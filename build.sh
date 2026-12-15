#!/bin/bash
# One-shot build with the Command Line Tools (no Xcode needed):
# vendors the MediaRemote adapter, compiles, assembles DynSys.app, signs, installs to ~/Applications, launches.
# Usage: ./build.sh          (release)
#        ./build.sh debug    (debug, runs self-checks)
set -uo pipefail
cd "$(dirname "$0")"

CONFIG=release
[ "${1:-}" = "debug" ] && CONFIG=debug
LOG="$PWD/build.log"

step() { printf "\n\033[1;34m▶ %s\033[0m\n" "$1"; }
fail() { printf "\n\033[1;31m✗ %s\033[0m\n" "$1"; exit 1; }

step "Checking tools"
command -v swift >/dev/null || fail "Install Command Line Tools: xcode-select --install"
swift --version 2>&1 | head -1

step "MediaRemote adapter"
if [ -d Vendor/MediaRemoteAdapter/MediaRemoteAdapter.framework ]; then
  echo "already vendored"
else
  command -v cmake >/dev/null || brew install cmake || echo "no cmake"
  ./scripts/vendor-mediaremote.sh || echo "adapter build failed, continuing without it (Spotify/Music only)"
fi

step "Compiling ($CONFIG)"
swift build -c "$CONFIG" >"$LOG" 2>&1
if [ $? -ne 0 ]; then
  grep -E "error:" "$LOG" | sort -u > build-errors.log
  printf "\n\033[1;31m✗ Build failed: %s errors\033[0m\n" "$(wc -l < build-errors.log | tr -d ' ')"
  head -20 build-errors.log
  echo
  echo "Full log: build.log · errors: build-errors.log  → tell Claude \"build gagal\""
  exit 1
fi
rm -f build-errors.log
BIN="$(swift build -c "$CONFIG" --show-bin-path)/DynSys"

step "Assembling DynSys.app"
APP="build/DynSys.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/DynSys"
cp Packaging/Info.plist "$APP/Contents/Info.plist"
if [ -d Vendor/MediaRemoteAdapter/MediaRemoteAdapter.framework ]; then
  cp -R Vendor/MediaRemoteAdapter/MediaRemoteAdapter.framework "$APP/Contents/Frameworks/"
  cp Vendor/MediaRemoteAdapter/mediaremote-adapter.pl "$APP/Contents/Resources/"
  codesign --force --options runtime --sign - "$APP/Contents/Frameworks/MediaRemoteAdapter.framework" || fail "sign adapter failed"
fi
# Ad-hoc signature + hardened runtime + entitlements (no developer account needed).
codesign --force --options runtime --entitlements Packaging/DynSys.entitlements --sign - "$APP" || fail "codesign failed"

step "Installing to ~/Applications"
pkill -x DynSys 2>/dev/null && sleep 1
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/DynSys.app"
cp -R "$APP" "$HOME/Applications/" || fail "copy failed"

step "Launching"
open "$HOME/Applications/DynSys.app"
printf "\n\033[1;32m✓ DynSys is running. Hover the notch.\033[0m\n"
echo "Note: ad-hoc builds get a new signature each build, so macOS may ask for permissions again."
