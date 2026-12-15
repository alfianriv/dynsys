#!/bin/sh
# Xcode build phase: copies the vendored adapter into the app and signs it. No-op if not vendored.
set -eu
SRC="$SRCROOT/Vendor/MediaRemoteAdapter"
[ -d "$SRC/MediaRemoteAdapter.framework" ] || { echo "MediaRemoteAdapter not vendored, skipping"; exit 0; }

FW="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH"
RES="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
mkdir -p "$FW" "$RES"
rm -rf "$FW/MediaRemoteAdapter.framework"
cp -R "$SRC/MediaRemoteAdapter.framework" "$FW/"
cp "$SRC/mediaremote-adapter.pl" "$RES/"

# Nested code must be signed (hardened runtime) before the app itself is signed.
codesign --force --options runtime --timestamp=none --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$FW/MediaRemoteAdapter.framework"
