# shellcheck shell=bash disable=SC2034,SC2154
# Play with a Steam account, and with ArenaNet's. Slice play, group settings.

section "Play"
GW2W='C:\Program Files (x86)\Steam\steamapps\common\Guild Wars 2\Gw2-64.exe'
: >"$STANDIN_LOG"
out=$(WINE_HEAT_NO_AVX=1 g play 2>&1) && rc=0 || rc=$?
started
check "play exits 0" [ "$rc" = 0 ]
check "the game itself with Steam's sign-in and the launch options, no Windows Steam" \
  eval '[ "$(grep "^wine " "$STANDIN_LOG")" = "wine $GW2W -provider Steam -maploadinfo" ]'
check "  Steam's app id for it, no overlay" \
  eval '[ "$(grep -E "^  (Steam|WINE_MAC_STEAM)" "$STANDIN_LOG" | sort | tr "\n" "|")" = "  SteamAppId=1284210|  SteamGameId=1284210|" ] && ! grep -q STEAM_OVERLAY "$AD/compatdb.rules"'
check "  my gw2steamclient in place, and the registry leads the game to it, with no pid or user made up" \
  eval 'steamclient_is && reg "$REG_STEAM" SteamClientDll64 "$SC_DATA" && ! grep -qiE "^\"(pid|ActiveUser)\"=" "$BOTTLE/user.reg"'
check "  session.env has the sign-in and the build that runs it" \
  eval 'has "$LOGS/session.env" "^SIGN_IN=steam$" && has "$LOGS/session.env" "^BUY_GEMS=off$" && has "$LOGS/session.env" "^LIB_gw2steamclient=mine $MYSC_COMMIT [0-9a-f]\{64\}$"'
check "  with the rules file and Mullion's variables: no options, the cache of a program without a rule, and no other MULLION_ or DXMT_ variable" \
  eval 'grep -qxF "  WINE_COMPATDB_FILE=$AD/compatdb.rules" "$STANDIN_LOG" && [ "$(grep -E "^  (MULLION|DXMT)_" "$STANDIN_LOG" | LC_ALL=C sort -u | tr "\n" "|")" = "  MULLION_DIAG_PATH=$LOGS|  MULLION_LOG_LEVEL=$([ "$(sett debug)" = on ] && echo debug || echo info)|  MULLION_LOG_PATH=$LOGS|  MULLION_SHADER_CACHE_PATH=$MULLION_CACHE/steam|" ]'
check "  the engine's FEX drops inherited WINE_HEAT_NO_AVX even with disableavx in compatdb.local" \
  eval '! grep -q "WINE_HEAT_NO_AVX=" "$STANDIN_LOG" "$LOGS/session.env"'
check "  play wrote compatdb.rules before it: the rules and compatdb.local" eval '[ "$(cat "$AD/compatdb.rules")" = "$(g rules)" ] && grep -q FEX_HOSTFEATURES "$AD/compatdb.rules"'
check "  session.env records the engine, its commits, the settings, the environment and the rules" \
  eval 'has "$LOGS/session.env" "^ENGINE=mach9-v0.8.1$" && has "$LOGS/session.env" "^ENGINE_FEX=" && has "$LOGS/session.env" "^SETTING_hud=off$" && has "$LOGS/session.env" "^WINE_COMPATDB_FILE=" && [ "$(sed -n "s/^RULE=//p" "$LOGS/session.env")" = "$(cat "$AD/compatdb.rules")" ]'
check "  and which Mullion the session loads" \
  eval '[ "$(sed -n "s/^MULLION=//p" "$LOGS/session.env")" = "$(head -1 "$COMP/mullion/VERSION")" ] && has "$LOGS/session.env" "^MULLION_COMMIT=[0-9a-f]\{40\}$"'
# (WINE_HEAT_APFLG when my ntdll.so names it, docs/adr/0039; launcher frames after them, with my
# Mac driver: no row since #446)
apflg_tail=""
! apflg || apflg_tail=";env=WINE_HEAT_APFLG=1"
drv_tail=""
! drv || drv_tail=";env=WINE_MACDRV_SURFACE=copy,skip"
if mine; then
  check "  and which ntdll.so: mine, its commit and the sha256 of the file in the engine; its switches in the game's rule" \
    eval '[ "$(sed -n "s/^LIB_wine=//p" "$LOGS/session.env")" = "ntdll.so mine $MYWINE_COMMIT $(shasum -a 256 "$COMP/ntdll/ntdll.so" | cut -d" " -f1)" ] && grep -q "^RULE=exe=Gw2-64.exe;.*;env=WINE_HEAT_WAKE=one,skip;env=WINE_HEAT_EVPOOL=1$apflg_tail$drv_tail$" "$LOGS/session.env"'
