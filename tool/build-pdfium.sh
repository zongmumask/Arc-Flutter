#!/usr/bin/env bash
# Refresh the vendored PDFium artifacts from the latest upstream commit.
#
# Scope in phase 1: macOS only. The script builds into a staging directory and
# only mutates the Flutter project after all extension sources compile against
# the freshly exported internal headers.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN="$ROOT/packages/arc_pdfium_flutter"
PDFIUM_URL='https://pdfium.googlesource.com/pdfium.git'
BUILD_ROOT="$ROOT/.pdfium_build"
PDFIUM_DIR="$BUILD_ROOT/pdfium"
DEPOT_TOOLS_DIR="$BUILD_ROOT/depot_tools"
STAGE="$BUILD_ROOT/stage"

TARGET="macos"
REF="main"
DRY_RUN=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target)
      TARGET="$2"
      shift 2
      ;;
    --ref)
      REF="$2"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    *)
      echo "unknown argument: $1" >&2
      echo "usage: $0 --target macos --ref main [--dry-run]" >&2
      exit 64
      ;;
  esac
done

if [[ "$TARGET" != "macos" ]]; then
  echo "Unsupported refresh target: $TARGET (phase 1 supports macos only)" >&2
  exit 64
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "[dry-run] refresh target=$TARGET ref=$REF"
  echo "[dry-run] source  -> $PDFIUM_DIR (gitignored)"
  echo "[dry-run] stage   -> $STAGE"
  echo "[dry-run] output  -> $PLUGIN/macos/native/Vendors/Pdfium.xcframework"
  echo "[dry-run] headers -> $PLUGIN/macos/native/PdfiumHeaders"
  echo "[dry-run] public  -> $PLUGIN/macos/native/StandardHeaders"
  echo "[dry-run] manifest-> $PLUGIN/native/manifest.json"
  exit 0
fi

mkdir -p "$BUILD_ROOT"
rm -rf "$STAGE"
mkdir -p "$STAGE"

resolve_ref() {
  if [[ "$REF" =~ ^[0-9a-f]{40}$ ]]; then
    echo "$REF"
  else
    git ls-remote "$PDFIUM_URL" "refs/heads/$REF" | awk 'NR==1 {print $1}'
  fi
}

SHA="$(resolve_ref)"
if [[ -z "$SHA" ]]; then
  echo "Cannot resolve PDFium ref: $REF" >&2
  exit 1
fi
echo "[1/7] PDFium ref=$REF sha=$SHA"

ensure_source() {
  if [[ ! -d "$DEPOT_TOOLS_DIR" ]]; then
    echo "  克隆 depot_tools ..."
    git clone -q https://chromium.googlesource.com/chromium/tools/depot_tools.git "$DEPOT_TOOLS_DIR"
  fi
  export PATH="$DEPOT_TOOLS_DIR:$PATH"
  export DEPOT_TOOLS_UPDATE=0

  if [[ ! -f "$BUILD_ROOT/.gclient" ]]; then
    echo "  初始化 gclient 工作区 ..."
    (cd "$BUILD_ROOT"
      gclient config --unmanaged "$PDFIUM_URL" --custom-var "checkout_configuration=minimal"
      echo "target_os = [ 'mac' ]" >> .gclient)
  fi

  echo "  gclient sync ..."
  (cd "$BUILD_ROOT" && gclient sync --shallow --no-history 2>&1 | tail -20)

  echo "  锁定到 $SHA ..."
  (cd "$PDFIUM_DIR"
    git fetch -q origin "$SHA" --depth 1 || true
    git checkout -q "$SHA")
  (cd "$BUILD_ROOT" && gclient sync --shallow --no-history 2>&1 | tail -20)
  echo "  源 @ $(git -C "$PDFIUM_DIR" rev-parse HEAD)"
}
ensure_source

GN_BIN=""
[[ -x "$PDFIUM_DIR/buildtools/mac/gn" ]] && GN_BIN="$PDFIUM_DIR/buildtools/mac/gn"
[[ -z "$GN_BIN" ]] && GN_BIN="$(command -v gn || true)"
[[ -z "$GN_BIN" ]] && { echo "gn not found" >&2; exit 1; }

NINJA_BIN=""
[[ -x /opt/homebrew/bin/ninja ]] && NINJA_BIN=/opt/homebrew/bin/ninja
[[ -z "$NINJA_BIN" ]] && NINJA_BIN="$(command -v ninja || true)"
[[ -z "$NINJA_BIN" ]] && { echo "ninja not found" >&2; exit 1; }
echo "[2/7] gn=$GN_BIN ninja=$NINJA_BIN"

GN_COMMON='is_component_build=false is_debug=false pdf_enable_v8=false pdf_enable_xfa=false pdf_is_standalone=true use_custom_libcxx=false pdf_is_complete_lib=true pdf_use_partition_alloc=false symbol_level=0 treat_warnings_as_errors=false clang_use_chrome_plugins=false use_sysroot=false'

