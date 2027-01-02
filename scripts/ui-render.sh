#!/bin/bash
# The launcher's own checks (src/native/tests) and a picture of every state of its window. They need
# the Mac's display on, but no more than 2 pt of a window shows there and the app never activates: the
# checks are an app of their own in .cache, with the launcher's sources and its bundle's layout but
# another bundle id. Without a built app the art, the icons and the licences come from the checkout,
# and Sparkle and the launcher kit (onmac-kit.lock) from the shared cache or their pinned downloads.
#
#   scripts/ui-render.sh [<out dir>]           the checks, then the pictures, into work/app-renders/
#   scripts/ui-render.sh --test-model [<app>]  the checks alone, with a built app's resources
#                                              (./build.sh --test-model)
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
OUT="$PWD/work/app-renders" APP="" PICTURES=1
case "$#:${1:-}" in
  0:) ;;
  1:--test-model|2:--test-model) PICTURES=0 APP="${2:-}" ;;
  1:[!-]*) OUT="$1" ;;
  *) echo "usage: scripts/ui-render.sh [<out dir> | --test-model [<app>]]" >&2; exit 2 ;;
esac
CACHE="${GW2_ON_MAC_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/gw2-on-mac}"
# shellcheck source=scripts/shared-cache.sh
. scripts/shared-cache.sh
# shellcheck source=scripts/onmac-kit.sh
. scripts/onmac-kit.sh
APP_NAME="$(sed -n 's/^APP_NAME="\(.*\)"$/\1/p' src/gw2om.sh)"
[ -n "$APP_NAME" ] || { echo "No APP_NAME=\"…\" line in src/gw2om.sh" >&2; exit 1; }
APP_ID="$(build_pin APP_ID)"
MACOS_MIN="$(plutil -extract LSMinimumSystemVersion raw src/Info.plist)"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
onmac_kit_prepare
sparkle_prepare

T="$PWD/.cache/launcher-tests"
C="$T/$APP_NAME.app/Contents"
rm -rf "$T"
mkdir -p "$C/MacOS" "$C/Frameworks"
if [ -n "$APP" ]; then
  R="$(cd "$APP/Contents/Resources" && pwd -P)"
else
  # laid out as build.sh does
  R="$T/Resources"
  mkdir -p "$R/Licenses/sparkle"
  stage_launcher_art "$R"
  stage_app_icons "$R" "$T/icons"
  onmac_kit_stage "$R"
  cp LICENSE "$R/Licenses/GW2-on-Mac-LICENSE.txt"
  cp THIRD_PARTY_NOTICES.md "$R/Licenses/"
  cp "$SPARKLE/LICENSE" "$R/Licenses/sparkle/"
fi
ln -s "$R" "$C/Resources"
ln -s "$SPARKLE/Sparkle.framework" "$C/Frameworks/Sparkle.framework"
sed -e "s/@NAME@/$APP_NAME/g" -e "s/@BUNDLE_ID@/$APP_ID.tests/g" -e "s/@VERSION@/1.0.0/g" -e "s/@BUILD@/1.0.0/g" \
  -e "s/@CHANNEL@/release/g" src/Info.plist >"$C/Info.plist"
BIN="$C/MacOS/GW2onMac"
swiftc "${LAUNCHER_SWIFT_FLAGS[@]}" -D GW2_MODEL_TESTS -target "arm64-apple-macos$MACOS_MIN" -F "$SPARKLE" -framework Sparkle \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  -o "$BIN" "${ONMAC_KIT_SOURCES[@]}" src/native/launcher/*.swift src/native/tests/*.swift

"$BIN" --test-model
if [ "$PICTURES" = 1 ]; then
  mkdir -p "$OUT"
  "$BIN" --render "$(cd "$OUT" && pwd -P)"
fi
