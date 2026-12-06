// Copyright 2026 The Quill Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// PDF page data extraction for the Office export extensions (P1: 对标 Stirling
// extract/PageReader.read + GlyphCollector). The public FPDFText_* API offers
// text, boxes, angles and colours, but not the semantics Stirling's PageData
// needs: per-character render mode (invisible/hidden), effective font size
// (text-matrix scale, not the nominal /FontSize), font ascent/descent/space
// metrics, content order and rotation. This extension reads those from the
// text page's internal CharInfo (CPDF_TextPage) so callers can split glyphs
// into visible / hidden / rotated exactly like PageReader.build does.
//
// All geometry is PDF user space (pre-display-transform); the caller folds in
// the CropBox/rotate/fit-scale like Stirling PageReader.displayTransform.

#ifndef FPDF_PAGE_EXTRACT_EXT_H_
#define FPDF_PAGE_EXTRACT_EXT_H_

#include <stddef.h>

#include "fpdfview.h"

#ifdef __cplusplus
extern "C" {
#endif

// Full-per-character raw info (Stirling RawGlyph + font metrics, PDF user
// space). |char_type| mirrors CPDF_TextPage::CharType (0 normal, 1 generated,
// 2 not-unicode, 3 hyphen, 4 piece, 5 actual-text).
typedef struct FPDFExt_RawGlyph {
  unsigned int unicode;
  unsigned int char_code;
  int char_type;
  int seq;
  double origin_x, origin_y;  // glyph origin (baseline start), user space
  double left, right, top, bottom;  // glyph box, user space
  double angle;   // text-matrix rotation, degrees
  double hscale;  // horizontal/vertical scale ratio (Stirling horizontalScale)
  double size;    // effective font size, user-space points (~ Stirl. fontSize())
  double ascent;      // font ascent at this size, points
  double descent;     // font descent at this size, points
  double space_width; // font space advance at this size, points
  int render_mode;    // PDF TextRenderingMode 0..7, -1 when unknown
  int invisible;      // 1 when render mode paints nothing (render mode 3/7)
} FPDFExt_RawGlyph;

// Fill |out| for character |index| (0 .. FPDFText_CountChars-1).
// Returns TRUE on success.
FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_TextPage_GetGlyphRaw(
    FPDF_TEXTPAGE text_page, int index, FPDFExt_RawGlyph* out);

// Normalized glyph outline bbox in 1/1000 em (font units), matching PDFBox
// PDVectorFont.getNormalizedPath(code).getBounds2D(). Used by Stirling
// GlyphCollector.hang(): TeX big delimiters/radicals hang below the baseline.
// Returns FALSE for characters without a text object/font. |out| order is
// min_x, max_x, min_y, max_y.
FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_TextPage_GetGlyphFontBBox(
    FPDF_TEXTPAGE text_page, int index, double* out_min_x, double* out_max_x,
    double* out_min_y, double* out_max_y);

// Fractional font advance for character |index|, in 1/1000 em (unscaled).
// PDFium's CPDF_Font::GetCharWidth returns an int and truncates fractional
// /Widths entries (e.g. 782.4 -> 782), which accumulates into visible 0.2-0.8pt
// column-edge drift on LaTeX PDFs. PDFBox keeps the float, so Stirling's
// getWidthDirAdj() needs the original value. Reads the font dict's /Widths
// array with GetNumberAt/GetNumber; falls back to GetCharWidth when unavailable.
FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_TextPage_GetGlyphWidthEm(
    FPDF_TEXTPAGE text_page, int index, double* out_width_em);

// PDFBox-equivalent advance of the current glyph, in text-space points and
// before GlyphCollector's [0.15,0.4]em clamp. This is the value PDFBox exposes
// as TextPosition.getWidthOfSpace(): endX - startX, including the glyph width,
// Tc/Tw and TJ adjustments, but without the text matrix's horizontal scaling.
// Unlike GetGlyphWidthEm this accounts for Type3 CharProc wx/wy and keeps
// fractional /Widths. Returns FALSE for generated characters with no text
// object item (callers should fall back to their space-width path).
FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_TextPage_GetGlyphAdvance(
    FPDF_TEXTPAGE text_page, int index, double* out_advance);

// Non-zero when the glyph's font is a Type3 font. Needed by callers that must
// mirror PDFBox's special space-width path for fonts without a mapped space.
FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_TextPage_IsType3Font(
    FPDF_TEXTPAGE text_page, int index, int* out_type3);

// Mirrors PDFBox PDImage.isStencil() + GraphicsCollector.solid(): non-zero
// when the page object is an image mask whose painted coverage is at least
// 95%. Used to turn thin stencil images into PageGraphics rules.
FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_ImageObj_IsSolidStencil(
    FPDF_PAGEOBJECT image_object, int* out_solid);

// PDFBox-equivalent glyph origin x (same text object, replayed with original
// float /Widths instead of PDFium's truncated int widths). Kerning, word/char
// spacing and text matrix are preserved from PDFium's own text object.
FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_TextPage_GetGlyphOriginX(
    FPDF_TEXTPAGE text_page, int index, double* out_x);

// TrueType-style ascent/descent from the font descriptor in 1/1000 em, as
// PDFium reports it (synthesized when absent). Lets callers distinguish a
// real 689/194 descriptor from the synthesized 716/205 default.
FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_TextPage_GetGlyphFontAscent(
    FPDF_TEXTPAGE text_page, int index, double* out_ascent, double* out_descent);

// Graphics-state flags for a filled path, mirroring the parts of Java's
// GraphicsCollector.emit() that decide whether a fill is a normal shape or a
// masked/translucent area.  Call only for text, path or form objects.
//  - out_fill_alpha: /ca (non-stroking alpha), 0..1.
//  - out_blend: 1 when the blend mode is neither Normal nor Compatible.
//  - out_soft_mask: 1 when an /SMask is active.
FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_PageObj_GetFillTransparency(
    FPDF_PAGEOBJECT page_object, double* out_fill_alpha, int* out_blend,
    int* out_soft_mask);

// Annotation field type (/FT) for a widget annotation, walking the /Parent
// chain up to 32 levels (Stirling PageReader.fieldType). Writes one of the
// FPDFExt_FIELD_* values into |field_type|.
#define FPDFExt_FIELD_NONE 0
#define FPDFExt_FIELD_TEXT 1
#define FPDFExt_FIELD_BUTTON 2
#define FPDFExt_FIELD_CHOICE 3
#define FPDFExt_FIELD_SIGNATURE 4
#define FPDFExt_FIELD_FD 5
FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_Annot_GetFieldType(
    FPDF_ANNOTATION annot, int* field_type);

// TRUE when the annotation draws an appearance (AP dict has an /N normal
// stream) — Stirling PageReader.drawn().
FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_Annot_HasNormalAppearance(
    FPDF_ANNOTATION annot);

// DOCX font embedding (P4): copy the decoded embedded font program for a text
// character. |font_type| receives 1 (FontFile2/TrueType sfnt), 2 (FontFile3
// OpenType/CFF) or 0 (none). |out_family| receives the PDF /BaseFont name if
// non-null (malloc buffer, caller frees with free()). On success *out_bytes is
// a malloc buffer the caller must free() and *out_len its byte count.
// |max_bytes| bounds the copied program (0 = no limit).
FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_TextPage_GetEmbeddedFont(
    FPDF_TEXTPAGE text_page, int index, size_t max_bytes,
    unsigned char** out_bytes, size_t* out_len, int* out_font_type,
    char** out_family);

#ifdef __cplusplus
}  // extern "C"
#endif

#endif  // FPDF_PAGE_EXTRACT_EXT_H_