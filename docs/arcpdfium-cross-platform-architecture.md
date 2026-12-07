# ArcPDFium 跨平台架构

> 范围：单一 Flutter 工程 `/Users/Daniel/Projects/Arc-Flutter`，目标平台 macOS / iOS / Windows / Linux / Android。本文描述目标架构；当前实现状态以“已实现 / 规划中”标注。

## 1. 设计目标

1. **一个工程**：Dart API、ABI 契约、烟测、CI 在五个平台共用；平台差异只体现在 native 构建脚本和产物格式。
2. **内核同源**：PDFium 二进制、公共头、内部头镜像、扩展源码必须来自同一 revision；接口漂移由清单校验提前发现。
3. **扩展可用**：ArcPDFium 的扩展 `.cpp` 在消费端编译，因此可直接 include `core/`、`fpdfsdk/`、`constants/` 等 PDFium 内部头，并在各平台保持同一套 C 接口。
4. **上层隔离**：Dart 只通过导出的纯 C ABI 调用内核；不接触 PDFium 内部符号、不持有 native 指针、不做并发引擎调用。
5. **可验收**：每个平台有统一的“打开 → 渲染首屏 → 调用扩展 → 关闭”烟测；CI 采用分层 gate。

## 2. 架构总览

```mermaid
flowchart TB
  subgraph App["Flutter App（lib/main.dart）"]
    UI["P2 Inspect 页 / 后续阅读器 UI"]
  end

  subgraph Wrapper["Dart L2（packages/arc_pdf/lib）"]
    DOC["PdfDocument / PdfPage / Text / Undo / Save"]
  end

  subgraph Dart["Dart L1（packages/arc_pdfium/lib）"]
    API["ArcPdfiumEngine 公共 API"]
    EXEC["进程唯一引擎 isolate<br/>typed command / reply / error"]
    BIND["ffigen 生成的 ArcPdfiumBindings"]
  end

  subgraph Bridge["C 桥接层（macos/Classes，其他平台同构）"]
    SHIM["ArcPdf_* 导出函数<br/>Init / Load / Render / Label 等"]
  end

  subgraph Native["平台原生层"]
    EXT["ArcPDFium Extensions/*.cpp<br/>（消费端编译，使用内部头）"]
    CORE["PDFium 静态库<br/>（同源预构建）"]
    HB["HarfBuzz 静态库"]
  end

  UI --> DOC
  DOC --> API
  API --> EXEC
  EXEC --> BIND
  BIND -->|dart:ffi| SHIM
  SHIM --> EXT
  SHIM --> CORE
  EXT --> CORE
  CORE --> HB
```

## 3. 四层契约

| 层 | 内容 | 当前状态 |
|---|---|---|
| L1 产物 | PDFium / HarfBuzz 预构建库、同源内部头镜像、扩展源码 | 已实现 macOS |
| L1 绑定 | `arc_pdfium_shim.h` 导出的纯 C 函数 + `ffigen` 绑定 | 已实现 |
| L1 引擎 | 进程唯一串行执行器、ready/error handshake、typed reply | 已实现最小形态 |
| L2 wrapper | `arc_pdf` 的 `PdfDocument` / 值模型 / 结构化错误 | P2 骨架已建立 |
| L3 UI | 阅读器、缓存、撤销、通知等 | 规划中；当前为 P2 inspect 页 |

### 3.1 L1：同源产物

`native/manifest.json` 记录：

- PDFium revision：`2b52a82ab8170966f08beec1c1bf1aa3d67b6b55`
- 每平台库的路径与 sha256
- 公共头、内部头、扩展源码逐文件 sha256
- 编译参数（C++ 标准、系统框架、链接库）

`tool/verify_artifacts.py --check --target macos` 在 CI 和本地 gate 中执行。升级 PDFium 时，必须同时升级库、内部头镜像、扩展源码和 manifest，否则会在编译期或清单校验期失败。

### 3.2 L2：C 桥接与 FFI 绑定

预构建 PDFium 静态库中的核心 `FPDF_*` 符号在本项目中是本地符号（`nm` 显示小写 `t`），不能直接被 Dart `dlsym` 到。因此不直接绑定核心符号，而是新增一层**随插件编译并显式导出**的 C 桥接：

