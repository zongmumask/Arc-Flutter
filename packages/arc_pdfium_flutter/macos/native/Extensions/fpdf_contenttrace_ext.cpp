#include "fpdf_contenttrace_ext.h"

FPDF_EXPORT void FPDF_CALLCONV
FPDFExt_ContentTrace_SetCallback(FPDFExt_ContentTraceCallback callback, void* context) {
  pdfium_contenttrace::callback = callback;
  pdfium_contenttrace::context = context;
  pdfium_contenttrace::Reset();
}

FPDF_EXPORT void FPDF_CALLCONV
FPDFExt_ContentTrace_Clear() {
  pdfium_contenttrace::callback = nullptr;
  pdfium_contenttrace::context = nullptr;
  pdfium_contenttrace::Reset();
}
