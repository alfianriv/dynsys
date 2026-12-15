#!/bin/sh
# Builds ungive/mediaremote-adapter (BSD-3) into Vendor/MediaRemoteAdapter so the app can bundle it.
# Needs: git, cmake, Xcode command line tools. Run once (and again to update): ./scripts/vendor-mediaremote.sh [git-ref]
set -eu
REF="${1:-master}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/Vendor/MediaRemoteAdapter"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

git clone --depth 1 --branch "$REF" https://github.com/ungive/mediaremote-adapter.git "$TMP/src"
cmake -S "$TMP/src" -B "$TMP/build" -DCMAKE_BUILD_TYPE=Release
cmake --build "$TMP/build" --config Release

rm -rf "$OUT" && mkdir -p "$OUT"
cp -R "$TMP/build/MediaRemoteAdapter.framework" "$OUT/"
cp "$TMP/src/bin/mediaremote-adapter.pl" "$OUT/"
cp "$TMP/src/LICENSE"* "$OUT/" 2>/dev/null || true
echo "Vendored into $OUT ($(cd "$TMP/src" && git rev-parse --short HEAD))"
