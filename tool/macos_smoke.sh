#!/usr/bin/env bash
# P1 macOS gate: verify the built FFI framework can load PDFium and call an
# ArcPDFium extension from a plain C process.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN="$ROOT/packages/arc_pdfium_flutter"
FRAMEWORK="${ARCPDF_FRAMEWORK:-$ROOT/build/macos/Build/Products/Debug/arc_pdfium_flutter/arc_pdfium_flutter.framework/arc_pdfium_flutter}"
PDF="${ARCPDF_SMOKE_PDF:-$PLUGIN/test/fixtures/smoke.pdf}"

if [[ ! -f "$FRAMEWORK" ]]; then
  echo "Framework not found: $FRAMEWORK" >&2
  echo "Run: flutter build macos --debug" >&2
  exit 1
fi
if [[ ! -f "$PDF" ]]; then
  echo "Smoke PDF not found: $PDF" >&2
  exit 1
fi

mkdir -p "$ROOT/build"
clang -std=c11 -Wall -Wextra \
  -I"$PLUGIN/macos/Classes" \
  "$ROOT/tool/macos_smoke.c" \
  -o "$ROOT/build/macos_smoke"

"$ROOT/build/macos_smoke" "$FRAMEWORK" "$PDF"
