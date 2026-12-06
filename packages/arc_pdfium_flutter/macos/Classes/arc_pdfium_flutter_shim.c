#include "arc_pdfium_flutter_shim.h"

#include "fpdf_pagelabel_ext.h"
#include "fpdfview.h"

#include <string.h>

void ArcPdf_InitLibrary(void) {
  FPDF_InitLibrary();
}

void ArcPdf_DestroyLibrary(void) {
  FPDF_DestroyLibrary();
}

ArcPdfDocument ArcPdf_LoadDocument(const char* path, const char* password) {
  return (ArcPdfDocument)FPDF_LoadDocument(path, password);
}

int ArcPdf_GetPageCount(ArcPdfDocument document) {
  return FPDF_GetPageCount((FPDF_DOCUMENT)document);
}

void ArcPdf_CloseDocument(ArcPdfDocument document) {
  FPDF_CloseDocument((FPDF_DOCUMENT)document);
}

ArcPdfPage ArcPdf_LoadPage(ArcPdfDocument document, int index) {
  return (ArcPdfPage)FPDF_LoadPage((FPDF_DOCUMENT)document, index);
}

float ArcPdf_GetPageWidth(ArcPdfPage page) {
  return FPDF_GetPageWidthF((FPDF_PAGE)page);
}

float ArcPdf_GetPageHeight(ArcPdfPage page) {
  return FPDF_GetPageHeightF((FPDF_PAGE)page);
}

void ArcPdf_ClosePage(ArcPdfPage page) {
  FPDF_ClosePage((FPDF_PAGE)page);
}

ArcPdfBitmap ArcPdf_CreateBitmap(int width, int height) {
  return (ArcPdfBitmap)FPDFBitmap_CreateEx(width, height, 4, NULL, 0);
}

void ArcPdf_RenderPage(ArcPdfBitmap bitmap,
                       ArcPdfPage page,
                       int width,
                       int height) {
  FPDF_RenderPageBitmap((FPDF_BITMAP)bitmap, (FPDF_PAGE)page, 0, 0, width,
                        height, 0, 0);
}

unsigned char* ArcPdf_GetBitmapBuffer(ArcPdfBitmap bitmap) {
  return (unsigned char*)FPDFBitmap_GetBuffer((FPDF_BITMAP)bitmap);
}

int ArcPdf_GetBitmapStride(ArcPdfBitmap bitmap) {
  return FPDFBitmap_GetStride((FPDF_BITMAP)bitmap);
}

void ArcPdf_DestroyBitmap(ArcPdfBitmap bitmap) {
  FPDFBitmap_Destroy((FPDF_BITMAP)bitmap);
}

int ArcPdf_SetPageLabels(ArcPdfDocument document,
                         int count,
                         const char* prefix,
                         int style,
                         int start_number) {
  FPDFPAGE_LabelRange range;
  range.first_index = 0;
  range.prefix = prefix;
  range.style = (FPDFPAGELABEL_STYLE)style;
  range.start_number = start_number;
  return FPDF_DocumentSetPageLabels((FPDF_DOCUMENT)document, &range, 1) ? count
                                                                       : 0;
}

int ArcPdf_GetPageLabelPrefix(ArcPdfDocument document,
                              char* out,
                              int capacity) {
  FPDFPAGE_LabelRange* ranges = NULL;
  int count = 0;
  if (!FPDF_DocumentGetPageLabelRanges((FPDF_DOCUMENT)document, &ranges,
                                       &count)) {
    return -1;
  }
  if (count < 1 || ranges == NULL || ranges->prefix == NULL || capacity < 1) {
    if (ranges != NULL) {
      FPDF_DocumentFreePageLabelRanges(ranges, count);
    }
    return count;
  }
  strncpy(out, ranges->prefix, (size_t)(capacity - 1));
  out[capacity - 1] = '\0';
  FPDF_DocumentFreePageLabelRanges(ranges, count);
  return count;
}
