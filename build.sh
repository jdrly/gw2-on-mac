#!/bin/bash
# Builds "dist/<the app's name>.app": a small SwiftUI app that sets up Guild Wars 2 on its own Wine
# engine (see README.md). Unlike SWTOR on Mac it changes no existing install: it creates its own
# engine and bottle and installs the game into them, through Steam or ArenaNet's own installer.
# The app bundles only its own pieces:
#   Contents/MacOS/GW2onMac            the window, menus, Settings and updates (src/native), arm64
#   Contents/Frameworks/Sparkle.framework  app updates (Sparkle 2, pinned below; off without a feed)
#   Contents/Resources/gw2om.sh        install/status/play/settings/uninstall logic (src/gw2om.sh)
#   Contents/Resources/collect-logs.sh "Collect Logs…" (src/collect-logs.sh)
#   Contents/Resources/session-report.sh  a game session in short (scripts/session-report.sh)
#   Contents/Resources/components/     dxmt/ (my DXMT fork, jdrly/dxmt, built for the engine),
#                                      which gw2om.sh puts into the engine's DXMT tree, ntdll/ (my
#                                      ntdll.so, jdrly/wine, built for the engine; only if staged),
#                                      macdrv/ (my Mac driver's winemac.so; only if staged) and mmdevapi/
#                                      (my mmdevapi.dll, jdrly/wine, ARM64X PE; only if staged),
#                                      which it puts into the engine next to the engine's own, fex/ (my FEX,
#                                      jdrly/FEX, built for the engine; only if staged), which it
#                                      puts there unless `fex` is `engine`, kosmickrisp/ (my
#                                      KosmicKrisp, the Vulkan driver from jdrly/mesa, built for the
#                                      engine; only if staged), which it puts into the engine next
#                                      to the engine's own, and
#                                      ui-scale/ (the interface addon), which it puts into the game
#                                      folder, staged in prebuilt/ by scripts/stage-components.sh
#   Contents/Resources/helpers/procpaths  every process's real executable (gw2om.sh's process
#                                      check; src/helpers/procpaths.c)
#   Contents/Resources/helpers/sessionlock  the game session's kernel lock (gw2om.sh's watcher;
#                                      src/helpers/sessionlock.c)
#   Contents/Resources/helpers/callsites  finds a list's call sites in another game build by their
#                                      patterns (gw2om.sh's callsite_list; src/helpers/callsites.c)
#   Contents/Resources/callsites/      the hot call sites of a game build for my FEX's
#                                      FEX_INLINECALLS in a development build, a list per build
#                                      named by its Gw2-64.exe's sha256, and the patterns that find
#                                      a list's sites in another build (src/callsites)
#   Contents/Resources/Fonts/, Art/    the design's typefaces (SIL OFL) and artwork
#   Contents/Resources/Licenses/       licences of the app and everything bundled
# The Wine engine is not bundled: gw2om.sh downloads athei's Mach9 release at install time (an arm64
# Wine with FEX and his DXMT build; pinned URL, size and sha256 in src/gw2om.sh) and uses it as it
# ships, but for its DXMT tree, its ntdll.so, its winemac.so and its mmdevapi.dll (mine, the
# engine's own kept next to each), its FEX unless `fex` is `engine`, and its KosmicKrisp. Steam and
# the game come from Valve or ArenaNet.
#
# Built with the macOS 27 SDK (Xcode 27) for macOS 26.0 and later, as 0.1.x: below 27.0, what the
# engine's loader needs (gw2om.sh's MACOS_MIN), the app opens only to say so (docs/adr/0021).
#
#   ./build.sh                   build into dist/, ad-hoc signed
#   ./build.sh --fast            reuse compiled Swift/helpers/Sparkle/resources when stamp matches
#
# Signing for distribution (Developer ID, hardened runtime, notarization) is scripts/release.sh,
# which re-signs a copy of dist/ inside out. GW2_ON_MAC_VERSION=X.Y.Z[-dev.N|-rc.N] or X.Y.Z.W sets the version;
# GW2_ON_MAC_FEED_URL and GW2_ON_MAC_ED_PUBLIC_KEY turn updates on; a build without them has them off.
set -euo pipefail
FAST=0
case "${1:-}" in
  "") [ $# -eq 0 ] || { echo "usage: ./build.sh [--fast]" >&2; exit 2; } ;;
  --fast) [ $# -eq 1 ] || { echo "usage: ./build.sh [--fast]" >&2; exit 2; }; FAST=1 ;;
  *) echo "usage: ./build.sh [--fast]" >&2; exit 2 ;;
esac
cd "$(dirname "$0")"
ROOT="$PWD"

# GW2_ON_MAC_VERSION overrides the version for test builds.
APP_VERSION=${GW2_ON_MAC_VERSION:-0.3.0}
# The Dev build workflow's version when it is given none, and the lowest one release.sh --adhoc
# publishes, so no dev build or release candidate number goes out twice. This script doesn't use it:
# APP_VERSION above is the release while I prepare it.
# shellcheck disable=SC2034 # (read by .github/workflows/devbuild.yml and scripts/release.sh)
DEV_VERSION=0.2.0-dev.5

