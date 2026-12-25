# shellcheck shell=bash disable=SC2034,SC2154
# The move of GW2 on Mac 0.1's install. Slice move, group move.

section "Move GW2 on Mac 0.1's install (install move), its fixture and the checks' own checks"
# GW2 on Mac 0.1.4's install as its folders hold it (main's gw2om.sh): a manifest, its state and
# settings, an engine, a bottle whose Windows user is crossover with Steam (its login, config and
# userdata) and the game in Steam's library, or the game in Program Files (ArenaNet's route); the
# game's settings and Steam's files in the profile; the addons in the game folder, arcdps alone
# as d3d11.dll or with ReShade, then at ReShade's chain path; the ReShade folder outside the bottle,
# its ini naming 0.1's folders, and the record of the compiler 0.1 placed.
OC="$H/Library/Caches/GW2 on Mac"
# (this app's folder empty, as on a Mac that had only 0.1: the sections before leave files in it;
# and install.log begun anew, since an import before may have cloned these same 0.1 folders, which
# no_cp_of must not count against the move)
rm -rf "$AD"
: >"$LOGS/install.log"
# shellcheck source=scripts/sandbox/blishhud-fixture.sh
. scripts/sandbox/blishhud-fixture.sh
O1B="$O1/bottle" O1ST="$O1/bottle/drive_c/Program Files (x86)/Steam" O1U="$O1/bottle/drive_c/users/crossover"
O1RS="$O1/ReShade"
winp() { printf 'Z:%s' "$1" | tr / '\\'; }
ARC_CHAIN=addons/arcdps/chain/d3d11.dll CHAINW='addons\arcdps\chain\d3d11.dll'
GW2_ON_MAC_RESHADE_DLL_SHA256="$(shasum -a 256 "$SANDBOX/pe/ReShade64.dll" | cut -d' ' -f1)"
export GW2_ON_MAC_RESHADE_DLL_SHA256
# every one of 0.1.4's keys off its default (reshade on, with the "both" layout), and the values a
# move gives them here (SETTINGS_FROM_01: kept, this version's default, or dropped)
OLD_SET="retina=off fpscap=40 metalfx=on hud=on warm=off coolworkers=3 fastlocks=off ncpu=2 uiscale=on uiscale_size=2.0 uiscale_sans=off uiscale_cinema=off gamemode=off launchopts=-maploadinfo rawmouse=off mousespeed=1.5 updates=off debug=on steambg=off quitsteam=off reshade=on nativefs=on blishhud=off"
FROM01=$(sed -n '/^SETTINGS_FROM_01="$/,/^"$/p' "$APP/Contents/Resources/gw2om.sh" | awk 'NF >= 2 { print $1, $2 }')
old01() { # <steam|arenanet> <arcdps|both> [<settings.conf lines>]
  local g k
  rm -rf "$O1" "$OC"
  mkdir -p "$O1/engine/bin" "$O1/engine/lib/wine/x86_64-unix" "$O1B/drive_c/windows" "$O1U/AppData/Local/Steam" \
    "$O1U/AppData/Roaming/Guild Wars 2/Screens" "$O1/gamemode/GW2.app/Contents/MacOS" "$OC/reshade" "$OC/dxmt/Gw2-64.exe"
  echo "0.1's loader" >"$O1/engine/lib/wine/x86_64-unix/wine"
  printf '{\n  "app": "GW2 on Mac",\n  "version": "0.1.4"\n}\n' >"$O1/install-manifest.json"
  printf 'WINE REGISTRY Version 2\n' >"$O1B/system.reg" && cp "$O1B/system.reg" "$O1B/user.reg"
  echo "0.1's local.vdf" >"$O1U/AppData/Local/Steam/local.vdf"
  echo "0.1 local.dat" >"$O1U/AppData/Roaming/Guild Wars 2/Local.dat"
  echo "<GSA_SDK 0.1/>" >"$O1U/AppData/Roaming/Guild Wars 2/GFXSettings.Gw2-64.exe.xml"
  echo "JPG" >"$O1U/AppData/Roaming/Guild Wars 2/Screens/gw001.jpg"
  echo "0.1's shaders" >"$OC/dxmt/Gw2-64.exe/shaders.bin" && echo "compiled" >"$OC/reshade/effect.bin"
  if [ "$1" = steam ]; then
    g="$O1ST/steamapps/common/Guild Wars 2"
    mkdir -p "$g" "$O1ST/config" "$O1ST/userdata/12345/config"
    echo "0.1's steam" >"$O1ST/steam.exe"
    printf '"users"\n{\n\t"76561190000000000"\n\t{\n\t\t"AccountName"\t\t"someone"\n\t\t"RememberPassword"\t\t"1"\n\t}\n}\n' >"$O1ST/config/loginusers.vdf"
    echo "0.1's config.vdf" >"$O1ST/config/config.vdf" && echo "0.1's localconfig" >"$O1ST/userdata/12345/config/localconfig.vdf"
    printf '"AppState"\n{\n\t"appid"\t\t"1284210"\n\t"installdir"\t\t"Guild Wars 2"\n\t"StateFlags"\t\t"4"\n}\n' >"$O1ST/steamapps/appmanifest_1284210.acf"
    printf 'route=steam\nstage=finished\ngame_dir=%s\ngame_exe=\norigin=download\n' "$g" >"$O1/state"
  else
    g="$O1B/drive_c/Program Files/Guild Wars 2"
    mkdir -p "$g"
    printf 'route=arenanet\nstage=finished\ngame_dir=%s\ngame_exe=\norigin=download\n' "$g" >"$O1/state"
  fi
  O1GAME=$g
  echo "stand-in game" >"$g/Gw2-64.exe" && mkfile -n 1100m "$g/Gw2.dat"
  mkdir -p "$g/addons/arcdps" && echo "[session]" >"$g/addons/arcdps/arcdps.ini"
  cp "$COMP/ui-scale/version.dll" "$g/version.dll" && echo "0.1's" >>"$g/version.dll" && echo "scale=1.5" >"$g/gw2-ui-scale.ini"
  if [ "$2" = arcdps ]; then
    cp "$SANDBOX/pe/arcdps.dll" "$g/d3d11.dll"
  else
    cp "$SANDBOX/pe/ReShade64.dll" "$g/d3d11.dll"
    mkdir -p "$g/addons/arcdps/chain" && cp "$SANDBOX/pe/arcdps.dll" "$g/$ARC_CHAIN"
    echo "0.1's compiler" >"$g/d3dcompiler_47.dll" && shasum -a 256 "$g/d3dcompiler_47.dll" | cut -d' ' -f1 >"$O1/reshade-compiler"
    printf '[INSTALL]\nBasePath=%s\n' "$(winp "$O1RS")" >"$g/ReShade.ini"
    mkdir -p "$O1RS/Presets" "$O1RS/Shaders/Standard" "$O1RS/Textures" "$O1RS/Screenshots"
    printf '[GENERAL]\nEffectSearchPaths=.\\Shaders\\**\nPresetPath=.\\Presets\\Mine.ini\nIntermediateCachePath=%s\n\n[PROXY]\nEnableProxyLibrary=1\nProxyLibrary=C:\\%s\\%s\n\n[SCREENSHOT]\nSavePath=%s\\Screenshots\n' \
      "$(winp "$OC/reshade")" "$(printf %s "${g#"$O1B/drive_c/"}" | tr / '\\')" "$CHAINW" "$(winp "$O1RS")" >"$O1RS/ReShade.ini"
    echo "[Mine]" >"$O1RS/Presets/Mine.ini" && echo "// fxh" >"$O1RS/Shaders/Standard/ReShade.fxh"
    # (on the ArenaNet route its ini is a link to a file beside it, as a player may keep one)
    if [ "$1" = arenanet ]; then mv "$O1RS/ReShade.ini" "$O1RS/Mine-settings.ini" && ln -s Mine-settings.ini "$O1RS/ReShade.ini"; fi
  fi
  if [ -n "${3+x}" ]; then printf '%s' "$3" >"$O1/settings.conf"
  else
    { echo "# GW2 on Mac settings"; for k in $OLD_SET; do
        case "$2 $k" in "arcdps reshade="*) echo reshade=off ;; *) echo "$k" ;; esac
      done; } >"$O1/settings.conf"
  fi
}
# 0.1's folders, <folder> left out: every file's size, mtime, mode and content, and every folder's
# mode (a rename out of a folder and back changes its mtime, nothing else)
o1snap() {
  local x=${1:-$SANDBOX/no-such-folder}
  { find "$O1" "$OC" -path "$x" -prune -o -type d -exec stat -f 'd %N %p' {} +
    find "$O1" "$OC" -path "$x" -prune -o ! -type d -exec stat -f 'f %N %z %m %p' {} +
    find "$O1" "$OC" -path "$x" -prune -o -type f ! -name Gw2.dat -exec shasum -a 256 {} +
    find "$O1" "$OC" -path "$x" -prune -o -type f -name Gw2.dat -print0 | dat_sums; } | LC_ALL=C sort
}
o1_same() { [ "$(o1snap)" = "$O1SNAP" ]; }
# o1_rest_same <folder>: 0.1's folders as they were but for <folder>, which the move renamed
o1_rest_same() { [ "$(o1snap "$1")" = "$(printf '%s\n' "$O1SNAP" | awk -v x="$1" '!index($0, x)')" ]; }
# ino <path>: its inode (a rename keeps it, a copy doesn't)
ino() { stat -f %i "$1"; }
# no_cp_of <folder>...: install.log (or NOCP_LOG) has no cp or mv of these folders, which could be a
# copy, only renames (the log's "+ cp", "+ mv" lines quote paths as printf %q does)
no_cp_of() {
  local f
  for f in "$@"; do
    Q=" $(printf '%q' "$f")" awk '/^\+ (cp|mv) / && (index($0, ENVIRON["Q"] " ") || substr($0, length($0) - length(ENVIRON["Q"]) + 1) == ENVIRON["Q"]) { f = 1 } END { exit f }' "${NOCP_LOG:-$LOGS/install.log}" || return 1
  done
}
# (the check itself: a cp of 0.1's Steam folder in a log is found, at the end of a line or not)
NOCP_LOG="$SANDBOX/nocp.log"
printf '+ cp -Rpc %q %q\n' "$H/Library/Application Support/GW2 on Mac/bottle/drive_c/Program Files (x86)/Steam" /x >"$NOCP_LOG"
check "no_cp_of finds a logged cp of a folder with spaces and parentheses in its path" \
  eval '! no_cp_of "$H/Library/Application Support/GW2 on Mac/bottle/drive_c/Program Files (x86)/Steam" && no_cp_of "$H/Library/Application Support/GW2 on Mac/bottle/drive_c/Program Files (x86)/Stea"'
