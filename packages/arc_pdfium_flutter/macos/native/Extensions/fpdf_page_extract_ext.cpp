// Copyright 2026 The Quill Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// PDF page data extraction (P1: 对标 Stirling extract/PageReader.read +
// GlyphCollector). Reads CPDF_TextPage::CharInfo so each glyph carries what the
// public FPDFText_* API drops: render mode (invisible/hidden), effective font
// size from the text matrix, font descent/space metrics and rotation.

#include "fpdf_page_extract_ext.h"

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <limits>

#include "core/fpdfapi/font/cpdf_font.h"
#include "core/fpdfapi/page/cpdf_annotcontext.h"
#include "core/fpdfapi/page/cpdf_image.h"
#include "core/fpdfapi/page/cpdf_imageobject.h"
#include "core/fpdfapi/page/cpdf_textobject.h"
#include "core/fpdfapi/parser/cpdf_array.h"
#include "core/fpdfapi/parser/cpdf_dictionary.h"
#include "core/fpdfapi/parser/cpdf_number.h"
#include "core/fpdfdoc/cpdf_annot.h"
#include "core/fpdftext/cpdf_textpage.h"
#include "core/fxge/dib/cfx_dibbase.h"
#include "core/fxcrt/fx_coordinates.h"
#include "core/fxcrt/retain_ptr.h"
#include "fpdf_text.h"
#include "fpdfsdk/cpdfsdk_helpers.h"

namespace {
constexpr double kPi = 3.14159265358979323846;
constexpr double kRadToDeg = 180.0 / kPi;

// Read a CID font's raw /W width as a float. PDFium's CPDF_Font::GetCharWidth
// truncates these values to int; PDFBox keeps them exact. Mirrors the PDF spec
// /W forms: c [w...] and cFirst cLast w. Missing entries use /DW (default 1000).
double CidWidthEm(const CPDF_Dictionary* dict, uint32_t code) {
  RetainPtr<const CPDF_Array> w = dict ? dict->GetArrayFor("W") : nullptr;
  double fallback = dict ? dict->GetFloatFor("DW") : 0.0;
  if (fallback == 0.0)
    fallback = 1000.0;
  if (!w)
    return fallback;
  size_t i = 0;
  while (i < w->size()) {
    RetainPtr<const CPDF_Object> first_obj = w->GetObjectAt(i++);
    if (!first_obj || !first_obj->IsNumber())
      break;
    const uint32_t first = static_cast<uint32_t>(first_obj->AsNumber()->GetNumber());
    if (i >= w->size())
      break;
    RetainPtr<const CPDF_Object> second = w->GetObjectAt(i);
    if (second && second->IsArray()) {
      RetainPtr<const CPDF_Array> values(second->AsArray());
      for (size_t k = 0; k < values->size(); ++k) {
        if (first + k == code) {
          RetainPtr<const CPDF_Number> num = values->GetNumberAt(k);
          return num ? num->GetNumber() : fallback;
        }
      }
      i++;
      continue;
    }
    if (i + 1 >= w->size() || !second->IsNumber())
      break;
    const uint32_t last = static_cast<uint32_t>(second->AsNumber()->GetNumber());
    RetainPtr<const CPDF_Number> num = w->GetNumberAt(i + 1);
    const double width = num ? num->GetNumber() : fallback;
    if (code >= first && code <= last)
      return width;
    i += 2;
  }
  return fallback;
}
}  // namespace

// pdfium public headers in this build don't expose plain TRUE/FALSE macros.
#ifndef TRUE
#define TRUE 1
#endif
#ifndef FALSE
#define FALSE 0
#endif