# Development builds: X.Y.Z-dev.N, as SWTOR on Mac's, and release candidates X.Y.Z-rc.N, N below
# 1000 in both. CFBundleShortVersionString is the version as is; CFBundleVersion (what Sparkle
# compares) is numeric and sorts above the previous release and below X.Y.Z, each rc above every
# dev build: 0.1.1-dev.N -> 0.1.0.(1000+N), 0.2.0-dev.N -> 0.1.9999.(1000+N), 0.2.0-rc.N ->
# 0.1.9999.(2000+N). Releases: CFBundleVersion = the version. X, Y and Z stay below 10000 and the
# numbers have no leading zeros, so no two versions get the same CFBundleVersion. A hotfix release,
# X.Y.Z.W with W from 1 to 999 (0.2.2.1), has no dev build or release candidate: its CFBundleVersion
# is the version too, above X.Y.Z and below the dev builds of the next version, X.Y.Z.(1000+N).
bundle_version() {
  local v=$1 x y z n
  if [[ $v =~ ^(0|[1-9][0-9]?[0-9]?[0-9]?)\.(0|[1-9][0-9]?[0-9]?[0-9]?)\.(0|[1-9][0-9]?[0-9]?[0-9]?)\.[1-9][0-9]?[0-9]?$ ]]; then echo "$v"; return; fi
  [[ $v =~ ^(0|[1-9][0-9]?[0-9]?[0-9]?)\.(0|[1-9][0-9]?[0-9]?[0-9]?)\.(0|[1-9][0-9]?[0-9]?[0-9]?)(-(dev|rc)\.(0|[1-9][0-9]?[0-9]?))?$ ]] &&
    [[ $v != 0.0.0-* ]] ||
    { echo "Unsupported version $v (X.Y.Z, X.Y.Z-dev.N, X.Y.Z-rc.N or X.Y.Z.W, above 0.0.0, no leading zeros, X, Y and Z below 10000, N and W below 1000)" >&2; return 1; }
  x=${BASH_REMATCH[1]} y=${BASH_REMATCH[2]} z=${BASH_REMATCH[3]}
  case "${BASH_REMATCH[5]}" in
    dev) n=$((1000 + ${BASH_REMATCH[6]})) ;;
    rc) n=$((2000 + ${BASH_REMATCH[6]})) ;;
    *) echo "$v"; return ;;
  esac
  if [ "$z" -gt 0 ]; then echo "$x.$y.$((z - 1)).$n"
  elif [ "$y" -gt 0 ]; then echo "$x.$((y - 1)).9999.$n"
  else echo "$((x - 1)).9999.9999.$n"; fi
}
BUNDLE_VERSION=$(bundle_version "$APP_VERSION")
case "$APP_VERSION" in *-*) CHANNEL=dev ;; *) CHANNEL=release ;; esac
APP_AUTHOR="Jan Drlý"
GITHUB_URL=https://github.com/jdrly
REPO_URL=https://github.com/jdrly/gw2-on-mac
# The macOS the app and its helpers are built for (swiftc's -target, clang's -mmacosx-version-min):
# Info.plist's LSMinimumSystemVersion, the macOS the app opens on, so the two can't differ. The one
# the engine needs is src/gw2om.sh's MACOS_MIN, which the update feed's item names (scripts/release.sh).
APP_MACOS_MIN="$(plutil -extract LSMinimumSystemVersion raw src/Info.plist)"
CACHE="${GW2_ON_MAC_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/gw2-on-mac}"
LOCAL_CACHE="$ROOT/.cache"
# The app's name (gw2om.sh has the one definition), which is also its file name, and its bundle id:
# 0.1.x's both, so Sparkle in a 0.1.x install takes 0.2 as its update and puts it in its place
# (ADR 0018). Its folders keep their own name (gw2om.sh's APP_FOLDER).
APP_NAME="$(sed -n 's/^APP_NAME="\(.*\)"$/\1/p' src/gw2om.sh)"
[ -n "$APP_NAME" ] || { echo "No APP_NAME=\"…\" line in src/gw2om.sh" >&2; exit 1; }
APP_ID=cz.jandrly.gw2onmac
APP="$ROOT/dist/$APP_NAME.app"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

# Pinned dependencies. Bump the version and sha256 together.
SPARKLE_VERSION=2.10.0
SPARKLE_URL=https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz
SPARKLE_SHA256=c2bf58aa8387266ac179357b1415d6f2635f044da8be41042af32425dae6da0c

# acquire_lock <lockdir>: atomic mkdir lock with serialized stale-owner reclaim
acquire_lock() {
  local lock=$1 waited=0 pid dead_pid="" dead_seen=0 empty_seen=0 cur_pid
  mkdir -p "$(dirname "$lock")" || return 1
  while ! mkdir "$lock" 2>/dev/null; do
    pid="$(cat "$lock/pid" 2>/dev/null || true)"
    case "$pid" in ''|*[!0-9]*) pid="" ;; esac
    if [ -n "$pid" ]; then
      empty_seen=0
      if ! kill -0 "$pid" 2>/dev/null; then
        if [ "$pid" = "$dead_pid" ]; then dead_seen=$((dead_seen + 1)); else dead_pid="$pid" dead_seen=1; fi
        if [ "$dead_seen" -ge 4 ] && mkdir "$lock.reclaim" 2>/dev/null; then
          cur_pid="$(cat "$lock/pid" 2>/dev/null || true)"
          case "$cur_pid" in ''|*[!0-9]*) cur_pid="" ;; esac
          if [ "$cur_pid" = "$dead_pid" ] && ! kill -0 "$cur_pid" 2>/dev/null; then
            if rm -rf "$lock" && mkdir "$lock" && printf '%s\n' "$$" >"$lock/pid"; then
              rm -rf "$lock.reclaim"
              return 0
            fi
            rm -rf "$lock.reclaim"
            return 1
          fi
          rm -rf "$lock.reclaim"
          dead_pid="" dead_seen=0
          continue
        fi
      else
        dead_pid="" dead_seen=0
      fi
    else
      dead_pid="" dead_seen=0
      empty_seen=$((empty_seen + 1))
      if [ "$empty_seen" -ge 10 ] && mkdir "$lock.reclaim" 2>/dev/null; then
        cur_pid="$(cat "$lock/pid" 2>/dev/null || true)"
        case "$cur_pid" in ''|*[!0-9]*) cur_pid="" ;; esac
        if [ -z "$cur_pid" ]; then
          if rm -rf "$lock" && mkdir "$lock" && printf '%s\n' "$$" >"$lock/pid"; then
            rm -rf "$lock.reclaim"
            return 0
          fi
          rm -rf "$lock.reclaim"
          return 1
        fi
        rm -rf "$lock.reclaim"
        empty_seen=0
        continue
      fi
    fi
    waited=$((waited + 1))
    if [ "$waited" -ge 600 ]; then
      echo "Timed out waiting for cache lock $lock" >&2
      return 1
    fi
    sleep 0.5
  done
  printf '%s\n' "$$" >"$lock/pid"
}