else
  check "  and which ntdll.so: the engine's own, no WINE_HEAT_* in the rules" \
    eval '[ "$(sed -n "s/^LIB_wine=//p" "$LOGS/session.env")" = "ntdll.so engine $ENGINE_WINE $GW2_ON_MAC_ENGINE_NTDLL_SHA256" ] && ! grep -q WINE_HEAT_ "$LOGS/session.env"'
fi
if drv; then
  check "  and which winemac.so: mine, its commit and the sha256 of the file in the engine; launcher frames in the game's rule" \
    eval '[ "$(sed -n "s/^LIB_macdrv=//p" "$LOGS/session.env")" = "winemac.so mine $MYDRV_COMMIT $(shasum -a 256 "$COMP/macdrv/winemac.so" | cut -d" " -f1)" ] && grep -qE "^RULE=exe=Gw2-64.exe;.*;env=WINE_MACDRV_SURFACE=copy,skip(;|$)" "$LOGS/session.env"'
else
  check "  and which winemac.so: the engine's own, no WINE_MACDRV_* in the rules" \
    eval '[ "$(sed -n "s/^LIB_macdrv=//p" "$LOGS/session.env")" = "winemac.so engine $ENGINE_WINE $GW2_ON_MAC_ENGINE_WINEMAC_SHA256" ] && ! grep -q WINE_MACDRV_ "$LOGS/session.env"'
fi
check "  and which FEX: the engine's own (fex=engine, set in Settings)" eval '[ "$(sed -n "s/^LIB_fex=//p" "$LOGS/session.env")" = engine ]'
check "  and Native fullscreen: SETTING_nativefs=off, no nativefs channel in its WINEDEBUG" \
  eval 'has "$LOGS/session.env" "^SETTING_nativefs=off$" && has "$LOGS/session.env" "^WINEDEBUG=" && ! grep -q "^WINEDEBUG=.*nativefs" "$LOGS/session.env"'
check "  and which KosmicKrisp: $(kkb && echo mine || echo "the engine's own"), with its commit and the sha256 of the file in the engine" \
  eval '[ "$(sed -n "s/^LIB_kosmickrisp=//p" "$LOGS/session.env")" = "$(kkb && echo "mine $MYKK_COMMIT" || echo "engine $ENGINE_MESA") $(shasum -a 256 "$KKF" | cut -d" " -f1)" ]'

check "  the watcher puts the registry value back once the session has ended, here to none" \
  eval 'watch_done && noreg "$REG_STEAM" SteamClientDll64 && [ ! -e "$AD/steamclient-was" ]'

section "Play and the window's question to Steam"
# (the session of a Play whose game hasn't shown yet: its watcher alone is what runs, and here it
# waits until it's ended)
WG=$GW2_ON_MAC_WATCH_GRACE; export GW2_ON_MAC_WATCH_GRACE=60
# (a watcher ended by a signal leaves the registry value to the next install lock)
session_over() { watcher_up; kill "$(sess watcher_pid)"; watch_done && g finish >/dev/null 2>&1; }
rm -f "$SANDBOX/probe.args"; : >"$STANDIN_LOG"
g play >/dev/null 2>&1; started; watcher_up
check "Play asks Steam before it starts the game" [ "$(wc -l <"$SANDBOX/probe.args")" -eq 1 ]
check "  and status and steam-status don't while its session is live" \
  eval 'watcher_runs && [ "$(st busy session)" = none/live ] && steam_unasked'
check "  once it is over they ask again" eval 'session_over && steam_asked'
# (between the game's start and the watcher neither shows a session: Play's lock does)
touch "$PAUSE"; rm -f "$PAUSE.at"
GW2_ON_MAC_TEST_PAUSE="$PAUSE" GW2_ON_MAC_TEST_PAUSE_AT=before-watcher "$G" play >/dev/null 2>&1 & pp=$!
wait_at; rm -f "$SANDBOX/probe.args"
g steam-status >"$SANDBOX/steam-status.txt" & qp=$!
sleep 1
check "Play has started the game and has no watcher yet: steam-status waits, and doesn't ask" \
  eval '[ "$(st busy session)" = none/none ] && [ ! -e "$SANDBOX/probe.args" ] && kill -0 $qp'
rm -f "$PAUSE" "$PAUSE.at"; wait $pp; wait $qp
check "  the watcher is there: ok, and still not asked" \
  eval 'has "$SANDBOX/steam-status.txt" "^steam_status=ok$" && [ ! -e "$SANDBOX/probe.args" ]'
session_over
# (the other way round: the window asks first, and its helper takes a while)
printf '#!/bin/bash\ntouch "%s"\nwhile [ -e "%s" ]; do sleep 0.1; done\necho reason=ok\n' "$PAUSE.at" "$PAUSE" >"$SANDBOX/bin/slow-probe"
chmod 755 "$SANDBOX/bin/slow-probe"
touch "$PAUSE"; rm -f "$SANDBOX/probe.args"; : >"$STANDIN_LOG"
GW2_ON_MAC_STEAM_PROBE="$SANDBOX/bin/slow-probe" "$G" steam-status >/dev/null 2>&1 & qp=$!
wait_at
"$G" play >/dev/null 2>&1 & pp=$!
wait_file "$SANDBOX/probe.args"; sleep 5
check "Play while steam-status still asks: the game waits" eval 'kill -0 $pp && ! has "$STANDIN_LOG" "^wine "'
rm -f "$PAUSE" "$PAUSE.at"; wait $qp; wait $pp; rc=$?
started
check "  and starts once it has its answer" eval '[ "$rc" = 0 ] && has "$STANDIN_LOG" "^wine "'
session_over
export GW2_ON_MAC_WATCH_GRACE=$WG

section "Play: how it signs in"
# quick <option...>: a Play whose watcher gives up at its first look
quick() { : >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 "$G" play "$@" 2>&1) && rc=0 || rc=$?; [ "$rc" != 0 ] || started; }
# (a value a Windows Steam wrote before, instead of the empty key the session above left)
sed -i '' '/^\[Software.*ActiveProcess\]/d' "$BOTTLE/user.reg"
printf '\n[Software\\\\Valve\\\\Steam\\\\ActiveProcess] 1700000000\n"ActiveUser"=dword:00000007\n"SteamClientDll64"="C:\\\\Program Files (x86)\\\\Steam\\\\steamclient64.dll"\n"pid"=dword:00000abc\n' >>"$BOTTLE/user.reg"
quick --buy-gems
check "play --buy-gems: Steam's overlay for Gw2-64.exe alone, taken from CefHost.exe" \
  eval '[ "$rc" = 0 ] && [ "$(grep -c "WINE_MAC_STEAM_OVERLAY=1" "$AD/compatdb.rules")" = 1 ] && grep "WINE_MAC_STEAM_OVERLAY=1" "$AD/compatdb.rules" | grep -q "^exe=Gw2-64.exe;" && grep "^exe=CefHost.exe;" "$AD/compatdb.rules" | grep -q "env=WINE_MAC_STEAM_OVERLAY=\(;\|$\)"'
