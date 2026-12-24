#!/bin/bash
# Stages the components the app bundles into prebuilt/ (ignored by git: binaries stay out of the
# repository), copied from the builds in my development workspace's work/. Nothing in the
# workspace is changed. build.sh checks prebuilt/ against the records copied here.
#
#   prebuilt/dxmt/      my DXMT fork (jdrly/dxmt, LGPL-2.1-or-later) built for this line's engine
#                       (jdrly/dxmt#182), in the engine's layout: aarch64-windows/ and i386-windows/
#                       (d3d11, dxgi, d3d10core, winemetal.dll) and aarch64-unix/winemetal.so, with
#                       VERSION (its first line names the commit), LICENSE and COPYING.LIB.
#                       SHA256SUMS is the record this script writes: every file's sha256, which
#                       build.sh checks. gw2om.sh puts it into the engine's DXMT tree.
#   prebuilt/ntdll/     my ntdll.so (jdrly/wine, LGPL-2.1-or-later) built for this line's engine
#                       (#40): ntdll.so, VERSION (its "commit:", "engine:" and "ntdll.so: sha256"
#                       lines name the fork's commit, the engine's tarball and the file as built),
#                       LICENSE and COPYING.LIB, and SHA256SUMS, the record this script writes.
#                       gw2om.sh puts ntdll.so into the engine, the engine's own kept next to it.
#                       Optional: a build without it leaves the engine's own in place.
#   prebuilt/macdrv/    my Mac driver's winemac.so (jdrly/wine, LGPL-2.1-or-later) built for this
#                       line's engine (#57), from the same commit's run: the same files with
#                       "winemac.so: sha256" in its VERSION. Optional, as ntdll/ is.
#   prebuilt/mmdevapi/  my mmdevapi.dll (jdrly/wine, LGPL-2.1-or-later, ARM64X PE) built for this
#                       line's engine (#388): mmdevapi.dll, VERSION ("commit:", "base:", "engine:"
#                       and "mmdevapi.dll: sha256", no "switches:" line), LICENSE and COPYING.LIB,
#                       and SHA256SUMS. gw2om.sh puts it into the engine's lib/wine/aarch64-windows
#                       with the wine setting, the engine's own kept next to it. Optional, as
#                       ntdll/ is.
#   prebuilt/fex/       my FEX (jdrly/FEX, MIT, with the notices of what it links) built for
#                       this line's engine (#110), its ARM64EC half in the engine's layout:
#                       aarch64-windows/libarm64ecfex.dll and aarch64-unix/libarm64ecfex.so, with
#                       VERSION (its "commit:", "base:", "engine:" and "<file>: sha256" lines name
#                       the fork's commit, the engine's FEX commit it starts from, the engine's
#                       tarball and the files as built; "switches:" the FEX_* options my commits
#                       add), LICENSE and NOTICES, and SHA256SUMS, the record this script writes.
#                       gw2om.sh puts it into the engine unless `fex` is `engine`, the engine's
#                       own kept next to it. Its WoW64 half is not staged. Optional, as ntdll/ is.
#   prebuilt/kosmickrisp/  my KosmicKrisp (jdrly/mesa, MIT and the licences Mesa lists), the engine's
#                       Vulkan driver built for this line's engine (#339): libvulkan_kosmickrisp.dylib,
#                       VERSION (its "commit:", "base:", "engine:" and "libvulkan_kosmickrisp.dylib:
#                       sha256" lines name the fork's commit, the engine's Mesa commit it starts
#                       from, the engine's tarball and the file as built) and LICENSE.rst, and
#                       SHA256SUMS, the record this script writes. gw2om.sh puts it into the engine,
#                       the engine's own kept next to it. Optional, as ntdll/ is.
#   prebuilt/mullion/   Mullion (jdrly/mullion, LGPL-2.1-or-later, a fork of DXMT), a candidate that
#                       replaces my DXMT fork only after `set dxmt mullion` (docs/adr/0050): the
#                       same DLLs and winemetal.so as dxmt/, with VERSION ("commit:" and "engine:"),
#                       LICENSE and NOTICES (DXMT, DXVK, LLVM and mingw-w64), and SHA256SUMS. Only
#                       when asked for, by MULLION_BUILD or prebuilt.lock's mullion_url: never found
#                       by itself, and without it nothing here changes.
#   prebuilt/ui-scale/  the interface-scale addon, version.dll and gw2-ui-scale.ini (the app's
#                       own code, addon/ui-scale; scripts/build-addon.sh builds the same thing)
#
# 0.1.x's Wine builds (heat/ and winemac/) are not staged on this line.
#
# Sources: GW2_ON_MAC_WORKSPACE (default ../gw2-on-mac, next to this repository) and in it
# DXMT_BUILD=work/dxmt-arm64/install (the fork's CI artifact, unpacked),
# NTDLL_BUILD=work/ntdll-arm64/install (jdrly/wine's asset ntdll-arm64-<commit>.tar.xz, unpacked;
# without it no ntdll/), MACDRV_BUILD=work/macdrv-arm64/install (its asset
# macdrv-arm64-<commit>.tar.xz, unpacked; without it no macdrv/),
# MMDEVAPI_BUILD=work/mmdevapi-arm64/install (its asset mmdevapi-arm64-<commit>.tar.xz, unpacked;
# without it no mmdevapi/),
# FEX_BUILD=work/fex-arm64/install (jdrly/FEX's asset fex-arm64-<commit>.tar.xz, unpacked; without
# it no fex/), KK_BUILD=work/kosmickrisp-arm64/install (jdrly/mesa's asset
# kosmickrisp-arm64-<commit>.tar.xz, unpacked; without it no kosmickrisp/) and
# UISCALE_BUILD=work/ui-scale/build (relative to the workspace, or absolute). MULLION_BUILD (the
# same) has no default: jdrly/mullion's asset mullion-gw2-<commit>.tar.xz, unpacked, checked as the
# DXMT build is, with MULLION_COMMIT the commit asked for. It
# refuses a DXMT build for another engine than src/gw2om.sh's ENGINE_DEV_SHA256, a Wine build, a
# FEX build or a KosmicKrisp build of mine for another engine than src/gw2om.sh's ENGINE_SHA256
# (its VERSION's engine: line; without one, Mach9 0.3.1), a Wine
# build on another base than its ENGINE_WINE, a FEX build on another base than its ENGINE_FEX, a
# KosmicKrisp build on another base than its ENGINE_MESA,
# a winemetal.so, ntdll.so, winemac.so, libarm64ecfex.so or libvulkan_kosmickrisp.dylib without a valid signature, an ntdll.so, winemac.so, mmdevapi.dll, FEX or KosmicKrisp file that isn't the file its VERSION
# names, and, with DXMT_COMMIT, WINE_COMMIT (ntdll.so, and mmdevapi.dll when present), MMDEVAPI_COMMIT
# (mmdevapi.dll), MACDRV_COMMIT (winemac.so), FEX_COMMIT or
# KK_COMMIT set, a build of another commit (or, for ntdll, macdrv, mmdevapi with MMDEVAPI_COMMIT,
# FEX and KosmicKrisp, none). STAGED_FROM replaces "the development workspace" in the first line of
# prebuilt/STAGED (the dev build workflow names the fork's commit and where its files came from).
#
# Without the workspace (GitHub's runners), or with --fetch, it downloads the files instead, each
# checked against its sha256 in prebuilt.lock before anything is unpacked: one archive, a
# pre-release of this repository pinned by tag, file name and sha256, of which only ui-scale/ and
# an arm64 dxmt/ are kept (0.1.x's archives have an x86_64 dxmt/, which isn't), and the archives of
# my ntdll.so, my Mac driver, my mmdevapi.dll, my FEX and my KosmicKrisp, pinned by ntdll_url and
# ntdll_sha256, macdrv_url and macdrv_sha256, mmdevapi_url and mmdevapi_sha256, fex_url and
# fex_sha256, kosmickrisp_url and kosmickrisp_sha256 when prebuilt.lock has them, checked as above
# (and Mullion's by mullion_url and mullion_sha256, which no lock on arm64 has).
# --pack <tag> makes that one archive from prebuilt/ as staged, without ntdll/, macdrv/, mmdevapi/,
# fex/ and kosmickrisp/, into release/<tag>/, and writes prebuilt.lock for it, keeping its ntdll_,
# macdrv_, mmdevapi_, fex_ and kosmickrisp_ lines;
# README.md (Building) says how I publish it.
#
# --standin adds a stand-in for each of dxmt/, ntdll/, macdrv/, mmdevapi/, fex/ and kosmickrisp/ that prebuilt/ lacks (files
# in the layout of the fork's build that only name themselves, and a VERSION whose engine: line
# names src/gw2om.sh's engine, as gw2om.sh asks of my files before they go into it), for the
# checks and the sandbox until prebuilt.lock pins the real ones. build.sh takes them;
# scripts/release.sh refuses them.
# Their VERSIONs' switches: lines are the real builds' (jdrly/wine#78, jdrly/FEX#53), so a
# pull request's sandbox reads the switches a dev build's does:
# when a build drops or adds one, these lines change with it.
#
#   scripts/stage-components.sh [--fetch | --pack <tag> | --standin | --verify-release <components>]
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
P="$ROOT/prebuilt"
LOCK="$ROOT/prebuilt.lock"
WS="${GW2_ON_MAC_WORKSPACE:-$ROOT/../gw2-on-mac}"
CACHE="${GW2_ON_MAC_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/gw2-on-mac}"
# The fork's files for this engine, in the engine's layout (lib/wine/dxgi/dxmt)
DXMT_LIBS="aarch64-windows/d3d11.dll aarch64-windows/dxgi.dll aarch64-windows/d3d10core.dll aarch64-windows/winemetal.dll
i386-windows/d3d11.dll i386-windows/dxgi.dll i386-windows/d3d10core.dll i386-windows/winemetal.dll
aarch64-unix/winemetal.so"
DXMT_FILES="$DXMT_LIBS VERSION LICENSE COPYING.LIB"
MULLION_FILES="$DXMT_LIBS VERSION LICENSE NOTICES"
# My Wine builds, each an archive of jdrly/wine with its files at the root: ntdll (ntdll.so),
# macdrv (my Mac driver, winemac.so) and mmdevapi
# (mmdevapi.dll, ARM64X PE)
WINE_KINDS="ntdll macdrv mmdevapi"
# wine_kind <kind>: WK_FILE, the library; WK_COMMIT, the commit checked when the build is present;
# WK_REQ, the commit that requires the build to exist (WINE_COMMIT allows mmdevapi to be absent for
# older Wine commits without the asset, while MMDEVAPI_COMMIT requires it); WK_BUILD, the unpacked
# build in the workspace
wine_kind() {
  case "$1" in
    ntdll) WK_FILE=ntdll.so WK_COMMIT="${WINE_COMMIT:-}" WK_REQ="${WINE_COMMIT:-}" WK_BUILD="${NTDLL_BUILD:-work/ntdll-arm64/install}" ;;
    macdrv) WK_FILE=winemac.so WK_COMMIT="${MACDRV_COMMIT:-}" WK_REQ="${MACDRV_COMMIT:-}" WK_BUILD="${MACDRV_BUILD:-work/macdrv-arm64/install}" ;;
    mmdevapi) WK_FILE=mmdevapi.dll WK_COMMIT="${MMDEVAPI_COMMIT:-${WINE_COMMIT:-}}" WK_REQ="${MMDEVAPI_COMMIT:-}" WK_BUILD="${MMDEVAPI_BUILD:-work/mmdevapi-arm64/install}" ;;
  esac
}

