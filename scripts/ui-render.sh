#!/bin/bash
# Renders the app's windows headlessly (scripts/ui-render.swift: no window is shown, the app
# never activates) into work/app-renders/, with compare-*.png next to the approved design's
# exports when there are any (DESIGN_EXPORTS, default the development workspace's
# docs/design/exports; the design file is not in this repository).
# Needs no built app: the fonts, the art, the icon and what the About panel names come from the
# checkout, and Sparkle and the launcher kit (onmac-kit.lock) from the shared cache or their
# pinned downloads. GW2_ON_MAC_VERSION is the version the pictures show, as for build.sh.
#
#   scripts/ui-render.sh [<out dir>]
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
OUT="${1:-$PWD/work/app-renders}"
DESIGN_EXPORTS="${DESIGN_EXPORTS:-${GW2_ON_MAC_WORKSPACE:-$PWD/../gw2-on-mac}/docs/design/exports}"
CACHE="${GW2_ON_MAC_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/gw2-on-mac}"
# shellcheck source=scripts/shared-cache.sh
. scripts/shared-cache.sh
# shellcheck source=scripts/onmac-kit.sh
. scripts/onmac-kit.sh
# pin <name>: a NAME=value line of build.sh
pin() { sed -n "s/^$1=//p" build.sh; }
SPARKLE_VERSION="$(pin SPARKLE_VERSION)" SPARKLE_URL="$(pin SPARKLE_URL)" SPARKLE_SHA256="$(pin SPARKLE_SHA256)"
SPARKLE_URL="${SPARKLE_URL//\$SPARKLE_VERSION/$SPARKLE_VERSION}"
REPO_URL="$(pin REPO_URL)" GITHUB_URL="$(pin GITHUB_URL)" AUTHOR="$(sed -n 's/^APP_AUTHOR="\(.*\)"$/\1/p' build.sh)"
VERSION="${GW2_ON_MAC_VERSION:-$(sed -n 's/^APP_VERSION=${GW2_ON_MAC_VERSION:-\(.*\)}$/\1/p' build.sh)}"
ENGINE_NAME="$(sed -n 's/^ENGINE_NAME=\([^ ]*\).*/\1/p' src/gw2om.sh)"
for v in SPARKLE_VERSION SPARKLE_URL SPARKLE_SHA256 REPO_URL GITHUB_URL AUTHOR VERSION; do
  [ -n "${!v}" ] || { echo "No $v in build.sh" >&2; exit 1; }
done
[ -n "$ENGINE_NAME" ] || { echo "No ENGINE_NAME=… line in src/gw2om.sh" >&2; exit 1; }
mkdir -p "$PWD/.cache"
BIN="$PWD/.cache/ui-render"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

# Sparkle, which the app's sources import: build.sh's from the shared cache, or a copy of this
# checkout's own, so no Sparkle is written into the cache build.sh locks
SPARKLE="$CACHE/deps/$SPARKLE_SHA256"
if [ ! -d "$SPARKLE/Sparkle.framework" ]; then
  SPARKLE="$PWD/.cache/sparkle-$SPARKLE_SHA256"
  if [ ! -d "$SPARKLE/Sparkle.framework" ]; then
    rm -rf "$SPARKLE" "$SPARKLE.new"
    mkdir -p "$SPARKLE.new"
    curl -fL --retry 3 --no-progress-meter -o "$SPARKLE.tar.xz" "$SPARKLE_URL"
    echo "$SPARKLE_SHA256  $SPARKLE.tar.xz" | shasum -a 256 -c --quiet
    tar -xJf "$SPARKLE.tar.xz" -C "$SPARKLE.new"
    rm "$SPARKLE.tar.xz"
    [ -d "$SPARKLE.new/Sparkle.framework" ] || { echo "Sparkle's archive has no Sparkle.framework" >&2; exit 1; }
    mv "$SPARKLE.new" "$SPARKLE"
  fi
fi

onmac_kit_prepare

# The Resources the windows read, laid out as build.sh does
R="$PWD/.cache/render-resources"
rm -rf "$R"
mkdir -p "$R/Fonts" "$R/Art" "$R/icon" "$R/Licenses/fonts" "$R/Licenses/lucide" "$R/Licenses/sparkle"
cp src/fonts/*.ttf "$R/Fonts/"
cp src/art/*.png src/art/*.webp "$R/Art/"
cp LICENSE "$R/Licenses/GW2-on-Mac-LICENSE.txt"
cp THIRD_PARTY_NOTICES.md "$R/Licenses/"
cp src/fonts/*-OFL.txt "$R/Licenses/fonts/"
cp src/icons/LICENSE.txt "$R/Licenses/lucide/"
cp "$SPARKLE/LICENSE" "$R/Licenses/sparkle/"
cp src/gw2om.sh "$R/"
onmac_kit_stage "$R"
xcrun actool "$PWD/src/AppIcon.icon" --compile "$R/icon" --platform macosx \
  --minimum-deployment-target "$(plutil -extract LSMinimumSystemVersion raw src/Info.plist)" \
  --app-icon AppIcon --output-partial-info-plist "$R/icon/partial.plist" >"$R/icon/actool.txt"
[ -f "$R/icon/AppIcon.icns" ] || { cat "$R/icon/actool.txt" >&2; exit 1; }
cp "$R/icon/AppIcon.icns" "$R/"
printf 'version=%s\nauthor=%s\ngithub=%s\nrepo=%s\n' "$VERSION" "$AUTHOR" "$GITHUB_URL" "$REPO_URL" >"$R/app.properties"
# (VERSIONS as far as the checkout names it: the commits of the pins' assets)
{ echo "mullion $(sed -n 's|^mullion_url=.*/mullion-gw2-\([0-9a-f]\{40\}\)\.tar\.xz$|\1|p' prebuilt.lock)"
  for k in ntdll macdrv fex; do
    echo "$k $(sed -n "s|^${k}_url=.*/$k-arm64-\([0-9a-f]\{40\}\)\.tar\.xz\$|\1|p" prebuilt.lock)" | sed 's/ $/ none/'
  done
  echo "engine $ENGINE_NAME"; echo "sparkle $SPARKLE_VERSION"; } >"$R/VERSIONS"

swiftc -parse-as-library -D GW2_RENDER -O -target arm64-apple-macos26.0 -F "$SPARKLE" -framework Sparkle \
  -Xlinker -rpath -Xlinker "$SPARKLE" -o "$BIN" "${ONMAC_KIT_SOURCES[@]}" src/native/*.swift scripts/ui-render.swift
mkdir -p "$OUT"
exports=(); [ ! -d "$DESIGN_EXPORTS" ] || exports=("$DESIGN_EXPORTS")
GW2OM_RESOURCES="$R" ONMAC_KIT_RESOURCES="$R" GW2OM_RENDER=1 "$BIN" "$OUT" ${exports[@]+"${exports[@]}"}