- 头文件：`macos/Classes/arc_pdfium_shim.h`
- 实现：`macos/Classes/arc_pdfium_shim.c`
- 导出函数：`ArcPdf_InitLibrary`、`ArcPdf_LoadDocument`、`ArcPdf_RenderPage`、`ArcPdf_SetPageLabels` 等
- 生成绑定：`lib/src/arc_pdfium_bindings.dart`，由 `dart run ffigen --config ffigen.yaml` 生成

这样 Dart 只依赖稳定的 `ArcPdf_*` 接口，PDFium 内部符号可见性不再影响上层。

### 3.3 L3：线程与执行域

PDFium 不是线程安全的。当前实现把全部调用放进一个引擎 isolate：

- UI isolate 只发送可序列化命令；
- 引擎 isolate 持有所有 native 对象，Init/Destroy 在此完成；
- 文档/页面/位图句柄不返回 Dart UI 层；
- 组合操作可在同一 isolate turn 内完成，避免重入死锁。

规划中的三个固定域：

| 域 | 职责 | 当前 |
|---|---|---|
| UI | 模型、Undo、事件通知 | 规划中 |
| Engine | 唯一 PDFium 串行执行器 | 已实现最小形态 |
| Decode/OCR | 无状态图片解码与识别 | 规划中 |

### 3.4 L4：UI 与事件

当前 `lib/main.dart` 是 P1 烟测页，显示：

- 页数与页面尺寸
- 首屏渲染的非背景字节数
- 扩展写入并读回的页面标签前缀

后续阅读器采用按文档实例隔离的类型化事件，不使用全局 `Any?` 事件总线；渲染缓存键必须包含 page index、scale bucket、theme、flags、content version。

## 4. 扩展代码策略

ArcPDFium 扩展中约 21/24 个 `.cpp` 依赖 PDFium 内部头，因此**不能只链接 PDFium，还必须把扩展源码一起编译**。

macOS 插件 podspec 做三件事：

1. `source_files` 纳入 `Classes/**/*.{c,h}` 与 `native/Extensions/**/*.{cpp,h}`；
2. `HEADER_SEARCH_PATHS` 指向内部头镜像、公共头、HarfBuzz/FreeType/libjpeg 头；
3. `vendored_frameworks` 链接同源 `Pdfium.xcframework` 和 `HarfBuzz.xcframework`。

已处理的 API 漂移：

- `CPDF_Path::IsRect()` → `CPDF_Path::GetRectOppositeCorner()`；
- `FPDFPAGE_LabelRange::styleAsInt` → `style`；
- PageLabels 必须是包含 `/Nums` 的数字树字典，不能直接把数组挂到 `/PageLabels`。

## 5. 平台构建矩阵

| 平台 | 产物格式 | 现状 | 后续动作 |
|---|---|---|---|
| macOS | XCFramework / Mach-O framework | 已实现 | 补充 Release 签名与 SPM 支持 |
| iOS | 同 XCFramework 的 device/simulator slice | 规划中 | podspec 增补 iOS platform 与签名配置 |
| Windows | `.lib` + DLL | 规划中 | 产出同源静态库，CMake 编译扩展并链接 |
| Linux | `.a` + `.so` | 规划中 | 同上，CMake 集成 |
| Android | 各 ABI `.so` | 规划中 | 构建 arm64 等 ABI 库，CMake + `dart:ffi` 加载 |

平台差异被限制在：

- `packages/arc_pdfium/<platform>/` 下的构建文件；
- 动态库加载路径（macOS/iOS 为 framework，Android/Linux 为 `.so`，Windows 为 `.dll`）；
- 对应 runner 的嵌入方式。

## 6. 调用链

```mermaid
sequenceDiagram
  participant UI as Flutter UI
  participant E as Engine isolate
  participant B as FFI bindings
  participant S as ArcPdf_* shim
  participant X as Extensions + PDFium

  UI->>E: _SmokeCommand(path)
  E->>B: ArcPdf_InitLibrary()
  B->>S: C ABI call
  S->>X: FPDF_InitLibrary()
  E->>B: ArcPdf_LoadDocument / LoadPage / CreateBitmap
  B->>S: C ABI call
  S->>X: PDFium core API
  E->>B: ArcPdf_SetPageLabels()
  B->>S: C ABI call
  S->>X: fpdf_pagelabel_ext.cpp（内部头依赖）
  X-->>E: label prefix
  E-->>UI: ArcPdfiumSmokeResult
  E->>B: ArcPdf_DestroyLibrary()
```