echo "[3/7] 构建 macOS arm64 + x86_64"
"$GN_BIN" gen "$STAGE/out/mac-arm64" --root="$PDFIUM_DIR" \
  --args="$GN_COMMON target_cpu=\"arm64\" target_os=\"mac\""
"$NINJA_BIN" -C "$STAGE/out/mac-arm64" pdfium
"$GN_BIN" gen "$STAGE/out/mac-x86_64" --root="$PDFIUM_DIR" \
  --args="$GN_COMMON target_cpu=\"x64\" target_os=\"mac\""
"$NINJA_BIN" -C "$STAGE/out/mac-x86_64" pdfium
lipo -create \
  "$STAGE/out/mac-arm64/obj/libpdfium.a" \
  "$STAGE/out/mac-x86_64/obj/libpdfium.a" \
  -output "$STAGE/libpdfium.a"

echo "[4/7] 合成 XCFramework 并导出头"
xcodebuild -create-xcframework \
  -library "$STAGE/libpdfium.a" \
  -headers "$PDFIUM_DIR/public" \
  -output "$STAGE/Pdfium.xcframework"

rm -rf "$STAGE/PdfiumHeaders" "$STAGE/StandardHeaders"
mkdir -p "$STAGE/PdfiumHeaders" "$STAGE/StandardHeaders"
(cd "$PDFIUM_DIR" && find core fpdfsdk constants public build -type f -name '*.h') | while read -r rel; do
  mkdir -p "$STAGE/PdfiumHeaders/$(dirname "$rel")"
  cp -p "$PDFIUM_DIR/$rel" "$STAGE/PdfiumHeaders/$rel"
done
cp -p "$PDFIUM_DIR"/public/*.h "$STAGE/StandardHeaders/"

mkdir -p "$STAGE/PdfiumHeaders/third_party/freetype"
cp -a "$PDFIUM_DIR/third_party/freetype/include/." "$STAGE/PdfiumHeaders/third_party/freetype/include/"
mkdir -p "$STAGE/PdfiumHeaders/third_party/freetype/src"
cp -a "$PDFIUM_DIR/third_party/freetype/src/include/." "$STAGE/PdfiumHeaders/third_party/freetype/src/include/"
mkdir -p "$STAGE/PdfiumHeaders/third_party/libjpeg"
for h in jconfig.h jerror.h jmorecfg.h jpeglib.h jpeglibmangler.h; do
  cp -p "$PDFIUM_DIR/third_party/libjpeg_turbo/src/$h" "$STAGE/PdfiumHeaders/third_party/libjpeg/$h"
done

cp -R "$PLUGIN/macos/native/Extensions" "$STAGE/Extensions"
cp -R "$PLUGIN/macos/Classes" "$STAGE/Classes"
cp -R "$PLUGIN/macos/native/Vendors/HarfBuzz.xcframework" "$STAGE/HarfBuzz.xcframework"

echo "[5/7] 校验 Extensions 对新内部头编译"
mkdir -p "$STAGE/verify"
inc=(
  -I"$STAGE/Classes"
  -I"$STAGE/Extensions"
  -I"$STAGE/StandardHeaders"
  -I"$STAGE/PdfiumHeaders"
  -I"$STAGE/PdfiumHeaders/public"
  -I"$STAGE/PdfiumHeaders/third_party/freetype/include"
  -I"$STAGE/PdfiumHeaders/third_party/freetype/src/include"
  -I"$STAGE/PdfiumHeaders/third_party/libjpeg"
  -I"$STAGE/HarfBuzz.xcframework/macos-arm64_x86_64/Headers"
)
for f in "$STAGE/Extensions"/*.cpp; do
  name="$(basename "$f" .cpp)"
  echo "  compile $name"
  clang++ -std=c++20 "${inc[@]}" -c "$f" -o "$STAGE/verify/$name.o"
done

echo "[6/7] 写入工程产物"
mkdir -p "$PLUGIN/macos/native/Vendors"
rsync -a --delete "$STAGE/Pdfium.xcframework/" "$PLUGIN/macos/native/Vendors/Pdfium.xcframework/"
rsync -a --delete "$STAGE/PdfiumHeaders/" "$PLUGIN/macos/native/PdfiumHeaders/"
rsync -a --delete "$STAGE/StandardHeaders/" "$PLUGIN/macos/native/StandardHeaders/"

python3 "$PLUGIN/tool/verify_artifacts.py" --generate --revision "$SHA"

echo "[7/7] 完成"
echo "REFRESH_SHA=$SHA"
git -C "$ROOT" status --short -- \
  packages/arc_pdfium_flutter/macos/native \
  packages/arc_pdfium_flutter/native/manifest.json
