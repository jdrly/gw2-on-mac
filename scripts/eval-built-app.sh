#!/bin/bash
# Checks a built app as a player gets it: its launcher's version, its signature, no test code in it,
# and its components against prebuilt.lock. Its window opens for a moment and quits. Then its own
# gw2om.sh runs with the real engine: it puts the app's parts in, and the engine's Wine makes a bottle
# with them. All of it has a folder of its own, the launcher may write no preferences, and the game there
# is two empty files, so neither it nor Steam ever starts and no install is read or changed. On a Mac.
#
#   scripts/eval-built-app.sh [--skip-wine] [--from <older app>] [<app>]
#     default dist/signed/<name>.app (./build.sh --sign)
#     --from: the older app makes that install, this one takes it over, and its Wine starts in there
#
# The pinned downloads come from the shared cache (about 200 MB the first time).
set -euo pipefail
cd "$(dirname "$0")/.."
die() { echo "FAIL $*" >&2; exit 1; }
WINE=yes FROM=""
[ "${1:-}" != --skip-wine ] || { WINE=""; shift; }
[ "${1:-}" != --from ] || { FROM="$(cd "${2:?}" && pwd -P)"; shift 2; }
name="$(sed -n 's/^APP_NAME="\(.*\)"$/\1/p' src/gw2om.sh)"
app="${1:-dist/signed/$name.app}"
[ $# -le 1 ] && [ -d "$app/Contents" ] || { echo "usage: scripts/eval-built-app.sh [--skip-wine] [--from <older app>] [<app>]: no $app" >&2; exit 2; }
app="$(cd "$app" && pwd -P)"
R="$app/Contents/Resources" bin="$app/Contents/MacOS/GW2onMac"

version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
said="$("$bin" --version)"
[ "$said" = "$version" ] || die "the launcher says version $said, its Info.plist $version"
echo "ok $name $version, and its launcher says so too"

codesign --verify --deep --strict "$app" || die "the signature"
signer="$(codesign -dvv "$app" 2>&1 | sed -n 's/^Authority=//p' | head -1)"
echo "ok the signature, every part of it (${signer:-ad hoc})"

! LC_ALL=C grep -aqE 'GW2(ModelTests|StageTests|SettingsTests|WindowTests|Sandbox|Preview|Camera)|--test-model' "$bin" ||
  die "the launcher has test code in it"
echo "ok no test code in the launcher"

scripts/stage-components.sh --verify-signed "$R/components" || die "the components"
echo "ok the components are prebuilt.lock's"

tmp="$(mktemp -d)" && tmp="$(cd "$tmp" && pwd -P)"
home="$tmp/root/home/Library" folder="$(sed -n 's/^APP_FOLDER="\(.*\)"$/\1/p' src/gw2om.sh)"
support="$home/Application Support/$folder" log="$home/Logs/$folder/install.log"
private=(env -i "PATH=$tmp/bin:/usr/bin:/bin:/usr/sbin:/sbin" "HOME=$tmp/root/home" "CFFIXED_USER_HOME=$tmp/root/home"
  "USER=$(id -un)" "TMPDIR=$tmp" LANG=en_US.UTF-8 "GW2_ON_MAC_ROOT=$tmp/root" GW2_ON_MAC_ALLOW_WINE=1)
launcher=""
limited() { /usr/bin/perl -e 'alarm shift; exec @ARGV or die "$!\n"' "$@"; }
cleanup() {
  [ -z "$launcher" ] || kill -9 "$launcher" 2>/dev/null || true
  local end
  for end in -k -w; do
    [ ! -x "$support/engine/bin/wineserver" ] ||
      limited 10 "${private[@]}" "WINEPREFIX=$support/bottle" "$support/engine/bin/wineserver" "$end" >/dev/null 2>&1 || true
  done
  rm -rf "$tmp"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$tmp/bin" "$tmp/game" "$tmp/cache" "$home/Caches/$folder/downloads"
# (Metal's cache follows my loader, so this run's has to be another than the real one)
printf '#!/bin/sh\necho "%s/cache/"\n' "$tmp" >"$tmp/bin/getconf" && chmod 755 "$tmp/bin/getconf"

# macOS keeps the preferences in my own home folder whatever HOME says, and takes a change from a process
# that may write either them or their file: this one may do neither.
preferences() { defaults export "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" -; }
before="$(preferences)"
"${private[@]}" /usr/bin/sandbox-exec -D "P=$(cd ~/Library/Preferences && pwd -P)" \
  -p '(version 1)(allow default)(deny user-preference-write)(deny file-write* (subpath (param "P")))' "$bin" >"$tmp/launcher" 2>&1 &
launcher=$!
osascript -l JavaScript - "$launcher" <<'JS' || { cat "$tmp/launcher" >&2; die "the launcher's window, or its quit"; }
ObjC.import('AppKit')
function run([pid]) {
  const app = () => $.NSRunningApplication.runningApplicationWithProcessIdentifier(Number(pid))
  const windows = () => ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo($.kCGWindowListOptionOnScreenOnly, 0)))
    .filter(window => window.kCGWindowOwnerPID === Number(pid) && window.kCGWindowLayer === 0)
  const until = (what, seconds, done) => {
    const start = Date.now()
    while (!done()) {
      if (Date.now() - start > seconds * 1000) throw new Error(what + ' took over ' + seconds + ' s')
      delay(0.02)
    }
    return ((Date.now() - start) / 1000).toFixed(2) + ' s'
  }
  const opened = until('the window', 15, () => windows().length === 1)
  delay(1)
  const { Width, Height } = windows()[0].kCGWindowBounds
  app().terminate
  return `ok the launcher opens a window of ${Width}x${Height} pt after ${opened} and quits in ` + until('the quit', 3, () => app().isNil())
}
JS
wait "$launcher" || die "the launcher ended with exit $?"
launcher=""
[ "$(preferences)" = "$before" ] || die "the launcher wrote my preferences"