check "  and never in the environment of Wine itself, nor in the settings; session.env says so" \
  eval '! grep -q "^  WINE_MAC_STEAM" "$STANDIN_LOG" && ! grep -qi "overlay\|gems" "$AD/settings.conf" && has "$LOGS/session.env" "^BUY_GEMS=on$"'
check "  a value from before is back after the session, the rest of the key as it was" \
  eval 'watch_done && reg "$REG_STEAM" SteamClientDll64 "C:\\\\Program Files (x86)\\\\Steam\\\\steamclient64.dll" && has "$BOTTLE/user.reg" "^\"pid\"=dword:00000abc$" && has "$BOTTLE/user.reg" "^\"ActiveUser\"=dword:00000007$"'
quick
check "the next Play has no overlay" eval '[ "$rc" = 0 ] && ! grep -q "WINE_MAC_STEAM_OVERLAY=1" "$AD/compatdb.rules" && has "$LOGS/session.env" "^BUY_GEMS=off$" && watch_done'
check "  and a Steam that is ready is never opened" [ ! -e "$SANDBOX/steam.opened" ]
probes "13 steam_not_running" "13 steam_not_running" "13 pipe_failed" "16 not_logged_on" "0 ok"
quick
check "Steam not running: started once, hidden and in the background, then the game once its login has connected" \
  eval '[ "$rc" = 0 ] && [ "$(cat "$SANDBOX/steam.opened")" = "-g -j -a /Applications/Steam.app --args -silent" ] && has <(echo "$out") "^@step Starting Steam" && has "$STANDIN_LOG" "Gw2-64.exe -provider Steam" && watch_done'
