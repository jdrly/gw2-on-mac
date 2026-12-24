# shellcheck shell=bash disable=SC2034,SC2154
# Blish HUD: On, Off, the native fullscreen guard and the session. Slice blishhud, group addons.

section "Blish HUD in the bottle (set blishhud, docs/adr/0051)"
# shellcheck source=scripts/sandbox/blishhud-fixture.sh
. scripts/sandbox/blishhud-fixture.sh
sessions_reset
BHDATA="$BOTTLE/drive_c/users/$BUSER/Documents/Guild Wars 2/addons/blishhud"
mkdir -p "$BHDATA" && echo '{"keys":1}' >"$BHDATA/settings.json"
bh_none() { [ ! -e "$BH" ] && [ -z "$(find "$BOTTLE/drive_c" -maxdepth 1 -name '.Blish*')" ] && [ ! -e "$CACHE/downloads/blishhud" ]; }
game_files() { (cd "$GD" && find . -type f | LC_ALL=C sort); }
game_files >"$SANDBOX/game-files.txt"
check "off by default, 1.3.2 on offer, Native fullscreen free" \
  eval 'SET_OUT=$(g settings); [ "$(kv "$SET_OUT" blishhud blishhud_state blishhud_version nativefs_state)" = off/off/1.3.2/ok ]'
: >"$STANDIN_LOG"
out=$(GW2_ON_MAC_BLISHHUD_SHA256=0000 "$G" set blishhud on 2>&1) && rc=0 || rc=$?
check "another file than the pinned zip: refused, Wine never starts, nothing left" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error The download of Blish HUD is not the file" && ! has "$STANDIN_LOG" "^wine " && bh_none && [ "$(sett blishhud)" = off ]'
touch "$SANDBOX/msiexec.fail"
out=$(g set blishhud on 2>&1) && rc=0 || rc=$?
rm -f "$SANDBOX/msiexec.fail"
check "Wine Mono's installer fails: refused, nothing left, the setting off" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error Wine Mono.s installer failed" && bh_none && [ "$(sett blishhud)" = off ]'
touch "$SANDBOX/msiexec.foreign"
out=$(g set blishhud on 2>&1) && rc=0 || rc=$?
rm -f "$SANDBOX/msiexec.foreign"
check "one the player puts there during the download: refused, nothing moved into it, the setting off" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error The bottle has a Blish HUD that" && [ -d "$BH" ] && [ -z "$(ls -A "$BH")" ] && [ "$(sett blishhud blishhud_state)" = off/foreign ]'
rm -rf "$BH" "$MONO"
g set nativefs on >/dev/null
: >"$STANDIN_LOG"
out=$(g set blishhud on 2>&1) && rc=0 || rc=$?
check "set blishhud on: the zip's files in C:\\Blish HUD with the app's record, no download left" \
  eval '[ "$rc" = 0 ] && diff -r -x .gw2om-blishhud "$BHF/in" "$BH" >/dev/null && [ "$(cat "$BH/.gw2om-blishhud")" = 1.3.2 ] && [ "$(st blishhud blishhud_state)" = on/on ] && [ ! -e "$CACHE/downloads/blishhud" ]'
check "  Wine Mono through the engine's msiexec, silently, as the bottle's user" \
  eval '[ -d "$MONO" ] && grep -q "^wine msiexec /i Z:.*wine-mono-11.3.0-x86.msi /qn$" "$STANDIN_LOG" && every_wine_as "$BUSER"'
check "  nothing in the game folder" eval 'game_files | cmp -s - "$SANDBOX/game-files.txt"'
check "  Native fullscreen went off with it, in the registry too, and it says so" \
  eval '[ "$(sett nativefs)" = off ] && nfreg n && has <(echo "$out") "^@done .*Native fullscreen is off now"'
check "  its window floats above the game's: WindowsFloatWhenInactive=all for Blish HUD.exe" reg "$BH_MAC" WindowsFloatWhenInactive all
out=$(g set nativefs on 2>&1) && rc=0 || rc=$?
check "  set nativefs on: refused with the reason the window shows, nothing changed" \
  eval '[ "$rc" != 0 ] && [ "off:${out#@error }" = "$(sett nativefs_state)" ] && has <(echo "$out") "Turn Blish HUD off first" && [ "$(sett nativefs)" = off ] && nfreg n'
