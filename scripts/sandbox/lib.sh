# shellcheck shell=bash disable=SC2034,SC2154
# The shared part of the sandbox suite, read by scripts/test-sandbox.sh from the repository's root:
# the sandbox, the clone of the app in it, the checks' helpers, the fixtures and the stand-in engine
# and downloads. Every run reads it anew, so nothing is shared between two runs. It takes APP_ARG
# (the app given, or nothing), SANDBOX and RUN (the run's name).
ROOT="$PWD"
# The name the app shows and its file name, from gw2om.sh, and its folders' name, written out
# here: the folders of every install before, which a new build must find where they are
APP_NAME="$(sed -n 's/^APP_NAME="\(.*\)"$/\1/p' src/gw2om.sh)"
[ -n "$APP_NAME" ] || { echo "No APP_NAME=\"…\" line in src/gw2om.sh" >&2; exit 1; }
APP_FOLDER="GW2 on Mac arm64"
WS="${GW2_ON_MAC_WORKSPACE:-$ROOT/../gw2-on-mac}"
APP="$(cd "${APP_ARG:-dist/$APP_NAME.app}" && pwd)"
G="$APP/Contents/Resources/gw2om.sh"
[ -f "$G" ] || { echo "no $G; run ./build.sh" >&2; exit 1; }
GW2OM="$G"
SANDBOX="${SANDBOX:-$ROOT/work/app-sandbox/test}"
case "$SANDBOX" in "$ROOT"/work/app-sandbox/*) ;; *) echo "SANDBOX must be under work/app-sandbox/" >&2; exit 1 ;; esac
# (no . or .. in it: the reset deletes SANDBOX and SANDBOX.failed, which must stay in that folder)
case "/$SANDBOX/" in */../*|*/./*) echo "SANDBOX must not have . or .. in it" >&2; exit 1 ;; esac
# The app's real folder (pwd -P: an app given through a symlink), which the sandbox clones below. Read
# before the sandbox is reset, and never one in work/app-sandbox/, compared as real folders (work/
# may be a link), since a reset deletes there
APP_SRC="$(cd "$APP" && pwd -P)"
SANDBOXES="$(mkdir -p "$ROOT/work/app-sandbox" && cd "$ROOT/work/app-sandbox" && pwd -P)"
case "$APP_SRC/" in /|"$SANDBOXES"/*) echo "The app must be outside work/app-sandbox/: $APP_SRC" >&2; exit 1 ;; esac
# (and the reset's targets really in that folder: neither a link, their folder inside it once its
# links are followed, as a link placed in work/app-sandbox/ could lead elsewhere)
if [ -d "${SANDBOX%/*}" ]; then
  case "$(cd "${SANDBOX%/*}" && pwd -P)/" in "$SANDBOXES"/*) ;; *) echo "SANDBOX must be in work/app-sandbox/ once its links are followed" >&2; exit 1 ;; esac
fi
[ ! -L "$SANDBOX" ] && [ ! -L "$SANDBOX.failed" ] || { echo "SANDBOX and SANDBOX.failed must not be links" >&2; exit 1; }
# (the checks' files after a failure)
FAILED="$SANDBOX.failed"
SIGNED_PE="${SIGNED_PE:-$WS/work/bottles/gw2/drive_c/Program Files (x86)/Steam/steamapps/common/Guild Wars 2/Gw2-64.exe}"
# the stand-in processes (sleepers) and watchers of an earlier run of this sandbox, and of this one
# at its end
end_sandbox_processes() { [ ! -d "$SANDBOX" ] || pkill -f "^$(cd "$SANDBOX" && pwd -P)/" 2>/dev/null || true; pkill -f "^/bin/bash $GW2OM watch-session" 2>/dev/null || true; }
end_sandbox_processes
# (and the watchers of an earlier run, which ran that run's clone of the app, below)
[ ! -d "$SANDBOX/app" ] || pkill -f "^/bin/bash $(cd "$SANDBOX" && pwd -P)/app/.*/Contents/Resources/gw2om.sh watch-session" 2>/dev/null || true
# (and the web server that stands in for ArenaNet's)
end_arenanet() { pkill -f "arenanet-fixture.py serve $SANDBOX/arenanet/www " 2>/dev/null || true; }
end_arenanet
# sessions_reset: a section that plays starts from no session: no stand-in game, no
# watcher and no holder of the session's lock left by an earlier check (one that failed leaves
# them running for minutes, and every check after it would fail on them)
sessions_reset() {
  local i=0
  end_sandbox_processes
  pkill -f "^$APP/Contents/Resources/helpers/sessionlock hold" 2>/dev/null || true
  while pgrep -f "^/bin/bash $GW2OM watch-session" >/dev/null && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
  # (and a write of them a killed watcher left half done: put's <file>.new.<pid>)
  rm -f "$AD/session" "$AD/session.req" "$AD"/session.new.* "$AD"/session.req.new.* "$SANDBOX/game.pid"
}
rm -rf "$SANDBOX" "$FAILED"
mkdir -p "$SANDBOX"
SANDBOX="$(cd "$SANDBOX" && pwd -P)"
# The checks run a clone of the app, so what they change in its files (records narrowed, a stand-in
# addon, quarantine attributes) never reaches the app given, also when a run stops early. Its
# contents are copied from the real folder, APP_SRC: an app given through a symlink would otherwise
# be cloned as the link. (cp -c clones on APFS)
mkdir -p "$SANDBOX/app/${APP##*/}"
cp -Rpc "$APP_SRC/." "$SANDBOX/app/${APP##*/}/" 2>/dev/null ||
  { rm -rf "$SANDBOX/app/${APP##*/}" && mkdir -p "$SANDBOX/app/${APP##*/}" && cp -Rp "$APP_SRC/." "$SANDBOX/app/${APP##*/}/"; } ||
  { echo "Could not clone $APP_SRC into $SANDBOX/app" >&2; exit 1; }
APP="$SANDBOX/app/${APP##*/}"
[ ! -L "$APP" ] && [ -f "$APP/Contents/Resources/gw2om.sh" ] || { echo "Could not clone $APP_SRC into $SANDBOX/app" >&2; exit 1; }
G="$APP/Contents/Resources/gw2om.sh"
GW2OM="$G"
H="$SANDBOX/home"
AD="$H/Library/Application Support/$APP_FOLDER"
LOGS="$H/Library/Logs/$APP_FOLDER"
CACHE="$H/Library/Caches/$APP_FOLDER"
ENG="$AD/engine"
BOTTLE="$AD/bottle"
STEAM="$BOTTLE/drive_c/Program Files (x86)/Steam"
# Mullion's shader caches, one folder a program
MULLION_CACHE="$CACHE/mullion"
STANDIN_LOG="$SANDBOX/standin.log"
COMP="$APP/Contents/Resources/components"
# The ntdll.so the app puts into the engine by default: mine when the app has a build of it (the
# checks' stand-in), else the engine's own (a dev build without one: the app leaves it in place)
if [ -f "$COMP/ntdll/ntdll.so" ]; then MYWINE=mine; else MYWINE=engine; fi
# the commit of the app's build (its VERSION's commit: line), and the engine's Wine's
MYWINE_COMMIT="$(sed -n 's/^commit: //p' "$COMP/ntdll/VERSION" 2>/dev/null || true)"
ENGINE_WINE=ba2c1c0c41e
# (MYWINE=mine only: the checks of my file say "skip" without it)
mine() { [ "$MYWINE" = mine ]; }
# my ntdll.so has WINE_HEAT_APFLG: its VERSION's switches: line explicitly names it
apflg() { mine && sed -n 's/^switches://p' "$COMP/ntdll/VERSION" 2>/dev/null | head -1 | tr ' ' '\n' | grep -qx WINE_HEAT_APFLG; }
skip() { echo "  skip   $* (this app has no ntdll.so of mine)"; }
# The same for my Mac driver's winemac.so (components/macdrv), apart from ntdll.so
if [ -f "$COMP/macdrv/winemac.so" ]; then MYDRV=mine; else MYDRV=engine; fi
MYDRV_COMMIT="$(sed -n 's/^commit: //p' "$COMP/macdrv/VERSION" 2>/dev/null || true)"
drv() { [ "$MYDRV" = mine ]; }
# my winemac.so has the mouse-look factor: its VERSION's switches: line names it, or it has no such
# line. A dev build from before the factor lists WINE_MACDRV_SURFACE alone
scale() { drv && { ! grep -q '^switches:' "$COMP/macdrv/VERSION" || in_switches WINE_MACDRV_MOUSE_SCALE; }; }
in_switches() { sed -n 's/^switches://p' "$COMP/macdrv/VERSION" | head -1 | tr ' ' '\n' | grep -qx "$1"; }
skipdrv() { echo "  skip   $* (this app has no winemac.so of mine)"; }
drvsays() { # mine|engine: the line the switch to that set logs
  if [ "$1" = mine ]; then echo "winemac.so: my winemac.so (jdrly/wine ${MYDRV_COMMIT:0:11}) is in the engine, the engine's own kept next to it as winemac.so.engine"
  else echo "winemac.so: the engine's own winemac.so (athei/wine $ENGINE_WINE) is in the engine"
  fi
}
# My FEX (components/fex): in the app or not. The setting fex starts at mine (docs/adr/0025), so my
# FEX goes in at the install when the app has it. The Settings section then sets fex engine, so the
# checks after it start from the engine's own FEX, until a check sets fex mine
if [ -f "$COMP/fex/aarch64-windows/libarm64ecfex.dll" ]; then MYFEX=yes; else MYFEX=no; fi
MYFEX_COMMIT="$(sed -n 's/^commit: //p' "$COMP/fex/VERSION" 2>/dev/null || true)"
ENGINE_FEX=a51beb137fe
fexb() { [ "$MYFEX" = yes ]; }
skipfex() { echo "  skip   $* (this app has no FEX of mine)"; }
# My KosmicKrisp (components/kosmickrisp): in the app or not. No setting: mine is in the engine
# whenever the app carries it (#339)
if [ -f "$COMP/kosmickrisp/libvulkan_kosmickrisp.dylib" ]; then MYKK=yes; else MYKK=no; fi
MYKK_COMMIT="$(sed -n 's/^commit: //p' "$COMP/kosmickrisp/VERSION" 2>/dev/null || true)"
ENGINE_MESA=ec4684d478
kkb() { [ "$MYKK" = yes ]; }
# My gw2steamclient (components/gw2steamclient): a Play with a Steam account needs it, so an app
# without it (a dev build) gets a stand-in here
if [ ! -f "$COMP/gw2steamclient/VERSION" ]; then
  mkdir -p "$COMP/gw2steamclient"
  echo "stand-in gw2steamclient.dll" >"$COMP/gw2steamclient/gw2steamclient.dll"
  echo "stand-in gw2steamclient.so" >"$COMP/gw2steamclient/gw2steamclient.so"
  printf 'stand-in\ncommit: %040d\nengine: stand-in record, sha256 %s\n' 0 "$(sed -n 's/^ENGINE_SHA256=\([0-9a-f]*\).*/\1/p' "$G")" >"$COMP/gw2steamclient/VERSION"