fetch() { # url sha256 -> prints path of the verified download (from the cache of a SWTOR on Mac
  # checkout next to this one, ../swtor-on-mac, if it has it)
  local url=$1 sha=$2 name dir file sibling
  name="$(basename "$url")"
  dir="$CACHE/downloads/$sha"
  file="$dir/$name"
  sibling="$ROOT/../swtor-on-mac/.cache/$sha/$name"
  if [ ! -f "$file" ]; then
    (
      set -e
      lock="$file.lock"
      tmp=""
      have_lock=""
      cleanup() { [ -z "$tmp" ] || rm -rf "$tmp"; [ -z "$have_lock" ] || rm -rf "$lock"; }
      trap cleanup EXIT
      trap 'cleanup; exit 130' INT
      trap 'cleanup; exit 143' TERM
      acquire_lock "$lock" || exit 1
      have_lock=1
      if [ ! -f "$file" ]; then
        tmp="$(mktemp -d "$dir/.tmp.XXXXXX")" || exit 1
        if [ -f "$sibling" ] && echo "$sha  $sibling" | shasum -a 256 -c --quiet >/dev/null 2>&1; then
          cp "$sibling" "$tmp/$name" || exit 1
        else
          echo "Downloading $url" >&2
          curl -fL --retry 3 --progress-bar -o "$tmp/$name" "$url" || exit 1
        fi
        echo "$sha  $tmp/$name" | shasum -a 256 -c --quiet >&2 || exit 1
        mv -f "$tmp/$name" "$file" || exit 1
      fi
    ) || return 1
  fi
  echo "$sha  $file" | shasum -a 256 -c --quiet >&2 || return 1
  echo "$file"
}
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }

CC_PREFIX=()
if command -v ccache >/dev/null 2>&1; then
  export CCACHE_DIR="$CACHE/ccache"
  export CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-10G}"
  export CCACHE_BASEDIR="$ROOT"
  export CCACHE_NOHASHDIR=true
  mkdir -p "$CCACHE_DIR"
  CC_PREFIX=(ccache)
fi
compile_helper() {
  local name=$1 src=$2 obj
  if [ "${#CC_PREFIX[@]}" -gt 0 ]; then
    mkdir -p "$LOCAL_CACHE/obj"
    obj="$LOCAL_CACHE/obj/$name.o"
    "${CC_PREFIX[@]}" clang -O2 -arch arm64 -mmacosx-version-min="$APP_MACOS_MIN" -c -o "$obj" "$src"
    clang -O2 -arch arm64 -mmacosx-version-min="$APP_MACOS_MIN" -o "$R/helpers/$name" "$obj"
  else
    clang -O2 -arch arm64 -mmacosx-version-min="$APP_MACOS_MIN" -o "$R/helpers/$name" "$src"
  fi
}

sdk="$(xcrun --sdk macosx --show-sdk-version)"
case "$sdk" in 2[7-9]*|[3-9]*) ;; *) echo "Needs the macOS 27 SDK (Xcode 27); found $sdk" >&2; exit 1 ;; esac

# The bundled components (scripts/stage-components.sh): my DXMT fork for the engine and, if staged,
# my ntdll.so, my Mac driver's winemac.so and my mmdevapi.dll, each checked against the record
# staging wrote (SHA256SUMS: every file, and nothing else), and the interface addon. 0.1.x's Wine
# builds (prebuilt/heat, winemac) aren't used on this line. A build without prebuilt/ntdll,
# prebuilt/macdrv or prebuilt/mmdevapi leaves the engine's own file in place.
P=prebuilt
# check_record <dir>: its files are the ones its SHA256SUMS names, with those hashes
check_record() {
  (cd "$1" && shasum -a 256 -c --quiet SHA256SUMS >&2) || { echo "$1 does not match its record (SHA256SUMS); stage it again" >&2; exit 1; }
  [ "$(cd "$1" && find . -type f ! -name SHA256SUMS | sed 's|^\./||' | LC_ALL=C sort)" = "$(sed 's/^[0-9a-f]*  //' "$1/SHA256SUMS")" ] ||
    { echo "$1 has files its record (SHA256SUMS) doesn't name; stage it again" >&2; exit 1; }
}
[ -f "$P/STAGED" ] || { echo "No $P/; run scripts/stage-components.sh" >&2; exit 1; }
for f in ui-scale/version.dll ui-scale/gw2-ui-scale.ini dxmt/SHA256SUMS dxmt/VERSION dxmt/LICENSE dxmt/COPYING.LIB \
  dxmt/aarch64-unix/winemetal.so; do
  [ -f "$P/$f" ] || { echo "Missing $P/$f; run scripts/stage-components.sh" >&2; exit 1; }
done
for a in aarch64-windows i386-windows; do for d in d3d11 dxgi d3d10core winemetal; do
  [ -f "$P/dxmt/$a/$d.dll" ] || { echo "Missing $P/dxmt/$a/$d.dll; run scripts/stage-components.sh" >&2; exit 1; }