die() { echo "stage-components: $*" >&2; exit 1; }
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }
need() { for f in "$@"; do [ -f "$f" ] || die "missing $f"; done; }
lock_get() { sed -n "s/^$1=//p" "$LOCK"; }
# The engine gw2om.sh installs: Wine, FEX and KosmicKrisp name the runtime tarball's sha256
# (ENGINE_SHA256), while DXMT builds against Mach9's split -dev tarball (ENGINE_DEV_SHA256).
engine_sha="$(sed -n 's/^ENGINE_SHA256=\([0-9a-f]*\).*/\1/p' "$ROOT/src/gw2om.sh")"
[ -n "$engine_sha" ] || die "no ENGINE_SHA256 in src/gw2om.sh"
engine_dev_sha="$(sed -n 's/^ENGINE_DEV_SHA256=\([0-9a-f]*\).*/\1/p' "$ROOT/src/gw2om.sh")"
[ -n "$engine_dev_sha" ] || die "no ENGINE_DEV_SHA256 in src/gw2om.sh"
engine_name="$(sed -n 's/^ENGINE_NAME=\([^ ]*\).*/\1/p' "$ROOT/src/gw2om.sh")"
# check_engine <VERSION> [dev]: that record of mine names the engine above (ENGINE_DEV_SHA256 with
# dev, for DXMT, else ENGINE_SHA256), else the refusal says which engine it names (a record without
# an engine: line is from before records named one: 0.3.1's)
check_engine() {
  local want="$engine_sha" pin="ENGINE_SHA256" named
  if [ "${2:-}" = dev ]; then want="$engine_dev_sha" pin="ENGINE_DEV_SHA256"; fi
  grep -q "^engine: .*sha256 $want" "$1" && return 0
  named="$(sed -n 's/^engine: \(Mach9 [^ ]*\).*/\1/p' "$1" | head -1)"
  die "$1 names another engine than $pin ($want): it is built for ${named:-Mach9 v0.3.1 (it has no engine: line)}, and src/gw2om.sh installs $engine_name"
}
# (the lines a stand-in's VERSION has)
engine_line="engine: ${engine_name/mach9-/Mach9 } (stand-in record, sha256 $engine_sha)"
engine_dev_line="engine: ${engine_name/mach9-/Mach9 } (stand-in record, sha256 $engine_dev_sha)"
# and the commit of athei/wine it was built from, which my Wine builds' VERSION names as their base
engine_wine="$(sed -n 's/^ENGINE_WINE=\([0-9a-f]*\).*/\1/p' "$ROOT/src/gw2om.sh")"
[ -n "$engine_wine" ] || die "no ENGINE_WINE in src/gw2om.sh"
# record <dir>: <dir>/SHA256SUMS, every file's sha256 (shasum -c reads it)
record() {
  (cd "$1" && find . -type f ! -name 'SHA256SUMS*' | sed 's|^\./||' | LC_ALL=C sort | while read -r f; do
    echo "$(sha "$f")  $f"
  done) >"$1/SHA256SUMS.new"
  mv "$1/SHA256SUMS.new" "$1/SHA256SUMS"
}
# check_wine <kind> <dir>: my Wine build in <dir> is for this engine and on its Wine, of the commit
# asked for if one is, its libraries the files its VERSION names, each with a valid signature (the
# linker's: nothing signs it again before the engine loads it)
check_wine() {
  local f
  wine_kind "$1"
  if [ "$1" = macdrv ] && { [ -n "$(find "$2" -name win32u.so -print)" ] || grep -Eq '^[[:space:]]*(file:[[:space:]]*)?win32u\.so([:[:space:]]|$)' "$2/VERSION"; }; then
    die "$2 contains or names win32u.so from before jdrly/wine#60"
  fi
  need "$2/$WK_FILE" "$2/VERSION" "$2/LICENSE" "$2/COPYING.LIB"
  check_engine "$2/VERSION"
  grep -q "^base: $engine_wine" "$2/VERSION" || die "$2/VERSION names another base than ENGINE_WINE ($engine_wine)"
  [ -z "$WK_COMMIT" ] || grep -qx "commit: $WK_COMMIT" "$2/VERSION" || die "$2/VERSION is not commit $WK_COMMIT"
  grep -qxF "$WK_FILE: sha256 $(sha "$2/$WK_FILE")" "$2/VERSION" || die "$2/$WK_FILE is not the file its VERSION names"
  case "$WK_FILE" in
    *.dll) ;;
    *) codesign --verify "$2/$WK_FILE" || die "$2/$WK_FILE has no valid signature" ;;
  esac
}
# copy_wine <kind> <from> <to>: its files and their record
copy_wine() {
  wine_kind "$1"
  mkdir -p "$3"
  cp "$2/$WK_FILE" "$2/VERSION" "$2/LICENSE" "$2/COPYING.LIB" "$3/"
  record "$3"
}
wine_line() {
  wine_kind "$1"
  echo "$1 $(sed -n 's/^commit: //p' "$2/VERSION") $WK_FILE $(sha "$2/$WK_FILE")"
}
# My FEX: its ARM64EC half from jdrly/FEX's archive (the WoW64 half isn't staged), and the record
FEX_FILES="aarch64-windows/libarm64ecfex.dll aarch64-unix/libarm64ecfex.so"
FEX_META="VERSION LICENSE NOTICES"
engine_fex="$(sed -n 's/^ENGINE_FEX=\([0-9a-f]*\).*/\1/p' "$ROOT/src/gw2om.sh")"
[ -n "$engine_fex" ] || die "no ENGINE_FEX in src/gw2om.sh"
# check_fex <dir>: my FEX build in <dir> (jdrly/FEX's archive, unpacked) is for this engine and on
# its FEX, of FEX_COMMIT if that is set, its files are the ones its VERSION names, and its .so has a
# valid signature (the linker's: nothing signs it again before the engine loads it)
check_fex() {
  local f
  for f in $FEX_FILES $FEX_META; do need "$1/$f"; done
  check_engine "$1/VERSION"
  grep -q "^base: $engine_fex" "$1/VERSION" || die "$1/VERSION names another base than ENGINE_FEX ($engine_fex)"
  [ -z "${FEX_COMMIT:-}" ] || grep -qx "commit: $FEX_COMMIT" "$1/VERSION" || die "$1/VERSION is not commit $FEX_COMMIT"
  for f in $FEX_FILES; do
    grep -qx "$f: sha256 $(sha "$1/$f")" "$1/VERSION" || die "$1/$f is not the file its VERSION names"
  done
  codesign --verify "$1/aarch64-unix/libarm64ecfex.so" || die "$1/aarch64-unix/libarm64ecfex.so has no valid signature"
}
# copy_fex <from> <to>: its files and their record
copy_fex() {
  local f
  for f in $FEX_FILES $FEX_META; do mkdir -p "$2/$(dirname "$f")" && cp "$1/$f" "$2/$f"; done
  record "$2"
}
# fex_line <dir>: its line in STAGED
fex_line() { echo "fex $(sed -n 's/^commit: //p' "$1/VERSION") libarm64ecfex.dll $(sha "$1/aarch64-windows/libarm64ecfex.dll")"; }
# My KosmicKrisp: jdrly/mesa's archive kosmickrisp-arm64-<commit>.tar.xz has the driver, its ICD
# manifest (the engine's own stays, so it isn't staged), Mesa's licence and VERSION
KK_FILES="libvulkan_kosmickrisp.dylib"
KK_META="VERSION LICENSE.rst"
engine_mesa="$(sed -n 's/^ENGINE_MESA=\([0-9a-f]*\).*/\1/p' "$ROOT/src/gw2om.sh")"
[ -n "$engine_mesa" ] || die "no ENGINE_MESA in src/gw2om.sh"
# check_kk <dir>: my KosmicKrisp build in <dir> (jdrly/mesa's archive, unpacked) is for this engine
# and on its Mesa, of KK_COMMIT if that is set, its dylib is the one its VERSION names and has a
# valid signature (ad hoc, as the engine's own: nothing signs it again before the engine loads it)
check_kk() {
  local f
  for f in $KK_FILES $KK_META; do need "$1/$f"; done
  check_engine "$1/VERSION"
  grep -Eq "^base: ${engine_mesa}[0-9a-f]{30}( |$)" "$1/VERSION" || die "$1/VERSION names another base than ENGINE_MESA ($engine_mesa)"
  [ -z "${KK_COMMIT:-}" ] || grep -qx "commit: $KK_COMMIT" "$1/VERSION" || die "$1/VERSION is not commit $KK_COMMIT"
  grep -qx "libvulkan_kosmickrisp.dylib: sha256 $(sha "$1/libvulkan_kosmickrisp.dylib")" "$1/VERSION" ||
    die "$1/libvulkan_kosmickrisp.dylib is not the file its VERSION names"
  codesign --verify "$1/libvulkan_kosmickrisp.dylib" || die "$1/libvulkan_kosmickrisp.dylib has no valid signature"
}
# copy_kk <from> <to>: its files and their record
copy_kk() {
  local f
  mkdir -p "$2"
  for f in $KK_FILES $KK_META; do cp "$1/$f" "$2/$f"; done
  record "$2"
}
# kk_line <dir>: its line in STAGED
kk_line() { echo "kosmickrisp $(sed -n 's/^commit: //p' "$1/VERSION") libvulkan_kosmickrisp.dylib $(sha "$1/libvulkan_kosmickrisp.dylib")"; }
# check_mullion <dir>: the Mullion build in <dir> is whole, for this engine, of MULLION_COMMIT if that
# is set, and its winemetal.so has a valid signature
check_mullion() {
  local f
  for f in $MULLION_FILES; do need "$1/$f"; done
  check_engine "$1/VERSION" dev
  grep -Eq '^commit: [0-9a-f]{40}$' "$1/VERSION" || die "$1/VERSION names no commit"
  [ -z "${MULLION_COMMIT:-}" ] || grep -qx "commit: $MULLION_COMMIT" "$1/VERSION" || die "$1/VERSION is not commit $MULLION_COMMIT"
  codesign --verify "$1/aarch64-unix/winemetal.so" || die "$1/aarch64-unix/winemetal.so has no valid signature"
}
# copy_mullion <from> <to>: its files and their record
copy_mullion() {
  local f
  for f in $MULLION_FILES; do mkdir -p "$2/$(dirname "$f")" && cp "$1/$f" "$2/$f"; done
  record "$2"
}
# mullion_line <dir>: its line in STAGED
mullion_line() { echo "mullion $(sed -n 's/^commit: //p' "$1/VERSION") d3d11 $(sha "$1/aarch64-windows/d3d11.dll") winemetal.so $(sha "$1/aarch64-unix/winemetal.so")"; }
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
    [ "$waited" -lt 600 ] || die "timed out waiting for cache lock $lock"
    sleep 0.5
  done
  printf '%s\n' "$$" >"$lock/pid"
}
# fetch_pinned <url> <sha256>: the download, from $CACHE/downloads/<sha256>/ if it is there,
# checked against the sha256 before anything uses it; prints its path
fetch_pinned() {
  local url=$1 want=$2 name dir file
  name="${url##*/}"
  dir="$CACHE/downloads/$want"
  file="$dir/$name"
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
        echo "stage-components: fetching $url" >&2
        tmp="$(mktemp -d "$dir/.tmp.XXXXXX")" || exit 1
        curl -fL --retry 3 --progress-bar -o "$tmp/$name" "$url" || exit 1
        [ "$(sha "$tmp/$name")" = "$want" ] || die "$url does not match the sha256 in prebuilt.lock"
        mv -f "$tmp/$name" "$file" || exit 1
      fi
    ) || return 1
  fi
  [ "$(sha "$file")" = "$want" ] || die "$file does not match the sha256 in prebuilt.lock; delete it to fetch it again"
  echo "$file"
}

