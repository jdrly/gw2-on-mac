#!/bin/bash
# Fast-restages dist/<app>.app with ./build.sh --fast, signs changed nested binaries and the
# bundle with my Developer ID (or ad-hoc with -), checks the signature with
# codesign --verify --deep --strict, and with --install atomically swaps the app into
# /Applications/<app>.app (skipping while GW2 runs unless --force).
#
#   scripts/restage-mac.sh [--install] [--identity <id>] [--force]
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"

DO_INSTALL=0
FORCE=0
IDENTITY_SET=0
IDENTITY="${IDENTITY:-}"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"

usage() {
  echo "usage: scripts/restage-mac.sh [--install] [--identity <id>] [--force]" >&2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --install) DO_INSTALL=1 ;;
    --force) FORCE=1 ;;
    --identity)
      [ $# -ge 2 ] && [ -n "$2" ] || { usage; exit 2; }
      IDENTITY="$2"
      IDENTITY_SET=1
      shift ;;
    --identity=*)
      IDENTITY="${1#--identity=}"
      [ -n "$IDENTITY" ] || { usage; exit 2; }
      IDENTITY_SET=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "restage-mac: unknown option: $1" >&2; usage; exit 2 ;;
  esac
  shift
done

"$ROOT/build.sh" --fast

APP_NAME="$(sed -n 's/^APP_NAME="\(.*\)"$/\1/p' src/gw2om.sh)"
[ -n "$APP_NAME" ] || { echo "restage-mac: no APP_NAME in src/gw2om.sh" >&2; exit 1; }
APP="$ROOT/dist/$APP_NAME.app"
R="$APP/Contents/Resources"
FW="$APP/Contents/Frameworks/Sparkle.framework"
ENT="$ROOT/src/entitlements/app.plist"

if [ "$IDENTITY_SET" = 0 ] && [ -z "$IDENTITY" ]; then
  IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null |
    sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -1 || true)"
  if [ -z "$IDENTITY" ]; then
    IDENTITY="-"
    echo "restage-mac: no Developer ID Application identity found; keeping ad-hoc signature"
  fi
fi

EXPECTED_AUTH=""
if [ "$IDENTITY" != "-" ]; then
  EXPECTED_AUTH="$(security find-identity -v -p codesigning 2>/dev/null |
    awk -v id="$IDENTITY" '$2 == toupper(id) || index($0, "\"" id "\"") {
      if (match($0, /"[^"]+"/)) { print substr($0, RSTART + 1, RLENGTH - 2); exit }
    }' || true)"
fi

already_signed() {
  local target=$1 info
  [ -n "$EXPECTED_AUTH" ] || return 1
  codesign --verify --strict "$target" >/dev/null 2>&1 || return 1
  info="$(codesign -dvv "$target" 2>&1 || true)"
  grep -qE '^CodeDirectory .*flags=.*\(runtime\)' <<<"$info" || return 1
  grep -qxF "Authority=$EXPECTED_AUTH" <<<"$info"
}

sign_item() {
  codesign --force --timestamp --options runtime --sign "$IDENTITY" "$@"
}

sign_if_needed() {
  if already_signed "$1"; then
    return 1
  fi
  sign_item "$1"
  return 0
}

if [ "$IDENTITY" != "-" ]; then
  echo "restage-mac: signing with $IDENTITY"
  for f in \
    "$R/helpers/procpaths" \
    "$R/helpers/sessionlock" \
    "$R/helpers/callsites" \
    "$R/components/dxmt/aarch64-unix/winemetal.so" \
    "$R/components/ntdll/ntdll.so" \
    "$R/components/macdrv/winemac.so" \
    "$R/components/macdrv/win32u.so" \
    "$R/components/fex/aarch64-unix/libarm64ecfex.so" \
    "$R/components/kosmickrisp/libvulkan_kosmickrisp.dylib"; do
    [ -f "$f" ] || continue
    sign_if_needed "$f" || true
  done
  fw_dirty=0
  if sign_if_needed "$FW/Versions/B/Autoupdate"; then fw_dirty=1; fi
  if sign_if_needed "$FW/Versions/B/Updater.app"; then fw_dirty=1; fi
  if [ "$fw_dirty" = 1 ]; then
    sign_item "$FW"
  else
    sign_if_needed "$FW" || true
  fi
  sign_item --entitlements "$ENT" "$APP"
  scripts/app-files.sh "$APP" >"$ROOT/dist/$APP_NAME.files"
fi

codesign --verify --deep --strict "$APP"
echo "restage-mac: verified $APP ($IDENTITY)"

if [ "$DO_INSTALL" = 1 ]; then
  if [ "$FORCE" = 0 ]; then
    if pgrep -f '[G]w2-64\.exe' >/dev/null 2>&1 || pgrep -x GW2onMac >/dev/null 2>&1; then
      echo "restage-mac: GW2 or GW2onMac is running; skipping --install (pass --force to override)" >&2
      exit 0
    fi
  fi
  TARGET="$INSTALL_DIR/$APP_NAME.app"
  STAGE="$INSTALL_DIR/.$APP_NAME.staging.$$"
  BACKUP="$INSTALL_DIR/.$APP_NAME.old.$$"
  cleanup_stage() { rm -rf "$STAGE"; }
  trap cleanup_stage EXIT
  trap 'cleanup_stage; exit 130' INT
  trap 'cleanup_stage; exit 143' TERM
  rm -rf "$STAGE" "$BACKUP"
  ditto "$APP" "$STAGE"
  xattr -cr "$STAGE"
  codesign --verify --deep --strict "$STAGE"
  if [ -e "$TARGET" ]; then
    mv "$TARGET" "$BACKUP"
    if ! mv "$STAGE" "$TARGET"; then
      mv "$BACKUP" "$TARGET" || true
      echo "restage-mac: failed to swap $TARGET into place" >&2
      exit 1
    fi
    rm -rf "$BACKUP"
  else
    mv "$STAGE" "$TARGET"
  fi
  echo "restage-mac: installed $TARGET"
fi