fi
MYSC_COMMIT="$(sed -n 's/^commit: //p' "$COMP/gw2steamclient/VERSION")"
# The interface addon as one from before #404: it goes in only for the larger interface, and no
# GW2_UI_SCALE_IMPORTS follows it into the rule. One built from this commit (a dev build's) also
# goes in for its import bodies alone and names the variable (#415, docs/adr/0030), which would
# change every check of the rules and the game folder. So a stand-in replaces it in the clone, the
# real one kept as UIREAL for the check that needs a real PE. The checks of #415 put in stand-ins of
# their own
UIREAL="$SANDBOX/ui-scale-version.dll"
cp -p "$COMP/ui-scale/version.dll" "$UIREAL"
printf 'MZ\0gw2-on-mac ui-scale, loaded as version.dll\0' >"$COMP/ui-scale/version.dll"
mkdir -p "$H"
# Another DXMT setup's caches in the per-user cache folder, which the app must never touch: a
# stand-in getconf on PATH points DARWIN_USER_CACHE_DIR at the sandbox's usercache/
USERCACHE="$SANDBOX/usercache/"
OTHER_DXMT="${USERCACHE}dxmt/Gw2-64.exe"
mkdir -p "$OTHER_DXMT" "$SANDBOX/bin" && echo "another setup's shaders" >"$OTHER_DXMT/shaders_320.db"
printf '#!/bin/bash\n[ "$1" = DARWIN_USER_CACHE_DIR ] && { echo "%s"; exit 0; }\nexec /usr/bin/getconf "$@"\n' "$USERCACHE" >"$SANDBOX/bin/getconf"
chmod 755 "$SANDBOX/bin/getconf"
export PATH="$SANDBOX/bin:$PATH"
other_dxmt_kept() { has "$OTHER_DXMT/shaders_320.db" "another setup's"; }

