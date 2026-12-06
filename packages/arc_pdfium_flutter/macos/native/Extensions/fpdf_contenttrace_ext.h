#ifndef FPDF_CONTENTTRACE_EXT_H_
#define FPDF_CONTENTTRACE_EXT_H_

#include "fpdfview.h"
#include "core/fpdfapi/page/fpdf_contenttrace_hook.h"

#ifdef __cplusplus
extern "C" {
#endif

// 设置当前线程的有序绘制事件回调。回调期间 event.object 仅作为身份 token。
FPDF_EXPORT void FPDF_CALLCONV
FPDFExt_ContentTrace_SetCallback(FPDFExt_ContentTraceCallback callback, void* context);

// 清空回调并把序号归零；每次 FPDF_LoadPage 前调用。
FPDF_EXPORT void FPDF_CALLCONV
FPDFExt_ContentTrace_Clear();

#ifdef __cplusplus
}
#endif

#endif  // FPDF_CONTENTTRACE_EXT_H_