done; done
check_record "$P/dxmt"
DXMT_VERSION="$(head -1 "$P/dxmt/VERSION")"
DXMT_COMMIT="$(printf '%s\n' "$DXMT_VERSION" | grep -oE '[0-9a-f]{7,40}' | tail -1 || true)"
[ -n "$DXMT_COMMIT" ] || { echo "$P/dxmt/VERSION names no commit on its first line ($DXMT_VERSION)" >&2; exit 1; }
grep -aq 'gw2-on-mac ui-scale' "$P/ui-scale/version.dll" || { echo "$P/ui-scale/version.dll is not the addon" >&2; exit 1; }
# The addon isn't older than addon/ui-scale: each setting in its ini is a string in version.dll (the
# key the DLL reads, between NULs) and a key=value line in the bundled ini
src_ini=addon/ui-scale/gw2-ui-scale.ini
[ -f "$src_ini" ] || { echo "Missing $src_ini" >&2; exit 1; }
keys="$(sed -n 's/^\([A-Za-z][A-Za-z0-9_-]*\)=.*/\1/p' "$src_ini")"
[ -n "$keys" ] || { echo "$src_ini has no settings" >&2; exit 1; }
mkdir -p "$LOCAL_CACHE"
LC_ALL=C tr '\0' '\n' <"$P/ui-scale/version.dll" >"$LOCAL_CACHE/ui-scale-strings.txt"
for k in $keys; do
  LC_ALL=C grep -aqxF -- "$k" "$LOCAL_CACHE/ui-scale-strings.txt" ||
    { echo "$P/ui-scale/version.dll has no $k setting: it is older than addon/ui-scale; rebuild it and restage" >&2; exit 1; }
  grep -q "^$k=" "$P/ui-scale/gw2-ui-scale.ini" ||
    { echo "$P/ui-scale/gw2-ui-scale.ini has no $k=: it is older than addon/ui-scale; restage it" >&2; exit 1; }
done
# My Wine builds, each optional: its VERSION names the fork's commit ("commit: <full sha>").
# wine_build <dir> <file>: "<commit> <the file's sha256>", or nothing without <dir>
wine_build() {
  local f commit
  [ -d "$P/$1" ] || return 0
  for f in "$2" VERSION LICENSE COPYING.LIB SHA256SUMS; do
    [ -f "$P/$1/$f" ] || { echo "Missing $P/$1/$f; run scripts/stage-components.sh" >&2; exit 1; }
  done
  check_record "$P/$1"
  commit="$(sed -n 's/^commit: \([0-9a-f]\{40\}\)$/\1/p' "$P/$1/VERSION")"
  [ -n "$commit" ] || { echo "$P/$1/VERSION names no commit (a line commit: <full sha>)" >&2; exit 1; }
  echo "$commit $(sha "$P/$1/$2")"
}
NTDLL_BUILD="$(wine_build ntdll ntdll.so)"
MACDRV_BUILD="$(wine_build macdrv winemac.so)"
MMDEVAPI_BUILD="$(wine_build mmdevapi mmdevapi.dll)"
NTDLL_COMMIT="${NTDLL_BUILD%% *}" MACDRV_COMMIT="${MACDRV_BUILD%% *}" MMDEVAPI_COMMIT="${MMDEVAPI_BUILD%% *}"
# My FEX, optional too (prebuilt/fex: its ARM64EC half, VERSION, LICENSE, NOTICES): FEX_BUILD is
# "<commit> <libarm64ecfex.dll's sha256>", or nothing
FEX_FILES="aarch64-windows/libarm64ecfex.dll aarch64-unix/libarm64ecfex.so VERSION LICENSE NOTICES"
FEX_BUILD=""
if [ -d "$P/fex" ]; then
  for f in $FEX_FILES SHA256SUMS; do
    [ -f "$P/fex/$f" ] || { echo "Missing $P/fex/$f; run scripts/stage-components.sh" >&2; exit 1; }
  done
  check_record "$P/fex"
  FEX_COMMIT="$(sed -n 's/^commit: \([0-9a-f]\{40\}\)$/\1/p' "$P/fex/VERSION")"
  [ -n "$FEX_COMMIT" ] || { echo "$P/fex/VERSION names no commit (a line commit: <full sha>)" >&2; exit 1; }
  FEX_BUILD="$FEX_COMMIT $(sha "$P/fex/aarch64-windows/libarm64ecfex.dll")"
fi
# My KosmicKrisp, optional too (prebuilt/kosmickrisp: the Vulkan driver, VERSION, LICENSE.rst):
# KK_BUILD is "<commit> <libvulkan_kosmickrisp.dylib's sha256>", or nothing
KK_FILES="libvulkan_kosmickrisp.dylib VERSION LICENSE.rst"
KK_BUILD=""
if [ -d "$P/kosmickrisp" ]; then
  for f in $KK_FILES SHA256SUMS; do
    [ -f "$P/kosmickrisp/$f" ] || { echo "Missing $P/kosmickrisp/$f; run scripts/stage-components.sh" >&2; exit 1; }
  done
  check_record "$P/kosmickrisp"
  KK_COMMIT="$(sed -n 's/^commit: \([0-9a-f]\{40\}\)$/\1/p' "$P/kosmickrisp/VERSION")"
  [ -n "$KK_COMMIT" ] || { echo "$P/kosmickrisp/VERSION names no commit (a line commit: <full sha>)" >&2; exit 1; }
  KK_BUILD="$KK_COMMIT $(sha "$P/kosmickrisp/libvulkan_kosmickrisp.dylib")"
fi
# Mullion, only in a build it was staged for (prebuilt/mullion, docs/adr/0050): MULLION_BUILD is
# "<commit> <its version>", or nothing, and then nothing in the app differs
MULLION_BUILD=""
if [ -d "$P/mullion" ]; then
  for f in aarch64-windows/{d3d11,dxgi,d3d10core,winemetal}.dll i386-windows/{d3d11,dxgi,d3d10core,winemetal}.dll \
    aarch64-unix/winemetal.so VERSION LICENSE NOTICES SHA256SUMS; do
    [ -f "$P/mullion/$f" ] || { echo "Missing $P/mullion/$f; run scripts/stage-components.sh" >&2; exit 1; }
  done
  check_record "$P/mullion"
  MULLION_COMMIT="$(sed -n 's/^commit: \([0-9a-f]\{40\}\)$/\1/p' "$P/mullion/VERSION")"
  [ -n "$MULLION_COMMIT" ] || { echo "$P/mullion/VERSION names no commit (a line commit: <full sha>)" >&2; exit 1; }
  MULLION_BUILD="$MULLION_COMMIT $(head -1 "$P/mullion/VERSION")"