# refused <in the error> <times opened>: that Play ended with the error, with nothing started or changed
refused() {
  [ "$rc" != 0 ] && has <(echo "$out") "^@error $1" && ! has "$STANDIN_LOG" "^wine " && [ ! -e "$AD/steamclient-was" ] &&
    [ "$(cat "$SANDBOX/steam.opened" 2>/dev/null | wc -l)" -eq "$2" ]
}
rm -f "$SANDBOX/steam.opened"; probes "13 steam_not_running" "16 not_logged_on"
GW2_ON_MAC_STEAM_GRACE=1 quick
check "  it comes up and nobody signs in: refused after the grace" refused "Nobody is signed in to Steam" 1
rm -f "$SANDBOX/steam.opened"; probe 13 steam_not_running
GW2_ON_MAC_STEAM_WAIT=2 quick
check "  it doesn't come up: refused after the wait" refused "Steam didn.t get ready in time\. Open Steam" 1
rm -f "$SANDBOX/steam.opened"; probe 13 pipe_failed
GW2_ON_MAC_STEAM_WAIT=2 quick
check "  one that runs without taking connections is waited for, not opened again" refused "Steam didn.t get ready in time" 0
rm -f "$SANDBOX/steam.opened"; probes "13 steam_not_running" "17 not_subscribed" "0 ok"
quick
check "  it comes up without the game on the account: refused at once" refused "The account signed in to Steam" 1
# (each would play if it were asked a second time)
rm -f "$SANDBOX/steam.opened"
for k in "10 signature_invalid" "10 library_missing" "10 app_missing_or_not_canonical" "16 not_logged_on" "17 not_subscribed" "12 interface_missing"; do
  probes "$k" "0 ok"
  quick
  check "Steam answers $k: refused at once, and never opened" refused "" 0
done
rm -f "$SANDBOX/probe.args"
g set launchopts "-maploadinfo -provider Portal" >/dev/null
quick --buy-gems
check "-provider Portal in the launch options: ArenaNet's sign-in, Steam not asked, no overlay and no app id" \
  eval '[ "$rc" = 0 ] && [ ! -e "$SANDBOX/probe.args" ] && [ "$(grep "^wine " "$STANDIN_LOG")" = "wine $GW2W -maploadinfo -provider Portal" ] && ! grep -q "^  Steam" "$STANDIN_LOG" && ! grep -q STEAM_OVERLAY=1 "$AD/compatdb.rules" && has <(echo "$out") "^@notice You sign in with ArenaNet" && has "$LOGS/session.env" "^SIGN_IN=arenanet$"'
check "  and the registry value stays the player's" eval 'watch_done && reg "$REG_STEAM" SteamClientDll64 "C:\\\\Program Files (x86)\\\\Steam\\\\steamclient64.dll"'
g set launchopts -maploadinfo >/dev/null
g set account arenanet >/dev/null
quick
check "account=arenanet: the same without the option" \
  eval '[ "$rc" = 0 ] && [ ! -e "$SANDBOX/probe.args" ] && [ "$(grep "^wine " "$STANDIN_LOG")" = "wine $GW2W -maploadinfo" ] && ! grep -q "^  Steam" "$STANDIN_LOG" && watch_done'
check "  only steam and arenanet are accounts" eval '! g set account portal >/dev/null 2>&1 && [ "$(sett account)" = arenanet ]'
g set account steam >/dev/null
probe 0
# (a session killed with its watcher: the next install lock puts the value back)
PAUSED=$(sed -n "s/^\"SteamClientDll64\"=//p" "$BOTTLE/user.reg")
printf '%s\n' "$PAUSED" >"$AD/steamclient-was"
SC_ESC='C:\\\\windows\\\\system32\\\\gw2steamclient.dll'
sed -i '' "s/^\"SteamClientDll64\"=.*/\"SteamClientDll64\"=\"$SC_ESC\"/" "$BOTTLE/user.reg"
g finish >/dev/null 2>&1
check "a value a killed session left behind goes back at the next command that takes the install lock" \
  eval '[ "$(sed -n "s/^\"SteamClientDll64\"=//p" "$BOTTLE/user.reg")" = "$PAUSED" ] && [ ! -e "$AD/steamclient-was" ]'
mv "$COMP/gw2steamclient" "$COMP/gw2steamclient.away"; rm -f "$SC_SO" "$SC_ENG" "$SC_DLL"
quick
check "an app without gw2steamclient: Play with Steam refused" eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error .*isn.t in this build of the app" && ! has "$STANDIN_LOG" "^wine "'
mv "$COMP/gw2steamclient.away" "$COMP/gw2steamclient"
quick
check "  back with it, Play puts its three files in again" eval '[ "$rc" = 0 ] && steamclient_is && watch_done'
rm -f "$SC_ENG"
quick
check "  and the engine's DLL alone, which leads Wine to the .so" eval '[ "$rc" = 0 ] && steamclient_is && watch_done'
# (a folder in its place: the copy lands inside it)
rm -f "$SC_ENG"; mkdir "$SC_ENG"
quick
check "  an engine that doesn't get the DLL: Play with Steam refused" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error .*isn.t in place. Click Repair" && ! has "$STANDIN_LOG" "^wine "'
rm -rf "$SC_ENG"
quick
check "  back in place, Play starts the game" eval '[ "$rc" = 0 ] && steamclient_is && watch_done'