pass=0 fail=0
# Each check's commands: what gw2om.sh prints goes to checks/NNNN.txt as well, through G, a wrapper
# that appends it there (GW2OM is the app's own gw2om.sh). checks.txt lists the results, and a
# failed check gets a copy of the state files next to it (NNNN.state). After a failure, the end
# copies the folder to $FAILED with summary.md, which the Checks workflow uploads.
CHECKS="$SANDBOX/checks"
export GW2OM CHECK_OUT="$CHECKS/0001.txt" CALL_LIMIT="${CALL_LIMIT:-120}"
G="$SANDBOX/bin/gw2om"
mkdir -p "$CHECKS" "$SANDBOX/bin"
clang -O2 -o "$G" "$ROOT/scripts/pgrun.c" || exit 1
# end_check <ok|FAIL> <what>: its line in checks.txt, the state files after a failure, and the next
# check's file
end_check() {
  local n f
  n=$(printf %04d $((pass + fail)))
  echo "$n $1 $2" >>"$CHECKS/checks.txt"
  if [ "$1" = FAIL ]; then
    mkdir -p "$CHECKS/$n.state"
    for f in "$AD/session" "$AD/session.req" "$AD/settings.conf" "$AD/state" "$AD/compatdb.rules" \
      "$LOGS/install.log" "$LOGS/wine.log" "$LOGS/session.env" "$STANDIN_LOG"; do
      [ ! -f "$f" ] || cp "$f" "$CHECKS/$n.state/"
    done
  fi
  CHECK_OUT="$CHECKS/$(printf %04d $((pass + fail + 1))).txt"
}
# A gw2om.sh call that ran out of CALL_LIMIT (the wrapper's record in checks/timeout.new) fails the
# check it ran in, or the next one for a call outside a check, whatever its commands said, and the
# FAIL line names the call and the file with the watchdog's process list
ok() { if [ -e "$CHECKS/timeout.new" ]; then bad "$*"; return; fi; pass=$((pass + 1)); echo "  ok   $*"; end_check ok "$*"; }
bad() {
  local why=""
  if [ -e "$CHECKS/timeout.new" ]; then
    why=" ($(tr '\n' ';' <"$CHECKS/timeout.new" | sed 's/;$//; s/;/; /g'))"
    rm -f "$CHECKS/timeout.new"
  fi
  fail=$((fail + 1)); echo "  FAIL $*$why"; end_check FAIL "$*$why"
}
check() { local what=$1; shift; if "$@"; then ok "$what"; else bad "$what"; fi; }
# section <name>: its heading; the seconds the one before it took are kept for the end
SEC_NAME="" SEC_T0=0 SEC_TIMES=""
section_end() {
  [ -z "$SEC_NAME" ] || SEC_TIMES="$SEC_TIMES$(printf '%6d s  %s' $((SECONDS - SEC_T0)) "$SEC_NAME")
"
  SEC_NAME=""
}
section() { section_end; SEC_NAME=$* SEC_T0=$SECONDS; echo; echo "== $*"; }
# finish: the seconds per section, the counts, and after a failure the summary and the checks' files
# in $FAILED; its status is the run's
finish() {
  section_end
  echo
  echo "Seconds per section ($RUN, $SECONDS s in all):"
  printf '%s' "$SEC_TIMES"
  [ -z "${GITHUB_STEP_SUMMARY:-}" ] || { echo "### test-sandbox.sh, $RUN: $SECONDS s"; echo '```'; printf '%s' "$SEC_TIMES"; echo '```'; } >>"$GITHUB_STEP_SUMMARY"
  echo
  echo "$pass passed, $fail failed"
  end_sandbox_processes
  end_arenanet
  if [ "$fail" != 0 ]; then
    first=$(grep -m1 '^[0-9]* FAIL ' "$CHECKS/checks.txt")
    { echo "First failed check: ${first#* FAIL }"; echo
      echo "The last 40 lines of its commands' output (checks/${first%% *}.txt; its state files in checks/${first%% *}.state):"; echo
      echo '```'; tail -n 40 "$CHECKS/${first%% *}.txt" 2>/dev/null; echo '```'; } >"$CHECKS/summary.md"
    cp -R "$CHECKS" "$FAILED"
    echo "The checks' files: $FAILED"
  fi
  [ -n "${KEEP:-}" ] || rm -rf "$SANDBOX"
  [ "$fail" = 0 ]
}
g() { "$G" "$@"; }
# st/sett <key>...: those fields of one status or settings call, joined by /. A check that reads
# several fields of one state reads them from one call: a call takes about 1 s on a runner.
# kv <output> <key>...: the same from a call's output a check keeps in ST_OUT or SET_OUT
kv() { local o=$1 k v=""; shift; for k; do v="$v/$(printf '%s\n' "$o" | sed -n "s/^$k=//p")"; done; printf '%s\n' "${v#/}"; }
st() { kv "$(g status)" "$@"; }
sett() { kv "$(g settings)" "$@"; }
has() { grep -q -- "$2" "$1" 2>/dev/null; }
# play starts Wine detached: wait (up to 5 s) for the stand-in's log of that start
started() { local i=0; while ! grep -q '^wine ' "$STANDIN_LOG" 2>/dev/null && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done; }
# the command play started (the stand-in's log of it)
play_cmd() { : >"$STANDIN_LOG"; g play >/dev/null 2>&1; started; grep -m1 '^wine ' "$STANDIN_LOG"; }
# regsec <key>: that section of user.reg; noreg <key> <name>: the name isn't set in it
regsec() { sed -n "/^\[$1\]/,/^\$/p" "$BOTTLE/user.reg" 2>/dev/null; }
noreg() { ! regsec "$1" | grep -q "^\"$2\"="; }
# reg <key> <name> <value>: user.reg has that value in that section, in any place of it (<key> as
# the checks write it: each of user.reg's doubled backslashes as \\\\)
reg() {
  K="[$(printf '%s' "$1" | sed 's/\\\\/\\/g')]" N="\"$2\"=\"$3\"" awk 'BEGIN { k = ENVIRON["K"]; n = ENVIRON["N"] }
    index($0, "[") == 1 { insec = (substr($0, 1, length(k)) == k && substr($0, length(k) + 1, 1) == " ") }
    insec && $0 == n { found = 1 } END { exit !found }' "$BOTTLE/user.reg" 2>/dev/null
}
ALL_MAC='Software\\\\Wine\\\\Mac Driver'
ALL_X11='Software\\\\Wine\\\\X11 Driver'
GW2_X11='Software\\\\Wine\\\\AppDefaults\\\\Gw2-64.exe\\\\X11 Driver'
REG_STEAM='Software\\\\Valve\\\\Steam\\\\ActiveProcess'
SC_DATA='C:\\windows\\system32\\gw2steamclient.dll'
GW2_MAC='Software\\\\Wine\\\\AppDefaults\\\\Gw2-64.exe\\\\Mac Driver'
# nfreg <y|n>: Native fullscreen's two values are that, each there once (docs/adr/0042)
nfreg() {
  reg "$GW2_MAC" NativeFullscreen "$1" && reg "$ALL_MAC" MonitorBelowHousing "$1" &&
    [ "$(grep -c '^"NativeFullscreen"=' "$BOTTLE/user.reg")" = 1 ] && [ "$(grep -c '^"MonitorBelowHousing"=' "$BOTTLE/user.reg")" = 1 ]
}
# rundll <on|off>: the game's compatdb rules have rundll32.exe's line, d3d11 and dxgi native first
# (arcdps's crash window and update), or no line for it
rundll() {
  if [ "$1" = on ]; then [ "$(g rules | grep '^exe=rundll32\.exe;')" = "exe=rundll32.exe;dll_overrides=d3d11,dxgi=n,b" ]
  else ! g rules | grep -q '^exe=rundll32\.exe;'
  fi
}
# compiler_rule <on|off>: the game's rule has d3dcompiler_47 native first (the compiler ReShade
# loads by name), or doesn't
compiler_rule() {
  if [ "$1" = on ]; then g rules | head -1 | grep -q ';dll_overrides=d3dcompiler_47=n,b;'
  else ! g rules | head -1 | grep -q 'd3dcompiler_47'
  fi
}
same() { cmp -s "$1" "$2"; }
# ad_list: what the app's folder holds, sorted, one line, but the session's lock file, which stays
# (a lock file is never removed while anyone may hold it)
ad_list() {
  local f
  for f in "$AD"/* "$AD"/.[!.]*; do
    { [ -e "$f" ] || [ -L "$f" ]; } && [ "${f##*/}" != .session.lock ] && printf '%s\n' "${f##*/}"
  done | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//'
}
# lsr_standin: from here on a stand-in for macOS's lsregister (docs/adr/0044) that writes down what it
# was called with, and what the bundle's Contents and Resources held right then. lsr_calls: the calls
# alone; lsr_clear: none so far
LSR_LOG="$SANDBOX/lsregister.log"
lsr_standin() {
  export GW2_ON_MAC_LSREGISTER="$SANDBOX/lsregister"
  cat >"$GW2_ON_MAC_LSREGISTER" <<EOF
#!/bin/sh
echo "\$*" >>"$LSR_LOG"
(cd "\$2/Contents" && ls . Resources) | tr '\\n' ' ' >>"$LSR_LOG.held"
EOF
  chmod 755 "$GW2_ON_MAC_LSREGISTER"
  lsr_clear
}
lsr_clear() { : >"$LSR_LOG"; : >"$LSR_LOG.held"; }
lsr_calls() { cat "$LSR_LOG"; }
# the game's own bundle (docs/adr/0045). identity_is: it has the app's icons, byte for byte, and
# nothing of a staging is left
IA="$AD/Guild Wars 2.app"
identity_is() {
  same "$IA/Contents/Resources/Assets.car" "$APP/Contents/Resources/Assets.car" &&
    same "$IA/Contents/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns" &&
    [ "$(plutil -extract CFBundleIdentifier raw -o - "$IA/Contents/Info.plist")" = cz.jandrly.gw2onmac.gw2 ] &&
    [ ! -e "$IA.new" ] && [ ! -e "$IA.old" ]
}
# the session's file, and waits (up to 10 s) for its watcher to reach a stage or end
sess() { sed -n "s/^$1=//p" "$AD/session" 2>/dev/null; }
wait_stage() { local i=0; while [ "$(sess stage)" != "$1" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done; [ "$(sess stage)" = "$1" ]; }
watcher_runs() { local p; p=$(sess watcher_pid); [ -n "$p" ] && kill -0 "$p" 2>/dev/null; }
# Play, then (up to 2 s) its watcher has written its pid
watcher_up() { local i=0; until watcher_runs || [ $i -ge 20 ]; do sleep 0.1; i=$((i + 1)); done; }
watch_done() { local i=0; while { watcher_runs || [ "$(sess stage)" != "done" ]; } && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done; ! watcher_runs && [ "$(sess stage)" = "done" ]; }
# A game and the bottle's Wine: sleepers at the engine's paths (proc_list: game, session), started apart
# from this shell (launchd reaps them), their pids in game.pid and server.pid. server_down puts the
# stand-in wineserver back
game_up() { [ -e "$ENG/bin/Gw2-64.exe" ] || cp "$SANDBOX/sleeper" "$ENG/bin/Gw2-64.exe"; ( "$ENG/bin/Gw2-64.exe" 120 & echo $! >"$SANDBOX/game.pid" ); }
game_down() { kill "$(cat "$SANDBOX/game.pid")" 2>/dev/null; }
# (a session: the game starts, runs, quits; it is ended even when the watcher doesn't see it)
game_session() { local r=0; game_up; wait_stage playing || r=1; game_down; [ $r = 0 ] && wait_stage grace; }
server_up() { mv "$ENG/bin/wineserver" "$SANDBOX/wineserver.keep" && cp "$SANDBOX/sleeper" "$ENG/bin/wineserver" && ( "$ENG/bin/wineserver" 120 & echo $! >"$SANDBOX/server.pid" ); sleep 0.2; }
server_down() { kill "$(cat "$SANDBOX/server.pid")" 2>/dev/null; rm -f "$SANDBOX/server.pid"; mv -f "$SANDBOX/wineserver.keep" "$ENG/bin/wineserver"; sleep 0.2; }
PAUSE="$SANDBOX/pause"
wait_at() { local i=0; until [ -e "$PAUSE.at" ] || [ $i -ge 100 ]; do sleep 0.1; i=$((i + 1)); done; [ -e "$PAUSE.at" ]; }
wait_file() { local i=0; until [ -e "$1" ] || [ $i -ge 100 ]; do sleep 0.1; i=$((i + 1)); done; [ -e "$1" ]; }
LK="$APP/Contents/Resources/helpers/sessionlock"
# lock_up: the session's lock held, as a Play that is starting holds it; lock_down lets it go
lock_up() { local i=0; "$LK" hold "$AD/.session.lock" 30 & hp=$!; until "$LK" held "$AD/.session.lock" || [ $i -ge 50 ]; do sleep 0.1; i=$((i + 1)); done; }
lock_down() { kill "$hp" 2>/dev/null; wait "$hp" 2>/dev/null; }

# apply_files: the app's files into the engine, as at any switch of one, with no setting changed.
# FILES_KEY: the setting that does it, one whose files this app has; empty without any
if drv; then FILES_KEY=macdrv; elif mine; then FILES_KEY=wine; elif fexb; then FILES_KEY=fex; else FILES_KEY=""; fi
apply_files() { [ -z "$FILES_KEY" ] || g set "$FILES_KEY" "$(sett "$FILES_KEY")"; }
# dxgi_is mullion|engine: the engine's driver trees as the app leaves them (lib/wine/dxgi). mullion:
# dxmt is the stand-in engine's tree with every file of the app's components/mullion over it (its
# winemetal.so a file of its own, not the engine's link) and the mark, and dxmt.engine the engine's
# own as it ships (its link included). engine: dxmt is the engine's own, and nothing else.
dxgi_is() {
  local D="$ENG/lib/wine/dxgi" f
  if [ "$1" = engine ]; then
    diff -r "$S/lib/wine/dxgi/dxmt" "$D/dxmt" >/dev/null && [ -L "$D/dxmt/aarch64-unix/winemetal.so" ] && [ "$(ls "$D")" = dxmt ]
    return
  fi
  diff -r "$S/lib/wine/dxgi/dxmt" "$D/dxmt.engine" >/dev/null && [ -L "$D/dxmt.engine/aarch64-unix/winemetal.so" ] &&
    [ -f "$D/dxmt/.gw2om-dxmt" ] && [ ! -L "$D/dxmt/aarch64-unix/winemetal.so" ] && [ "$(ls "$D" | tr '\n' ' ')" = "dxmt dxmt.engine " ] &&
    same "$S/lib/wine/dxgi/dxmt/aarch64-windows/d3d10.dll" "$D/dxmt/aarch64-windows/d3d10.dll" || return 1
  for f in $(cd "$COMP/mullion" && find . -type f ! -name SHA256SUMS); do same "$COMP/mullion/$f" "$D/dxmt/$f" || return 1; done
  # (and the engine's own winemetal.so, which the link points at, as it ships)
  same "$S/lib/wine/aarch64-unix/winemetal.so" "$ENG/lib/wine/aarch64-unix/winemetal.so"
}
# wineapp_sums <engine>: every loader file in wine.app (outside Contents/SharedSupport) with its sha256
wineapp_sums() { (cd "$1/wine.app" && find . -path ./Contents/SharedSupport -prune -o -type f -exec shasum -a 256 {} + | LC_ALL=C sort); }
# unix_is <file> <its folder in components/> mine|engine: the engine's <file> as the app leaves
# it. mine: the app's components/<folder>/<file>, the engine's own next to it as <file>.engine.
# engine: the engine's own, nothing next to it. Never an unfinished <file>.new.
NT="$ENG/lib/wine/aarch64-unix"
unix_is() {
  [ ! -e "$NT/$1.new" ] || return 1
  if [ "$3" = engine ]; then
    same "$S/lib/wine/aarch64-unix/$1" "$NT/$1" && [ ! -e "$NT/$1.engine" ]
    return
  fi
  same "$COMP/$2/$1" "$NT/$1" && same "$S/lib/wine/aarch64-unix/$1" "$NT/$1.engine"
}
ntdll_is() { unix_is ntdll.so ntdll "$1"; }
winemac_is() { unix_is winemac.so macdrv "$1"; }
win32u_is() { unix_is win32u.so macdrv "$1"; }
# fex_is mine|engine: FEX's three files as the app leaves them. mine: the app's
# components/fex/aarch64-windows/libarm64ecfex.dll as both DLLs and its libarm64ecfex.so, the
# engine's own next to each as <file>.engine. engine: the engine's own, nothing next to them. Never
# an unfinished <file>.new, and the i386 half as it ships
FW="$ENG/lib/wine"
FEXF="aarch64-windows/xtajit64.dll aarch64-windows/libarm64ecfex.dll aarch64-unix/libarm64ecfex.so"
fex_src_of() { case "$1" in *.dll) echo "$COMP/fex/aarch64-windows/libarm64ecfex.dll" ;; *) echo "$COMP/fex/$1" ;; esac; }
# kk_is mine|engine: KosmicKrisp as the app leaves it. mine: the app's
# components/kosmickrisp/libvulkan_kosmickrisp.dylib, the engine's own next to it as <file>.engine.
# engine: the engine's own, nothing next to it. Never an unfinished <file>.new
KKF="$ENG/lib/external/libvulkan_kosmickrisp.dylib"
kk_is() {
  [ ! -e "$KKF.new" ] || return 1
  if [ "$1" = engine ]; then
    same "$S/lib/external/libvulkan_kosmickrisp.dylib" "$KKF" && [ ! -e "$KKF.engine" ]
    return
  fi
  same "$COMP/kosmickrisp/libvulkan_kosmickrisp.dylib" "$KKF" && same "$S/lib/external/libvulkan_kosmickrisp.dylib" "$KKF.engine"
}
# steamclient_is: my gw2steamclient's three files where the game's Wine finds them, and nothing unfinished
SC_SO="$NT/gw2steamclient.so" SC_ENG="$ENG/lib/wine/aarch64-windows/gw2steamclient.dll" SC_DLL="$BOTTLE/drive_c/windows/system32/gw2steamclient.dll"
steamclient_is() {
  same "$COMP/gw2steamclient/gw2steamclient.so" "$SC_SO" && same "$COMP/gw2steamclient/gw2steamclient.dll" "$SC_ENG" &&
    same "$COMP/gw2steamclient/gw2steamclient.dll" "$SC_DLL" && [ ! -e "$SC_SO.new" ] && [ ! -e "$SC_ENG.new" ] && [ ! -e "$SC_DLL.new" ]
}
# unixlibs_lost: what keeps Wine from the Unix half of a builtin DLL in components/ (a <name>.dll, .drv
# or .exe with a <name>.so in the same component), one line each; nothing when all is well. Wine looks for
# <tree>/aarch64-unix/<name>.so only once it has found the DLL in <tree>/aarch64-windows (its
# find_builtin_dll), so a DLL in system32 alone doesn't load (#681)
unixlibs_lost() {
  local so pe name tree found pairs=0
  while IFS= read -r so; do
    name="${so##*/}"; name="${name%.so}"
    pe="${so#"$COMP/"}"
    pe="$(find "$COMP/${pe%%/*}" -type f ! -path '*/i386-windows/*' \( -name "$name.dll" -o -name "$name.drv" -o -name "$name.exe" \) | head -1)"
    [ -n "$pe" ] || continue
    pairs=$((pairs + 1)) found=""
    while IFS= read -r tree; do
      same "$so" "$tree" || continue
      found=yes tree="${tree%/*/*}"
      same "$pe" "$tree/aarch64-windows/${pe##*/}" ||
        echo "${pe##*/} isn't in ${tree#"$ENG/"}/aarch64-windows, so Wine never loads the $name.so next to it. Copy components/${pe#"$COMP/"} there in apply_engine_files (src/gw2om.sh), as steamclient_engine does."
    done < <(find "$ENG/lib/wine/" -type f -path '*/aarch64-unix/*' -name "$name.so" | sed 's|//*|/|g')
    [ -n "$found" ] ||
      echo "$name.so isn't in any aarch64-unix folder of the engine's lib/wine. Copy components/${so#"$COMP/"} there in apply_engine_files (src/gw2om.sh), and ${pe##*/} into the aarch64-windows folder next to it."
  done < <(find "$COMP" -type f -name '*.so' | LC_ALL=C sort)
  [ "$pairs" -gt 0 ] || echo "No DLL with a .so in $COMP: unixlibs_lost (scripts/sandbox/lib.sh) no longer finds the pairs."
}
MMDEVF="$ENG/lib/wine/aarch64-windows/mmdevapi.dll"
# dwrite_is mine|engine: dwrite.dll as the app leaves it. mine: the app's components/dwrite/dwrite.dll,
# the engine's own next to it as dwrite.dll.engine. engine: the engine's own, nothing next to it. Never
# an unfinished dwrite.dll.new
DWF="$ENG/lib/wine/aarch64-windows/dwrite.dll"
dwrite_is() {
  [ ! -e "$DWF.new" ] || return 1
  if [ "$1" = engine ]; then
    same "$S/lib/wine/aarch64-windows/dwrite.dll" "$DWF" && [ ! -e "$DWF.engine" ]
    return
  fi
  same "$COMP/dwrite/dwrite.dll" "$DWF" && same "$S/lib/wine/aarch64-windows/dwrite.dll" "$DWF.engine"
}
fex_is() {
  local f
  same "$S/lib/wine/aarch64-windows/xtajit.dll" "$FW/aarch64-windows/xtajit.dll" || return 1
  for f in $FEXF; do
    [ ! -e "$FW/$f.new" ] || return 1
    if [ "$1" = engine ]; then
      same "$S/lib/wine/$f" "$FW/$f" && [ ! -e "$FW/$f.engine" ] || return 1
    else
      same "$(fex_src_of "$f")" "$FW/$f" && same "$S/lib/wine/$f" "$FW/$f.engine" || return 1
    fi
  done
}