: >"$STANDIN_LOG"
out=$(GW2_ON_MAC_BLISHHUD_URL="file://$BHF/none" GW2_ON_MAC_MONO_URL="file://$BHF/none" "$G" set blishhud on 2>&1) && rc=0 || rc=$?
check "  on again: no download, no Wine" eval '[ "$rc" = 0 ] && ! has "$STANDIN_LOG" "^wine "'
rm -rf "$BH" "$MONO"
g repair >/dev/null 2>&1
check "Repair puts both back" eval '[ -d "$MONO" ] && [ "$(st blishhud_state)" = on ]'

section "Blish HUD in a session (the watcher)"
# stand-in Steam and game as in the watch area, and a login Steam remembers, so Steam quits at the end
BHSTEAM="$SANDBOX/steam.pid"
cp "$SANDBOX/sleeper" "$ENG/bin/steam.exe" && cp "$SANDBOX/sleeper" "$ENG/bin/Gw2-64.exe" && cp "$SANDBOX/sleeper" "$ENG/bin/Blish HUD.exe"
cp "$STEAM/config/loginusers.vdf" "$SANDBOX/loginusers.blish" 2>/dev/null
printf '"users"\n{\n\t"76561198000000042"\n\t{\n\t\t"AccountName"\t\t"zz_acct_name"\n\t\t"RememberPassword"\t\t"1"\n\t\t"MostRecent"\t\t"1"\n\t}\n}\n' >"$STEAM/config/loginusers.vdf"
bh_up() { kill -0 "$(cat "$SANDBOX/blish.pid" 2>/dev/null)" 2>/dev/null; }
bh_wait() { local i=0; until bh_up || [ $i -ge 50 ]; do sleep 0.1; i=$((i + 1)); done; bh_up; }
bh_gone() { local i=0; while bh_up && [ $i -lt 200 ]; do sleep 0.1; i=$((i + 1)); done; ! bh_up; }
bh_game_up() { ( "$ENG/bin/Gw2-64.exe" 120 & echo $! >"$SANDBOX/game.pid" ); }
bh_game_down() { kill "$(cat "$SANDBOX/game.pid")" 2>/dev/null; }
bh_play() { : >"$STANDIN_LOG"; g play >/dev/null 2>&1; started; watcher_up; ( "$ENG/bin/steam.exe" 120 & echo $! >"$BHSTEAM" ); sleep 1; }
# (order <pattern> <pattern>: the stand-in's log has the first before the second)
order() { awk -v a="$1" -v b="$2" '$0 ~ a && !x { x = NR } $0 ~ b && !y { y = NR } END { exit !(x && y && x < y) }' "$STANDIN_LOG"; }
# (bh_env: what Blish HUD's start had in its environment, by the stand-in's log)
bh_env() { awk '/^wine / { p = $0 ~ /Blish HUD.exe$/ } p && /^  / { sub(/^  /, ""); print }' "$STANDIN_LOG" | grep -v ^WINEDEBUG= | tr '\n' '|'; }
bh_play
check "Steam runs, the game not yet: no Blish HUD" eval '[ "$(sess stage)" = waiting_game ] && ! has "$STANDIN_LOG" "^wine .*Blish HUD"'
bh_game_up
check "the game starts: Blish HUD starts after it" eval 'wait_stage playing && bh_wait && grep -qxF "wine C:\\Blish HUD\\Blish HUD.exe" "$STANDIN_LOG"'
check "  with its own environment alone: DXMT's logs and cache, the transparent layer, its rule, none of the game's switches" \
  eval '[ "$(bh_env)" = "DXMT_CACHE_DIR=$CACHE/fork|DXMT_LAYER_ALPHA=1|DXMT_LOG_PATH=$LOGS|USER=$BUSER|WINEMSYNC=1|WINEPREFIX=$BOTTLE|WINE_COMPATDB=$(cat scripts/compatdb-check/rules/blishhud.rules)|" ]'
