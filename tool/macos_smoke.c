// P1 native gate: load the built Flutter FFI framework, exercise PDFium core
// APIs through the exported C bridge and call one extension that depends on
// PDFium internal headers. The Dart UI runs the same sequence via dart:ffi.
#include "arc_pdfium_flutter_shim.h"

#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

#define RESOLVE(dst, name)                                                    \
  do {                                                                        \
    (dst) = dlsym(handle, name);                                              \
    if ((dst) == NULL) {                                                      \
      fprintf(stderr, "missing symbol: %s\n", name);                          \
      dlclose(handle);                                                        \
      return 2;                                                               \
    }                                                                         \
  } while (0)

int main(int argc, char** argv) {
  if (argc < 3) {
    fprintf(stderr, "usage: %s <framework-binary> <smoke.pdf>\n", argv[0]);
    return 64;
  }

  void* handle = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  if (handle == NULL) {
    fprintf(stderr, "dlopen failed: %s\n", dlerror());
    return 2;
  }

  void (*init)(void) = NULL;
  void (*destroy)(void) = NULL;
  ArcPdfDocument (*load_doc)(const char*, const char*) = NULL;
  int (*page_count)(ArcPdfDocument) = NULL;
  void (*close_doc)(ArcPdfDocument) = NULL;
  ArcPdfPage (*load_page)(ArcPdfDocument, int) = NULL;
  void (*close_page)(ArcPdfPage) = NULL;
  float (*page_width)(ArcPdfPage) = NULL;
  float (*page_height)(ArcPdfPage) = NULL;
  ArcPdfBitmap (*create_bitmap)(int, int) = NULL;
  void (*render_page)(ArcPdfBitmap, ArcPdfPage, int, int) = NULL;
  unsigned char* (*bitmap_buffer)(ArcPdfBitmap) = NULL;
  int (*bitmap_stride)(ArcPdfBitmap) = NULL;
  void (*destroy_bitmap)(ArcPdfBitmap) = NULL;
  int (*set_labels)(ArcPdfDocument, int, const char*, int, int) = NULL;
  int (*get_label)(ArcPdfDocument, char*, int) = NULL;

  RESOLVE(init, "ArcPdf_InitLibrary");
  RESOLVE(destroy, "ArcPdf_DestroyLibrary");
  RESOLVE(load_doc, "ArcPdf_LoadDocument");
  RESOLVE(page_count, "ArcPdf_GetPageCount");
  RESOLVE(close_doc, "ArcPdf_CloseDocument");
  RESOLVE(load_page, "ArcPdf_LoadPage");
  RESOLVE(close_page, "ArcPdf_ClosePage");
  RESOLVE(page_width, "ArcPdf_GetPageWidth");
  RESOLVE(page_height, "ArcPdf_GetPageHeight");
  RESOLVE(create_bitmap, "ArcPdf_CreateBitmap");
  RESOLVE(render_page, "ArcPdf_RenderPage");
  RESOLVE(bitmap_buffer, "ArcPdf_GetBitmapBuffer");
  RESOLVE(bitmap_stride, "ArcPdf_GetBitmapStride");
  RESOLVE(destroy_bitmap, "ArcPdf_DestroyBitmap");
  RESOLVE(set_labels, "ArcPdf_SetPageLabels");
  RESOLVE(get_label, "ArcPdf_GetPageLabelPrefix");

  init();
  ArcPdfDocument doc = load_doc(argv[2], "");
  if (doc == NULL) {
    fprintf(stderr, "ArcPdf_LoadDocument failed\n");
    destroy();
    dlclose(handle);
    return 1;
  }
  const int pages = page_count(doc);
  if (pages < 1) {
    fprintf(stderr, "document has no pages\n");
    close_doc(doc);
    destroy();
    dlclose(handle);
    return 1;
  }

  ArcPdfPage page = load_page(doc, 0);
  if (page == NULL) {
    fprintf(stderr, "ArcPdf_LoadPage failed\n");
    close_doc(doc);
    destroy();
    dlclose(handle);
    return 1;
  }
  const int width = (int)page_width(page);
  const int height = (int)page_height(page);
  ArcPdfBitmap bitmap = create_bitmap(width, height);
  if (bitmap == NULL) {
    fprintf(stderr, "ArcPdf_CreateBitmap failed\n");
    close_page(page);
    close_doc(doc);
    destroy();
    dlclose(handle);
    return 1;
  }
  unsigned char* pixels = bitmap_buffer(bitmap);
  const int stride = bitmap_stride(bitmap);
  memset(pixels, 0xff, (size_t)stride * (size_t)height);
  render_page(bitmap, page, width, height);
  int painted = 0;
  for (int i = 0; i < stride * height; ++i) {
    if (pixels[i] != 0xff) painted++;
  }
  destroy_bitmap(bitmap);
  close_page(page);
  if (painted == 0) {
    fprintf(stderr, "rendered page is blank\n");
    close_doc(doc);
    destroy();
    dlclose(handle);
    return 1;
  }

  if (set_labels(doc, 1, "P1-", 1, 1) < 1) {
    fprintf(stderr, "ArcPdf_SetPageLabels failed\n");
    close_doc(doc);
    destroy();
    dlclose(handle);
    return 1;
  }
  char prefix[128] = {0};
  const int label_count = get_label(doc, prefix, sizeof(prefix));
  if (label_count < 1 || strcmp(prefix, "P1-") != 0) {
    fprintf(stderr, "extension readback failed: %d / %s\n", label_count, prefix);
    close_doc(doc);
    destroy();
    dlclose(handle);
    return 1;
  }

  close_doc(doc);
  destroy();
  dlclose(handle);
  printf("P1 macOS smoke: OK (pages=%d, painted=%d, prefix=%s)\n",
         pages, painted, prefix);
  return 0;
}
