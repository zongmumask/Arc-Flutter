# Arc Flutter

单一 Flutter 工程，目标平台：macOS / iOS / Windows / Linux / Android。P1 已先跑通 macOS：消费 ArcPDFium 的预构建 PDFium、编译扩展源码、通过 dart:ffi 调用，并验证一个依赖 PDFium 内部头的扩展。

## 结构

- `lib/main.dart`：P1 烟测页面（打开 PDF → 渲染首页 → 读写页面标签 → 关闭）。
- `packages/arc_pdfium_flutter/`：FFI 插件。
  - `macos/native/Vendors/`：ArcPDFium 的 PDFium / HarfBuzz XCFramework。
  - `macos/native/PdfiumHeaders/`：与预构建库同源的 PDFium 内部头镜像。
  - `macos/native/Extensions/`：ArcPDFium 扩展源码（随插件编译）。
  - `macos/Classes/arc_pdfium_flutter_shim.{h,c}`：导出的纯 C 桥接层。
  - `lib/src/arc_pdfium_bindings.dart`：`ffigen` 生成的绑定。
  - `native/manifest.json`：revision / 库 / 头 / 扩展源码的 sha256 清单。
- `tool/check.sh`：本地 P1 总验收门。
- `.github/workflows/p1.yml`：参考 Arc-Rust 的分层 CI（source-gate + macOS gate）。

## 本地验收

```bash
./tool/check.sh --app
flutter run -d macos
```

`check.sh` 依次执行：manifest 校验、生成绑定漂移检查、`flutter analyze`、`flutter test`、`flutter build macos --debug`、原生 C 冒烟。通过时输出 `P1 gate: PASS`。

## CI

拆成两个 workflow：

- `APP-CI`（`.github/workflows/app-ci.yml`）：每次 push/PR 触发，只做 App 侧编译与验收，不重建 PDFium。包含 `source-gate`（Ubuntu：manifest/FFI/analyze/test）和 `macos-gate`（macOS：build + native smoke）。
- `PDFIUM-REFRESH`（`.github/workflows/pdfium-refresh.yml`）：每周一及 `workflow_dispatch` 触发，拉 PDFium main 最新提交重建 macOS 产物，校验扩展编译；成功后提 PR 更新构建库、头文件和 manifest，失败则开 Issue 且保留 last-known-good。

本地对应命令：

```bash
./tool/check.sh --app
./tool/check.sh --refresh --target macos --dry-run
```

## 当前限制

- P1 只完成 macOS；Windows / Linux / Android 的原生产物和平台构建待后续扩展。
- Debug entitlements 关闭应用沙盒，便于从工程目录读取测试 PDF。
- macOS 部署目标提升到 13.0，以满足 vendored XCFramework。
- Flutter 3.50 提示该插件尚未支持 Swift Package Manager for macOS；目前仍走 CocoaPods。