# (the engine as it ships: every file the stand-in's, minus the SDK, plus the app's record of the
# archive; nothing of the app's in it but its driver trees, ntdll.so, winemac.so, win32u.so,
# FEX's three files, KosmicKrisp and gw2steamclient's two, which dxgi_is, ntdll_is, winemac_is,
# win32u_is, fex_is, kk_is and steamclient_is check, and dwrite.dll as this app has one or not)
engine_diff() {
  diff -rq --no-dereference -x dxgi -x 'ntdll.so*' -x 'winemac.so*' -x 'win32u.so*' -x 'xtajit64.dll*' -x 'libarm64ecfex.*' -x 'libvulkan_kosmickrisp.dylib*' -x 'gw2steamclient.*' -x 'dwrite.dll*' "$S" "$ENG" 2>&1 | sed -e "s|$S|S|g" -e "s|$ENG|E|g" | LC_ALL=C sort | tr '\n' '|'
  # (FEX's three files as settings.conf asks, since the diff leaves them out)
  fex_as_set || printf 'FEX not as settings.conf asks|'
  dwrite_is "$([ -f "$COMP/dwrite/dwrite.dll" ] && echo mine || echo engine)" || printf 'dwrite.dll not as this app has it|'
}
# fex_as_set: fex_is mine when the app has my FEX and fex is mine, fex_is engine otherwise
fex_as_set() { if fexb && [ "$(sett fex)" = mine ]; then fex_is mine; else fex_is engine; fi; }
SDK_DIFF="Only in E: .gw2om-source|"
# the game's folder in the bottle: where 0.2.x's Windows Steam put it, which most areas start from,
# and where a new install has it
GD="$STEAM/steamapps/common/Guild Wars 2"
AG="$BOTTLE/drive_c/Program Files/Guild Wars 2"

