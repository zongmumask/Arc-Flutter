// Copyright 2026 The Quill Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// JPEG encoding for the Office export path. PDFium links its own copy of
// libjpeg-turbo with chromium_jpeg_* symbols; this ABI exposes that encoder
// so consumers do not need a system libjpeg or a second JPEG implementation.
// Input is tightly packed 24-bit RGB (R,G,B per pixel), output is a malloc'd
// JPEG byte stream that the caller releases with free().

#ifndef FPDF_JPEG_ENCODE_EXT_H_
#define FPDF_JPEG_ENCODE_EXT_H_

#include <stddef.h>

#include "fpdfview.h"

#ifdef __cplusplus
extern "C" {
#endif

// Encode |width|x|height| RGB pixels at |quality| (1..100) to a JPEG buffer.
// On success returns TRUE, sets *out_bytes to a malloc-allocated buffer and
// *out_len to its length; the caller must free(*out_bytes). Returns FALSE on
// invalid arguments or encoder failure, leaving the output parameters unset.
FPDF_EXPORT FPDF_BOOL FPDF_CALLCONV FPDFExt_EncodeJpeg(
    const unsigned char* rgb, int width, int height, int quality,
    unsigned char** out_bytes, size_t* out_len);

#ifdef __cplusplus
}  // extern "C"
#endif

#endif  // FPDF_JPEG_ENCODE_EXT_H_