fi
# The engine gw2om.sh downloads, for the licences and VERSIONS
engine_pin() { sed -n "s/^$1=\([^ ]*\).*/\1/p" src/gw2om.sh; }
ENGINE_NAME="$(engine_pin ENGINE_NAME)" ENGINE_URL="$(engine_pin ENGINE_URL)"
[ -n "$ENGINE_NAME" ] && [ -n "$ENGINE_URL" ] || { echo "No ENGINE_NAME or ENGINE_URL in src/gw2om.sh" >&2; exit 1; }

# Content-hash stamp over compiled/static app inputs, build.sh, and toolchain for --fast restage.
compute_fast_stamp() {
  local swift_ver clang_ver
  swift_ver="$(swiftc --version 2>/dev/null | tr '\n' ' ' || true)"
  clang_ver="$(clang --version 2>/dev/null | head -1 || true)"
  {
    printf 'app_name=%s\napp_id=%s\napp_version=%s\nbundle_version=%s\nchannel=%s\nmacos_min=%s\nsdk=%s\n' \
      "$APP_NAME" "$APP_ID" "$APP_VERSION" "$BUNDLE_VERSION" "$CHANNEL" "$APP_MACOS_MIN" "$sdk"
    printf 'sparkle_version=%s\nsparkle_sha256=%s\nfeed_url=%s\ned_key=%s\n' \
      "$SPARKLE_VERSION" "$SPARKLE_SHA256" "${GW2_ON_MAC_FEED_URL:-}" "${GW2_ON_MAC_ED_PUBLIC_KEY:-}"
    printf 'swiftc=%s\nclang=%s\n' "$swift_ver" "$clang_ver"
    {
      find src/native -maxdepth 1 -type f -name '*.swift'
      find src/helpers -maxdepth 1 -type f -name '*.c'
      printf '%s\n' build.sh src/Info.plist src/icons/LICENSE.txt
      find src/art src/fonts src/AppIcon.icon -type f
    } | LC_ALL=C sort | tr '\n' '\0' | xargs -0 shasum -a 256
  } | shasum -a 256 | cut -d' ' -f1
}

SPARKLE="$CACHE/deps/$SPARKLE_SHA256"
STAMP_FILE="$ROOT/dist/.fast-stamp"
FAST_STAMP="$(compute_fast_stamp)"
R="$APP/Contents/Resources"
FAST_HIT=0
if [ "$FAST" = 1 ] && [ -f "$STAMP_FILE" ] && [ "$(cat "$STAMP_FILE" 2>/dev/null || true)" = "$FAST_STAMP" ] &&
  [ -x "$APP/Contents/MacOS/GW2onMac" ] && [ -f "$APP/Contents/Info.plist" ] &&
  [ -d "$APP/Contents/Frameworks/Sparkle.framework" ] &&
  [ -x "$R/helpers/procpaths" ] && [ -x "$R/helpers/sessionlock" ] && [ -x "$R/helpers/callsites" ] &&
  [ -f "$R/Assets.car" ] && [ -f "$R/AppIcon.icns" ] &&
  [ -f "$R/Licenses/sparkle/LICENSE" ] && [ -d "$R/Licenses/fonts" ] && [ -f "$R/Licenses/lucide/LICENSE.txt" ] &&
  [ -d "$R/Fonts" ] && [ -d "$R/Art" ]; then
  FAST_HIT=1
fi

# Sparkle (app updates, as in SWTOR on Mac): the framework goes into the app, its tools are used
# from here by scripts/release.sh.
if [ "$FAST_HIT" = 0 ] && [ ! -d "$SPARKLE/Sparkle.framework" ]; then
  sparkle_txz=$(fetch "$SPARKLE_URL" "$SPARKLE_SHA256")
  (
    lock="$SPARKLE.lock"
    tmp=""
    have_lock=""
    cleanup() { [ -z "$tmp" ] || rm -rf "$tmp"; [ -z "$have_lock" ] || rm -rf "$lock"; }
    trap cleanup EXIT
    trap 'cleanup; exit 130' INT
    trap 'cleanup; exit 143' TERM
    acquire_lock "$lock"
    have_lock=1
    if [ ! -d "$SPARKLE/Sparkle.framework" ]; then
      tmp="$(mktemp -d "$CACHE/deps/.tmp.XXXXXX")"
      tar -xJf "$sparkle_txz" -C "$tmp"
      [ -d "$tmp/Sparkle.framework" ] || { echo "Sparkle archive missing Sparkle.framework" >&2; exit 1; }
      rm -rf "$SPARKLE"
      mv "$tmp" "$SPARKLE"
      tmp=""
    fi
  )
fi

# The commit the app is built from, what release.sh tags (dist/<name>.commit, written at the end):
# "<sha>", "<sha> with changes" when the checkout differs from it before or after the build (a
# tracked file changed or an untracked one that isn't ignored), or "none" outside a git checkout
built_from=$(git -C "$ROOT" rev-parse HEAD 2>/dev/null) || built_from=none
[ "$built_from" = none ] || [ -z "$(git -C "$ROOT" status --porcelain)" ] || built_from="$built_from with changes"