# The fixtures: what an area starts from when the areas before it didn't run (a slice, or a group
# whose first area isn't install). Each goes on from the one before it here and ends as those areas
# leave the sandbox. left_* are their steps after the install.
# from_02x: a finished install as 0.2.x left it: the game in the Windows Steam's folder with Steam's
# record of it, and no account in settings.conf
from_02x() {
  mkdir -p "$GD" "$BOTTLE/drive_c/users/$BUSER/AppData/Local/Steam"
  printf '"AppState"\n{\n\t"appid"\t\t"1284210"\n\t"installdir"\t\t"Guild Wars 2"\n\t"StateFlags"\t\t"4"\n\t"BytesToDownload"\t\t"58900000000"\n\t"BytesDownloaded"\t\t"21400000000"\n}\n' >"$STEAM/steamapps/appmanifest_1284210.acf"
  echo "stand-in steam" >"$STEAM/steam.exe"
  echo "stand-in game" >"$GD/Gw2-64.exe"
  rm -rf "$AG"
  sed -i '' '/^account=/d' "$AD/settings.conf"
}
# fixture_steam: a finished 0.2.x install through Steam, every setting at its default, as the install
# area leaves it
fixture_steam() {
  GW2_ON_MAC_WATCH_GRACE=0 g install steam >/dev/null 2>&1 && from_02x && g finish >/dev/null 2>&1
}
# left <key> <value>: that setting, or which one failed (a fixture must not half succeed)
left() { g set "$1" "$2" >/dev/null 2>&1 || { echo "  the fixture's set $1 $2 failed"; return 1; }; }
# (settings: on a Mac with fewer than 8 CPUs, as GitHub's runners, ncpu ends at all of them)
left_settings() {
  local c; c=$(sysctl -n hw.logicalcpu)
  left launchopts -maploadinfo && { [ "$c" -ge 8 ] || left ncpu "$c"; } && { ! fexb || left fex engine; }
}
# (found by comparing the two sandboxes where the session checks start: uiscale's size and font, rules'
# debug and fastlocks, and logs' Steam config/ and logs/)
left_later() {
  left uiscale_size 2.0 && left uiscale_sans off && left debug off &&
    { ! mine || left fastlocks off; } &&
    mkdir -p "$STEAM/config" "$STEAM/logs" "$BOTTLE/drive_c/users/$BUSER/AppData/Roaming/Guild Wars 2"
}
# (rules leaves this file for play and logs, and logs takes it away)
left_local() { printf 'exe=Gw2-64.exe;env=FEX_HOSTFEATURES=disableavx\n' >"$AD/compatdb.local"; }
# (steam: Retina off)
left_steam() { left retina off; }
fixture_settings() { fixture_steam && left_settings; }
fixture_install() { fixture_settings && left_later; }
fixture_sessions() { fixture_install && left_steam; }
fixture_play() { fixture_install && left_local; }
# (the areas before uninstall leave ReShade off and its folder there, with a preset of the player's)
fixture_uninstall() {
  fixture_install || return 1
  # shellcheck source=scripts/sandbox/reshade-fixture.sh
  . scripts/sandbox/reshade-fixture.sh
  left reshade on && echo preset >"$RSF/Presets/Mine.ini" && left reshade off
}
# (and a Play whose watcher has given up)
fixture_logs() { fixture_play && : >"$STANDIN_LOG" && g play >/dev/null 2>&1 && started && watch_done; }

# --- The stand-in engine: the real engine's layout (Mach9 v0.8.1's: wine.app holding
# Contents/SharedSupport/wine, relative bin/lib/share links into it, Frameworks/winerealloc.dylib,
# and the dxmt tree for arm64), files that only pretend
section "Stand-in engine and downloads"
S="$SANDBOX/standin/wine"
LOADER=wine.app/Contents/MacOS/wine
WINEREALLOC=wine.app/Contents/Frameworks/winerealloc.dylib
SS="$S/wine.app/Contents/SharedSupport/wine"
mkdir -p "$S/wine.app/Contents/MacOS" "$S/wine.app/Contents/Frameworks" "$SS/bin" "$SS/lib/wine/aarch64-unix" "$SS/share/man"
ln -s wine.app/Contents/SharedSupport/wine/bin "$S/bin"
ln -s wine.app/Contents/SharedSupport/wine/lib "$S/lib"
ln -s wine.app/Contents/SharedSupport/wine/share "$S/share"
echo "man page" >"$S/share/man/wine.1"
for a in aarch64-windows i386-windows aarch64-unix; do
  mkdir -p "$S/lib/wine/dxgi/dxmt/$a"
  for f in d3d11.dll dxgi.dll d3d10core.dll winemetal.dll d3d10.dll; do echo "engine's $a $f" >"$S/lib/wine/dxgi/dxmt/$a/$f"; done
