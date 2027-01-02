# shellcheck shell=bash
# What the launcher (src/native) is compiled with and reads, for build.sh, scripts/ui-render.sh and
# scripts/verify.sh: the launcher kit onmac-kit.lock pins, Sparkle, the art and the icons. The script
# that sources this sources scripts/shared-cache.sh too.
#
#   onmac_kit_prepare            fetches the kit into the shared cache, checks it and sets
#                                ONMAC_KIT_VERSION, ONMAC_KIT_COMMIT and ONMAC_KIT_SOURCES
#   sparkle_prepare              the same for the Sparkle build.sh pins, as SPARKLE
#   onmac_kit_stage <Resources>  the kit's font and licences, laid out as in the app
#   stage_launcher_art <Resources>, stage_app_icons <Resources> <work dir>

# shellcheck disable=SC2034 # (read by the scripts that source this one)
LAUNCHER_SWIFT_FLAGS=(-parse-as-library -O -whole-module-optimization -strict-concurrency=complete -swift-version 6 -warnings-as-errors)

onmac_kit_pin() {
  local v
  v="$(sed -n "s/^$1=//p" "$ROOT/onmac-kit.lock")"
  [ -n "$v" ] || { echo "No $1= in onmac-kit.lock" >&2; return 1; }
  printf '%s\n' "$v"
}