check "  the game's rules and environment know nothing of it" eval '! { g rules; g env; } | grep -q -e "Blish HUD" -e DXMT_LAYER_ALPHA'
out=$(g set blishhud off 2>&1) && rc=0 || rc=$?
check "  set blishhud off meanwhile: refused" eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error Quit Guild Wars 2 and Steam first" && [ "$(sett blishhud)" = on ]'
bh_game_down
check "the game quits: Blish HUD is asked to close" eval 'wait_stage grace && bh_gone && has "$STANDIN_LOG" "^wine taskkill /IM Blish HUD.exe$"'
# (Mullion's mark on the engine's DXMT tree, for this start alone)
BHM="$ENG/lib/wine/dxgi/dxmt/.gw2om-dxmt"
cp "$BHM" "$SANDBOX/blish.mark" && echo "Mullion stand-in" >"$BHM"
: >"$STANDIN_LOG"
bh_game_up
check "  the game again within the grace: Blish HUD again" eval 'wait_stage playing && bh_wait'
check "  and with Mullion in the engine: Mullion's logs, dumps and a cache of its own, no DXMT_ variable" \
  eval '[ "$(bh_env)" = "MULLION_DIAG_PATH=$LOGS|MULLION_LOG_PATH=$LOGS|MULLION_SHADER_CACHE_PATH=$CACHE/mullion/Blish HUD.exe|USER=$BUSER|WINEMSYNC=1|WINEPREFIX=$BOTTLE|WINE_COMPATDB=exe=Blish HUD.exe;dxgi=dxmt;emulate_modeset=false|" ]'
mv "$SANDBOX/blish.mark" "$BHM"
touch "$SANDBOX/blish.stubborn"
bh_game_down
check "  one that doesn't close is ended, and then Steam is asked to quit" \
  eval 'bh_gone && watch_done && [ "$(sess result)" = quit ] && has "$LOGS/install.log" "session: Blish HUD didn.t close; ending it" && order "^wine taskkill" "steam.exe -shutdown"'
rm -f "$SANDBOX/blish.stubborn"
sessions_reset
( "$ENG/bin/Blish HUD.exe" 60 & echo $! >"$SANDBOX/blish.pid" ); sleep 0.3
out=$(g uninstall 2>&1) && rc=0 || rc=$?
check "Blish HUD left alone in the bottle: status says so, and Uninstall waits for it" \
  eval '[ "$(st busy busy_detail)" = "blishhud/Blish HUD.exe" ] && [ "$rc" != 0 ] && has <(echo "$out") "^@error Blish HUD is running"'
sessions_reset

section "Blish HUD off, and one the app didn't place"
mkdir "$BH/Settings"
out=$(g set blishhud off 2>&1) && rc=0 || rc=$?
check "the player's settings in its own folder (portable): off refused, all of it stays" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error Blish HUD keeps your settings" && [ "$(st blishhud blishhud_state)" = on/on ] && [ -d "$BH/Settings" ]'
rmdir "$BH/Settings"
out=$(g set blishhud off 2>&1) && rc=0 || rc=$?
check "set blishhud off: its folder goes, its settings in Documents stay, Native fullscreen is free again" \
  eval '[ "$rc" = 0 ] && bh_none && has "$BHDATA/settings.json" keys && [ "$(sett blishhud blishhud_state nativefs_state)" = off/off/ok ]'
mkdir -p "$BH" && echo "mine" >"$BH/Blish HUD.exe"
out=$(g set blishhud on 2>&1) && rc=0 || rc=$?
check "a Blish HUD the app didn't place: foreign, on refused" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error The bottle has a Blish HUD that" && [ "$(sett blishhud blishhud_state)" = off/foreign ]'
out=$(g set blishhud off 2>&1) && rc=0 || rc=$?
check "  off leaves it" eval '[ "$rc" = 0 ] && [ "$(cat "$BH/Blish HUD.exe")" = mine ]'
rm -rf "$BH" "$MONO" "$ENG/bin/steam.exe" "$ENG/bin/Gw2-64.exe" "$ENG/bin/Blish HUD.exe" "$BOTTLE/drive_c/users/$BUSER/Documents/Guild Wars 2"
rm -f "$STEAM/config/loginusers.vdf"; [ ! -f "$SANDBOX/loginusers.blish" ] || mv "$SANDBOX/loginusers.blish" "$STEAM/config/loginusers.vdf"