done
# (winemetal.so as the real engine has it: a link to lib/wine/aarch64-unix/winemetal.so)
echo "engine's winemetal.so" >"$S/lib/wine/aarch64-unix/winemetal.so"
rm -f "$S/lib/wine/dxgi/dxmt/aarch64-unix/"*.dll && ln -s ../../../aarch64-unix/winemetal.so "$S/lib/wine/dxgi/dxmt/aarch64-unix/winemetal.so"
echo "engine's ntdll.so" >"$S/lib/wine/aarch64-unix/ntdll.so"
echo "engine's winemac.so" >"$S/lib/wine/aarch64-unix/winemac.so"
echo "engine's win32u.so" >"$S/lib/wine/aarch64-unix/win32u.so"
# (FEX's x86_64 half: one DLL under two names and its .so; and its i386 half, which the app leaves
# alone)
mkdir -p "$S/lib/wine/aarch64-windows"
echo "engine's libarm64ecfex.dll" >"$S/lib/wine/aarch64-windows/libarm64ecfex.dll"
cp "$S/lib/wine/aarch64-windows/libarm64ecfex.dll" "$S/lib/wine/aarch64-windows/xtajit64.dll"
echo "engine's libarm64ecfex.so" >"$S/lib/wine/aarch64-unix/libarm64ecfex.so"
echo "engine's xtajit.dll" >"$S/lib/wine/aarch64-windows/xtajit.dll"
# (KosmicKrisp, the engine's Vulkan driver)
mkdir -p "$S/lib/external"
echo "engine's libvulkan_kosmickrisp.dylib" >"$S/lib/external/libvulkan_kosmickrisp.dylib"
# (mmdevapi.dll, which an earlier development build of the app replaced)
echo "engine's aarch64 mmdevapi.dll" >"$S/lib/wine/aarch64-windows/mmdevapi.dll"
echo "engine's aarch64 dwrite.dll" >"$S/lib/wine/aarch64-windows/dwrite.dll"
echo "engine's winerealloc.dylib" >"$S/$WINEREALLOC"
echo "<plist/>" >"$S/wine.app/Contents/Info.plist"
ln -s ../../../MacOS/wine "$SS/bin/wine"
ln -s ../../../../../MacOS/wine "$SS/lib/wine/aarch64-unix/wine"
cat >"$S/bin/wineserver" <<'EOF'
#!/bin/bash
# stand-in wineserver: nothing runs, so -k and -w have nothing to do
echo "wineserver $*" >>"$STANDIN_LOG"
EOF
cat >"$S/$LOADER" <<'EOF'
#!/bin/bash
# stand-in wine: pretends, and logs each start with the environment the game would get
{ echo "wine $*"; env | grep -E '^(WINE|DXMT_|MULLION_|MTL_|Steam|USER=)' | LC_ALL=C sort | sed 's/^/  /'; } >>"$STANDIN_LOG"
case "${1:-}" in
  wineboot)
    mkdir -p "$WINEPREFIX/drive_c/windows/system32" "$WINEPREFIX/drive_c/users/Default" "$WINEPREFIX/drive_c/users/${USER:-$(id -un)}/Documents"
    printf 'WINE REGISTRY Version 2\n;; All keys relative to \\\\Machine\n' >"$WINEPREFIX/system.reg"
    printf 'WINE REGISTRY Version 2\n;; All keys relative to \\\\User\\\\S-1-5-21\n\n[Software\\\\Wine] 1700000000\n#time=1\n' >"$WINEPREFIX/user.reg"
    cp "$WINEPREFIX/system.reg" "$WINEPREFIX/userdef.reg" ;;
  # Mullion's prewarm: what the check wrote for it (scripts/sandbox/prewarm.sh)
  */mullion-prewarm.exe) . "$(dirname "$STANDIN_LOG")/prewarm.sh" ;;
  # ArenaNet's client downloading the game: what image wrote for it ($gd: the game's
  # folder, $client: where a sleeper of the client's name goes, $d: the sandbox)
  *'\Gw2-64.exe')
    if [ "${2:-}" = -image ]; then
      d=$(dirname "$STANDIN_LOG") gd=${1#C:\\} client="$(dirname "$0")/Gw2-64.exe"
      gd=${gd%\\*} && gd="$WINEPREFIX/drive_c/${gd//\\//}"
      . "$d/image.sh"
    # (wine.delay: a start that hangs before Wine is up, deaf to TERM, as a stopped launcher would;
    # wine.delay.pid: its pid, which the exec keeps)
    elif [ -e "$(dirname "$STANDIN_LOG")/wine.delay" ]; then
      echo $$ >"$(dirname "$STANDIN_LOG")/wine.delay.pid"; trap '' TERM; exec sleep 31.25
    fi ;;
esac
EOF
chmod 755 "$S/$LOADER" "$S/bin/wineserver"
export STANDIN_LOG
# (the bottle's Windows user: Mach9's Wine names it after USER, as the stand-in's wineboot does, and
# the app passes crossover for a new bottle, the name 0.1.x's engine gave it)
BUSER=crossover
# every_wine_as <user>: each Wine start in the stand-in's log has USER=<user> (and there is one)
every_wine_as() { awk -v u="  USER=$1" '/^wine / { n++ } $0 == u { m++ } END { exit !(n > 0 && n == m) }' "$STANDIN_LOG"; }
( cd "$SANDBOX/standin" && tar -cJf ../engine.tar.xz wine )
export GW2_ON_MAC_ROOT="$SANDBOX"
export GW2_ON_MAC_ENGINE_URL="file://$SANDBOX/engine.tar.xz"
GW2_ON_MAC_ENGINE_SHA256="$(shasum -a 256 "$SANDBOX/engine.tar.xz" | cut -d' ' -f1)"
GW2_ON_MAC_ENGINE_SIZE="$(stat -f %z "$SANDBOX/engine.tar.xz")"
export GW2_ON_MAC_ENGINE_SHA256 GW2_ON_MAC_ENGINE_SIZE
export GW2_ON_MAC_ENGINE_CHECKS=0
# (the stand-in engine's own DXMT, which Mullion's tree is made from)
GW2_ON_MAC_ENGINE_D3D11_SHA256="$(shasum -a 256 "$S/lib/wine/dxgi/dxmt/aarch64-windows/d3d11.dll" | cut -d' ' -f1)"
GW2_ON_MAC_ENGINE_WINEMETAL_SHA256="$(shasum -a 256 "$S/lib/wine/dxgi/dxmt/aarch64-unix/winemetal.so" | cut -d' ' -f1)"
export GW2_ON_MAC_ENGINE_D3D11_SHA256 GW2_ON_MAC_ENGINE_WINEMETAL_SHA256
# (and its ntdll.so: what the app moves aside for mine, unix_lib)
GW2_ON_MAC_ENGINE_NTDLL_SHA256="$(shasum -a 256 "$S/lib/wine/aarch64-unix/ntdll.so" | cut -d' ' -f1)"
GW2_ON_MAC_ENGINE_WINEMAC_SHA256="$(shasum -a 256 "$S/lib/wine/aarch64-unix/winemac.so" | cut -d' ' -f1)"
GW2_ON_MAC_ENGINE_WIN32U_SHA256="$(shasum -a 256 "$S/lib/wine/aarch64-unix/win32u.so" | cut -d' ' -f1)"
export GW2_ON_MAC_ENGINE_NTDLL_SHA256 GW2_ON_MAC_ENGINE_WINEMAC_SHA256 GW2_ON_MAC_ENGINE_WIN32U_SHA256
GW2_ON_MAC_ENGINE_FEX_DLL_SHA256="$(shasum -a 256 "$S/lib/wine/aarch64-windows/libarm64ecfex.dll" | cut -d' ' -f1)"
GW2_ON_MAC_ENGINE_FEX_SO_SHA256="$(shasum -a 256 "$S/lib/wine/aarch64-unix/libarm64ecfex.so" | cut -d' ' -f1)"
export GW2_ON_MAC_ENGINE_FEX_DLL_SHA256 GW2_ON_MAC_ENGINE_FEX_SO_SHA256
GW2_ON_MAC_ENGINE_KK_SHA256="$(shasum -a 256 "$S/lib/external/libvulkan_kosmickrisp.dylib" | cut -d' ' -f1)"
export GW2_ON_MAC_ENGINE_KK_SHA256
GW2_ON_MAC_ENGINE_MMDEVAPI_SHA256="$(shasum -a 256 "$S/lib/wine/aarch64-windows/mmdevapi.dll" | cut -d' ' -f1)"
export GW2_ON_MAC_ENGINE_MMDEVAPI_SHA256
GW2_ON_MAC_ENGINE_DWRITE_SHA256="$(shasum -a 256 "$S/lib/wine/aarch64-windows/dwrite.dll" | cut -d' ' -f1)"
export GW2_ON_MAC_ENGINE_DWRITE_SHA256
export GW2_ON_MAC_MACOS=27.0
unset GW2_ON_MAC_DRY_RUN GW2_ON_MAC_ALLOW_WINE GW2_ON_MAC_SIGNER GW2_ON_MAC_MACOS_MIN GW2_ON_MAC_ENGINE_LOADER_SHA256 GW2_ON_MAC_ENGINE_WINEREALLOC_SHA256 GW2_ON_MAC_SIGNER_CAS GW2_ON_MAC_ARENANET_URL GW2_ON_MAC_ARENANET_CA
# the session's watcher (play starts it), with its times shortened: a 2 s grace, 2 s for Wine to
# end, a look every 0.2 s (the 15 minutes for the game to appear only in the timeout check). A
# Play whose checks end before Wine starts, with no game and no second Play after it, runs with
# GW2_ON_MAC_WATCH_GRACE=0: its watcher gives up at its first look, not 2 s later (watch_done)
export GW2_ON_MAC_WATCH_GRACE=2 GW2_ON_MAC_WATCH_QUITWAIT=2 GW2_ON_MAC_WATCH_POLL=0.2 GW2_ON_MAC_WATCH_TIMEOUT=60
# A development build's switches (the rows on once, dev-switches.conf) off for every check but those
# of their own section at the end: the others check the app as a release sets it up, apart from
# Debug logging's default
export GW2_ON_MAC_DEV_SWITCHES=off
# (a pass in the groups settings, sessions and rest only, so the five groups' passes keep adding up to
# the checks there are, and the slices' to the same)
case "$RUN" in
  "group settings"|"group sessions"|"group rest"|"group all"|"slice install") ok "stand-in engine ($GW2_ON_MAC_ENGINE_SIZE bytes)" ;;
  *) echo "  stand-in engine ($GW2_ON_MAC_ENGINE_SIZE bytes)" ;;