printf '+ mv /y %q\n' "$H/a b/(c)" >"$NOCP_LOG"
check "  and a logged mv at the end of a line" eval '! no_cp_of "$H/a b/(c)"'
unset NOCP_LOG
# (the session's lock file stays, held or not: a lock file is never removed while anyone may hold it)
nothing_made() { [ -z "$(ad_list)" ]; }
# ini_clean <file>: no line names 0.1's folders (Application Support's or Caches' GW2 on Mac)
ini_clean() { ! grep -iqF -e "$(winp "$O1")\\" -e "$(winp "$OC")\\" "$1" && ! grep -iqE "$(winp "$O1" | sed 's/\\/\\\\/g')$" "$1"; }
# settings_moved: this app's settings.conf as SETTINGS_FROM_01 says for the OLD_SET file, key by key
settings_moved() {
  local k how want got now defaults
  # (this app's settings and the defaults, each read once for every key)
  now=$(g settings) defaults=$(GW2_ON_MAC_ROOT="$SANDBOX/nowhere-root" "$GW2OM" settings)
  printf '%s\n' "$FROM01" | while read -r k how; do
    case " $OLD_SET " in *" $k="*) ;; *) echo "OLD_SET has no $k"; return 1 ;; esac
    want=$(printf '%s\n' $OLD_SET | sed -n "s/^$k=//p")
    # (0.1's cap of 40 is no choice here: 45 is the nearest)
    [ "$k=$want" != fpscap=40 ] || want=45
    got=$(kv "$now" "$k")
    case "$how" in
      kept) [ "$got" = "$want" ] || { echo "$k: $got, not $want"; return 1; } ;;
      default) [ "$got" = "$(kv "$defaults" "$k")" ] || { echo "$k: $got, not the default"; return 1; } ;;
      dropped) ! grep -q "^$k=" "$AD/settings.conf" || [ "$k" = gamemode ] || { echo "$k is in settings.conf"; return 1; } ;;
      *) echo "$k: $how?"; return 1 ;;
    esac
  done
}
# as_02 [<journal>]: a Steam install the move brought here, made what 0.2.x's move left: 0.1's whole
# Steam folder renamed into the bottle (its inode in O1INO), the profile's Steam files, and the record
# with the game's path in that folder. With <journal>, the move-undo of 0.2.x's move cut short
# after its rename instead of the record: no version, else the same keys
O1REL="steamapps/common/Guild Wars 2"
as_02() {
  mv "$GD" "$SANDBOX/game.02" && rm -r "$STEAM" && mv "$SANDBOX/game.02" "$O1ST/$O1REL" || return 1
  O1INO=$(ino "$O1ST")
  mv "$O1ST" "$STEAM" && mkdir -p "$BOTTLE/drive_c/users/crossover/AppData/Local" &&
    cp -Rp "$O1U/AppData/Local/Steam" "$BOTTLE/drive_c/users/crossover/AppData/Local/Steam" || return 1
  if [ -z "${1:-}" ]; then
    printf 'moved\nold=%s\nnew=%s\ngame=%s\ninode=%s\n' "$O1ST" "$STEAM" "$O1REL" "$O1INO" >"$AD/moved-from-0.1"
  else
    printf 'kind=install\nfrom=%s\nto=%s\ninode=%s\ngame=%s\nsnapshot=%s\n%s\n' "$O1ST" "$STEAM" "$O1INO" "$O1REL" \
      "$AD/0.1-addons" "$(grep '^created=' "$AD/move-undo")" >"$AD/move-undo.02" && mv "$AD/move-undo.02" "$AD/move-undo"
  fi
}
mv_done() { echo "$out" | sed -n 's/^@done //p'; }

section "Below the engine's macOS nothing is written (macOS 26.4.1, over 0.1's install)"
# (this app's three folders out of the way, back after this section)
mv "$LOGS" "$LOGS.aside" 2>/dev/null; mv "$CACHE" "$CACHE.aside" 2>/dev/null
old01 steam both
O1SNAP=$(o1snap) O1INO="$(ino "$O1ST") $(ino "$O1GAME") $(ino "$O1B")"
GATE_ERR="@error $APP_NAME needs macOS 27.0 or later for its Wine engine. This Mac has macOS 26.4.1. Update macOS in System Settings › General › Software Update, then try again. Or use $APP_NAME 0.1.4 on this macOS."
echo "[Mine]" >"$SANDBOX/gate-preset.ini"
# every command that writes, each refused with preflight's sentence and nothing else
gate_out=""
while IFS= read -r c; do
  # shellcheck disable=SC2086 # (the command and its arguments, one word each)
  out=$(GW2_ON_MAC_MACOS=26.4.1 "$G" $c 2>&1 </dev/null) && rc=0 || rc=$?
  [ "$rc" != 0 ] && [ "$out" = "$GATE_ERR" ] || gate_out="$gate_out [$c: $rc $out]"
done <<GATE
install steam
install move
install arenanet $SANDBOX/gate-preset.ini
install import $SANDBOX
check-setup $SANDBOX/gate-preset.ini
finish
stop-waiting
repair
uninstall
start-fresh
start-fresh --before-move
rollback
recover
move-in
play
watch-session
show-steam
set fpscap 60
set arcdps on
set reshade on
reshade import $SANDBOX/gate-preset.ini
reshade use Mine.ini
reset-shaders
reinstall-engine
end-leftovers
fetch-engine
vmmap
GATE
check "every command that writes is refused, with preflight's sentence only" eval '[ -z "$gate_out" ] || { echo "$gate_out"; false; }'
# (and what only reads answers: status sees 0.1's install and names the last 0.1.x's DMG)
for c in settings session-status scan rules env; do GW2_ON_MAC_MACOS=26.4.1 "$G" $c >/dev/null 2>&1; done
out=$(GW2_ON_MAC_MACOS=26.4.1 "$G" status 2>&1)
V=$(echo "$out" | sed -n 's/^fallback_version=//p')
RV=$(echo "$out" | sed -n 's/^rollback_version=//p')
check "status answers: macos_ok=no, 0.1's install to move, fallback and rollback 0.1.x DMGs" \
  eval 'echo "$out" | grep -qx macos_ok=no && echo "$out" | grep -qx move=yes && echo "$V" | grep -qx "0\.1\.[0-9]*" &&
    echo "$out" | grep -qxF "fallback_dmg=https://github.com/jdrly/gw2-on-mac/releases/download/v$V/GW2-on-Mac-$V.dmg" &&
    [ "$RV" = "$V" ] && echo "$out" | grep -qxF "rollback_dmg=https://github.com/jdrly/gw2-on-mac/releases/download/v$RV/GW2-on-Mac-$RV.dmg"'
