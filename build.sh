#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
source "$ROOT/versions.env"

BUILD="$ROOT/build"
DIST="$ROOT/dist"
OUT="$BUILD/src/out/macos-arm64"
FRAMEWORK="$BUILD/WebRTC.framework"
GN_ARGS='target_os="mac" target_cpu="arm64" is_debug=false is_component_build=false
rtc_include_tests=false rtc_enable_objc_symbol_export=true rtc_libvpx_build_vp9=true
rtc_system_openh264=true rtc_use_h265=true rtc_ios_use_opengl_rendering=true
enable_stripping=true enable_dsyms=true use_lld=true'

fail() {
  echo "ERROR: $1" >&2
  exit 1
}

# Checks out one commit of a repository without its history.
checkout() {
  local url="$1" commit="$2" directory="$3"
  if [[ ! -d "$directory/.git" ]]; then
    git init -q "$directory"
    git -C "$directory" remote add origin "$url"
  fi
  git -C "$directory" fetch -q --depth 1 origin "$commit"
  git -C "$directory" checkout -q --detach "$commit"
}

[[ "$(xcodebuild -version | head -1)" == "Xcode $XCODE_VERSION" ]] \
  || fail "Xcode $XCODE_VERSION is required. Name it in DEVELOPER_DIR."

mkdir -p "$BUILD"
rm -rf "$DIST" "$OUT" "$FRAMEWORK"
mkdir -p "$DIST"

echo "== Fetching WebRTC $WEBRTC_COMMIT"
checkout https://webrtc.googlesource.com/src.git "$WEBRTC_COMMIT" "$BUILD/src"
DEPOT_TOOLS_COMMIT=$(sed -nE "s|.*/chromium/tools/depot_tools\.git@([0-9a-f]{40})'.*|\1|p" "$BUILD/src/DEPS")
[[ "$DEPOT_TOOLS_COMMIT" =~ ^[0-9a-f]{40}$ ]] || fail "DEPS names no single depot_tools commit."
checkout https://chromium.googlesource.com/chromium/tools/depot_tools.git "$DEPOT_TOOLS_COMMIT" "$BUILD/depot_tools"

# Keeps depot_tools at the commit above instead of its newest one.
export DEPOT_TOOLS_UPDATE=0
export PATH="$BUILD/depot_tools:$PATH"
ensure_bootstrap

echo "== Fetching the dependencies"
cd "$BUILD"
gclient config --name src --unmanaged https://webrtc.googlesource.com/src.git
gclient sync --no-history

echo "== Building"
cd "$BUILD/src"
[[ "$(git rev-parse HEAD)" == "$WEBRTC_COMMIT" ]] || fail "The source is not at $WEBRTC_COMMIT."
[[ -z "$(git status --porcelain --untracked-files=no)" ]] || fail "The source has local changes."
gn gen "$OUT" --args="${GN_ARGS//$'\n'/ }"
ninja -C "$OUT" mac_framework_objc

echo "== Repairing the bundle"
cp -RP "$OUT/WebRTC.framework" "$FRAMEWORK"
# Google's Mac target stages only the umbrella header: https://github.com/stasel/WebRTC/issues/132
cp "$OUT/gen/sdk/WebRTC.framework/Headers/"*.h "$FRAMEWORK/Versions/A/Headers/"
# It also puts the privacy manifest into a second Versions folder inside the first.
NESTED="$FRAMEWORK/Versions/A/Versions"
if [[ -d "$NESTED" ]]; then
  mv "$NESTED/A/Resources/PrivacyInfo.xcprivacy" "$FRAMEWORK/Versions/A/Resources/"
  rm -rf "$NESTED"
fi

echo "== Checking the bundle"
BINARY="$FRAMEWORK/Versions/A/WebRTC"
ARCHES=$(lipo -archs "$BINARY")
[[ "$ARCHES" == "arm64" ]] || fail "Expected arm64, got $ARCHES."
[[ -f "$FRAMEWORK/Versions/A/Resources/PrivacyInfo.xcprivacy" ]] || fail "The privacy manifest is missing."
HEADERS=$(sed -nE 's|^#import <WebRTC/(.+)>.*|\1|p' "$FRAMEWORK/Versions/A/Headers/WebRTC.h")
[[ -n "$HEADERS" ]] || fail "The umbrella header imports nothing."
while read -r header; do
  [[ -f "$FRAMEWORK/Versions/A/Headers/$header" ]] || fail "$header is missing."
done <<< "$HEADERS"

echo "== Packing"
xcodebuild -create-xcframework -framework "$FRAMEWORK" -output "$DIST/WebRTC.xcframework"
cp "$BUILD/src/LICENSE" "$DIST/WebRTC.xcframework/"
cp -R "$OUT/WebRTC.dSYM" "$DIST/"
cd "$DIST"
zip --symlinks -rqm WebRTC.xcframework.zip WebRTC.xcframework
zip -rqm WebRTC.dSYM.zip WebRTC.dSYM
shasum -a 256 WebRTC.xcframework.zip WebRTC.dSYM.zip | tee checksums.txt