[ -n "$WINE" ] || { echo "skip the engine (--skip-wine)"; exit 0; }
# shellcheck disable=SC2034 # (read by scripts/shared-cache.sh)
ROOT="$PWD" CACHE="${GW2_ON_MAC_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/gw2-on-mac}"
# shellcheck source=scripts/shared-cache.sh
. scripts/shared-cache.sh
pin() { sed -n "s/^$1=//p" src/gw2om.sh | head -1; }
engine="$(fetch "$(pin ENGINE_URL)" "$(pin ENGINE_SHA256)")"
cp "$engine" "$home/Caches/$folder/downloads/$(basename "$(pin ENGINE_URL)")"
: >"$tmp/game/Gw2-64.exe" && mkfile -n 1100m "$tmp/game/Gw2.dat"
gw2om() { limited 240 "${private[@]}" /bin/bash "${by:-$app}/Contents/Resources/gw2om.sh" "$@"; }
state() { gw2om status | grep -E '^(installed|engine_installed|engine_sync|busy)=' | tr '\n' ' '; }
by="$FROM" gw2om install import "$tmp/game" --copy --confirm-path "$tmp/game" --confirm-bytes $((1100 * 1048576)) >"$tmp/out" 2>&1 ||
  { tail -20 "$tmp/out" "$log" >&2; die "the app's parts in the engine, or its Wine"; }
if [ -n "$FROM" ]; then
  by="$FROM" gw2om set fpscap 60 >"$tmp/out" || die "a setting of the older app: $(cat "$tmp/out")"
  before="$(state)"
  [[ "$before" =~ ^"installed=yes engine_installed="(yes|old)" busy=none engine_sync="(ok|needs_sync)" "$ ]] || die "the older install says $before"
  gw2om repair >"$tmp/out" 2>&1 || { tail -20 "$tmp/out" >&2; die "the update of the older install"; }
  { gw2om settings >"$tmp/out" && grep -qx fpscap=60 "$tmp/out"; } || die "the update lost a setting: $(grep ^fpscap= "$tmp/out")"
fi
now="$(state)"
[ "$now" = "installed=yes engine_installed=yes busy=none engine_sync=ok " ] || die "the install says $now"
if [ -n "$FROM" ]; then
  echo "ok an install of $(plutil -extract CFBundleShortVersionString raw "$FROM/Contents/Info.plist") is taken over with its settings ($before)"
  # (a repair starts no Wine: until here only the older app's parts have run)
  gw2om env >"$tmp/out"
  play=()
  while IFS= read -r line; do play+=("$line"); done <"$tmp/out"
  limited 120 "${private[@]}" "${play[@]}" "$support/engine/bin/wine" cmd /c exit 0 </dev/null >>"$log" 2>&1 ||
    { tail -20 "$log" >&2; die "this app's Wine in the older install"; }
fi
! grep -aiE 'version mismatch|dyld\[|Library not loaded|Symbol not found' "$log" >&2 || die "Wine's start"
echo "ok the engine with this app's parts in it, and its Wine $([ -n "$FROM" ] && echo "starts in that install" || echo "made the bottle")"
