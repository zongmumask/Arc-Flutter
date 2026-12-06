// ArcPDFium 有序绘制事件 hook（PDFium 内核侧最小侵入点）。
// 在 CPDF_PageObjectHolder::AppendPageObject() 中调用；事件顺序即内容流解析顺序。
#ifndef CORE_FPDFAPI_PAGE_FPDF_CONTENTTRACE_HOOK_H_
#define CORE_FPDFAPI_PAGE_FPDF_CONTENTTRACE_HOOK_H_

#include <cstddef>
#include <cstdint>

#include "core/fpdfapi/page/cpdf_pageobject.h"
#include "core/fpdfapi/page/cpdf_pathobject.h"

extern "C" {

struct FPDFExt_ContentTraceEvent {
  int kind;  // CPDF_PageObject::Type: 1=Text, 2=Path, 3=Image, 4=Shading, 5=Form
  uint64_t order;
  float left;
  float bottom;
  float right;
  float top;
  const void* object;  // CPDF_PageObject*，仅在当前解析批次内作为身份 token
  int paintKind;       // 0=无填充,1=winding,2=evenodd；stroke 见 lower bit
};

typedef void (*FPDFExt_ContentTraceCallback)(const FPDFExt_ContentTraceEvent*, void*);

void FPDFExt_ContentTrace_SetCallback(FPDFExt_ContentTraceCallback callback, void* context);
void FPDFExt_ContentTrace_Reset();

}  // extern "C"

namespace pdfium_contenttrace {

inline thread_local FPDFExt_ContentTraceCallback callback = nullptr;
inline thread_local void* context = nullptr;
inline thread_local uint64_t order = 0;

inline void Reset() {
  order = 0;
}

inline void Emit(const CPDF_PageObject* object) {
  if (callback == nullptr || object == nullptr) {
    return;
  }
  const CFX_FloatRect& r = object->GetRect();
  FPDFExt_ContentTraceEvent event;
  event.kind = static_cast<int>(object->GetType());
  event.order = ++order;
  event.left = r.left;
  event.bottom = r.bottom;
  event.right = r.right;
  event.top = r.top;
  event.object = object;
  event.paintKind = 0;
  if (object->GetType() == CPDF_PageObject::Type::kPath) {
    const auto* path = static_cast<const CPDF_PathObject*>(object);
    event.paintKind = static_cast<int>(path->filltype());
    if (path->stroke()) event.paintKind |= 4;
  }
  callback(&event, context);
}

}  // namespace pdfium_contenttrace

#endif  // CORE_FPDFAPI_PAGE_FPDF_CONTENTTRACE_HOOK_H_