if [ "$FAST_HIT" = 0 ]; then
  echo "Assembling $APP"
  rm -rf "$APP" "$ROOT/dist/$APP_NAME.commit" "$STAMP_FILE"
  mkdir -p "$APP/Contents/MacOS" "$R"
  sed -e "s/@NAME@/$APP_NAME/g" -e "s/@BUNDLE_ID@/$APP_ID/g" -e "s/@VERSION@/$APP_VERSION/g" -e "s/@BUILD@/$BUNDLE_VERSION/g" -e "s/@CHANNEL@/$CHANNEL/g" \
    src/Info.plist >"$APP/Contents/Info.plist"
  # Updates: off without a feed. GW2_ON_MAC_FEED_URL and GW2_ON_MAC_ED_PUBLIC_KEY (Sparkle's
  # EdDSA public key, generate_keys) turn them on for a release build (scripts/release.sh).
  if [ -n "${GW2_ON_MAC_FEED_URL:-}" ]; then
    [ -n "${GW2_ON_MAC_ED_PUBLIC_KEY:-}" ] || { echo "GW2_ON_MAC_FEED_URL needs GW2_ON_MAC_ED_PUBLIC_KEY" >&2; exit 1; }
    plutil -replace SUFeedURL -string "$GW2_ON_MAC_FEED_URL" "$APP/Contents/Info.plist"
    plutil -replace SUPublicEDKey -string "$GW2_ON_MAC_ED_PUBLIC_KEY" "$APP/Contents/Info.plist"
    [ "$CHANNEL" != release ] || plutil -replace SUEnableAutomaticChecks -bool YES "$APP/Contents/Info.plist"
  fi
  plutil -lint -s "$APP/Contents/Info.plist"
  printf 'APPL????' >"$APP/Contents/PkgInfo"

  # Development builds compile their dev-only UI (badge, About line) in with GW2_DEV.
  dev_flags=(); [ "$CHANNEL" = release ] || dev_flags=(-D GW2_DEV)
  swiftc -parse-as-library -O ${dev_flags[@]+"${dev_flags[@]}"} -target "arm64-apple-macos$APP_MACOS_MIN" -F "$SPARKLE" -framework Sparkle \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    -o "$APP/Contents/MacOS/GW2onMac" src/native/*.swift
  mkdir -p "$APP/Contents/Frameworks"
  ditto "$SPARKLE/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
  rm -rf "$APP/Contents/Frameworks/Sparkle.framework/XPCServices" \
    "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices"

  mkdir -p "$R/Fonts" "$R/Art"
  install -m 644 src/fonts/*.ttf "$R/Fonts/"
  install -m 644 src/art/* "$R/Art/"

  # The process lister gw2om.sh tells its own Wine processes by (proc_pidpath), the session lock,
  # and the call-site scan
  mkdir -p "$R/helpers"
  compile_helper procpaths src/helpers/procpaths.c
  compile_helper sessionlock src/helpers/sessionlock.c
  compile_helper callsites src/helpers/callsites.c

  # Static licences (Sparkle, Fonts, Lucide)
  mkdir -p "$R/Licenses/sparkle" "$R/Licenses/fonts" "$R/Licenses/lucide"
  cp "$SPARKLE/LICENSE" "$R/Licenses/sparkle/LICENSE"
  cp src/fonts/*-OFL.txt "$R/Licenses/fonts/"
  cp src/icons/LICENSE.txt "$R/Licenses/lucide/LICENSE.txt"

  # The Liquid Glass icon from Icon Composer's document (Assets.car, CFBundleIconName), plus the
  # .icns actool makes from it (CFBundleIconFile, the fallback). actool needs absolute paths.
  icon="$LOCAL_CACHE/AppIcon"
  rm -rf "$icon"
  mkdir -p "$icon"
  xcrun actool "$ROOT/src/AppIcon.icon" --compile "$icon" --platform macosx \
    --minimum-deployment-target "$APP_MACOS_MIN" \
    --app-icon AppIcon --output-partial-info-plist "$icon/partial.plist" >"$icon/actool.txt"
  [ -f "$icon/Assets.car" ] && [ -f "$icon/AppIcon.icns" ] || { cat "$icon/actool.txt" >&2; exit 1; }
  cp "$icon/Assets.car" "$icon/AppIcon.icns" "$R/"
else
  echo "Fast-restaging $APP"
  rm -f "$ROOT/dist/$APP_NAME.commit"
fi

install -m 755 src/gw2om.sh "$R/gw2om.sh"
install -m 755 src/collect-logs.sh "$R/collect-logs.sh"
install -m 755 scripts/session-report.sh "$R/session-report.sh"
# FEX_INLINECALLS's call-site lists, one per game build, named by its Gw2-64.exe's sha256 (#408), and
# the patterns made from one, which find its sites in another build (#416)
rm -rf "$R/callsites"
mkdir -p "$R/callsites"
install -m 644 src/callsites/*.txt src/callsites/*.patterns "$R/callsites/"

C="$R/components"
rm -rf "$C"
mkdir -p "$C"
cp -R "$P/ui-scale" "$C/"
mkdir -p "$C/dxmt"
(cd "$P/dxmt" && find . -type f ! -name SHA256SUMS | while read -r f; do mkdir -p "$C/dxmt/$(dirname "$f")"; cp "$f" "$C/dxmt/$f"; done)
chmod 644 "$C"/dxmt/*-windows/*.dll "$C"/dxmt/VERSION "$C"/dxmt/LICENSE "$C"/dxmt/COPYING.LIB
chmod 755 "$C/dxmt/aarch64-unix/winemetal.so"
if [ -n "$NTDLL_COMMIT" ]; then
  mkdir -p "$C/ntdll"
  cp "$P/ntdll/ntdll.so" "$P/ntdll/VERSION" "$P/ntdll/LICENSE" "$P/ntdll/COPYING.LIB" "$C/ntdll/"
  chmod 644 "$C/ntdll/VERSION" "$C/ntdll/LICENSE" "$C/ntdll/COPYING.LIB"
  chmod 755 "$C/ntdll/ntdll.so"
fi
if [ -n "$MACDRV_COMMIT" ]; then
  mkdir -p "$C/macdrv"
  cp "$P/macdrv/winemac.so" "$P/macdrv/VERSION" "$P/macdrv/LICENSE" "$P/macdrv/COPYING.LIB" "$C/macdrv/"
  chmod 644 "$C/macdrv/VERSION" "$C/macdrv/LICENSE" "$C/macdrv/COPYING.LIB"
  chmod 755 "$C/macdrv/winemac.so"
fi
if [ -n "$MMDEVAPI_COMMIT" ]; then
  mkdir -p "$C/mmdevapi"
  cp "$P/mmdevapi/mmdevapi.dll" "$P/mmdevapi/VERSION" "$P/mmdevapi/LICENSE" "$P/mmdevapi/COPYING.LIB" "$C/mmdevapi/"
  chmod 644 "$C/mmdevapi/mmdevapi.dll" "$C/mmdevapi/VERSION" "$C/mmdevapi/LICENSE" "$C/mmdevapi/COPYING.LIB"
fi
if [ -n "$FEX_BUILD" ]; then
  for f in $FEX_FILES; do mkdir -p "$C/fex/$(dirname "$f")" && cp "$P/fex/$f" "$C/fex/$f" && chmod 644 "$C/fex/$f"; done
  chmod 755 "$C/fex/aarch64-unix/libarm64ecfex.so"
fi
if [ -n "$KK_BUILD" ]; then
  mkdir -p "$C/kosmickrisp"
  for f in $KK_FILES; do cp "$P/kosmickrisp/$f" "$C/kosmickrisp/$f" && chmod 644 "$C/kosmickrisp/$f"; done
  chmod 755 "$C/kosmickrisp/libvulkan_kosmickrisp.dylib"
fi
if [ -n "$MULLION_BUILD" ]; then
  cp -R "$P/mullion" "$C/"
  rm "$C/mullion/SHA256SUMS"
  chmod 644 "$C"/mullion/*-windows/*.dll "$C"/mullion/VERSION "$C"/mullion/LICENSE "$C"/mullion/NOTICES
  chmod 755 "$C/mullion/aarch64-unix/winemetal.so"
fi

# Licences: the app's own (zlib), the overview of what is bundled and what is downloaded
# (THIRD_PARTY_NOTICES.md), and each component's
L="$R/Licenses"
rm -rf "$L/dxmt" "$L/wine" "$L/macdrv" "$L/mmdevapi" "$L/fex" "$L/kosmickrisp" "$L/mullion"
mkdir -p "$L/dxmt"
cp LICENSE "$L/GW2-on-Mac-LICENSE.txt"
cp THIRD_PARTY_NOTICES.md "$L/THIRD_PARTY_NOTICES.md"
cp "$P/dxmt/LICENSE" "$P/dxmt/COPYING.LIB" "$P/dxmt/VERSION" "$L/dxmt/"
NTDLL_NOTE="This build has no ntdll.so of mine: the engine's own stays in place."
if [ -n "$NTDLL_COMMIT" ]; then
  mkdir -p "$L/wine"
  cp "$P/ntdll/LICENSE" "$P/ntdll/COPYING.LIB" "$P/ntdll/VERSION" "$L/wine/"
  NTDLL_NOTE="components/ntdll: ntdll.so, built from my Wine fork jdrly/wine (a fork of athei/wine)
for the engine below, https://github.com/jdrly/wine/tree/$NTDLL_COMMIT: LGPL-2.1-or-later
(wine/COPYING.LIB, wine/LICENSE). Its complete source is that commit of the fork."
fi
MACDRV_NOTE="This build has no winemac.so of mine: the engine's own stays in place."
if [ -n "$MACDRV_COMMIT" ]; then
  mkdir -p "$L/macdrv"
  cp "$P/macdrv/LICENSE" "$P/macdrv/COPYING.LIB" "$P/macdrv/VERSION" "$L/macdrv/"
  MACDRV_NOTE="components/macdrv: winemac.so, Wine's Mac driver, built from my Wine fork jdrly/wine (a fork
of athei/wine) for the engine below, https://github.com/jdrly/wine/tree/$MACDRV_COMMIT:
LGPL-2.1-or-later (macdrv/COPYING.LIB, macdrv/LICENSE). Its complete source is that commit of the
fork."
fi
MMDEVAPI_NOTE="This build has no mmdevapi.dll of mine: the engine's own stays in place."
if [ -n "$MMDEVAPI_COMMIT" ]; then
  mkdir -p "$L/mmdevapi"
  cp "$P/mmdevapi/LICENSE" "$P/mmdevapi/COPYING.LIB" "$P/mmdevapi/VERSION" "$L/mmdevapi/"
  MMDEVAPI_NOTE="components/mmdevapi: mmdevapi.dll (ARM64X PE), built from my Wine fork jdrly/wine (a fork
of athei/wine) for the engine below, https://github.com/jdrly/wine/tree/$MMDEVAPI_COMMIT:
LGPL-2.1-or-later (mmdevapi/COPYING.LIB, mmdevapi/LICENSE). Its complete source is that commit of
the fork."
fi
FEX_NOTE="This build has no FEX of mine: the engine's own stays in place."
if [ -n "$FEX_BUILD" ]; then
  mkdir -p "$L/fex"
  cp "$P/fex/LICENSE" "$P/fex/NOTICES" "$P/fex/VERSION" "$L/fex/"
  FEX_NOTE="components/fex: FEX's ARM64EC half (libarm64ecfex.dll and libarm64ecfex.so), built from my
FEX fork jdrly/FEX (a fork of athei/FEX) for the engine below,
https://github.com/jdrly/FEX/tree/${FEX_BUILD%% *}: MIT (fex/LICENSE), with the code it links
under the licences in fex/NOTICES. Its complete source is that commit of the fork."
fi
KK_NOTE="This build has no KosmicKrisp of mine: the engine's own stays in place."
if [ -n "$KK_BUILD" ]; then
  mkdir -p "$L/kosmickrisp"
  cp "$P/kosmickrisp/LICENSE.rst" "$P/kosmickrisp/VERSION" "$L/kosmickrisp/"
  KK_NOTE="components/kosmickrisp: KosmicKrisp (libvulkan_kosmickrisp.dylib), Mesa's Vulkan driver on Metal,
built from my Mesa fork jdrly/mesa (a fork of athei/mesa) for the engine below,
https://github.com/jdrly/mesa/tree/${KK_BUILD%% *}: MIT and the other licences Mesa's
kosmickrisp/LICENSE.rst lists. Its complete source is that commit of the fork."
fi
MULLION_NOTE=""
if [ -n "$MULLION_BUILD" ]; then
  mkdir -p "$L/mullion"
  cp "$P/mullion/LICENSE" "$P/mullion/NOTICES" "$P/mullion/VERSION" "$L/mullion/"
  MULLION_NOTE="

components/mullion: Mullion (${MULLION_BUILD#* }), a fork of DXMT, built for the engine below,
https://github.com/jdrly/mullion/tree/${MULLION_BUILD%% *}: LGPL-2.1-or-later (mullion/LICENSE),
with DXMT, LLVM and the rest it includes under the licences in mullion/NOTICES. Its complete source
is that commit. It draws the game only after \`gw2om.sh set dxmt mullion\`."
fi
cat >"$L/README.txt" <<EOF
$APP_NAME $APP_VERSION - licences

GW2 on Mac's own code (the app, gw2om.sh, collect-logs.sh, session-report.sh, the interface
addon in components/ui-scale): zlib licence, see GW2-on-Mac-LICENSE.txt. What the app bundles and
what it downloads at install time: THIRD_PARTY_NOTICES.md.

components/dxmt: DXMT ($DXMT_VERSION), the jdrly/dxmt fork of 3Shain/dxmt, built for the
engine below, https://github.com/jdrly/dxmt/tree/$DXMT_COMMIT: LGPL-2.1-or-later (dxmt/COPYING.LIB,
dxmt/LICENSE). Its complete source is that commit of the fork.

$NTDLL_NOTE

$MACDRV_NOTE

$MMDEVAPI_NOTE

$FEX_NOTE

$KK_NOTE$MULLION_NOTE

Sparkle $SPARKLE_VERSION (app updates), https://sparkle-project.org: MIT-style licence, see
sparkle/LICENSE.

Fonts/: Cinzel (https://github.com/NDISCOVER/Cinzel), Marcellus (Astigmatic) and Alegreya Sans
(Huerta Tipográfica), from Google Fonts, unmodified: SIL Open Font License 1.1, see fonts/.

Icons: Lucide (lucide-static 0.460.0, https://lucide.dev), drawn from their path data: ISC
licence, see lucide/LICENSE.txt.

Not included in this app: the Wine engine, athei's Mach9 ($ENGINE_NAME: Wine with his patches,
FEX, DXMT, Mesa, vkd3d-proton, GStreamer and the rest its release page lists, each under its own
licence), is downloaded at install time from $ENGINE_URL
and used as it ships, but for its DXMT tree, its ntdll.so, its winemac.so, its mmdevapi.dll, its
FEX and its KosmicKrisp: components/dxmt, components/ntdll, components/macdrv, components/mmdevapi,
components/fex and components/kosmickrisp go there, the engine's own next to each. Its sources and
that list: https://github.com/athei/mach9/releases.
Steam comes from Valve, Guild Wars 2 from Valve (Steam) or ArenaNet.
ReShade (by crosire, BSD-3-Clause), two effect packs and, when the game has none, Microsoft's
d3dcompiler_47.dll are downloaded from their publishers only when the ReShade switch is turned on:
see THIRD_PARTY_NOTICES.md.
EOF

# channel: release, or dev (development build; gw2om.sh and the app read it)
printf 'version=%s\nbuild=%s\nchannel=%s\nauthor=%s\ngithub=%s\nrepo=%s\nfeed=%s\n' "$APP_VERSION" "$BUNDLE_VERSION" \
  "$CHANNEL" "$APP_AUTHOR" "$GITHUB_URL" "$REPO_URL" "$(plutil -extract SUFeedURL raw "$APP/Contents/Info.plist" 2>/dev/null || true)" >"$R/app.properties"
# (ntdll, macdrv, mmdevapi, fex and kosmickrisp: my ntdll.so's, my winemac.so's, my mmdevapi.dll's,
# my libarm64ecfex.dll's and my libvulkan_kosmickrisp.dylib's commit and sha256 as built, or none)
printf 'app %s\ndxmt %s %s\nntdll %s\nmacdrv %s\nmmdevapi %s\nfex %s\nkosmickrisp %s\nengine %s wine %s fex %s dxmt %s mesa %s\nui-scale %s\nsparkle %s\nsdk %s\n' \
  "$APP_VERSION" "$DXMT_COMMIT" "$DXMT_VERSION" "${NTDLL_BUILD:-none}" "${MACDRV_BUILD:-none}" "${MMDEVAPI_BUILD:-none}" "${FEX_BUILD:-none}" "${KK_BUILD:-none}" \
  "$ENGINE_NAME" "$(engine_pin ENGINE_WINE)" "$(engine_pin ENGINE_FEX)" "$(engine_pin ENGINE_DXMT)" "$(engine_pin ENGINE_MESA)" \
  "$(sha "$P/ui-scale/version.dll" | cut -c1-12)" "$SPARKLE_VERSION" "$sdk" >"$R/VERSIONS"
[ -z "$MULLION_BUILD" ] || echo "mullion $MULLION_BUILD" >>"$R/VERSIONS"

xattr -cr "$APP"
# Ad-hoc signatures (Developer ID: scripts/release.sh). Sparkle without its XPC services no longer
# matches its own signature (release.sh signs it for real, in the same order).
if [ "$FAST_HIT" = 0 ]; then
  fw="$APP/Contents/Frameworks/Sparkle.framework"
  for f in "$fw/Versions/B/Autoupdate" "$fw/Versions/B/Updater.app" "$fw"; do codesign --force --sign - "$f"; done
  codesign --force --sign - "$R/helpers/procpaths"
  codesign --force --sign - "$R/helpers/sessionlock"
  codesign --force --sign - "$R/helpers/callsites"
fi
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
# Every file's sha256, what scripts/release.sh --adhoc compares the app in its DMG with
scripts/app-files.sh "$APP" >"$ROOT/dist/$APP_NAME.files"
case "$built_from" in
  none|*" with changes") ;;
  *) [ "$(git -C "$ROOT" rev-parse HEAD)" = "$built_from" ] && [ -z "$(git -C "$ROOT" status --porcelain)" ] ||
       built_from="$built_from with changes" ;;
esac
echo "$built_from" >"$ROOT/dist/$APP_NAME.commit"
printf '%s\n' "$FAST_STAMP" >"$STAMP_FILE"
if [ "$FAST_HIT" = 1 ]; then
  echo "Fast-restaged $APP ($(du -sh "$APP" | cut -f1))"
else
  echo "Built $APP ($(du -sh "$APP" | cut -f1))"
fi