esac

# Stand-in PEs (an x86_64 DLL whose export directory holds the given names; a fixture, not a
# loadable DLL): arcdps exports its extension API (addextension2) and names itself; another addon
# can carry those words elsewhere and is still not arcdps
le32w() { printf "\\x$(printf %02x $(($1 & 255)))\\x$(printf %02x $((($1 >> 8) & 255)))\\x$(printf %02x $((($1 >> 16) & 255)))\\x$(printf %02x $((($1 >> 24) & 255)))"; }
le16w() { printf "\\x$(printf %02x $(($1 & 255)))\\x$(printf %02x $((($1 >> 8) & 255)))"; }
make_pe() {   # <out> <export names...>
  local out=$1 strs n size
  shift
  strs="d3d11.dll"; for n in "$@"; do strs="$strs $n"; done
  size=$((40 + $(printf '%s\n' $strs | wc -c)))
  {
    printf 'MZ'; head -c 58 /dev/zero; le32w 64
    printf 'PE\0\0'; le16w 34404; le16w 1; head -c 12 /dev/zero; le16w 240; le16w 8226
    le16w 523; head -c 106 /dev/zero; le32w 16; le32w 4096; le32w "$size"; head -c 120 /dev/zero
    printf '.edata\0\0'; le32w 512; le32w 4096; le32w 512; le32w 512; head -c 16 /dev/zero
    head -c 144 /dev/zero
    head -c 12 /dev/zero; le32w 4136; le32w 1; head -c 20 /dev/zero
    for n in $strs; do printf '%s\0' "$n"; done
    head -c $((512 - size)) /dev/zero
  } >"$out"
}
ARCSRV="$SANDBOX/deltaconnected"
mkdir -p "$ARCSRV" "$SANDBOX/pe"
make_pe "$SANDBOX/pe/arcdps.dll" CreateDXGIFactory D3D11CreateDevice addextension2 listextension removeextension2
printf 'arcdps build 20261023 (stand-in)\n' >>"$SANDBOX/pe/arcdps.dll"
make_pe "$SANDBOX/pe/nexus.dll" CreateDXGIFactory D3D11CreateDevice
printf 'GetProcAddress addextension2 for arcdps\n' >>"$SANDBOX/pe/nexus.dll"
# ReShade's ReShade64.dll, and a ReShade the app didn't place: the same PE with other bytes
make_pe "$SANDBOX/pe/ReShade64.dll" ReShadeRegisterAddon ReShadeUnregisterAddon ReShadeRegisterEvent
printf 'ReShade 6.8.0 (stand-in)\n' >>"$SANDBOX/pe/ReShade64.dll"
cp "$SANDBOX/pe/ReShade64.dll" "$SANDBOX/pe/reshade-addon.dll" && printf 'the Addon build\n' >>"$SANDBOX/pe/reshade-addon.dll"
# arcdps from a local deltaconnected.com (each group's addon checks; the arcdps section changes it
# and puts it back)
cp "$SANDBOX/pe/arcdps.dll" "$ARCSRV/d3d11.dll"
echo "$(md5 -q "$ARCSRV/d3d11.dll")  d3d11.dll" >"$ARCSRV/d3d11.dll.md5sum"
export GW2_ON_MAC_ARCDPS_URL="file://$ARCSRV"
arcst() { g status | sed -n "s/^arcdps_state=//p"; }
# collect: Collect Logs into $SANDBOX/zip, unzipped into $SANDBOX/unzipped (Z: its folder)
collect() {
  rm -rf "$SANDBOX/zip" "$SANDBOX/unzipped" && mkdir -p "$SANDBOX/zip" "$SANDBOX/unzipped"
  zip=$("$APP/Contents/Resources/collect-logs.sh" "$SANDBOX/zip" 2>"$SANDBOX/collect.err" | tail -1)
  Z="$SANDBOX/unzipped/$(basename "$zip" .zip)"
  [ -f "$zip" ] && (cd "$SANDBOX/unzipped" && unzip -q "$zip")
}
# winf <path>: the path as Wine writes it, without the Z:; no_home <files or folders>: no home
# folder (as / or \ paths) and no user name in them
winf() { printf '%s' "$1" | tr / '\\'; }
no_home() {
  ! grep -rqiF -e "$HOME/" -e "$H/" -e "$(winf "$HOME")\\" -e "$(winf "$H")\\" -e "\\Users\\$(id -un)\\" "$@" &&
    ! grep -rqiw -e "$(id -un)" "$@"
}
# (macOS kills copies of /bin/sleep: an ad-hoc signed program of my own keeps its signature)
printf '#include <unistd.h>\n#include <stdlib.h>\nint main(int c, char **v) { sleep(c > 1 ? atoi(v[1]) : 60); return 0; }\n' >"$SANDBOX/sleeper.c"
clang -O2 -o "$SANDBOX/sleeper" "$SANDBOX/sleeper.c"