out=$(GW2_ON_MAC_MACOS=26.5 "$G" install move 2>&1 </dev/null) && rc=0 || rc=$?
ST265=$(GW2_ON_MAC_MACOS=26.5 "$G" status 2>&1)
check "  with MACOS_MIN=27.0 on macOS 26.5: install move is refused and status points fallback to 0.2.4 (Rollback stays 0.1.4)" \
  eval '[ "$rc" != 0 ] && [ "$out" = "@error $APP_NAME needs macOS 27.0 or later for its Wine engine. This Mac has macOS 26.5. Update macOS in System Settings › General › Software Update, then try again. Or use $APP_NAME 0.2.4 on this macOS." ] &&
    [ "$(kv "$ST265" macos_ok move fallback_version fallback_dmg rollback_version rollback_dmg)" = "no/yes/0.2.4/https://github.com/jdrly/gw2-on-mac/releases/download/v0.2.4/GW2-on-Mac-0.2.4.dmg/0.1.4/https://github.com/jdrly/gw2-on-mac/releases/download/v0.1.4/GW2-on-Mac-0.1.4.dmg" ]'
check "  and none of the app's three folders exists afterwards" eval '[ ! -e "$AD" ] && [ ! -e "$LOGS" ] && [ ! -e "$CACHE" ]'
check "  0.1's install as it was: the same inodes, every file the same, no move record" \
  eval '[ "$(ino "$O1ST") $(ino "$O1GAME") $(ino "$O1B")" = "$O1INO" ] && o1_same && [ ! -e "$AD/moved-from-0.1" ]'
rm -f "$SANDBOX/gate-preset.ini"
mv "$LOGS.aside" "$LOGS" 2>/dev/null; mv "$CACHE.aside" "$CACHE" 2>/dev/null
mkdir -p "$LOGS" && : >"$LOGS/install.log"

section "Move GW2 on Mac 0.1's install (install move), the move"
old01 steam both
check "status: 0.1's install, to move (the Steam route, nothing of 0.1 runs)" \
  [ "$(st old_install move move_route move_busy)" = yes/yes/steam/none ]