if [ "${1:-}" = --pack ]; then
  tag="${2:-}"
  case "$tag" in components-*) ;; *) die "usage: scripts/stage-components.sh --pack components-<date>" ;; esac
  [ -f "$P/STAGED" ] || die "no $P/ to pack; stage it from the workspace first"
  ! grep -q '^stand-in' "$P/dxmt/VERSION" 2>/dev/null || die "$P/dxmt is the stand-in; stage the real one first"
  file="gw2-on-mac-$tag.tar.xz"
  mkdir -p "$ROOT/release/$tag"
  # (my Wine builds, my FEX, my KosmicKrisp and Mullion are downloads of their own: the ntdll_,
  # macdrv_, mmdevapi_, fex_, kosmickrisp_ and mullion_ lines stay)
  wine_lines="$(grep -E '^(ntdll|macdrv|mmdevapi|fex|kosmickrisp|mullion)_' "$LOCK" 2>/dev/null || true)"
  COPYFILE_DISABLE=1 tar --no-mac-metadata --no-xattrs --uid 0 --gid 0 --uname root --gname wheel \
    --exclude ./ntdll --exclude ./macdrv --exclude ./mmdevapi --exclude ./fex --exclude ./kosmickrisp --exclude ./mullion -cJf "$ROOT/release/$tag/$file" -C "$P" .
  { sed -n '/^#/p' "$LOCK" 2>/dev/null || true
    echo "tag=$tag"
    echo "file=$file"
    echo "sha256=$(sha "$ROOT/release/$tag/$file")"
    [ -z "$wine_lines" ] || echo "$wine_lines"; } >"$LOCK.new"
  mv "$LOCK.new" "$LOCK"
  echo "release/$tag/$file ($(du -h "$ROOT/release/$tag/$file" | cut -f1)), prebuilt.lock:"
  cat "$LOCK"
  exit 0