# onmac_kit_check <dir>: it is the pinned kit, every file of it and nothing else
onmac_kit_check() {
  local dir=$1 names
  echo "$ONMAC_KIT_MANIFEST  $dir/MANIFEST.sha256" | shasum -a 256 -c --quiet >&2 || return 1
  (cd "$dir" && shasum -a 256 -c --quiet MANIFEST.sha256 >&2) || return 1
  names="$({ echo MANIFEST.sha256; sed 's/^[0-9a-f]*  //' "$dir/MANIFEST.sha256"; } | LC_ALL=C sort)"
  [ "$(cd "$dir" && find . ! -type d | sed 's|^\./||' | LC_ALL=C sort)" = "$names" ] || return 1
  [ "$(cat "$dir/VERSION")" = "$ONMAC_KIT_VERSION
$ONMAC_KIT_COMMIT" ]
}

onmac_kit_prepare() {
  local url sha256 archive list f
  ONMAC_KIT_VERSION="$(onmac_kit_pin version)" || return 1
  ONMAC_KIT_COMMIT="$(onmac_kit_pin commit)" || return 1
  ONMAC_KIT_MANIFEST="$(onmac_kit_pin manifest_sha256)" || return 1
  url="$(onmac_kit_pin url)" || return 1
  sha256="$(onmac_kit_pin sha256)" || return 1
  ONMAC_KIT="$CACHE/deps/$sha256"
  if [ ! -d "$ONMAC_KIT" ]; then
    archive="$(fetch "$url" "$sha256")" ||
      { echo "The launcher kit $url does not match the sha256 in onmac-kit.lock or can't be downloaded" >&2; return 1; }
    (
      lock="$ONMAC_KIT.lock" tmp="" have_lock=""
      cleanup() { [ -z "$tmp" ] || rm -rf "$tmp"; tmp=""; [ -z "$have_lock" ] || { have_lock=""; rm -rf "$lock"; }; }
      trap cleanup EXIT
      trap 'cleanup; exit 130' INT
      trap 'cleanup; exit 143' TERM
      acquire_lock "$lock" || exit 1
      have_lock=1
      if [ ! -d "$ONMAC_KIT" ]; then
        tmp="$(mktemp -d "$CACHE/deps/.tmp.XXXXXX")" || exit 1
        tar -xJf "$archive" -C "$tmp" || exit 1
        kit="$tmp/$(basename "$url" .tar.xz)"
        onmac_kit_check "$kit" ||
          { echo "The launcher kit in $archive is not the one onmac-kit.lock names" >&2; exit 1; }
        mv "$kit" "$ONMAC_KIT" || exit 1
      fi
    ) || return 1
  fi
  onmac_kit_check "$ONMAC_KIT" ||
    { echo "The launcher kit in $ONMAC_KIT is not the one onmac-kit.lock names; delete that folder and build again" >&2; return 1; }
  ONMAC_KIT_SOURCES=()
  for list in standalone-base-sources.list launcher-sources.list; do
    while IFS= read -r f || [ -n "$f" ]; do
      ONMAC_KIT_SOURCES+=("$ONMAC_KIT/Sources/$f")
    done <"$ONMAC_KIT/$list"
  done
}

# build_pin <NAME>: a NAME=value line of build.sh
build_pin() {
  local v
  v="$(sed -n "s/^$1=//p" "$ROOT/build.sh")"
  [ -n "$v" ] || { echo "No $1= in build.sh" >&2; return 1; }
  printf '%s\n' "$v"
}

# The whole archive stays there: scripts/release.sh uses its tools
sparkle_prepare() {
  local version url sha256 archive
  version="$(build_pin SPARKLE_VERSION)" || return 1
  url="$(build_pin SPARKLE_URL)" || return 1
  sha256="$(build_pin SPARKLE_SHA256)" || return 1
  SPARKLE="$CACHE/deps/$sha256"
  [ ! -d "$SPARKLE/Sparkle.framework" ] || return 0
  archive="$(fetch "${url//\$SPARKLE_VERSION/$version}" "$sha256")" || return 1
  (
    lock="$SPARKLE.lock" tmp="" have_lock=""
    cleanup() { [ -z "$tmp" ] || rm -rf "$tmp"; tmp=""; [ -z "$have_lock" ] || { have_lock=""; rm -rf "$lock"; }; }
    trap cleanup EXIT
    trap 'cleanup; exit 130' INT
    trap 'cleanup; exit 143' TERM
    acquire_lock "$lock" || exit 1
    have_lock=1
    if [ ! -d "$SPARKLE/Sparkle.framework" ]; then
      tmp="$(mktemp -d "$CACHE/deps/.tmp.XXXXXX")" || exit 1
      tar -xJf "$archive" -C "$tmp" || exit 1
      [ -d "$tmp/Sparkle.framework" ] || { echo "Sparkle's archive has no Sparkle.framework" >&2; exit 1; }
      rm -rf "$SPARKLE"
      mv "$tmp" "$SPARKLE" || exit 1
      tmp=""
    fi
  )
}

onmac_kit_stage() {
  mkdir -p "$1/Fonts" "$1/Licenses/fonts" "$1/Licenses/onmac-kit" || return 1
  install -m 644 "$ONMAC_KIT/Resources/Fonts/BarlowCondensed-Bold.ttf" "$1/Fonts/" || return 1
  install -m 644 "$ONMAC_KIT/Resources/Fonts/BarlowCondensed-OFL.txt" "$1/Licenses/fonts/" || return 1
  install -m 644 "$ONMAC_KIT/LICENSE" "$1/Licenses/onmac-kit/LICENSE"
}

stage_launcher_art() {
  mkdir -p "$1/Art" "$1/Fonts" "$1/Licenses/fonts" "$1/Licenses/icons"
  install -m 644 src/art/*.png src/art/*.jpg src/art/*.svg "$1/Art/"
  install -m 644 src/fonts/Inter.ttf "$1/Fonts/"
  install -m 644 src/fonts/Inter-OFL.txt "$1/Licenses/fonts/"
  install -m 644 src/art/*-LICENSE.txt "$1/Licenses/icons/"
}

# Icon Composer's four documents, compiled by actool alone: src/AppIcon.icon is the app's own icon
# (Assets.car, with AppIcon.icns next to it for what can't read it), and each of the four is an .icns
# for the Dock and its choice in Settings. Nothing else draws or pads an icon.
stage_app_icons() {
  local name document out min
  min="$(plutil -extract LSMinimumSystemVersion raw "$ROOT/src/Info.plist")" || return 1
  mkdir -p "$1/Art" || return 1
  for name in dragon charr aurene tree; do
    # (actool needs absolute paths)
    document="$ROOT/src/art/DockIcons/$name/AppIcon.icon" out="$2/$name"
    [ "$name" != dragon ] || document="$ROOT/src/AppIcon.icon"
    rm -rf "$out"
    mkdir -p "$out" || return 1
    xcrun actool "$document" --compile "$out" --platform macosx --minimum-deployment-target "$min" \
      --app-icon AppIcon --output-partial-info-plist "$out/partial.plist" >"$out/actool.txt" &&
      [ -s "$out/Assets.car" ] && [ -s "$out/AppIcon.icns" ] ||
      { cat "$out/actool.txt" >&2; echo "actool made no icon from $document" >&2; return 1; }
    install -m 644 "$out/AppIcon.icns" "$1/Art/dock-$name.icns" || return 1
  done
  install -m 644 "$2/dragon/Assets.car" "$2/dragon/AppIcon.icns" "$1/"
}