# 0.1's processes, a sleeper at each place 0.1's proc_list counts: its Steam, the game as the Game
# Mode bundle's copy of the loader, the stock wineserver kept next to mine, and the game through a
# winetemp link of the loader
WT="$SANDBOX/T/winetemp-$(stat -f '%i-%z' "$O1/engine/lib/wine/x86_64-unix/wine")-x"
mkdir -p "$WT"
O1SNAP=$(o1snap)
for p in "$O1/engine/bin/steam.exe:steam" "$O1/gamemode/GW2.app/Contents/MacOS/Gw2-64.exe:game" \
  "$O1/engine/bin/wineserver.stock:session" "$WT/Gw2-64.exe:game"; do
  f=${p%:*} k=${p##*:}
  cp "$SANDBOX/sleeper" "$f"
  "$f" 30 & sp=$!
  sleep 0.3
  out=$(g install move 2>&1) && rc=0 || rc=$?
  check "  $k of 0.1 runs ($(basename "$f")): status says so, the move is refused with why, nothing made" \
    eval 'ST_OUT=$(g status); [ "$(kv "$ST_OUT" move_busy)" = "$k" ] && [ -n "$(kv "$ST_OUT" move_wait)" ] && [ "$rc" != 0 ] && has <(echo "$out") "^@error $(kv "$ST_OUT" move_wait | sed "s/[().]/./g")" && nothing_made'
  kill "$sp" 2>/dev/null; wait "$sp" 2>/dev/null; rm -f "$f"
done
out=$(g start-fresh --before-move 2>&1) && rc=0 || rc=$?
check "Start fresh before the move: the move no longer starts by itself, nothing else made" \
  eval '[ "$rc" = 0 ] && [ "$(st move move_record)" = no/skipped ] && [ "$(ad_list)" = moved-from-0.1 ]'
rm -f "$AD/moved-from-0.1"
check "  Steam's sentence names 0.1 and says to quit Steam there" \
  eval 'cp "$SANDBOX/sleeper" "$O1/engine/bin/steam.exe" && { "$O1/engine/bin/steam.exe" 30 & sp=$!; sleep 0.3; w=$(st move_wait); kill $sp; wait $sp 2>/dev/null; rm -f "$O1/engine/bin/steam.exe"; [ "$w" = "Steam is running in GW2 on Mac 0.1. Quit Steam there (Steam > Exit), and the move starts." ]; }'
O1SNAP=$(o1snap)

out=$(GW2_ON_MAC_DRY_RUN=1 g install move 2>&1) && rc=0 || rc=$?
check "dry-run install move: exits 0, makes nothing; every Wine call as crossover; it would rename the game folder alone" \
  eval '[ "$rc" = 0 ] && nothing_made && echo "$out" | grep -qxF "[dry-run] wine (USER=crossover) wineboot --init" && ! echo "$out" | grep "^\[dry-run\] wine " | grep -qv "(USER=crossover)" && has <(echo "$out") "^\[dry-run\] rename $O1GAME to $GD\$"'

# a failure at each step, and a cancel after the rename: the game folder back in 0.1's bottle (the
# same inode), with the addon files 0.1 had; nothing of the move stays, 0.1 as it was
O1INO=$(ino "$O1GAME")
for p in engine settings bottle files profile reshade finish; do
  out=$(GW2_ON_MAC_MOVE_FAIL=$p g install move 2>&1) && rc=0 || rc=$?
  check "the move failing at $p leaves nothing, and 0.1 as it was" \
    eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error The move failed at $p" && nothing_made && o1_same && [ "$(ino "$O1GAME")" = "$O1INO" ] && [ "$(st move)" = yes ]'
done
PAUSE="$SANDBOX/pause"
# move_paused <signal> <command...>: the command stopped by <signal> at the pause it names
# (paused: yes when it got to the pause before the signal; rc: its exit status)
move_paused() {
  local sig=$1; shift
  touch "$PAUSE"
  GW2_ON_MAC_TEST_PAUSE="$PAUSE" "$@" >"$SANDBOX/cancel.txt" 2>&1 & mp=$!
  i=0; until [ -e "$PAUSE.at" ] || [ $i -ge 100 ]; do sleep 0.1; i=$((i + 1)); done
  if [ -e "$PAUSE.at" ]; then paused=yes; else paused=no; fi
  kill "-$sig" "$mp" 2>/dev/null; rm -f "$PAUSE"; wait "$mp"; rc=$?
  rm -f "$PAUSE.at"
}
# TERM (a cancel) and KILL (a crash) before the rename and after it: the game back in 0.1's place
# (the same inode), nothing of the move left, 0.1 as it was. After a KILL the next status, or the
# next command that takes the install lock, undoes the move before it removes anything.
move_paused TERM env GW2_ON_MAC_TEST_PAUSE_AT=move-before-rename "$GW2OM" install move
check "a move cancelled before the rename (TERM): nothing left, 0.1 as it was" \
  eval '[ "$paused $rc" = "yes 143" ] && nothing_made && o1_same && [ "$(ino "$O1GAME")" = "$O1INO" ]'
move_paused KILL env GW2_ON_MAC_TEST_PAUSE_AT=move-before-rename "$GW2OM" install move
check "a move killed before the rename: its record of the move is there, the game in 0.1's place" \
  eval '[ "$paused $rc" = "yes 137" ] && [ -f "$AD/move-undo" ] && [ "$(ino "$O1GAME")" = "$O1INO" ]'
out=$(g uninstall 2>&1) || true
check "  then Uninstall: what the move made goes, 0.1 as it was" \
  eval '[ ! -e "$AD/move-undo" ] && [ ! -e "$BOTTLE" ] && o1_same && [ "$(ino "$O1GAME")" = "$O1INO" ]'
rm -rf "$AD"
move_paused TERM env GW2_ON_MAC_TEST_PAUSE_AT=move-renamed "$GW2OM" install move
check "a move cancelled after the rename (TERM) renames it back, leaves nothing, 0.1 as it was" \
  eval '[ "$paused $rc" = "yes 143" ] && nothing_made && o1_same && [ "$(ino "$O1GAME")" = "$O1INO" ]'
move_paused KILL env GW2_ON_MAC_TEST_PAUSE_AT=move-renamed "$GW2OM" install move
check "a move killed after the rename: the game folder alone is in the new bottle, the versioned record of the move beside it" \
  eval '[ "$paused $rc" = "yes 137" ] && [ ! -e "$O1GAME" ] && [ -f "$O1ST/steam.exe" ] && [ "$(ino "$GD")" = "$O1INO" ] && [ "$(sed "/^created=/d" "$AD/move-undo")" = "$(printf "version=2\nkind=install\nfrom=%s\nto=%s\ninode=%s\ngame=\nsnapshot=%s" "$O1GAME" "$GD" "$O1INO" "$AD/0.1-addons")" ]'
sed 's/^version=2$/version=3/' "$AD/move-undo" >"$AD/move-undo.3" && mv "$AD/move-undo" "$SANDBOX/move-undo.2" && mv "$AD/move-undo.3" "$AD/move-undo"
out=$(g recover 2>&1) && rc=0 || rc=$?
check "  a record of a newer version: refused, nothing changed" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error A newer version of GW2 on Mac left a move of Guild Wars 2 unfinished" && [ "$(ino "$GD")" = "$O1INO" ] && [ -f "$AD/move-undo" ]'
mv "$SANDBOX/move-undo.2" "$AD/move-undo"
check "  the next status renames it back and removes what the move made: 0.1 as it was, the move ready again" \
  eval '[ "$(st move)" = yes ] && nothing_made && o1_same && [ "$(ino "$O1GAME")" = "$O1INO" ]'
# 0.2.x's move cut short the same way, with this app opened over it: its whole Steam folder goes back
move_paused KILL env GW2_ON_MAC_TEST_PAUSE_AT=move-renamed "$GW2OM" install move
check "0.2.x's move killed after its rename: 0.1's whole Steam folder in the bottle, a record without a version" \
  eval '[ "$paused $rc" = "yes 137" ] && as_02 journal && [ ! -e "$O1ST" ] && ! grep -q "^version=" "$AD/move-undo"'
check "  the next status renames that folder back: 0.1 as it was, the move ready again" \
  eval '[ "$(st move)" = yes ] && nothing_made && o1_same && [ "$(ino "$O1ST")" = "$O1INO" ]'
O1INO=$(ino "$O1GAME")
# another disk (forced, then a real one: a disk image mounted where 0.1's Program Files (x86) is),
# and a link on the way (0.1's Steam folder, or a folder above that one on the same disk): refused before
# anything is written, the logs untouched too
logstamp() { stat -f '%z %m' "$LOGS/install.log" 2>/dev/null; }
LST=$(logstamp)
out=$(GW2_ON_MAC_IMPORT_COPY=1 g install move 2>&1) && rc=0 || rc=$?
check "0.1's game folder on another disk (forced): refused, nothing written, 0.1 as it was" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error GW2 on Mac 0.1.s game folder is on another disk .* never by copying it, so nothing changed" && nothing_made && [ "$(logstamp)" = "$LST" ] && o1_same'
PF="$O1B/drive_c/Program Files (x86)"
mv "$PF" "$PF.away" && mkdir "$PF"
if hdiutil create -quiet -size 4g -type SPARSE -fs APFS -volname gw2om-o1 "$SANDBOX/o1vol" >/dev/null 2>&1 &&
  hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$PF" "$SANDBOX/o1vol.sparseimage" >/dev/null 2>&1; then
  trap 'hdiutil detach -quiet -force "$PF" 2>/dev/null' EXIT
  rsync -a --exclude Gw2.dat "$PF.away/" "$PF/" && mkfile -n 1100m "$PF/Steam/steamapps/common/Guild Wars 2/Gw2.dat"
  out=$(g install move 2>&1) && rc=0 || rc=$?
  check "0.1's game folder on another volume (a disk image mounted in 0.1's bottle, no link): refused, nothing written" \
    eval '[ "$(st old_install)" = yes ] && [ "$rc" != 0 ] && has <(echo "$out") "^@error GW2 on Mac 0.1.s game folder is on another disk" && nothing_made && [ "$(logstamp)" = "$LST" ] && [ -f "$PF/Steam/steam.exe" ]'
  hdiutil detach -quiet -force "$PF" >/dev/null 2>&1; trap - EXIT
else
  echo "  skip the disk image (hdiutil could not attach one); the forced refusal above covers the branch"
fi
rmdir "$PF" && mv "$PF.away" "$PF"
check "  0.1 as it was" o1_same
mv "$O1ST" "$SANDBOX/linked-steam" && ln -s "$SANDBOX/linked-steam" "$O1ST"
out=$(g install move 2>&1) && rc=0 || rc=$?
check "0.1's Steam folder as a link: refused, nothing written" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error GW2 on Mac 0.1.s game folder is on another disk .*or reached through a link" && nothing_made'
rm "$O1ST" && mv "$SANDBOX/linked-steam" "$O1ST"
mv "$PF" "$SANDBOX/linked-pf86" && ln -s "$SANDBOX/linked-pf86" "$PF"
out=$(g install move 2>&1) && rc=0 || rc=$?
check "0.1's Program Files (x86) as a link on the same disk: refused, nothing written" \
  eval '[ "$(st old_install)" = yes ] && [ "$rc" != 0 ] && has <(echo "$out") "^@error GW2 on Mac 0.1.s game folder is on another disk .*or reached through a link" && nothing_made'
rm "$PF" && mv "$SANDBOX/linked-pf86" "$PF"
check "  0.1 as it was" o1_same
# the game folder's ReShade.ini as a link to a file beside it: refused before the rename (Rollback
# couldn't put the file it leads to back), 0.1 as it was
mv "$O1GAME/ReShade.ini" "$O1GAME/Mine.ini" && ln -s Mine.ini "$O1GAME/ReShade.ini"
O1SNAP=$(o1snap)
out=$(g install move 2>&1) && rc=0 || rc=$?
check "a ReShade.ini in the game folder that is a link: refused, nothing left, 0.1 as it was" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error .*ReShade.ini is a link, so GW2 on Mac couldn.t put GW2 on Mac 0.1.s addon files back" && nothing_made && o1_same && [ "$(ino "$O1GAME")" = "$O1INO" ]'
rm "$O1GAME/ReShade.ini" && mv "$O1GAME/Mine.ini" "$O1GAME/ReShade.ini"
O1SNAP=$(o1snap)
# a game folder that is a link (out of 0.1's bottle): refused before the rename, nothing written
# through it
mv "$O1GAME" "$SANDBOX/linked-game" && ln -s "$SANDBOX/linked-game" "$O1GAME"
LSNAP=$(find "$SANDBOX/linked-game" -exec stat -f '%N %z %m %p' {} + | LC_ALL=C sort)
out=$(g install move 2>&1) && rc=0 || rc=$?
check "a game folder that is a link: refused, nothing written through it, nothing left" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error GW2 on Mac 0.1.s game folder is on another disk .*or reached through a link" && nothing_made && [ "$(find "$SANDBOX/linked-game" -exec stat -f "%N %z %m %p" {} + | LC_ALL=C sort)" = "$LSNAP" ]'
rm "$O1GAME" && mv "$SANDBOX/linked-game" "$O1GAME"
# a link into 0.1's ReShade folder inside its game folder: refused after the rename, nothing left
ln -s "$O1RS" "$O1GAME/linked-reshade"
O1SNAP=$(o1snap)
out=$(g install move 2>&1) && rc=0 || rc=$?
check "a link into 0.1's folders inside its game folder: refused, nothing left, 0.1 as it was" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error .*linked-reshade is a link to a folder or out of the files the move brought" && nothing_made && o1_same'
rm "$O1GAME/linked-reshade"
# 0.1's ReShade folder's screenshots on another disk, which 0.1 writes too: refused, nothing left
mkdir -p "$SANDBOX/ext-shots" && rmdir "$O1RS/Screenshots" && ln -s "$SANDBOX/ext-shots" "$O1RS/Screenshots"
O1SNAP=$(o1snap)
out=$(g install move 2>&1) && rc=0 || rc=$?
check "a link in 0.1's ReShade folder to a folder elsewhere: refused, nothing left, 0.1 as it was" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error .*Screenshots is a link to a folder or out of the files the move brought" && nothing_made && o1_same && [ -z "$(ls -A "$SANDBOX/ext-shots")" ]'
rm "$O1RS/Screenshots" && mkdir "$O1RS/Screenshots"
# a link to a folder inside the clone (Screenshots to Presets): refused too, since what is in a
# linked folder isn't looked through
rmdir "$O1RS/Screenshots" && ln -s Presets "$O1RS/Screenshots"
O1SNAP=$(o1snap)
out=$(g install move 2>&1) && rc=0 || rc=$?
check "a link to a folder beside it in 0.1's ReShade folder: refused, nothing left, 0.1 as it was" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error .*Screenshots is a link to a folder or out of the files the move brought" && nothing_made && o1_same'
rm "$O1RS/Screenshots" && mkdir "$O1RS/Screenshots"
O1SNAP=$(o1snap)

: >"$STANDIN_LOG"
GDINO=$(ino "$O1GAME/Gw2.dat")
# (TERM and KILL once the move's record is written: the move is done and stays; then Rollback and
# Uninstall, for the move below)
for p in "TERM move-done" "KILL move-done" "TERM move-retired"; do
  sig=${p% *}
  move_paused "$sig" env GW2_ON_MAC_TEST_PAUSE_AT="${p#* }" "$GW2OM" install move
  check "a move stopped ($p: after its record is written) keeps the move: installed, the game here" \
    eval '[ "$paused" = yes ] && [ "$rc" = "$([ "$sig" = TERM ] && echo 143 || echo 137)" ] && [ "$(st installed move_game)" = yes/here ] && [ ! -e "$AD/move-undo" ] && [ "$(ino "$GD")" = "$O1INO" ] && [ -f "$GD/Gw2.dat" ]'
  g rollback >/dev/null 2>&1; g uninstall >/dev/null 2>&1; rm -rf "$AD"
  check "  Rollback, Uninstall: 0.1 as it was" eval 'o1_same && [ "$(ino "$O1GAME")" = "$O1INO" ]'
done
: >"$STANDIN_LOG"
out=$(g install move 2>&1) && rc=0 || rc=$?
GM="$GD" U="$BOTTLE/drive_c/users/crossover"
check "install move (Steam, ReShade with arcdps) exits 0, the phases 1, 2, 4 and 5" \
  eval '[ "$rc" = 0 ] && [ "$(echo "$out" | grep "^@phase" | tr "\n" " ")" = "@phase 1 @phase 2 @phase 4 @phase 5 " ]'
check "  installed, route=steam account=steam origin=move stage=finished game=yes; the move is done and won't start again" \
  [ "$(st installed route account origin stage game move move_record)" = yes/steam/steam/move/finished/yes/no/moved ]
check "  every Wine call as crossover, and the bottle's user is crossover" eval 'every_wine_as crossover && [ -d "$U" ] && [ -d "$BOTTLE/drive_c/users/Default" ]'
check "  0.1's game folder alone renamed into the new bottle, to the same path in drive_c (the same inode), gone from 0.1's" \
  eval '[ ! -e "$O1GAME" ] && [ "$(ino "$GD")" = "$O1INO" ] && [ "$(ino "$GM/Gw2.dat")" = "$GDINO" ] && [ "${GD#"$BOTTLE"}" = "${O1GAME#"$O1B"}" ] && [ "$(stat -f %z "$GM/Gw2.dat")" = 1153433600 ] && has "$GM/Gw2-64.exe" "stand-in game"'
check "  0.1's Windows Steam stays whole in 0.1: steam.exe, the login, config, userdata, its record of the game; none of it here" \
  eval '[ -f "$O1ST/steam.exe" ] && has "$O1ST/config/loginusers.vdf" RememberPassword && [ -f "$O1ST/config/config.vdf" ] && [ -f "$O1ST/userdata/12345/config/localconfig.vdf" ] && has "$O1ST/steamapps/appmanifest_1284210.acf" 1284210 && [ "$(cd "$STEAM" && find . | LC_ALL=C sort | head -4 | tr "\n" "|")" = ".|./steamapps|./steamapps/common|./steamapps/common/Guild Wars 2|" ] && [ "$(LC_ALL=C ls -A "$STEAM/steamapps/common")" = "Guild Wars 2" ]'
check "  no step copied or cloned the game's folder (install.log), and no line of gw2om.sh does" \
  eval 'no_cp_of "$O1GAME" && ! grep -nE "(clone_tree|cp )[^#]*[$][{]?OLD_(STEAM|GAME)" "$APP/Contents/Resources/gw2om.sh"'
check "  the record names both places; status: the game is here, Rollback names 0.1.4" \
  eval 'ST_OUT=$(g status); [ "$(cat "$AD/moved-from-0.1")" = "$(printf "moved\nold=%s\nnew=%s\ngame=\ninode=%s" "$O1GAME" "$GD" "$O1INO")" ] && [ "$(kv "$ST_OUT" move_game)/$(sett move_game rollback_version)" = here/here/0.1.4 ] && [ "$(kv "$ST_OUT" rollback_dmg)" = https://github.com/jdrly/gw2-on-mac/releases/download/v0.1.4/GW2-on-Mac-0.1.4.dmg ] && [ ! -e "$AD/move-undo" ]'
OLDW="Don't start GW2 on Mac 0.1 while Guild Wars 2 is in this app: it no longer finds the game and may download it again, and then Go back to 0.1.4 has no place to put this one."
check "  the move warns against starting 0.1 now, and status keeps saying so" \
  eval 'echo "$out" | grep -qxF "@warn $OLDW" && [ "$(st move_warning)" = "$OLDW" ]'
check "  the game's settings folder whole, and no Steam files in the profile" \
  eval '[ ! -e "$U/AppData/Local/Steam" ] && same "$O1U/AppData/Roaming/Guild Wars 2/Local.dat" "$U/AppData/Roaming/Guild Wars 2/Local.dat" && same "$O1U/AppData/Roaming/Guild Wars 2/GFXSettings.Gw2-64.exe.xml" "$U/AppData/Roaming/Guild Wars 2/GFXSettings.Gw2-64.exe.xml" && has "$U/AppData/Roaming/Guild Wars 2/Screens/gw001.jpg" JPG'
check "  arcdps at ReShade's chain path, its settings with it; ReShade as d3d11.dll with the compiler and its record" \
  eval 'same "$SANDBOX/pe/arcdps.dll" "$GM/$ARC_CHAIN" && has "$GM/addons/arcdps/arcdps.ini" session && same "$SANDBOX/pe/ReShade64.dll" "$GM/d3d11.dll" && has "$GM/d3dcompiler_47.dll" "0.1.s compiler" && same "$O1/reshade-compiler" "$AD/reshade-compiler" && [ "$(st arcdps_state reshade_state)" = on/on ]'
check "  0.1's addon files kept apart: its own version.dll and both inis as they were" \
  eval 'has "$AD/0.1-addons/files/version.dll" "0.1.s\$" && has "$AD/0.1-addons/files/ReShade.ini" "BasePath=$(winp "$O1RS" | sed "s/\\\\/\\\\\\\\/g")\$" && has "$AD/0.1-addons/files/gw2-ui-scale.ini" "scale=1.5"'
check "  the game folder's ReShade.ini names this app's ReShade folder" \
  eval '[ "$(cat "$GM/ReShade.ini")" = "$(printf "[INSTALL]\nBasePath=%s" "$(winp "$AD/ReShade")")" ]'
check "  the ReShade folder with the preset and shaders; its ini names this app's cache and folder, the chain path on" \
  eval 'same "$O1RS/Presets/Mine.ini" "$AD/ReShade/Presets/Mine.ini" && same "$O1RS/Shaders/Standard/ReShade.fxh" "$AD/ReShade/Shaders/Standard/ReShade.fxh" && has "$AD/ReShade/ReShade.ini" "^IntermediateCachePath=$(winp "$CACHE/reshade" | sed "s/\\\\/\\\\\\\\/g")\$" && has "$AD/ReShade/ReShade.ini" "^SavePath=$(winp "$AD/ReShade" | sed "s/\\\\/\\\\\\\\/g")\\\\Screenshots\$" && has "$AD/ReShade/ReShade.ini" "^EnableProxyLibrary=1\$"'
check "  no line of either ini names a folder of 0.1's" eval 'ini_clean "$GM/ReShade.ini" && ini_clean "$AD/ReShade/ReShade.ini"'
check "  the larger interface: this app's version.dll, its ini from the settings" \
  eval 'same "$COMP/ui-scale/version.dll" "$GM/version.dll" && has "$GM/gw2-ui-scale.ini" "^scale=2.0\$"'
check "  the settings, key by key as SETTINGS_FROM_01 says, at this version; fpscap=40 as 45, no Shader warming" \
  eval 'settings_moved && grep -q "^settings_version=" "$AD/settings.conf" && ! grep -q -e "^coolworkers=" -e "^gamemode=" -e "^warm=" "$AD/settings.conf"'
check "  no DXMT or ReShade cache of 0.1's came along" eval '[ -z "$(find "$CACHE" -type f \( -name shaders.bin -o -name effect.bin \) 2>/dev/null)" ]'
check "  the summary: what came along, what changed, the way back, 0.1 as it was" \
  eval 'has <(mv_done) "^Your install moved from GW2 on Mac 0.1: Guild Wars 2 (moved on this disk, no extra space), your game settings, your addons as they were (arcdps, ReShade with your presets, the larger interface) and your settings\. Changed from GW2 on Mac 0\.1: Frame limit is 45: 40 isn.t a choice here; Shader warming isn.t a setting on this engine; Cooler job workers isn.t a setting on this engine; Faster locks is on, this version.s default; Game Mode is always on here\. To play on GW2 on Mac 0\.1 again, choose Go back to 0\.1\.4 in Settings › Help\. Press Play\.$" || { mv_done; false; }'
check "  0.1's folders as they were, but for the game folder" o1_rest_same "$O1GAME"
c=$(play_cmd)
check "  Play: the game itself with Steam's sign-in, as crossover" eval 'every_wine_as crossover && [[ "$c" == *"common\Guild Wars 2\Gw2-64.exe -provider Steam"* ]]'
sessions_reset
# The same install as 0.2.x's move left it, updated to this version: it plays from where it is, and
# Rollback, Move in and Start fresh move the whole Steam folder
check "an install 0.2.x moved: the whole Steam folder here, the game played from its library" \
  eval 'as_02 && ST_OUT=$(g status) && [ "$(kv "$ST_OUT" installed game move_game game_dir)" = "yes/yes/here/$GD" ] && [ ! -e "$O1ST" ]'
out=$(g rollback 2>&1) && rc=0 || rc=$?
check "  Rollback: the whole Steam folder back in 0.1 (the same inode), 0.1 as it was" \
  eval '[ "$rc" = 0 ] && [ "$(ino "$O1ST")" = "$O1INO" ] && o1_same && [ "$(st move_game move_warning)" = 01/ ]'
out=$(g move-in 2>&1) && rc=0 || rc=$?
check "  Move in: the whole Steam folder here again" \
  eval '[ "$rc" = 0 ] && [ "$(ino "$STEAM")" = "$O1INO" ] && [ ! -e "$O1ST" ] && [ "$(st game move_game)" = yes/here ]'
move_paused KILL env GW2_ON_MAC_TEST_PAUSE_AT=rollback-renamed "$GW2OM" rollback
check "  Rollback killed after its rename: the next status brings the whole folder here again" \
  eval '[ "$paused $rc" = "yes 137" ] && [ -e "$O1ST" ] && [ "$(st move_game game)" = here/yes ] && [ ! -e "$O1ST" ] && [ "$(ino "$STEAM")" = "$O1INO" ] && [ ! -e "$AD/move-undo" ]'
# Its Steam moved the game to another library in this app's bottle: Rollback (and with it Start fresh)
# refuses, the game stays where Steam put it
SL="$BOTTLE/drive_c/SteamLibrary/steamapps"
mkdir -p "$SL/common" && mv "$GM" "$SL/common/" && mv "$STEAM/steamapps/appmanifest_1284210.acf" "$SL/" &&
  printf '"libraryfolders"\n{\n\t"1"\n\t{\n\t\t"path"\t\t"C:\\\\SteamLibrary"\n\t}\n}\n' >"$STEAM/steamapps/libraryfolders.vdf"
check "Steam's game in another library of the bottle: status follows it" eval 'ST_OUT=$(g status); [ "$(kv "$ST_OUT" game_dir)" = "$SL/common/Guild Wars 2" ] && [ "$(kv "$ST_OUT" game)" = yes ]'
out=$(g rollback 2>&1) && rc=0 || rc=$?
check "  Rollback refuses: the game isn't in the folder that came from 0.1; nothing moved" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error Guild Wars 2 isn.t in the folder that came from GW2 on Mac 0.1" && [ "$(ino "$STEAM")" = "$O1INO" ] && [ -f "$SL/common/Guild Wars 2/Gw2.dat" ] && [ ! -e "$AD/move-undo" ]'
out=$(g start-fresh --moved 2>&1) && rc=0 || rc=$?
check "  Start fresh refuses too, and Uninstall; the game stays" \
  eval '[ "$rc" != 0 ] && ! g uninstall >/dev/null 2>&1 && [ -f "$SL/common/Guild Wars 2/Gw2.dat" ] && [ "$(st installed)" = yes ]'
mv "$SL/common/Guild Wars 2" "$STEAM/steamapps/common/" && mv "$SL/appmanifest_1284210.acf" "$STEAM/steamapps/" &&
  rm "$STEAM/steamapps/libraryfolders.vdf" && rm -r "$BOTTLE/drive_c/SteamLibrary"
# Steam moved the game to another folder inside the Steam folder: a Gw2.dat is in what would go
# back, but the game folder the move recorded isn't there, so 0.1's addon files can't go back:
# Rollback refuses, nothing changed
mv "$GM" "$STEAM/steamapps/common/Elsewhere"
out=$(g rollback 2>&1) && rc=0 || rc=$?
check "Rollback with the game moved elsewhere inside Steam's folder: refused, nothing changed" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error The game.s folder isn.t where the move put it" && [ "$(ino "$STEAM")" = "$O1INO" ] && [ -f "$STEAM/steamapps/common/Elsewhere/Gw2.dat" ] && [ ! -e "$AD/move-undo" ]'
mv "$STEAM/steamapps/common/Elsewhere" "$GM"
# Repair with the bottle's system.reg gone: it would make the bottle anew, but the game is in it
mv "$BOTTLE/system.reg" "$SANDBOX/system.reg"
out=$(g repair 2>&1) && rc=0 || rc=$?
check "Repair with system.reg gone and the game in the bottle: refused, the game stays" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error The game.s bottle has no system.reg, and a game is in it" && [ "$(ino "$STEAM")" = "$O1INO" ] && [ -f "$GM/Gw2.dat" ]'
mv "$SANDBOX/system.reg" "$BOTTLE/system.reg"
out=$(g start-fresh --before-move 2>&1) && rc=0 || rc=$?
check "Start fresh confirmed before the move, with the move finished meanwhile: refused, the install stays" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error The move from GW2 on Mac 0.1 has finished meanwhile" && [ "$(st installed move_record)" = yes/moved ]'
mv "$AD/moved-from-0.1" "$SANDBOX/record"
out=$(g start-fresh --moved 2>&1) && rc=0 || rc=$?
check "Start fresh with the move's record missing: refused, the game stays here" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error GW2 on Mac can.t give the game back to GW2 on Mac 0.1" && [ "$(st installed)" = yes ] && [ "$(ino "$STEAM")" = "$O1INO" ]'
out=$(g uninstall 2>&1) && rc=0 || rc=$?
check "  Uninstall with the record missing (origin move): refused, the game stays" \
  eval '[ "$rc" != 0 ] && [ "$(ino "$STEAM")" = "$O1INO" ] && [ -f "$GM/Gw2.dat" ] && [ "$(st installed)" = yes ]'
cp "$SANDBOX/record" "$AD/moved-from-0.1"
out=$(g start-fresh --moved 2>&1) && rc=0 || rc=$?
check "Start fresh: the game goes back first (the same inode, 0.1's addon files), this app's install goes, the move doesn't start by itself again; 0.1 as it was" \
  eval '[ "$rc" = 0 ] && has <(echo "$out") "^@done .*Guild Wars 2 went back to GW2 on Mac 0.1.s folder first" && [ "$(st installed move move_record old_install)" = no/no/skipped/yes ] && [ "$(ad_list)" = "ReShade moved-from-0.1" ] && [ "$(ino "$O1ST")" = "$O1INO" ] && o1_same'
rm -rf "$AD"

# a 0.1.3-age settings file (keys missing: 0.1's defaults) with Cooler job workers at 3, arcdps
# alone, and Blish HUD on with Native fullscreen, its data in 0.1's own Documents
old01 steam arcdps "$(printf 'fpscap=60\ncoolworkers=3\nncpu=99\nnativefs=on\nblishhud=on\n')"
cp -R "$BHF/in" "$O1B/drive_c/Blish HUD" && echo "0.1's" >"$O1B/drive_c/Blish HUD/Content/mine.txt"
BHD="Documents/Guild Wars 2/addons/blishhud"
mkdir -p "$O1U/$BHD/modules" && echo '{"key":"0.1"}' >"$O1U/$BHD/settings.json" && echo BHM >"$O1U/$BHD/modules/a.bhm"
O1SNAP=$(o1snap) O1INO=$(ino "$O1GAME")
out=$(g install move 2>&1) && rc=0 || rc=$?
check "install move (Steam, arcdps alone, an older settings file with coolworkers=3 and ncpu=99) exits 0" [ "$rc" = 0 ]
check "  arcdps as d3d11.dll, no ReShade, no ReShade folder made" \
  eval 'same "$SANDBOX/pe/arcdps.dll" "$GD/d3d11.dll" && [ "$(st arcdps_state reshade_state)" = on/off ] && [ ! -e "$AD/ReShade" ]'
check "  the keys the file lacks read as 0.1's defaults (uiscale_cinema on), the rest as kept, ncpu=99 as this Mac's 8; coolworkers dropped" \
  eval '[ "$(sett fpscap uiscale_cinema steambg fastlocks ncpu)" = 60/on/on/on/8 ] && ! grep -q "^coolworkers=" "$AD/settings.conf"'
check "  the summary names Cooler job workers and the CPUs, not Faster locks, on as 0.1's default was" \
  has <(mv_done) "Changed from GW2 on Mac 0.1: Cooler job workers isn.t a setting on this engine; CPUs the game sees is 8: 99 isn.t a choice here; Fullscreen in its own Space is off, not on\."
check "  Blish HUD with its settings and modules, on, and Wine Mono installed for it; Native fullscreen off with it" \
  eval '[ "$(sett blishhud blishhud_state nativefs)" = on/on/off ] && has "$BH/Content/mine.txt" "0.1.s" && [ -d "$MONO" ] && diff -r "$O1U/$BHD" "$U/$BHD" >/dev/null && has <(mv_done) "(arcdps, .*Blish HUD)"'
c=$(play_cmd)
check "  Play starts the game itself, with Steam's sign-in" \
  eval '[[ "$c" == *"common\Guild Wars 2\Gw2-64.exe -provider Steam"* ]] && [ "$(st origin)" = moved ]'
sessions_reset
check "  0.1's folders as they were, but for the game folder" o1_rest_same "$O1GAME"
# Go back to 0.1.4 (Settings › Help): refused while this app's Wine runs
mv "$ENG/bin/wineserver" "$ENG/bin/wineserver.heat" && cp "$SANDBOX/sleeper" "$ENG/bin/wineserver"
"$ENG/bin/wineserver" 30 & sp=$!
sleep 0.3
out=$(g rollback 2>&1) && rc=0 || rc=$?
kill "$sp" 2>/dev/null; wait "$sp" 2>/dev/null; mv -f "$ENG/bin/wineserver.heat" "$ENG/bin/wineserver"
check "Rollback while this app's Wine runs: refused, the game stays here" \
  eval '[ "$rc" != 0 ] && [ "$(st move_game)" = here ] && [ ! -e "$O1GAME" ] && [ "$(ino "$GD")" = "$O1INO" ]'
# (a file 0.1's addon list names, missing from what was kept: refused, nothing changed, the
# snapshot of this app's put back by the undo. gw2-ui-scale.ini comes after version.dll, which
# differs between the two (0.1's has its own mark), so the restore has really changed a file first)
GSNAP0=$(find "$GD" -path "$GD/Gw2.dat" -prune -o -type f -exec shasum -a 256 {} + | LC_ALL=C sort)
mv "$AD/0.1-addons/files/gw2-ui-scale.ini" "$SANDBOX/kept-ini"
out=$(g rollback 2>&1) && rc=0 || rc=$?
check "Rollback with one of 0.1's kept addon files missing, after another went back: refused, the game here, its addon files as they were" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error GW2 on Mac couldn.t put back GW2 on Mac 0.1.s addon files" && [ "$(ino "$GD")" = "$O1INO" ] && [ ! -e "$AD/move-undo" ] && [ "$(find "$GD" -path "$GD/Gw2.dat" -prune -o -type f -exec shasum -a 256 {} + | LC_ALL=C sort)" = "$GSNAP0" ]'
mv "$SANDBOX/kept-ini" "$AD/0.1-addons/files/gw2-ui-scale.ini"
mv "$AD/0.1-addons/list" "$SANDBOX/kept-list"
out=$(g rollback 2>&1) && rc=0 || rc=$?
check "Rollback without the list of 0.1's kept addon files: refused, nothing changed" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error GW2 on Mac didn.t find GW2 on Mac 0.1.s addon files" && [ "$(ino "$GD")" = "$O1INO" ] && [ ! -e "$AD/move-undo" ] && [ "$(find "$GD" -path "$GD/Gw2.dat" -prune -o -type f -exec shasum -a 256 {} + | LC_ALL=C sort)" = "$GSNAP0" ]'
mv "$SANDBOX/kept-list" "$AD/0.1-addons/list"
# (0.1's place taken: refused before anything changes, this app's addon files as they were)
gsnap() { find "$GD" -path "$GD/Gw2.dat" -prune -o -type f -exec shasum -a 256 {} + | LC_ALL=C sort; }
GSNAP=$(gsnap)
mkdir "$O1GAME"
out=$(g rollback 2>&1) && rc=0 || rc=$?
check "Rollback with 0.1's place taken: refused, nothing changed, the game here" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error .*Guild Wars 2 is there already" && [ "$(gsnap)" = "$GSNAP" ] && [ "$(ino "$GD")" = "$O1INO" ] && [ ! -e "$AD/move-undo" ]'
rmdir "$O1GAME"
move_paused KILL env GW2_ON_MAC_TEST_PAUSE_AT=rollback-renamed "$GW2OM" rollback
check "Rollback killed after its rename: the next status renames it in again, the install as it was" \
  eval '[ "$paused $rc" = "yes 137" ] && [ -e "$O1GAME" ] && [ "$(st move_game game)" = here/yes ] && [ ! -e "$O1GAME" ] && [ "$(ino "$GD")" = "$O1INO" ] && [ ! -e "$AD/move-undo" ] && [ "$(gsnap)" = "$GSNAP" ]'
out=$(g rollback 2>&1) && rc=0 || rc=$?
check "Rollback: the game folder back in 0.1's bottle, at its exact place (the same inode), with the addon files 0.1 had: 0.1 as it was" \
  eval '[ "$rc" = 0 ] && [ "$(ino "$O1GAME")" = "$O1INO" ] && o1_same'
check "  this app stays installed, without the game; the summary says how to go back to 0.1.4" \
  eval '[ "$(st installed game move_game move)" = yes/no/01/no ] && has <(echo "$out") "^@done Guild Wars 2 is back in GW2 on Mac 0.1.s folder\. To play on it, download GW2 on Mac 0\.1\.4, quit GW2 on Mac, and drag GW2 on Mac 0\.1\.4 to Applications over it\.$"'
out=$(g rollback 2>&1) && rc=0 || rc=$?
check "  a second Rollback changes nothing" eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error There is no game moved from" && o1_same'
out=$(g move-in 2>&1) && rc=0 || rc=$?
check "Move in: the game folder renamed in again (the same inode), the game ready, arcdps as it was" \
  eval '[ "$rc" = 0 ] && [ ! -e "$O1GAME" ] && [ "$(ino "$GD")" = "$O1INO" ] && [ "$(st game stage move_game arcdps_state)" = yes/finished/here/on ] && same "$SANDBOX/pe/arcdps.dll" "$GD/d3d11.dll" && no_cp_of "$O1GAME"'
# (the game back in 0.1 before Uninstall, which would remove it with the bottle)
g rollback >/dev/null 2>&1
# another volume mounted inside the bottle: Uninstall leaves the bottle (rm -x wouldn't cross into
# it, and find -xdev doesn't look there), and what is on it
MNT="$BOTTLE/drive_c/mnt"
mkdir -p "$MNT"
if hdiutil create -quiet -size 20m -type SPARSE -fs APFS -volname gw2om-mnt "$SANDBOX/mnt" >/dev/null 2>&1 &&
  hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$MNT" "$SANDBOX/mnt.sparseimage" >/dev/null 2>&1; then
  trap 'hdiutil detach -quiet -force "$MNT" 2>/dev/null' EXIT
  echo "on another volume" >"$MNT/kept.txt" && echo "beside it" >"$BOTTLE/drive_c/sentinel.txt"
  out=$(g uninstall 2>&1) && rc=0 || rc=$?
  check "Uninstall with another volume mounted in the bottle: refused, the bottle (a file beside the mount too) and the volume's file stay" \
    eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error GW2 on Mac kept its bottle" && has "$BOTTLE/drive_c/sentinel.txt" beside && has "$MNT/kept.txt" "another volume" && has "$LOGS/install.log" "another volume is mounted inside it"'
  # (detached for sure before the next check: a runner may still hold the volume a moment. The
  # mount table read whole, no pipe; a mount that fails to list counts as still mounted. The EXIT
  # trap that detaches goes only once it is detached)
  mnt_listed() { local m; m=$(mount) || return 0; case "$m" in *" on $MNT ("*) return 0 ;; esac; return 1; }
  i=0
  while mnt_listed && [ $i -lt 20 ]; do
    hdiutil detach -quiet -force "$MNT" >/dev/null 2>&1 || sleep 0.5
    i=$((i + 1))
  done
  check "  the volume is detached again" eval '! mnt_listed'
  mnt_listed || trap - EXIT