extern "C" {

FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_TextPage_GetGlyphRaw(
    FPDF_TEXTPAGE text_page, int index, FPDFExt_RawGlyph* out) {
  if (!text_page || index < 0 || !out)
    return FALSE;
  CPDF_TextPage* tp = CPDFTextPageFromFPDFTextPage(text_page);
  if (!tp || index >= tp->CountChars())
    return FALSE;
  const CPDF_TextPage::CharInfo& ci =
      tp->GetCharInfo(static_cast<size_t>(index));
  out->unicode = ci.unicode();
  out->char_code = ci.char_code();
  out->char_type = static_cast<int>(ci.char_type());
  out->seq = index;
  out->origin_x = ci.origin().x;
  out->origin_y = ci.origin().y;
  out->left = ci.char_box().left;
  out->right = ci.char_box().right;
  out->top = ci.char_box().top;
  out->bottom = ci.char_box().bottom;
  const CFX_Matrix& m = ci.matrix();
  const double szx = std::hypot(static_cast<double>(m.a), static_cast<double>(m.b));
  const double szy = std::hypot(static_cast<double>(m.c), static_cast<double>(m.d));
  out->angle = std::atan2(static_cast<double>(m.b), static_cast<double>(m.a)) * kRadToDeg;
  int dir = static_cast<int>(std::lround(out->angle)) % 360;
  if (dir < 0)
    dir += 360;
  // Effective size = text-matrix scale on the reading axis (Stirling
  // GlyphCollector.fontSize); sanity window [0.5, 400]pt, then the nominal
  // /FontSize, then the box height.
  double size = (dir % 180 != 0) ? szx : szy;
  if (size <= 0.5 || size > 400.0) {
    size = FPDFText_GetFontSize(text_page, index);
    if (size <= 0.5 || size > 400.0)
      size = std::max((out->top - out->bottom) * 1.4, 4.0);
  }
  out->size = size;
  // Stirling horizontalScale: along/across reading axis, clamped to [0.2, 5].
  const double along = (dir % 180 != 0) ? szy : szx;
  const double across = (dir % 180 != 0) ? szx : szy;
  double hscale = across > 0.5 ? along / across : 1.0;
  out->hscale = (hscale > 0.2 && hscale < 5.0) ? hscale : 1.0;

  // Stirling metrics(): defaults 0.8/0.2 em, overridden by descriptor values.
  out->ascent = 0.8 * size;
  out->descent = 0.2 * size;
  out->space_width = 0.27 * size;
  out->render_mode = -1;
  out->invisible = 0;
  const CPDF_TextObject* to = ci.text_object();
  if (!to)
    return TRUE;
  const TextRenderingMode mode = to->GetTextRenderMode();
  out->render_mode = static_cast<int>(mode);
  out->invisible = (mode == TextRenderingMode::MODE_INVISIBLE ||
                    mode == TextRenderingMode::MODE_CLIP)
                       ? 1
                       : 0;
  RetainPtr<CPDF_Font> font = to->GetFont();
  if (font) {
    // Font descriptor ascent/descent in 1000-unit space (Stirling metrics():
    // clamped to [0.5,1.2] / [0.05,0.45] em, else the 0.8/0.2 default).
    const double ac = font->GetTypeAscent() / 1000.0;
    const double dc = -font->GetTypeDescent() / 1000.0;
    if (ac >= 0.5 && ac <= 1.2)
      out->ascent = ac * size;
    if (dc >= 0.05 && dc <= 0.45)
      out->descent = dc * size;
    // Space advance = font /Widths space (1000-unit) x hscale (Stirling
    // spaceWidth), clamped to [0.15, 0.4] em.
    uint32_t space_code = font->CharCodeFromUnicode(L' ');
    if (space_code == CPDF_Font::kInvalidCharCode && !font->IsCIDFont())
      space_code = 0x20;  // standard encoding: space is code 32.
    int space_adv = space_code != CPDF_Font::kInvalidCharCode
                        ? font->GetCharWidth(space_code)
                        : 0;
    if (space_adv > 0 && !font->IsCIDFont()) {
      RetainPtr<const CPDF_Array> m = font->GetFontDict()->GetArrayFor("FontMatrix");
      if (m && m->size() > 0 && m->GetFloatAt(0) > 0)
        space_adv = static_cast<int>(space_adv * static_cast<double>(m->GetFloatAt(0)) / 0.001);
    }
    if (space_adv > 0) {
      double em = space_adv / 1000.0;
      em = std::max(0.15, std::min(0.4, em));
      out->space_width = em * size * out->hscale;
    }
  }
  return TRUE;
}

FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_TextPage_GetGlyphFontBBox(
    FPDF_TEXTPAGE text_page, int index, double* out_min_x, double* out_max_x,
    double* out_min_y, double* out_max_y) {
  if (!text_page || index < 0 || !out_min_x || !out_max_x || !out_min_y ||
      !out_max_y)
    return FALSE;
  CPDF_TextPage* tp = CPDFTextPageFromFPDFTextPage(text_page);
  if (!tp || index >= tp->CountChars())
    return FALSE;
  const CPDF_TextObject* to =
      tp->GetCharInfo(static_cast<size_t>(index)).text_object();
  if (!to)
    return FALSE;
  RetainPtr<CPDF_Font> font = to->GetFont();
  if (!font)
    return FALSE;
  const FX_RECT rect =
      font->GetCharBBox(tp->GetCharInfo(static_cast<size_t>(index)).char_code());
  *out_min_x = rect.left;
  *out_max_x = rect.right;
  *out_min_y = rect.bottom;
  *out_max_y = rect.top;
  return TRUE;
}

FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_TextPage_GetGlyphWidthEm(
    FPDF_TEXTPAGE text_page, int index, double* out_width_em) {
  if (!text_page || !out_width_em)
    return FALSE;
  CPDF_TextPage* tp = CPDFTextPageFromFPDFTextPage(text_page);
  if (!tp || index < 0 || index >= tp->CountChars())
    return FALSE;
  const CPDF_TextObject* to =
      tp->GetCharInfo(static_cast<size_t>(index)).text_object();
  if (!to)
    return FALSE;
  const CPDF_TextPage::CharInfo& info = tp->GetCharInfo(static_cast<size_t>(index));
  // RTL shaping pieces (CharType::kPiece) can carry kInvalidCharCode: PDFium
  // has already applied the ligature advance in the glyph origin, but there is
  // no font /Width entry for that synthetic code. Reporting font->GetCharWidth
  // here would fabricate the font's default width and overwrite the real
  // positioned advance in the caller. Signal "no width" instead.
  if (info.char_code() == CPDF_Font::kInvalidCharCode)
    return FALSE;
  RetainPtr<CPDF_Font> font = to->GetFont();
  if (!font)
    return FALSE;
  // PDF font widths are floats (e.g. 782.4) but CPDF_Font::GetCharWidth
  // returns int and truncates. PDFBox reads the raw float. Mirror PDFium's
  // LoadCharWidths indexing against the font dict, but keep the float.
  if (font->IsCIDFont()) {
    RetainPtr<const CPDF_Array> descendants =
        font->GetFontDict()->GetArrayFor("DescendantFonts");
    RetainPtr<const CPDF_Dictionary> cid_dict =
        descendants && descendants->size() == 1 ? descendants->GetDictAt(0) : nullptr;
    if (cid_dict && cid_dict->GetArrayFor("W")) {
      *out_width_em = CidWidthEm(cid_dict.Get(), info.char_code());
      return TRUE;
    }
  } else {
    RetainPtr<const CPDF_Array> widths = font->GetFontDict()->GetArrayFor("Widths");
    if (widths) {
      const uint32_t code = info.char_code();
      const size_t first = font->GetFontDict()->GetIntegerFor("FirstChar", 0);
      if (code >= first && code - first < widths->size()) {
        RetainPtr<const CPDF_Number> num = widths->GetNumberAt(code - first);
        if (num) {
          double raw = num->GetNumber();
          RetainPtr<const CPDF_Array> m = font->GetFontDict()->GetArrayFor("FontMatrix");
          if (m && m->size() > 0 && m->GetFloatAt(0) > 0)
            raw *= static_cast<double>(m->GetFloatAt(0)) / 0.001;
          *out_width_em = raw;
          return TRUE;
        }
      }
    }
  }
  double raw = font->GetCharWidth(info.char_code());
  if (!font->IsCIDFont()) {
    // PDFBox normalizes /Widths through /FontMatrix to 1/1000 em. PDFium
    // keeps the raw font units (e.g. 102 with /FontMatrix [0.00833334 ...]).
    RetainPtr<const CPDF_Array> m = font->GetFontDict()->GetArrayFor("FontMatrix");
    if (m && m->size() > 0 && m->GetFloatAt(0) > 0) {
      raw *= static_cast<double>(m->GetFloatAt(0)) / 0.001;
    }
  }
  *out_width_em = raw;
  return TRUE;
}

FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_ImageObj_IsSolidStencil(
    FPDF_PAGEOBJECT image_object, int* out_solid) {
  if (!out_solid)
    return FALSE;
  *out_solid = 0;
  if (!image_object)
    return FALSE;
  CPDF_PageObject* page_object = CPDFPageObjectFromFPDFPageObject(image_object);
  const CPDF_ImageObject* image = page_object ? page_object->AsImage() : nullptr;
  if (!image)
    return FALSE;
  RetainPtr<CPDF_Image> cpdf_image = image->GetImage();
  if (!cpdf_image || !cpdf_image->IsMask())
    return TRUE;
  RetainPtr<CFX_DIBBase> dib = cpdf_image->LoadDIBBase();
  if (!dib || !dib->IsMaskFormat())
    return TRUE;
  const int width = dib->GetWidth();
  const int height = dib->GetHeight();
  if (width <= 0 || height <= 0)
    return TRUE;
  int painted = 0;
  for (int y = 0; y < height; ++y) {
    pdfium::span<const uint8_t> scanline = dib->GetScanline(y);
    for (int x = 0; x < width; ++x) {
      const uint8_t bit = static_cast<uint8_t>((scanline[static_cast<size_t>(x / 8)] >> (7 - (x % 8))) & 1);
      painted += bit;
    }
  }
  *out_solid = painted * 20 >= width * height * 19 ? 1 : 0;
  return TRUE;
}

FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_TextPage_IsType3Font(
    FPDF_TEXTPAGE text_page, int index, int* out_type3) {
  if (!text_page || !out_type3)
    return FALSE;
  CPDF_TextPage* tp = CPDFTextPageFromFPDFTextPage(text_page);
  if (!tp || index < 0 || index >= tp->CountChars())
    return FALSE;
  const CPDF_TextObject* to = tp->GetCharInfo(static_cast<size_t>(index)).text_object();
  RetainPtr<CPDF_Font> font = to ? to->GetFont() : nullptr;
  if (!font)
    return FALSE;
  *out_type3 = font->IsType3Font() ? 1 : 0;
  return TRUE;
}

FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_TextPage_GetGlyphAdvance(
    FPDF_TEXTPAGE text_page, int index, double* out_advance) {
  if (!text_page || !out_advance)
    return FALSE;
  CPDF_TextPage* tp = CPDFTextPageFromFPDFTextPage(text_page);
  if (!tp || index < 0 || index >= tp->CountChars())
    return FALSE;
  const CPDF_TextPage::CharInfo& ci = tp->GetCharInfo(static_cast<size_t>(index));
  const CPDF_TextObject* to = ci.text_object();
  if (!to)
    return FALSE;
  const std::vector<float>& positions = to->GetCharPositions();
  if (positions.empty())
    return FALSE;
  // PDFBox computes TextPosition.getWidthOfSpace() once per text-show object
  // from its first glyph (endX-startX) and reuses that value for the whole
  // object. Mirror that instead of using the current glyph's advance.
  const size_t at = 0;
  double advance = 0;
  if (at + 1 < positions.size())
    advance = positions[at + 1] - positions[at];
  else if (at > 0)
    advance = positions[at] - positions[at - 1];
  if (advance <= 0)
    return FALSE;
  *out_advance = advance;
  return TRUE;
}

FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_TextPage_GetGlyphOriginX(
    FPDF_TEXTPAGE text_page, int index, double* out_x) {
  if (!text_page || !out_x)
    return FALSE;
  CPDF_TextPage* tp = CPDFTextPageFromFPDFTextPage(text_page);
  if (!tp || index < 0 || index >= tp->CountChars())
    return FALSE;
  const auto& ci = tp->GetCharInfo(static_cast<size_t>(index));
  const CPDF_TextObject* to = ci.text_object();
  if (!to)
    return FALSE;
  // PDFium's CharInfo origin uses PDF font widths truncated to int. Replay the
  // same text object with the original float /Widths (PDFBox semantics),
  // preserving kerning / word & char spacing from the text object.
  RetainPtr<CPDF_Font> font = to->GetFont();
  if (!font || font->IsType3Font())
    return FALSE;
  const bool cid = font->IsCIDFont();
  RetainPtr<const CPDF_Array> widths;
  RetainPtr<const CPDF_Dictionary> cid_dict;
  size_t first = 0;
  if (cid) {
    RetainPtr<const CPDF_Array> descendants =
        font->GetFontDict()->GetArrayFor("DescendantFonts");
    if (descendants && descendants->size() == 1)
      cid_dict = descendants->GetDictAt(0);
    widths = cid_dict ? cid_dict->GetArrayFor("W") : nullptr;
    if (!widths)
      return FALSE;
  } else {
    widths = font->GetFontDict()->GetArrayFor("Widths");
    if (!widths)
      return FALSE;
    first = font->GetFontDict()->GetIntegerFor("FirstChar", 0);
  }
  const float fontSize = to->GetFontSize();
  const size_t n = to->CountItems();
  // Match the CharInfo origin to its text-object item: CharInfo origins are
  // page space, item origins are text space, so invert the text matrix first.
  size_t start = 0;
  double best = std::numeric_limits<double>::max();
  const CFX_Matrix& im = ci.matrix();
  const CFX_Matrix inv = im.GetInverse();
  CFX_PointF local = inv.Transform(ci.origin());
  for (size_t j = 0; j < n; ++j) {
    const auto item = to->GetItemInfo(j);
    const double d = std::fabs(item.origin_.x - local.x);
    if (d < best) {
      best = d;
      start = j;
    }
  }
  if (best > 0.5)
    return FALSE;
  double pos = 0;
  for (size_t i = 0; i < start; ++i) {
    const uint32_t code = to->GetItemInfo(i).char_code_;
    double w = 0;
    if (cid) {
      w = CidWidthEm(cid_dict.Get(), code);
    } else {
      if (code < first || code - first >= widths->size())
        return FALSE;
      RetainPtr<const CPDF_Number> num = widths->GetNumberAt(code - first);
      w = num ? num->GetNumber() : 0;
    }
    // PDFium char_positions_ already includes kerning; add only the
    // float-vs-int width delta to the existing origin.
    const int truncated = font->GetCharWidth(code);
    pos += (w - truncated) / 1000.0 * fontSize;
  }
  const CFX_Matrix& m = ci.matrix();
  *out_x = ci.origin().x + pos * std::hypot(m.a, m.b);
  return TRUE;
}

FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_TextPage_GetGlyphFontAscent(
    FPDF_TEXTPAGE text_page, int index, double* out_ascent,
    double* out_descent) {
  if (!text_page || !out_ascent || !out_descent)
    return FALSE;
  CPDF_TextPage* tp = CPDFTextPageFromFPDFTextPage(text_page);
  if (!tp || index < 0 || index >= tp->CountChars())
    return FALSE;
  const CPDF_TextObject* to =
      tp->GetCharInfo(static_cast<size_t>(index)).text_object();
  if (!to)
    return FALSE;
  RetainPtr<CPDF_Font> font = to->GetFont();
  if (!font)
    return FALSE;
  *out_ascent = font->GetTypeAscent();
  *out_descent = -font->GetTypeDescent();
  return TRUE;
}

FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_Annot_GetFieldType(
    FPDF_ANNOTATION annot, int* field_type) {
  if (!annot || !field_type)
    return FALSE;
  CPDF_AnnotContext* ctx = CPDFAnnotContextFromFPDFAnnotation(annot);
  if (!ctx)
    return FALSE;
  const CPDF_Dictionary* dict = ctx->GetAnnotDict();
  // /FT may live on the field dict; walk up /Parent (Stirling fieldType()).
  for (int depth = 0; dict && depth < 32; ++depth) {
    ByteString ft = dict->GetNameFor("FT");
    if (ft == "Tx") {
      *field_type = FPDFExt_FIELD_TEXT;
      return TRUE;
    }
    if (ft == "Btn") {
      *field_type = FPDFExt_FIELD_BUTTON;
      return TRUE;
    }
    if (ft == "Ch") {
      *field_type = FPDFExt_FIELD_CHOICE;
      return TRUE;
    }
    if (ft == "Sig") {
      *field_type = FPDFExt_FIELD_SIGNATURE;
      return TRUE;
    }
    if (ft == "Fd") {
      *field_type = FPDFExt_FIELD_FD;
      return TRUE;
    }
    if (ft.IsEmpty())
      break;
    return FALSE;
  }
  *field_type = FPDFExt_FIELD_NONE;
  return TRUE;
}

FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_PageObj_GetFillTransparency(
    FPDF_PAGEOBJECT page_object, double* out_fill_alpha, int* out_blend,
    int* out_soft_mask) {
  CPDF_PageObject* obj = CPDFPageObjectFromFPDFPageObject(page_object);
  if (!obj || !out_fill_alpha || !out_blend || !out_soft_mask)
    return FALSE;
  const CPDF_GeneralState& gs = obj->general_state();
  *out_fill_alpha = gs.GetFillAlpha();
  BlendMode blend = gs.GetBlendType();
  *out_blend = blend != BlendMode::kNormal ? TRUE : FALSE;
  *out_soft_mask = gs.GetSoftMask() ? TRUE : FALSE;
  return TRUE;
}

FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_Annot_HasNormalAppearance(
    FPDF_ANNOTATION annot) {
  if (!annot)
    return FALSE;
  CPDF_AnnotContext* ctx = CPDFAnnotContextFromFPDFAnnotation(annot);
  if (!ctx)
    return FALSE;
  const CPDF_Dictionary* dict = ctx->GetAnnotDict();
  if (!dict || !dict->KeyExist("AP"))
    return FALSE;
  const CPDF_Dictionary* ap = dict->GetDictFor("AP").Get();
  // Stirling drawn(): a normal (/N) appearance stream is present.
  return ap && ap->KeyExist("N");
}

}  // extern "C"