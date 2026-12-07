#!/usr/bin/env python3
"""Generate and verify the vendored ArcPDFium artifact manifest.

The manifest pins the PDFium revision, the prebuilt libraries, the exported
public headers, the internal header mirror and the extension sources. It is the
Flutter-side equivalent of the manifest idea used by the Arc-Rust CI, but it
does not depend on Arc-Rust code or artifacts.

Usage:
  python3 tool/verify_artifacts.py --generate --revision <sha>
  python3 tool/verify_artifacts.py --check --target macos
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "native" / "manifest.json"
DEFAULT_REVISION = "2b52a82ab8170966f08beec1c1bf1aa3d67b6b55"
PDFIUM_URL = "https://pdfium.googlesource.com/pdfium.git"

TARGETS = {
    "macos": {
        "library": "macos/native/Vendors/Pdfium.xcframework/macos-arm64_x86_64/libpdfium.a",
        "harfbuzz": "macos/native/Vendors/HarfBuzz.xcframework/macos-arm64_x86_64/libharfbuzz-combined.a",
        "trees": {
            "public_headers": "macos/native/StandardHeaders",
            "internal_headers": "macos/native/PdfiumHeaders",
            "extensions": "macos/native/Extensions",
        },
        "build": {
            "cxx_standard": "gnu++20",
            "link_frameworks": ["CoreFoundation", "CoreGraphics", "CoreText"],
            "link_libraries": ["pdfium", "harfbuzz-combined"],
        },
    }
}


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def hash_tree(relative: str) -> dict[str, str]:
    directory = ROOT / relative
    if not directory.is_dir():
        raise SystemExit(f"missing directory: {directory}")
    result: dict[str, str] = {}
    for path in sorted(directory.rglob("*")):
        if not path.is_file() or path.name == ".DS_Store":
            continue
        result[str(path.relative_to(directory))] = sha256(path)
    return result


def generate(revision: str, verified_at: str) -> None:
    targets: dict[str, object] = {}
    for target, spec in TARGETS.items():
        targets[target] = {
            "library": spec["library"],
            "library_sha256": sha256(ROOT / spec["library"]),
            "harfbuzz": spec["harfbuzz"],
            "harfbuzz_sha256": sha256(ROOT / spec["harfbuzz"]),
            "hashes": {
                name: hash_tree(relative)
                for name, relative in spec["trees"].items()
            },
            "build": spec["build"],
        }
    payload = {
        "schema_version": 1,
        "pdfium": {
            "revision": revision,
            "url": PDFIUM_URL,
            "verified_at": verified_at,
            "status": "last-known-good",
        },
        "targets": targets,
    }
    MANIFEST.parent.mkdir(parents=True, exist_ok=True)
    MANIFEST.write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n")
    print(f"wrote {MANIFEST.relative_to(ROOT)}")


def check(target: str) -> None:
    if not MANIFEST.is_file():
        raise SystemExit(f"missing manifest: {MANIFEST}")
    manifest = json.loads(MANIFEST.read_text())
    if manifest.get("schema_version") != 1:
        raise SystemExit("unsupported manifest schema")
    revision = manifest.get("pdfium", {}).get("revision")
    if not revision:
        raise SystemExit("manifest has no pdfium.revision")
    if target not in manifest.get("targets", {}):
        raise SystemExit(f"target {target!r} is not pinned in the manifest")
    pinned = manifest["targets"][target]
    expected = TARGETS[target]
    errors: list[str] = []

    for key in ("library", "harfbuzz"):
        path = ROOT / pinned[key]
        if not path.is_file():
            errors.append(f"missing {key}: {path}")
            continue
        actual = sha256(path)
        if actual != pinned[f"{key}_sha256"]:
            errors.append(f"{key} sha256 mismatch: {actual}")
        if pinned[key] != expected[key]:
            errors.append(f"{key} path mismatch: {pinned[key]}")

    for name, relative in expected["trees"].items():
        wanted = pinned.get("hashes", {}).get(name, {})
        actual = hash_tree(relative)
        if actual != wanted:
            missing = sorted(set(wanted) - set(actual))
            extra = sorted(set(actual) - set(wanted))
            changed = sorted(k for k in set(wanted) & set(actual) if wanted[k] != actual[k])
            errors.append(
                f"{name} mismatch (missing={missing[:5]}, extra={extra[:5]}, changed={changed[:5]})"
            )

    if errors:
        for error in errors:
            print(f"ERROR: {error}", file=sys.stderr)
        raise SystemExit(1)
    print(f"artifact manifest OK: {target} (PDFium {revision[:7]})")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--generate", action="store_true")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--target", default="macos")
    parser.add_argument("--revision", default=DEFAULT_REVISION)
    parser.add_argument("--verified-at", default="")
    args = parser.parse_args()
    if args.generate == args.check:
        parser.error("choose exactly one of --generate or --check")
    if args.generate:
        verified_at = args.verified_at
        if not verified_at:
            from datetime import date

            verified_at = date.today().isoformat()
        generate(args.revision, verified_at)
    else:
        check(args.target)


if __name__ == "__main__":
    main()