else
  echo "  skip the mounted volume (hdiutil could not attach one)"
fi
rmdir "$MNT" 2>/dev/null || true
# (no watcher of the Plays above left to write the session's files into the app's folder)
sessions_reset
out=$(g uninstall 2>&1)
check "uninstall after a move keeps the move's record: no second move by itself" \
  eval '[ "$(st installed move move_record)" = no/no/moved ] && { [ "$(ad_list)" = moved-from-0.1 ] || { echo "    the app folder holds: $(ad_list)"; false; }; }'
out=$(g install move 2>&1) && rc=0 || rc=$?
check "  install move refused with the record there, nothing else made" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error GW2 on Mac doesn.t move GW2 on Mac 0.1.s install again: it was moved here before" && { [ "$(ad_list)" = moved-from-0.1 ] || { echo "    the app folder holds: $(ad_list)"; false; }; } && o1_same'
GW2_ON_MAC_WATCH_GRACE=0 g install steam >/dev/null 2>&1
out=$(g start-fresh --moved 2>&1) && rc=0 || rc=$?
check "  Start fresh over an install made after it (not the moved one): refused, the install stays" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error This install isn.t the one moved from GW2 on Mac 0.1" && [ "$(st installed move_record)" = yes/moved ]'
g uninstall >/dev/null 2>&1
rm -rf "$AD"