# ArenaNet's installer, as install steam and install arenanet --download get it: a program signed by a
# certificate of this sandbox's own authority, from a web server on this Mac that serves $AN/www
AN="$SANDBOX/arenanet"
mkdir -p "$AN/www"
FIX="$ROOT/scripts/sandbox/arenanet-fixture.py"
# an_cert <name> <organisation> [<issuer's name>]: $AN/<name>.pem and .key, self-signed without an issuer
an_cert() {
  printf '[req]\ndistinguished_name=d\nprompt=no\n[d]\nO=%s\nCN=%s\n[v]\nbasicConstraints=CA:%s\nsubjectAltName=DNS:localhost\n' \
    "$2" "$1" "$([ $# = 3 ] && echo FALSE || echo TRUE)" >"$AN/$1.cnf"
  /usr/bin/openssl req -new -newkey rsa:2048 -nodes -sha256 -config "$AN/$1.cnf" -keyout "$AN/$1.key" -out "$AN/$1.csr" 2>/dev/null || return 1
  if [ $# = 3 ]; then set -- "$1" -CA "$AN/$3.pem" -CAkey "$AN/$3.key"; else set -- "$1" -signkey "$AN/$1.key"; fi
  /usr/bin/openssl x509 -req -sha256 -days 30 -set_serial $((RANDOM + 1)) -in "$AN/$1.csr" -extfile "$AN/$1.cnf" -extensions v "${@:2}" -out "$AN/$1.pem" 2>/dev/null
}
an_sign() { local out=$1 by=$2; shift 2; /usr/bin/python3 -I "$FIX" sign "$AN/unsigned.exe" "$AN/$by.pem" "$AN/$by.key" "$out" "$@"; }
SETUP="$AN/www/Gw2Setup-64.exe"
make_pe "$AN/unsigned.exe" main
an_cert ca "Sandbox Authority" && an_cert leaf "ArenaNet, LLc" ca && an_cert web "Sandbox Web" && an_sign "$SETUP" leaf "$AN/ca.pem" ||
  { echo "Could not make the stand-in for ArenaNet's installer" >&2; exit 1; }
/usr/bin/python3 -I "$FIX" serve "$AN/www" "$AN/web.pem" "$AN/web.key" >/dev/null 2>"$AN/serve.err" &
wait_file "$AN/www/ports" || { echo "The stand-in for ArenaNet's server didn't start" >&2; exit 1; }
read -r TLS PLAIN <"$AN/www/ports"
GW2_ON_MAC_SIGNER_CAS="$(/usr/bin/openssl x509 -in "$AN/ca.pem" -outform DER | shasum -a 256 | cut -d' ' -f1)"
export GW2_ON_MAC_SIGNER_CAS GW2_ON_MAC_ARENANET_CA="$AN/web.pem" GW2_ON_MAC_ARENANET_URL="https://localhost:$TLS/Gw2Setup-64.exe"
# image <commands>: what the stand-in client does with -image; without another word, the whole game
image() { printf '%s\n' "$1" >"$SANDBOX/image.sh"; }
IMAGE_ALL='mkfile -n 50g "$gd/Gw2.dat"'
image "$IMAGE_ALL"
images() { grep -c '^wine .*Gw2-64.exe -image$' "$STANDIN_LOG"; }
# Steam for Mac as gw2-steam-probe finds it: probe <exit code> [<reason>] sets what the stand-in
# answers (0: ready), and probe.args has what it was called with. probes "<exit code> <reason>"...: one
# answer after the other, the last one from then on. steam.opened: each `open` that would start Steam
export GW2_ON_MAC_STEAM_PROBE="$SANDBOX/bin/gw2-steam-probe"
probe() { probes "$1 ${2:-ok}"; }
probes() { printf '%s\n' "$@" >"$SANDBOX/probe.says"; }
probe 0
cat >"$GW2_ON_MAC_STEAM_PROBE" <<EOF
#!/bin/bash
echo "\$*" >>"$SANDBOX/probe.args"
[ ! -e "$SANDBOX/probe.hang" ] || exec sleep 60
read -r code reason <"$SANDBOX/probe.says"
[ "\$(wc -l <"$SANDBOX/probe.says")" -le 1 ] || sed -i '' 1d "$SANDBOX/probe.says"
printf 'mode=preflight\nticket_requested=no\nreason=%s\nexit=%s\n' "\$reason" "\$code"
exit "\$code"
EOF
# steam_unasked: status and steam-status say Steam is ready, and neither starts the helper (#713)
steam_unasked() {
  local o
  rm -f "$SANDBOX/probe.args"
  o=$(g steam-status)
  [ "$(st steam_status)/$(kv "$o" steam_status)" = ok/ok ] && [ ! -e "$SANDBOX/probe.args" ]
}
# steam_asked: each of them asks it once
steam_asked() { rm -f "$SANDBOX/probe.args"; g status >/dev/null; g steam-status >/dev/null; [ "$(wc -l <"$SANDBOX/probe.args")" -eq 2 ]; }
export GW2_ON_MAC_STEAM_OPEN="$SANDBOX/bin/steam-open"
cat >"$GW2_ON_MAC_STEAM_OPEN" <<EOF
#!/bin/bash
echo "\$*" >>"$SANDBOX/steam.opened"
EOF
chmod 755 "$GW2_ON_MAC_STEAM_PROBE" "$GW2_ON_MAC_STEAM_OPEN"

# (a stand-in for macOS's vmmap, $ROOT/bin/vmmap: it notes the pid it was given and prints an
# excerpt of the first 0.2 session's, with FEX's three code buffers among other regions)
# (with the file vmmap.hang it hangs instead)
{ printf '#!/bin/bash\necho "$1" >>"%s/vmmap.args"\n[ ! -e "%s/vmmap.hang" ] || exec sleep 60\ncat <<'"'"'MAP'"'"'\n' "$SANDBOX" "$SANDBOX"; cat <<'EOF'; echo MAP; } >"$SANDBOX/bin/vmmap"
Process:         Gw2-64.exe [70549]
Path:            /Users/*/Library/Application Support/GW2 on Mac arm64/*/wine.app/Contents/MacOS/wine
Load Address:    0x104508000
Identifier:      wine
Version:         11.21 (0)
Code Type:       ARM64
Platform:        macOS
Parent Process:  launchd [1]
Target Type:     live task (Roots Present)

Date/Time:       2026-11-11 18:29:37.635 +0100
Launch Time:     2026-11-11 18:22:04.591 +0100
OS Version:      macOS 27.2 (26B123)
Report Version:  7
Analysis Tool:   /usr/bin/vmmap

Physical footprint:         8.4G
Physical footprint (peak):  9.0G
Idle exit:                  untracked
----

Virtual Memory Map of process 70549 (Gw2-64.exe)
Output report format:  2.4  -- 64-bit process
VM page size:  16384 bytes
Collected with PhysFootprint mode enabled

==== regions for process 70549  (non-writable and writable regions are interleaved)
REGION TYPE                    START - END         [ VSIZE  RSDNT  DIRTY   SWAP] PRT/MAX SHRMOD PURGE    REGION DETAIL
mapped file                     10000-12000        [    8K     8K     0K     0K] r--/r-x SM=ALI          /Users/USER/Library/Application Support/GW2 o
Untagged                        12000-22000        [   64K     0K     0K     0K] ---/rwx SM=NUL
Untagged                 7fe9dbbf1000-7fe9dbff1000 [ 4096K     0K     0K    16K] rw-/rwx SM=COW
Untagged                 7fe9dbff1000-7fe9dbff2000 [    4K     0K     0K     0K] ---/rwx SM=NUL
Untagged                 7fe9dc000000-7fe9dffff000 [ 64.0M  25.4M  25.4M   224K] rwx/rwx SM=PRV
Untagged                 7fe9dffff000-7fe9e0000000 [    4K     0K     0K     0K] ---/rwx SM=PRV
Untagged                 7fea90b90000-7fea91b90000 [ 16.0M     0K     0K   112K] rw-/rwx SM=COW
Untagged                 7fea91b90000-7fea93b8f000 [ 32.0M  24.8M  24.8M  7392K] rwx/rwx SM=PRV
Untagged                 7fea93b8f000-7fea93b90000 [    4K     4K     4K     0K] ---/rwx SM=PRV
Untagged                 7feffdb30000-7feffdb31000 [    4K     4K     4K     0K] rw-/rwx SM=COW
Untagged                 7feffdb40000-7feffeb3f000 [ 16.0M  9280K  9280K  7100K] rwx/rwx SM=PRV
Untagged                 7feffeb3f000-7feffeb40000 [    4K     0K     0K     4K] ---/rwx SM=PRV
owned unmapped (graphics)    unmapped-unmapped     [  352K   352K   352K     0K] rw-/rw- SM=PRV PURGE=N  owned physical footprint (unmapped) (graphics
page table in kernel           kernel-kernel       [ 21.8M  21.8M  21.8M     0K] rw-/rw- SM=PRV          charged to process physical footprint

==== Legend
SM=sharing mode:
        COW=copy_on_write PRV=private NUL=empty ALI=aliased
        SHM=shared ZER=zero_filled S/A=shared_alias
PURGE=purgeable mode:
        V=volatile N=nonvolatile E=empty   otherwise is unpurgeable

==== Summary for process 70549
ReadOnly portion of Libraries: Total=3.0G resident=898.2M(29%) swapped_out_or_unallocated=2.1G(71%)
Writable regions: Total=268.0G written=5.0G(2%) resident=6.2G(2%) swapped_out=1.2G(0%) unallocated=260.6G(97%)

                                VIRTUAL RESIDENT    DIRTY  SWAPPED VOLATILE   NONVOL    EMPTY   REGION
REGION TYPE                        SIZE     SIZE     SIZE     SIZE     SIZE     SIZE     SIZE    COUNT (non-coalesced)
===========                     ======= ========    =====  ======= ========   ======    =====  =======
Accelerate Framework               128K      32K      32K      96K       0K      32K       0K        1
Activity Tracing                   256K      24K      48K       0K       0K      24K       0K        1
page table in kernel              21.8M    21.8M    21.8M       0K       0K       0K       0K        1
shared memory                     13.7M    12.8M    12.8M       0K       0K      12K       0K       46
unused but dirty shlib __DATA      420K     243K     243K     177K       0K       0K       0K      353
===========                     ======= ========    =====  ======= ========   ======    =====  =======
TOTAL                              1.0T     7.3G     6.7G     1.4G      68K   514.4M    11.5M    52825
TOTAL, minus reserved VM space   745.6G     7.3G     6.7G     1.4G      68K   514.4M    11.5M    52825
EOF
chmod 755 "$SANDBOX/bin/vmmap"

# What more than one area uses. What a session with Debug logging on has in WINEDEBUG:
WINEDEBUG_ON="err+all,fixme-all$(! drv || echo ,Gw2-64.exe:+macsurface)"
# dat_sums: "sparse <sha256>  <path>" of each Gw2.dat named on stdin (each name ended by a NUL), by
# content. Here a Gw2.dat is over 1 GB of zeros, so it goes through sparsesum, which reads every byte
# but gives shasum only the size and the blocks that aren't all zero. One it can't read never compares
# as the same
clang -O2 -o "$SANDBOX/bin/sparsesum" scripts/sandbox/sparsesum.c || exit 1
dat_sums() {
  local f sum
  while IFS= read -r -d '' f; do
    sum=$("$SANDBOX/bin/sparsesum" "$f" | shasum -a 256) || sum="unreadable-$RANDOM$RANDOM$RANDOM"
    echo "sparse ${sum%% *}  $f"
  done
}
# GW2 on Mac 0.1's folders, which the areas import and move both make, and a checksum of every file
# in them, by content
O1="$H/Library/Application Support/GW2 on Mac"
o1sum() {
  (cd "$H/Library" || exit
    find "Application Support/GW2 on Mac" "Caches/GW2 on Mac" -type f ! -name Gw2.dat -print0 | sort -z | xargs -0 shasum -a 256
    find "Application Support/GW2 on Mac" "Caches/GW2 on Mac" -type f -name Gw2.dat -print0 | sort -z | dat_sums) | shasum -a 256
}