## 7. CI 与验收

远端 CI 只做快速验收；PDFium 重构建在本机执行，产物随仓库提交并由 CI 验证。

### 7.1 工作流

| Workflow | 文件 | 触发 | 职责 |
|---|---|---|---|
| `CI` | `.github/workflows/ci.yml` | push / PR | App 侧编译与验收，不重建 PDFium |

`CI` jobs：

- `source-gate`（Ubuntu）：manifest 校验、ffigen 生成物漂移检查、`flutter analyze`、`flutter test`；
- `macos-gate`（macOS runner）：`flutter build macos --debug` + `tool/macos_smoke.sh`。

### 7.2 本地 PDFium 刷新（非 CI）

PDFium 由本机定期构建，不走远端定时 workflow。`tool/build-pdfium.sh` 会解析 PDFium SHA、拉取源码到 `.pdfium_build/`、构建 arm64 + x86_64 静态库、合成 `Pdfium.xcframework`、导出同源头文件并更新 manifest。产物提交后由 `CI` 验收。

步骤：

1. 解析目标 PDFium main HEAD SHA；
2. `gclient sync` 到该 SHA；
3. GN/Ninja 构建 macOS arm64 + x86_64 静态库；
4. 合成 `Pdfium.xcframework`；
5. 导出同源公共头与内部头；
6. 编译全部 `Extensions/*.cpp` 验证 API 漂移；
7. 成功后由人工提交构建库、头文件和 manifest；
8. 失败时保留 last-known-good 产物。

### 7.3 本地 gate

```bash
./tool/check.sh --app
./tool/check.sh --refresh --target macos --dry-run
```

`--app` 镜像 CI：manifest 校验 → ffigen 漂移检查 → analyze/test → macOS 构建 → 原生 C 冒烟。  
`--refresh --dry-run` 检查刷新脚本参数和路径，不拉源码、不构建、不修改产物。

### 7.4 烟测判据

同一套判据在 Dart 侧和原生 C 侧各跑一次：

1. 动态库/framework 可加载；
2. 文档打开且页数大于 0；
3. 首页渲染出非空像素；
4. 至少一个依赖内部头的扩展可写/读；
5. 文档与引擎正确关闭/销毁。

当前 macOS 实测：

```
P1 OK — PDFium loaded, extension called
pages=1, size=612.0x792.0, renderedBytes=14790, labelPrefix=P1-, labels=1
```

## 8. 当前限制与风险

1. **平台覆盖**：仅 macOS 跑通；其余四平台缺原生产物与构建配置。
2. **调试沙盒**：`macos/Runner/DebugProfile.entitlements` 关闭沙盒，便于读取工程内 fixture；Release 需要安全作用域文件授权。
3. **SPM 配置**：`pubspec.yaml` 显式关闭 `enable-swift-package-manager`；macOS 构建通过 CocoaPods 集成。
4. **PDFium revision 升级**：内部头与库必须同步升级；扩展源码需重新适配内部 API。
5. **符号可见性**：核心 `FPDF_*` 是本地符号，新增上层能力必须扩展 `ArcPdf_*` 桥接，而不是直接绑定核心符号。

## 9. 目录索引

```text
Arc-Flutter/
├── lib/main.dart
├── packages/arc_pdf/
│   ├── lib/arc_pdf.dart
│   └── lib/src/{document,errors,models}.dart
├── packages/arc_pdfium/
│   ├── lib/src/arc_pdfium_bindings.dart
│   ├── lib/src/engine.dart
│   ├── macos/Classes/arc_pdfium_shim.{h,c}
│   ├── macos/native/Extensions/
│   ├── macos/native/PdfiumHeaders/
│   ├── macos/native/StandardHeaders/
│   ├── macos/native/Vendors/
│   ├── native/manifest.json
│   └── tool/verify_artifacts.py
├── tool/check.sh
├── tool/build-pdfium.sh
├── tool/macos_smoke.c
├── tool/macos_smoke.sh
└── .github/workflows/ci.yml
```
