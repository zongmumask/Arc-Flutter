#ifndef ARCPDFIUM_FLUTTER_SHIM_H_
#define ARCPDFIUM_FLUTTER_SHIM_H_

#include <stddef.h>
#include <stdint.h>

#if defined(_WIN32)
#define ARCPDF_FLUTTER_EXPORT __declspec(dllexport)
#else
#define ARCPDF_FLUTTER_EXPORT __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

// Pure C bridge. The prebuilt PDFium archive keeps its core FPDF_* symbols
// private; these exported wrappers are compiled with the plugin and can call
// both the core API and the ArcPDFium extension API.
typedef void* ArcPdfDocument;
typedef void* ArcPdfPage;
typedef void* ArcPdfBitmap;

ARCPDF_FLUTTER_EXPORT void ArcPdf_InitLibrary(void);
ARCPDF_FLUTTER_EXPORT void ArcPdf_DestroyLibrary(void);

ARCPDF_FLUTTER_EXPORT ArcPdfDocument ArcPdf_LoadDocument(
    const char* path,
    const char* password);
ARCPDF_FLUTTER_EXPORT int ArcPdf_GetPageCount(ArcPdfDocument document);
ARCPDF_FLUTTER_EXPORT void ArcPdf_CloseDocument(ArcPdfDocument document);

ARCPDF_FLUTTER_EXPORT ArcPdfPage ArcPdf_LoadPage(ArcPdfDocument document,
                                                 int index);
ARCPDF_FLUTTER_EXPORT float ArcPdf_GetPageWidth(ArcPdfPage page);
ARCPDF_FLUTTER_EXPORT float ArcPdf_GetPageHeight(ArcPdfPage page);
ARCPDF_FLUTTER_EXPORT void ArcPdf_ClosePage(ArcPdfPage page);

ARCPDF_FLUTTER_EXPORT ArcPdfBitmap ArcPdf_CreateBitmap(int width, int height);
ARCPDF_FLUTTER_EXPORT void ArcPdf_RenderPage(ArcPdfBitmap bitmap,
                                             ArcPdfPage page,
                                             int width,
                                             int height);
ARCPDF_FLUTTER_EXPORT unsigned char* ArcPdf_GetBitmapBuffer(
    ArcPdfBitmap bitmap);
ARCPDF_FLUTTER_EXPORT int ArcPdf_GetBitmapStride(ArcPdfBitmap bitmap);
ARCPDF_FLUTTER_EXPORT void ArcPdf_DestroyBitmap(ArcPdfBitmap bitmap);

// Extension call that requires the core internal headers at compile time.
ARCPDF_FLUTTER_EXPORT int ArcPdf_SetPageLabels(ArcPdfDocument document,
                                               int count,
                                               const char* prefix,
                                               int style,
                                               int start_number);
ARCPDF_FLUTTER_EXPORT int ArcPdf_GetPageLabelPrefix(ArcPdfDocument document,
                                                    char* out,
                                                    int capacity);

#ifdef __cplusplus
}  // extern "C"
#endif

#endif  // ARCPDFIUM_FLUTTER_SHIM_H_
