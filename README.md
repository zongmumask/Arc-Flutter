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
- `tool/check.sh`：本地 CI 镜像验收门。
- `.github/workflows/ci.yml`：单一 `CI` workflow（source-gate + macOS gate）。

## 本地验收

```bash
./tool/check.sh --app
flutter run -d macos
```

`check.sh` 依次执行：manifest 校验、生成绑定漂移检查、`flutter analyze`、`flutter test`、`flutter build macos --debug`、原生 C 冒烟。通过时输出 `CI: PASS`。

## CI

只有一个 workflow：`CI`（`.github/workflows/ci.yml`），每次 push/PR 触发，只做 App 侧编译与验收，不重建 PDFium。包含：

- `source-gate`（Ubuntu）：manifest 校验、ffigen 生成物漂移检查、`flutter analyze`、`flutter test`；
- `macos-gate`（macOS）：`flutter build macos --debug` + `tool/macos_smoke.sh`。

PDFium 构建不在远端 CI 中做。需要升级时在本机执行：

```bash
./tool/check.sh --refresh --target macos            # 重新构建并更新 vendored 产物
./tool/check.sh --refresh --target macos --dry-run  # 只检查脚本参数与路径
```

构建库与同源头文件随仓库提交，由 `CI` 在每次 push/PR 时验证。

## 当前限制

- P1 只完成 macOS；Windows / Linux / Android 的原生产物和平台构建待后续扩展。
- Debug entitlements 关闭应用沙盒，便于从工程目录读取测试 PDF。
- macOS 部署目标提升到 13.0，以满足 vendored XCFramework。
- Flutter 3.50 提示该插件尚未支持 Swift Package Manager for macOS；目前仍走 CocoaPods。