fi

if [ "${1:-}" = --standin ]; then
  [ -f "$P/STAGED" ] || die "no $P/; stage or fetch it first"
  if [ ! -d "$P/dxmt" ]; then
    rm -rf "$P/dxmt.new" && mkdir -p "$P/dxmt.new"
    for f in $DXMT_FILES; do
      mkdir -p "$P/dxmt.new/$(dirname "$f")"
      echo "stand-in $f" >"$P/dxmt.new/$f"
    done
    { echo "stand-in v0.80-0-g0000000 (not a build: scripts/stage-components.sh --standin)"; echo "$engine_dev_line"; } >"$P/dxmt.new/VERSION"
    record "$P/dxmt.new"
    mv "$P/dxmt.new" "$P/dxmt"
    echo "dxmt stand-in by scripts/stage-components.sh --standin" >>"$P/STAGED"
  fi
  for k in $WINE_KINDS; do
    [ ! -d "$P/$k" ] || continue
    wine_kind "$k"
    rm -rf "$P/$k.new" && mkdir -p "$P/$k.new"
    for f in $WK_FILE VERSION LICENSE COPYING.LIB; do echo "stand-in $f" >"$P/$k.new/$f"; done
    { echo "stand-in wine-12.0-rc2-0-g0000000 (not a build: scripts/stage-components.sh --standin)"
      echo "commit: 0000000000000000000000000000000000000000"
      echo "$engine_line"
      case "$k" in
        ntdll) echo "switches: WINE_HEAT_ALERT_PARK WINE_HEAT_APFLG WINE_HEAT_COUNT WINE_HEAT_DUMP_MS WINE_HEAT_EVPOOL WINE_HEAT_EXE WINE_HEAT_GAME_PRIO WINE_HEAT_LOG WINE_HEAT_NO_AVX WINE_HEAT_PROF WINE_HEAT_PROF_FEX WINE_HEAT_PROF_HZ WINE_HEAT_PROF_THREADS WINE_HEAT_SEM_ONE_SPIN WINE_HEAT_SPIN WINE_HEAT_SPIN_ISB WINE_HEAT_SPIN_PAUSE WINE_HEAT_WAKE" ;;
        macdrv) echo "switches: WINE_MACDRV_MOUSE_SCALE WINE_MACDRV_SURFACE" ;;
      esac
      echo "$WK_FILE: sha256 $(sha "$P/$k.new/$WK_FILE")"; } >"$P/$k.new/VERSION"
    record "$P/$k.new"
    mv "$P/$k.new" "$P/$k"
    echo "$k stand-in by scripts/stage-components.sh --standin" >>"$P/STAGED"
  done
  if [ ! -d "$P/fex" ]; then
    rm -rf "$P/fex.new" && mkdir -p "$P/fex.new"
    for f in $FEX_FILES $FEX_META; do mkdir -p "$P/fex.new/$(dirname "$f")" && echo "stand-in $f" >"$P/fex.new/$f"; done
    { echo "stand-in FEX-2610-0-g0000000 (not a build: scripts/stage-components.sh --standin)"
      echo "commit: 0000000000000000000000000000000000000000"
      echo "$engine_line"
      echo "switches: FEX_ABIFLAGS FEX_BITTESTFOLD FEX_COPYPROP FEX_DISPATCHERL1LOOKUP FEX_ENTRYHEADERLOOKUP FEX_EXITDOORBELLFROMFRAME FEX_EXITFPCRCHECK FEX_FOLDBRANCHPASTMARKERS FEX_GUESTADDRESSLITERALS FEX_HARDWARETSOSYSCALLS FEX_INDIRECTCALLCACHE FEX_INITIALCODEBUFFERMB FEX_INLINECALLS FEX_INLINECALLSITES FEX_INLINECALLS_FALLTHROUGH FEX_INLINECALLS_SMALL FEX_INLINERETELIDE FEX_LOOKUPCACHEUNMARKFIRST FEX_MEMCPYTAIL FEX_RETURNLOOKUPOUTOFLINE FEX_SKIPRETURNSITESUSPENDCHECK FEX_SUSPENDWITHOUTPOLL FEX_TIGHT_CAS FEX_HOSTFEATURES=disableavx FEX_HOSTFEATURES=enableapflg"
      for f in $FEX_FILES; do echo "$f: sha256 $(sha "$P/fex.new/$f")"; done
      echo "libarm64ecfex.dll: build id 0123456789abcdef0123456789abcdef age 1, SizeOfImage 0x426000"; } >"$P/fex.new/VERSION"
    record "$P/fex.new"
    mv "$P/fex.new" "$P/fex"
    echo "fex stand-in by scripts/stage-components.sh --standin" >>"$P/STAGED"
  fi
  if [ ! -d "$P/kosmickrisp" ]; then
    rm -rf "$P/kosmickrisp.new" && mkdir -p "$P/kosmickrisp.new"
    for f in $KK_FILES $KK_META; do echo "stand-in $f" >"$P/kosmickrisp.new/$f"; done
    { echo "stand-in (not a build: scripts/stage-components.sh --standin)"
      echo "commit: 0000000000000000000000000000000000000000"
      echo "base: $engine_mesa"
      echo "$engine_line"
      for f in $KK_FILES; do echo "$f: sha256 $(sha "$P/kosmickrisp.new/$f")"; done; } >"$P/kosmickrisp.new/VERSION"
    record "$P/kosmickrisp.new"
    mv "$P/kosmickrisp.new" "$P/kosmickrisp"
    echo "kosmickrisp stand-in by scripts/stage-components.sh --standin" >>"$P/STAGED"
  fi
  cat "$P/STAGED"
  exit 0
