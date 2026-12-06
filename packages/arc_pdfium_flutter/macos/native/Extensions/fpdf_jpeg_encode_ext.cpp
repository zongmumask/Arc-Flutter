// Copyright 2026 The Quill Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// JPEG encoding via the libjpeg-turbo symbols already linked into PDFium.
// MANGLE_JPEG_NAMES redirects jpeg_* calls to chromium_jpeg_*, so no system
// libjpeg and no vendored JPEG source are needed.

#include "fpdf_jpeg_encode_ext.h"

#include <csetjmp>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <limits>

#define MANGLE_JPEG_NAMES
#include "jpeglib.h"

#ifndef TRUE
#define TRUE 1
#endif
#ifndef FALSE
#define FALSE 0
#endif

namespace {

// libjpeg's default error manager calls exit(1) after any fatal error. Use a
// C++ exception (kept inside this translation unit) so a bad encode can be
// reported as FALSE to callers instead of terminating the conversion.
struct ErrorManager {
  jpeg_error_mgr base;
  jmp_buf jump;
};

void OnError(j_common_ptr cinfo) {
  auto* err = reinterpret_cast<ErrorManager*>(cinfo->err);
  longjmp(err->jump, 1);
}

void NoMessage(j_common_ptr, int) {}

}  // namespace

FPDF_BOOL FPDF_CALLCONV FPDFExt_EncodeJpeg(const unsigned char* rgb, int width,
                                           int height, int quality,
                                           unsigned char** out_bytes,
                                           size_t* out_len) {
  if (!rgb || !out_bytes || !out_len || width <= 0 || height <= 0 ||
      static_cast<size_t>(width) > std::numeric_limits<int>::max() / 3 ||
      static_cast<size_t>(height) > std::numeric_limits<unsigned long>::max() /
                                        static_cast<unsigned long>(width) / 3) {
    return FALSE;
  }
  quality = quality < 1 ? 1 : quality > 100 ? 100 : quality;

  jpeg_compress_struct cinfo{};
  ErrorManager jerr{};
  cinfo.err = jpeg_std_error(&jerr.base);
  jerr.base.error_exit = &OnError;
  jerr.base.emit_message = &NoMessage;
  jpeg_create_compress(&cinfo);
  if (setjmp(jerr.jump)) {
    jpeg_destroy_compress(&cinfo);
    return FALSE;
  }

  unsigned char* bytes = nullptr;
  unsigned long len = 0;
  jpeg_mem_dest(&cinfo, &bytes, &len);
  cinfo.image_width = static_cast<JDIMENSION>(width);
  cinfo.image_height = static_cast<JDIMENSION>(height);
  cinfo.input_components = 3;
  cinfo.in_color_space = JCS_RGB;
  jpeg_set_defaults(&cinfo);
  jpeg_set_quality(&cinfo, quality, TRUE);
  jpeg_start_compress(&cinfo, TRUE);
  const size_t stride = static_cast<size_t>(width) * 3;
  while (cinfo.next_scanline < cinfo.image_height) {
    JSAMPROW row = const_cast<unsigned char*>(
        rgb + static_cast<size_t>(cinfo.next_scanline) * stride);
    jpeg_write_scanlines(&cinfo, &row, 1);
  }
  jpeg_finish_compress(&cinfo);
  jpeg_destroy_compress(&cinfo);

  if (!bytes || len == 0) {
    std::free(bytes);
    return FALSE;
  }
  *out_bytes = bytes;
  *out_len = static_cast<size_t>(len);
  return TRUE;
}