old01 arenanet both
O1SNAP=$(o1snap) O1INO=$(ino "$O1GAME")
: >"$STANDIN_LOG"
out=$(g install move 2>&1) && rc=0 || rc=$?
GA="$BOTTLE/drive_c/Program Files/Guild Wars 2"
check "install move (ArenaNet, ReShade with arcdps) exits 0, the phases 1-4, no Windows Steam" \
  eval '[ "$rc" = 0 ] && [ "$(echo "$out" | grep "^@phase" | tr "\n" " ")" = "@phase 1 @phase 2 @phase 3 @phase 4 " ] && [ "$(st account)" = arenanet ] && [ ! -e "$STEAM" ]'
check "  route=arenanet origin=move game=yes, the game in Program Files" \
  eval 'ST_OUT=$(g status); [ "$(kv "$ST_OUT" route origin game)" = arenanet/move/yes ] && [ "$(kv "$ST_OUT" game_dir)" = "$GA" ] && [ "$(stat -f %z "$GA/Gw2.dat")" = 1153433600 ]'
check "  the game's settings; no Steam files in the profile" \
  eval 'same "$O1U/AppData/Roaming/Guild Wars 2/Local.dat" "$BOTTLE/drive_c/users/crossover/AppData/Roaming/Guild Wars 2/Local.dat" && [ ! -e "$BOTTLE/drive_c/users/crossover/AppData/Local/Steam" ]'
