#!/usr/bin/env bash
# Local mirror of the GitHub Actions CI workflow.
#
#   ./tool/check.sh --app
#   ./tool/check.sh --refresh --target macos --dry-run
#
# --refresh is for local PDFium rebuilds; it is not part of remote CI.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN="$ROOT/packages/arc_pdfium"
MODE="app"
TARGET="macos"
DRY_RUN=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app)
      MODE="app"
      shift
      ;;
    --refresh)
      MODE="refresh"
      shift
      ;;
    --target)
      TARGET="$2"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    *)
      echo "unknown argument: $1" >&2
      echo "usage: $0 [--app | --refresh --target macos --dry-run]" >&2
      exit 64
      ;;
  esac
done

if [[ "$MODE" == "refresh" ]]; then
  args=(--target "$TARGET")
  [[ "$DRY_RUN" -eq 1 ]] && args+=(--dry-run)
  exec "$ROOT/tool/build-pdfium.sh" "${args[@]}"
fi

echo "[1/5] Artifact manifest"
python3 "$PLUGIN/tool/verify_artifacts.py" --check --target macos

echo "[2/5] FFI bindings are up to date"
(cd "$PLUGIN" && flutter pub get)
BEFORE="$(shasum -a 256 "$PLUGIN/lib/src/arc_pdfium_bindings.dart" | awk '{print $1}')"
(cd "$PLUGIN" && dart run ffigen --config ffigen.yaml >/dev/null)
AFTER="$(shasum -a 256 "$PLUGIN/lib/src/arc_pdfium_bindings.dart" | awk '{print $1}')"
if [[ "$BEFORE" != "$AFTER" ]]; then
  echo "Generated bindings changed; commit lib/src/arc_pdfium_bindings.dart." >&2
  exit 1
fi

echo "[3/5] Dart analysis and tests"
(cd "$ROOT" && flutter analyze)
(cd "$ROOT" && flutter test)
(cd "$ROOT/packages/arc_pdf" && flutter test)

echo "[4/5] macOS build"
(cd "$ROOT/macos" && pod install)
(cd "$ROOT" && flutter build macos --debug)

echo "[5/5] macOS native smoke"
"$ROOT/tool/macos_smoke.sh"

echo "CI: PASS"