fi

if [ "${1:-}" = --verify-release ]; then
  [ -d "${2:-}" ] && [ ! -L "$2" ] || die "expected the app's components directory"
  scratch=$(mktemp -d)
  trap 'rm -rf "$scratch"' EXIT
  P="$scratch/prebuilt"
fi

if [ "${1:-}" = --fetch ] || [ "${1:-}" = --verify-release ] || [ ! -d "$WS" ]; then
  [ -f "$LOCK" ] || die "no workspace at $WS and no prebuilt.lock"
  tag="$(lock_get tag)" file="$(lock_get file)" want="$(lock_get sha256)"
  [ -n "$tag" ] && [ -n "$file" ] && [ -n "$want" ] || die "prebuilt.lock needs tag=, file= and sha256="
  for k in $WINE_KINDS fex kosmickrisp mullion; do
    url="$(lock_get "${k}_url")" sum="$(lock_get "${k}_sha256")"
    { [ -z "$url" ] && [ -z "$sum" ]; } || { [ -n "$url" ] && [ -n "$sum" ]; } ||
      die "prebuilt.lock needs ${k}_url= and ${k}_sha256= together"
  done
  archive="$(fetch_pinned "https://github.com/jdrly/gw2-on-mac/releases/download/$tag/$file" "$want")"
  rm -rf "$P.new" "$P.all" "$P.wine" && mkdir -p "$P.new" "$P.all"
  tar -xJf "$archive" -C "$P.all"
  mv "$P.all/ui-scale" "$P.new/"
  if [ -d "$P.all/dxmt/aarch64-windows" ]; then mv "$P.all/dxmt" "$P.new/"; fi
  rm -rf "$P.all"
  echo "fetched $file ($want) by scripts/stage-components.sh" >>"$P.new/STAGED"
  for k in $WINE_KINDS; do
    url="$(lock_get "${k}_url")" sum="$(lock_get "${k}_sha256")"
    [ -n "$url" ] || continue
    wine_archive="$(fetch_pinned "$url" "$sum")"
    wine_kind "$k"
    mkdir -p "$P.wine"
    tar -xJf "$wine_archive" -C "$P.wine"
    check_wine "$k" "$P.wine"
    copy_wine "$k" "$P.wine" "$P.new/$k"
    if [ "$k" = macdrv ]; then wine_line "$k" "$P.wine"
    else echo "$(wine_line "$k" "$P.wine"), fetched ${url##*/} ($sum)"
    fi >>"$P.new/STAGED"
    rm -rf "$P.wine"
  done
  url="$(lock_get fex_url)" sum="$(lock_get fex_sha256)"
  if [ -n "$url" ]; then
    fex_archive="$(fetch_pinned "$url" "$sum")"
    rm -rf "$P.fex" && mkdir -p "$P.fex"
    tar -xJf "$fex_archive" -C "$P.fex"
    check_fex "$P.fex"
    copy_fex "$P.fex" "$P.new/fex"
    echo "$(fex_line "$P.fex"), fetched ${url##*/} ($sum)" >>"$P.new/STAGED"
    rm -rf "$P.fex"
  fi
  url="$(lock_get kosmickrisp_url)" sum="$(lock_get kosmickrisp_sha256)"
  if [ -n "$url" ]; then
    # (the commit the asset's name says, which its VERSION has to name too)
    named="$(echo "${url##*/}" | sed -n 's/^kosmickrisp-arm64-\([0-9a-f]\{40\}\)\.tar\.xz$/\1/p')"
    [ -n "$named" ] || die "kosmickrisp_url names no kosmickrisp-arm64-<full sha>.tar.xz: $url"
    [ -z "${KK_COMMIT:-}" ] || [ "$KK_COMMIT" = "$named" ] || die "kosmickrisp_url is commit $named, not KK_COMMIT $KK_COMMIT"
    KK_COMMIT=$named
    kk_archive="$(fetch_pinned "$url" "$sum")"
    rm -rf "$P.kk" && mkdir -p "$P.kk"
    tar -xJf "$kk_archive" -C "$P.kk"
    check_kk "$P.kk"
    copy_kk "$P.kk" "$P.new/kosmickrisp"
    echo "$(kk_line "$P.kk"), fetched ${url##*/} ($sum)" >>"$P.new/STAGED"
    rm -rf "$P.kk"
  fi
  url="$(lock_get mullion_url)" sum="$(lock_get mullion_sha256)"
  if [ -n "$url" ]; then
    # (the commit the asset's name says, which its VERSION has to name too)
    named="$(echo "${url##*/}" | sed -n 's/^mullion-gw2-\([0-9a-f]\{40\}\)\.tar\.xz$/\1/p')"
    [ -n "$named" ] || die "mullion_url names no mullion-gw2-<full sha>.tar.xz: $url"
    [ -z "${MULLION_COMMIT:-}" ] || [ "$MULLION_COMMIT" = "$named" ] || die "mullion_url is commit $named, not MULLION_COMMIT $MULLION_COMMIT"
    MULLION_COMMIT=$named
    mullion_archive="$(fetch_pinned "$url" "$sum")"
    rm -rf "$P.mullion" && mkdir -p "$P.mullion"
    tar -xJf "$mullion_archive" -C "$P.mullion"
    check_mullion "$P.mullion"
    copy_mullion "$P.mullion" "$P.new/mullion"
    echo "$(mullion_line "$P.mullion"), fetched ${url##*/} ($sum)" >>"$P.new/STAGED"
    rm -rf "$P.mullion"
  fi
  if [ "${1:-}" = --verify-release ]; then
    for k in $WINE_KINDS fex kosmickrisp; do
      url="$(lock_get "${k}_url")"
      named="$(echo "${url##*/}" | sed -n "s/^${k}-arm64-\([0-9a-f]\{40\}\)\.tar\.xz$/\1/p")"
      [ -n "$named" ] && [ "$(sed -n 's/^commit: //p' "$P.new/$k/VERSION")" = "$named" ] ||
        die "missing or mismatched $k commit in prebuilt.lock or VERSION"
    done
    for f in $DXMT_FILES; do need "$P.new/dxmt/$f"; done
    check_engine "$P.new/dxmt/VERSION" dev
    grep -Eq '^commit: [0-9a-f]{40}$' "$P.new/dxmt/VERSION" || die "missing DXMT commit"
    need "$P.new/ui-scale/version.dll" "$P.new/ui-scale/gw2-ui-scale.ini"
    rm "$P.new/STAGED" "$P.new"/*/SHA256SUMS
    [ -z "$(find "$2" ! -type f ! -type d -print)" ] && diff -qr "$P.new" "$2" ||
      die "the app's components differ from prebuilt.lock before signing"
    exit 0
  fi
  rm -rf "$P" && mv "$P.new" "$P"
  cat "$P/STAGED"
  [ -d "$P/dxmt" ] || echo "stage-components: $file has no arm64 DXMT; scripts/stage-components.sh --standin adds a stand-in" >&2
  for k in $WINE_KINDS; do
    wine_kind "$k"
    [ -d "$P/$k" ] || echo "stage-components: prebuilt.lock pins no $WK_FILE; scripts/stage-components.sh --standin adds a stand-in" >&2
  done
  [ -d "$P/fex" ] || echo "stage-components: prebuilt.lock pins no FEX of mine; scripts/stage-components.sh --standin adds a stand-in" >&2
  [ -d "$P/kosmickrisp" ] || echo "stage-components: prebuilt.lock pins no KosmicKrisp of mine; scripts/stage-components.sh --standin adds a stand-in" >&2
  exit 0
fi

WS="$(cd "$WS" && pwd)"
in_ws() { case "$1" in /*) echo "$1" ;; *) echo "$WS/$1" ;; esac; }
DXMT_BUILD="$(in_ws "${DXMT_BUILD:-work/dxmt-arm64/install}")"
UISCALE_BUILD="$(in_ws "${UISCALE_BUILD:-work/ui-scale/build}")"
FEX_BUILD="$(in_ws "${FEX_BUILD:-work/fex-arm64/install}")"
KK_BUILD="$(in_ws "${KK_BUILD:-work/kosmickrisp-arm64/install}")"

# DXMT: the PE DLLs and winemetal.so of one build always go together
for f in $DXMT_FILES; do need "$DXMT_BUILD/$f"; done
# Built for the engine gw2om.sh installs (VERSION's engine: line names its -dev tarball's sha256), from
# the commit asked for (DXMT_COMMIT, a full sha; the dev build sets it), and a winemetal.so with a
# valid signature (the linker's: nothing signs it again before the engine loads it)
check_engine "$DXMT_BUILD/VERSION" dev
[ -z "${DXMT_COMMIT:-}" ] || grep -qx "commit: $DXMT_COMMIT" "$DXMT_BUILD/VERSION" || die "$DXMT_BUILD/VERSION is not commit $DXMT_COMMIT"
codesign --verify "$DXMT_BUILD/aarch64-unix/winemetal.so" || die "$DXMT_BUILD/aarch64-unix/winemetal.so has no valid signature"
need "$UISCALE_BUILD/version.dll" "$UISCALE_BUILD/gw2-ui-scale.ini"
grep -aq 'gw2-on-mac ui-scale' "$UISCALE_BUILD/version.dll" || die "$UISCALE_BUILD/version.dll is not the ui-scale addon"
# My ntdll.so, my Mac driver and my mmdevapi.dll, each if there is a build of it (WINE_COMMIT,
# MACDRV_COMMIT and MMDEVAPI_COMMIT ask for one; WINE_COMMIT allows mmdevapi to be absent for
# older Wine commits without the asset)
for k in $WINE_KINDS; do
  wine_kind "$k"
  b="$(in_ws "$WK_BUILD")"
  if [ -e "$b" ]; then check_wine "$k" "$b"
  elif [ -n "$WK_REQ" ]; then die "no $WK_FILE build at $b for commit $WK_REQ"
  fi
done
# My FEX, if there is a build of it (FEX_COMMIT asks for one)
if [ -e "$FEX_BUILD" ]; then check_fex "$FEX_BUILD"
elif [ -n "${FEX_COMMIT:-}" ]; then die "no FEX build at $FEX_BUILD for commit $FEX_COMMIT"
fi
# My KosmicKrisp, if there is a build of it (KK_COMMIT asks for one)
if [ -e "$KK_BUILD" ]; then check_kk "$KK_BUILD"
elif [ -n "${KK_COMMIT:-}" ]; then die "no KosmicKrisp build at $KK_BUILD for commit $KK_COMMIT"
fi
# Mullion, only when MULLION_BUILD names a build of it
if [ -n "${MULLION_BUILD:-}" ]; then
  MULLION_BUILD="$(in_ws "$MULLION_BUILD")"
  check_mullion "$MULLION_BUILD"
elif [ -n "${MULLION_COMMIT:-}" ]; then die "MULLION_COMMIT needs MULLION_BUILD, the unpacked build"
fi

rm -rf "$P.new" && mkdir -p "$P.new/dxmt"
for f in $DXMT_FILES; do mkdir -p "$P.new/dxmt/$(dirname "$f")" && cp "$DXMT_BUILD/$f" "$P.new/dxmt/$f"; done
record "$P.new/dxmt"
for k in $WINE_KINDS; do
  wine_kind "$k"
  b="$(in_ws "$WK_BUILD")"
  [ ! -e "$b" ] || copy_wine "$k" "$b" "$P.new/$k"
done
[ ! -e "$FEX_BUILD" ] || copy_fex "$FEX_BUILD" "$P.new/fex"
[ ! -e "$KK_BUILD" ] || copy_kk "$KK_BUILD" "$P.new/kosmickrisp"
[ -z "${MULLION_BUILD:-}" ] || copy_mullion "$MULLION_BUILD" "$P.new/mullion"
mkdir -p "$P.new/ui-scale" && cp "$UISCALE_BUILD"/{version.dll,gw2-ui-scale.ini} "$P.new/ui-scale/"
# The record names the sources relative to the workspace (no home folder in it)
rel() { echo "${1#"$WS"/}"; }
{ echo "staged $(date '+%F %T') by scripts/stage-components.sh from ${STAGED_FROM:-the development workspace}"
  echo "dxmt $(head -1 "$DXMT_BUILD/VERSION") d3d11 $(sha "$DXMT_BUILD/aarch64-windows/d3d11.dll") winemetal.so $(sha "$DXMT_BUILD/aarch64-unix/winemetal.so") from $(rel "$DXMT_BUILD")"
  for k in $WINE_KINDS; do
    wine_kind "$k"
    b="$(in_ws "$WK_BUILD")"
    if [ -e "$b" ]; then
      echo "$(wine_line "$k" "$b") from $(rel "$b")"
    else
      echo "$k none (no $(rel "$b")): the app leaves the engine's own $WK_FILE in place"
    fi
  done
  if [ -e "$FEX_BUILD" ]; then echo "$(fex_line "$FEX_BUILD") from $(rel "$FEX_BUILD")"
  else echo "fex none (no $(rel "$FEX_BUILD")): the app leaves the engine's own FEX in place"
  fi
  if [ -e "$KK_BUILD" ]; then echo "$(kk_line "$KK_BUILD") from $(rel "$KK_BUILD")"
  else echo "kosmickrisp none (no $(rel "$KK_BUILD")): the app leaves the engine's own KosmicKrisp in place"
  fi
  [ -z "${MULLION_BUILD:-}" ] || echo "$(mullion_line "$MULLION_BUILD") from $(rel "$MULLION_BUILD")"
  echo "ui-scale $(sha "$UISCALE_BUILD/version.dll") from $(rel "$UISCALE_BUILD")"; } >"$P.new/STAGED"
rm -rf "$P" && mv "$P.new" "$P"
cat "$P/STAGED"