check "  arcdps at the chain path, ReShade in, both inis name only this app's folders, the linked one's file too" \
  eval 'same "$SANDBOX/pe/arcdps.dll" "$GA/$ARC_CHAIN" && [ "$(st arcdps_state reshade_state)" = on/on ] && ini_clean "$GA/ReShade.ini" && ini_clean "$AD/ReShade/ReShade.ini" && ini_clean "$AD/ReShade/Mine-settings.ini" && [ -L "$AD/ReShade/ReShade.ini" ] && has "$AD/ReShade/ReShade.ini" "^ProxyLibrary=C:.Program Files.Guild Wars 2.addons.arcdps.chain.d3d11.dll\$"'
check "  the summary" has <(mv_done) "^Your install moved from GW2 on Mac 0.1: Guild Wars 2 (moved on this disk, no extra space), your game settings, your addons as they were (arcdps, ReShade with your presets, the larger interface) and your settings\..* To play on GW2 on Mac 0\.1 again, choose Go back to 0\.1\.4 in Settings › Help\. Press Play\.$"
check "  the game folder renamed (the same inode, gone from 0.1's bottle); 0.1's folders as they were but for it" \
  eval '[ ! -e "$O1GAME" ] && [ "$(ino "$GA")" = "$O1INO" ] && o1_rest_same "$O1GAME" && no_cp_of "$O1GAME" && [ "$(sed -n "s/^game=//p" "$AD/moved-from-0.1")" = "" ]'
out=$(g rollback 2>&1) && rc=0 || rc=$?
check "Rollback (ArenaNet): the game folder back with 0.1's addon files and its own ReShade.ini, 0.1 as it was" \
  eval '[ "$rc" = 0 ] && [ "$(ino "$O1GAME")" = "$O1INO" ] && o1_same && [ "$(st installed game move_game)" = yes/no/01 ]'
out=$(g move-in 2>&1) && rc=0 || rc=$?
check "  Move in: the game folder here again, both inis name only this app's folders" \
  eval '[ "$rc" = 0 ] && [ "$(ino "$GA")" = "$O1INO" ] && [ "$(st game move_game reshade_state)" = yes/here/on ] && ini_clean "$GA/ReShade.ini"'
# a bottle an earlier version made keeps its user's name (the Mac's login there)
mv "$BOTTLE/drive_c/users/crossover" "$BOTTLE/drive_c/users/$(id -un)x"
c=$(play_cmd)
check "a bottle with another user's name: Wine runs as that user" eval 'every_wine_as "$(id -un)x" && [[ "$c" == *Gw2-64.exe* ]]'
sessions_reset
out=$(g uninstall 2>&1) && rc=0 || rc=$?
check "Uninstall with the moved game in the bottle: refused, Rollback named, nothing removed" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error .*only copy. Choose Go back to 0.1.4" && [ "$(ino "$GA")" = "$O1INO" ] && [ "$(st installed)" = yes ]'
mv "$BOTTLE/drive_c/users/$(id -un)x" "$BOTTLE/drive_c/users/crossover"
g rollback >/dev/null 2>&1; g uninstall >/dev/null 2>&1
rm -rf "$AD" "$O1" "$OC"
check "no 0.1 install: status offers no move" [ "$(st old_install move)" = no/no ]
# Uninstall takes a game with the bottle only when no move is recorded: Start fresh's record counts
# as none only as exactly the one line "skipped" (a NUL in it, say, makes it a move's)
GW2_ON_MAC_WATCH_GRACE=0 g install steam >/dev/null 2>&1
# A start of the game that hangs is ended (SIGKILL, reaped) at the time limit before the session's
# lock goes
rm -f "$SANDBOX/wine.delay.pid" && touch "$SANDBOX/wine.delay"
out=$(GW2_ON_MAC_LAUNCH_WAIT=20 g play 2>&1) && rc=0 || rc=$?
DP=$(cat "$SANDBOX/wine.delay.pid" 2>/dev/null || true)
check "Play with a start that hangs: it reached the hang, refused at the limit, that start ended, the session's lock free" \
  eval '[ -n "$DP" ] && [ "$rc" != 0 ] && has <(echo "$out") "^@error Wine didn.t start" && ! kill -0 "$DP" 2>/dev/null && ! "$APP/Contents/Resources/helpers/sessionlock" held "$AD/.session.lock"'
[ -z "$DP" ] || kill -KILL "$DP" 2>/dev/null || true
rm -f "$SANDBOX/wine.delay" "$SANDBOX/wine.delay.pid"
rm -rf "$AG"
mkdir -p "$BOTTLE/drive_c/games" && echo "a game" >"$BOTTLE/drive_c/games/Gw2.dat"
printf 'skipped\0\n' >"$AD/moved-from-0.1"
out=$(g uninstall 2>&1) && rc=0 || rc=$?
check "Uninstall with a record that isn't exactly \"skipped\": the bottle with the game stays" \
  eval '[ "$rc" != 0 ] && [ -f "$BOTTLE/drive_c/games/Gw2.dat" ]'
printf 'skipped\n' >"$AD/moved-from-0.1"
out=$(g uninstall 2>&1) && rc=0 || rc=$?
check "  with exactly \"skipped\": Uninstall removes it, the game with it" eval '[ "$rc" = 0 ] && [ ! -e "$BOTTLE" ]'
rm -rf "$AD"
