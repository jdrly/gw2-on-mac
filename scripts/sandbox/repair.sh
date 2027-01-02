# shellcheck shell=bash disable=SC2034,SC2154
# Repair and Settings › Help. Slice repair, group sessions.

section "Repair and Settings › Help"
sessions_reset
T="$ENG/lib/wine/dxgi/dxmt"
echo "an earlier build" >"$T/aarch64-windows/d3d11.dll"; echo v0.80-500-g0123456 >"$T/.gw2om-dxmt"
check "my DXMT fork in the engine (an earlier version's): graphics=switch, engine_sync=needs_sync" [ "$(st graphics mullion_tree engine_sync)" = switch/old/needs_sync ]
: >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1); started
check "  Play puts Mullion in before Wine starts, and says so" eval 'dxgi_is mullion && echo "$out" | grep -q "^Mullion (.*) draws the game$" && has "$LOGS/session.env" "^MULLION_COMMIT=$(sed -n "s/^commit: //p" "$COMP/mullion/VERSION")$"'
watch_done
echo "something else" >"$T/aarch64-windows/d3d11.dll"
check "graphics=other, engine_sync=needs_repair: a file of this version's Mullion that changed" [ "$(st graphics mullion_tree engine_sync)" = other/other/needs_repair ]
: >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1) && rc=0 || rc=$?
check "  Play refuses, says Repair, starts no Wine and leaves the engine as it is" eval '[ "$rc" != 0 ] && echo "$out" | grep -q "^@error .*Click Repair" && ! grep -q "^wine " "$STANDIN_LOG" && has "$T/aarch64-windows/d3d11.dll" "something else"'
watch_done
replace_during_start() {
  local before owner result
  before=$(wineapp_sums "$ENG")
  : >"$STANDIN_LOG"; touch "$PAUSE"; rm -f "$PAUSE.at"
  GW2_ON_MAC_TEST_PAUSE="$PAUSE" GW2_ON_MAC_TEST_PAUSE_AT=engine-ready "$G" "$1" >"$SANDBOX/replace.txt" 2>&1 & owner=$!
  check "$1 ready to replace the engine holds the session lock" eval 'wait_at && "$LK" held "$AD/.session.lock"'
  server_up
  result=$(CALL_LIMIT=15 GW2_ON_MAC_WATCH_POLL=0 g play 2>&1) && rc=0 || rc=$?
  check "  play during $1 refuses promptly without starting Wine" \
    eval '[ "$rc" = 1 ] && has <(echo "$result") "^@error .*Try" && [ ! -s "$STANDIN_LOG" ]'
  server_down
  rm -f "$PAUSE"; wait "$owner"; rc=$?
  out=$(cat "$SANDBOX/replace.txt")
  check "  $1 finishes, releases both locks and preserves wine.app" \
    eval '[ "$rc" = 0 ] && [ ! -e "$AD/.lock" ] && ! "$LK" held "$AD/.session.lock" && [ -n "$before" ] && [ "$(wineapp_sums "$ENG")" = "$before" ]'
}
replace_during_start repair
check "repair exits 0, unpacking the engine again" eval '[ "$rc" = 0 ] && echo "$out" | grep -q "unpacking the engine again"'
check "graphics=yes and engine_sync=ok after repair, the engine as it ships with Mullion in its tree" eval '[ "$(st graphics engine_sync)" = yes/ok ] && [ "$(engine_diff)" = "$SDK_DIFF" ] && dxgi_is mullion && steamclient_is'
check "  repair says what draws the game" eval 'echo "$out" | grep -q "^@done Repaired: .* The game draws with Mullion ("'
check "  the Retina setting saved during the session is in the registry" reg "$ALL_MAC" RetinaMode n
g set retina on >/dev/null
rm "$T.engine/aarch64-unix/winemetal.so" && echo "something else" >"$T.engine/aarch64-unix/winemetal.so"
check "graphics=other with another winemetal.so in the engine's own tree, which Mullion's is made from" [ "$(st graphics)" = other ]
g repair >/dev/null 2>&1
check "  repair puts both back" eval 'dxgi_is mullion && [ "$(st graphics)" = yes ]'
# An ntdll.so that is neither the engine's own nor mine, and no engine's own next to it
echo "something else" >"$NT/ntdll.so" && rm -f "$NT/ntdll.so.engine"
check "wine_ready=other, engine_sync=ok since Play starts: an ntdll.so that is neither the engine's own nor mine, and none next to it" [ "$(st wine_ready wine_file engine_sync)" = other/other/ok ]
: >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1); started
check "  Play says Repair and leaves it as it is" eval 'echo "$out" | grep -q "^@warn The engine.s ntdll.so is neither its own nor mine. Click Repair." && has "$NT/ntdll.so" "something else"'
watch_done
if mine; then
  out=$(g set wine engine 2>&1)
  check "  set wine says Repair too, and changes nothing" eval 'echo "$out" | grep -q "^@warn .*ntdll.so .*Click Repair" && has "$NT/ntdll.so" "something else"'
  g set wine mine >/dev/null
fi
out=$(g repair 2>&1) && rc=0 || rc=$?
check "  repair unpacks the engine again and puts the ntdll.so Settings asks for in: $MYWINE" \
  eval '[ "$rc" = 0 ] && echo "$out" | grep -q "unpacking the engine again" && ntdll_is $MYWINE && [ "$(st wine_ready)" = yes ] && [ "$(engine_diff)" = "$SDK_DIFF" ]'
check "  and says which ntdll.so, winemac.so and FEX are in the engine" has <(echo "$out") "^@done Repaired: .*, with $([ "$MYWINE" = mine ] && echo "my ntdll.so (jdrly/wine ${MYWINE_COMMIT:0:11})" || echo "the engine's own ntdll.so (athei/wine $ENGINE_WINE)"), with $(drv && echo "my winemac.so (jdrly/wine ${MYDRV_COMMIT:0:11})" || echo "the engine's own winemac.so (athei/wine $ENGINE_WINE)"), and runs on the engine's own FEX (athei/FEX $ENGINE_FEX)\.$"
check "  wine.app untouched" [ "$(wineapp_sums "$ENG")" = "$(wineapp_sums "$S")" ]
# A winemac.so that is neither the engine's own nor mine, and no engine's own next to it
echo "something else" >"$NT/winemac.so" && rm -f "$NT/winemac.so.engine"
check "macdrv_ready=other, engine_sync=needs_repair: a winemac.so that is neither the engine's own nor mine, and none next to it" \
  [ "$(st macdrv_ready macdrv_file engine_sync)" = other/other/needs_repair ]
out=$(g repair 2>&1) && rc=0 || rc=$?
check "  repair unpacks the engine again and puts the winemac.so Settings asks for in: $MYDRV, and the ntdll.so: $MYWINE" \
  eval '[ "$rc" = 0 ] && echo "$out" | grep -q "unpacking the engine again" && winemac_is $MYDRV && ntdll_is $MYWINE && [ "$(st macdrv_ready)" = yes ] && [ "$(engine_diff)" = "$SDK_DIFF" ]'
check "  wine.app untouched" [ "$(wineapp_sums "$ENG")" = "$(wineapp_sums "$S")" ]
# An engine and a settings.conf as 0.3.0-dev.12 to dev.15 left them (docs/adr/0059): my mmdevapi.dll
# with the engine's own next to it, a copy of it cut short, and Blish HUD on
mv "$MMDEVF" "$MMDEVF.engine" && echo "my mmdevapi.dll" >"$MMDEVF" && echo half >"$MMDEVF.new"
echo "blishhud=on" >>"$AD/settings.conf"
out=$(g settings 2>&1) && rc=0 || rc=$?
check "a settings.conf with blishhud=on: read without it, the other settings as they were" \
  eval '[ "$rc" = 0 ] && ! echo "$out" | grep -q -e "^@" -e blishhud && [ "$(sett launchopts nativefs)" = -maploadinfo/off ]'
out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1) && rc=0 || rc=$?; started
check "  Play puts the engine's own mmdevapi.dll back, nothing next to it" \
  eval '[ "$rc" = 0 ] && echo "$out" | grep -qxF "mmdevapi.dll: the engine'"'"'s own is back in place" && [ "$(engine_diff)" = "$SDK_DIFF" ]'
watch_done
check "  the next change writes settings.conf without blishhud" \
  eval 'g set launchopts -maploadinfo >/dev/null && ! grep -q blishhud "$AD/settings.conf"'
printf 'future=on\nfpscap=999\nlauncher=\nnot a setting\n=\n' >>"$AD/settings.conf"
check "keys, values and lines in settings.conf this version doesn't know: status, Play, Repair and Clear shader cache work as before" \
  eval '[ "$(st installed engine_sync)/$(sett fpscap launcher launchopts)" = yes/ok/off/off/-maploadinfo ] && GW2_ON_MAC_WATCH_GRACE=0 g play >/dev/null 2>&1 && started && watch_done && g repair >/dev/null 2>&1 && g reset-shaders >/dev/null 2>&1'
check "  and the next change leaves them out" \
  eval 'g set launchopts -maploadinfo >/dev/null && ! grep -q -e future -e 999 -e "not a setting" "$AD/settings.conf"'
echo "something else" >"$MMDEVF" && echo "not the engine's" >"$MMDEVF.engine"
out=$(g repair 2>&1)
check "  a kept mmdevapi.dll that isn't the engine's own never goes in" \
  eval 'echo "$out" | grep -q "^@warn The engine.s mmdevapi.dll is not its own" && has "$MMDEVF" "something else"'
cp "$S/lib/wine/aarch64-windows/mmdevapi.dll" "$MMDEVF"
check "  one next to the engine's own goes" eval 'g repair >/dev/null 2>&1 && [ "$(engine_diff)" = "$SDK_DIFF" ]'
# My dwrite.dll (#716), in this app or not: a stand-in of its own, so the checks run either way
[ ! -d "$COMP/dwrite" ] || mv "$COMP/dwrite" "$SANDBOX/dwrite.keep"
g repair >/dev/null 2>&1
check "an app without my dwrite.dll: the engine's own in place, nothing next to it" dwrite_is engine
mkdir "$COMP/dwrite" && echo "my dwrite.dll" >"$COMP/dwrite/dwrite.dll"
DW_COMMIT=$(printf '%040d' 7)
printf 'stand-in\ncommit: %s\nengine: stand-in record, sha256 %s\n' "$DW_COMMIT" "$(sed -n 's/^ENGINE_SHA256=\([0-9a-f]*\).*/\1/p' "$GW2OM")" >"$COMP/dwrite/VERSION"
echo half >"$DWF.new"
out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1) && rc=0 || rc=$?; started
check "an app with it: Play puts mine in, the engine's own next to it, and session.env names it" \
  eval '[ "$rc" = 0 ] && dwrite_is mine && [ "$(engine_diff)" = "$SDK_DIFF" ] && echo "$out" | grep -qxF "dwrite.dll: my dwrite.dll (jdrly/wine ${DW_COMMIT:0:11}) is in the engine, the engine'"'"'s own kept next to it as dwrite.dll.engine" && has "$LOGS/session.env" "^LIB_dwrite=mine $DW_COMMIT $(shasum -a 256 "$COMP/dwrite/dwrite.dll" | cut -d" " -f1)$"'
watch_done
echo "a later dwrite.dll of mine" >"$COMP/dwrite/dwrite.dll"
check "  a later build of mine replaces it, the engine's own still next to it" eval 'g repair >/dev/null 2>&1 && dwrite_is mine'
rm "$DWF"
check "  a switch cut short between its renames is finished" eval 'g repair >/dev/null 2>&1 && dwrite_is mine'
mv "$COMP/dwrite" "$SANDBOX/dwrite.mine"
out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1) && rc=0 || rc=$?; started
check "  a later app without it: Play puts the engine's own back, nothing next to it" \
  eval '[ "$rc" = 0 ] && dwrite_is engine && echo "$out" | grep -qxF "dwrite.dll: the engine'"'"'s own dwrite.dll (athei/wine $ENGINE_WINE) is in the engine" && ! grep -q "^LIB_dwrite=" "$LOGS/session.env"'
watch_done
mv "$SANDBOX/dwrite.mine" "$COMP/dwrite"
# What mine never goes over: a file that isn't the engine's own by the pin, and a link. Play starts the
# game as it is, and Repair unpacks the engine again
dwrite_kept_out() { # <what is there> [<its sha256 in session.env: a link is never read>]
  DW_SUM="${2:-}"
  out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1) && rc=0 || rc=$?; started
  check "$1: Play leaves it, puts nothing in and says Repair" \
    eval '[ "$rc" = 0 ] && echo "$out" | grep -qxF "@warn The engine'"'"'s dwrite.dll is neither its own nor mine. Click Repair." && ! same "$COMP/dwrite/dwrite.dll" "$DWF" && has "$LOGS/session.env" "^LIB_dwrite=other  $DW_SUM$" && dwrite_as_left'
  watch_done
  out=$(g repair 2>&1) && rc=0 || rc=$?
  check "  Repair unpacks the engine again and puts mine in, nothing outside the engine touched" \
    eval '[ "$rc" = 0 ] && echo "$out" | grep -q "unpacking the engine again" && dwrite_is mine && [ ! -L "$DWF" ] && [ ! -L "${DWF%/*}" ] && same "$S/lib/wine/aarch64-windows/dwrite.dll" "$OUTSIDE/dwrite.dll" && [ "$(ls "$OUTSIDE")" = dwrite.dll ]'
}
OUTSIDE="$SANDBOX/outside" && mkdir "$OUTSIDE" && cp "$S/lib/wine/aarch64-windows/dwrite.dll" "$OUTSIDE/dwrite.dll"
rm -f "$DWF.engine" && echo "something else" >"$DWF"
dwrite_as_left() { has "$DWF" "something else" && [ ! -e "$DWF.engine" ] && [ ! -e "$DWF.new" ]; }
dwrite_kept_out "a dwrite.dll that isn't the engine's own by its pin" "$(shasum -a 256 "$DWF" | cut -d' ' -f1)"
# (the link's target is the engine's own, byte for byte, so only the link tells)
rm -f "$DWF.engine" "$DWF" && ln -s "$OUTSIDE/dwrite.dll" "$DWF"
dwrite_as_left() { [ "$(readlink "$DWF")" = "$OUTSIDE/dwrite.dll" ] && [ ! -e "$DWF.engine" ] && [ ! -e "$DWF.new" ]; }
dwrite_kept_out "a dwrite.dll that is a link out of the engine"
mv -f "$DWF.engine" "$DWF" && ln -s "$OUTSIDE/new.dll" "$DWF.new"
dwrite_as_left() { [ -L "$DWF.new" ] && [ ! -e "$OUTSIDE/new.dll" ] && [ ! -e "$DWF.engine" ]; }
dwrite_kept_out "a dwrite.dll.new that is a link out of the engine"
mv -f "$DWF.engine" "$DWF" && mkdir "$DWF.new"
dwrite_as_left() { [ -d "$DWF.new" ] && [ ! -e "$DWF.engine" ]; }
dwrite_kept_out "a folder in the place of dwrite.dll.new"
# (the folder itself, with every DLL of the engine: moved out and linked back)
mv -f "$DWF.engine" "$DWF" && mv "${DWF%/*}" "$SANDBOX/dlls-out" && ln -s "$SANDBOX/dlls-out" "${DWF%/*}"
dwrite_as_left() { [ -L "${DWF%/*}" ] && [ ! -e "$SANDBOX/dlls-out/dwrite.dll.engine" ] && [ ! -e "$SANDBOX/dlls-out/dwrite.dll.new" ]; }
dwrite_kept_out "the folder of dwrite.dll linked out of the engine"
rm -rf "$SANDBOX/dlls-out" "$OUTSIDE" "$COMP/dwrite"
[ ! -d "$SANDBOX/dwrite.keep" ] || mv "$SANDBOX/dwrite.keep" "$COMP/dwrite"
g repair >/dev/null 2>&1
check "the game and the settings stay" [ "$(st game)/$(sett launchopts)" = yes/-maploadinfo ]

MF="$AD/install-manifest.json"
watch_done
# the install lock: one left by a process that is gone is taken over by exactly one contender (the
# claim, a kernel lock), and a live owner's lock is never removed by anyone else
( exit 0 ) & dp=$!; wait $dp
mkdir "$AD/.lock" && echo "$dp" >"$AD/.lock/pid"
touch "$PAUSE"; rm -f "$PAUSE.at"
GW2_ON_MAC_TEST_PAUSE="$PAUSE" GW2_ON_MAC_TEST_PAUSE_AT=lock-stale-checked "$G" set launchopts -contenderA >"$SANDBOX/contA.txt" 2>&1 & ca=$!
check "a lock left by a gone process: the first contender has the claim (paused after its check)" eval 'wait_at && "$APP/Contents/Resources/helpers/sessionlock" held "$LOGS/.lock-claim"'
out=$(GW2_ON_MAC_LOCK_WAIT=1 "$G" repair 2>&1) && rc=0 || rc=$?
check "  a second contender is refused meanwhile and leaves the lock alone" eval '[ "$rc" != 0 ] && echo "$out" | grep -q "Another $APP_NAME" && [ "$(cat "$AD/.lock/pid")" = "$dp" ]'
out=$(GW2_ON_MAC_LOCK_WAIT=1 "$G" set launchopts -contenderB 2>&1) && rc=0 || rc=$?
check "  so does a third (a settings change)" eval '[ "$rc" != 0 ] && [ "$(cat "$AD/.lock/pid")" = "$dp" ]'
rm -f "$PAUSE"; wait $ca; rc=$?
check "  the first one takes it over, does its work and removes its own lock" eval '[ "$rc" = 0 ] && [ "$(sett launchopts)" = -contenderA ] && [ ! -e "$AD/.lock" ] && has "$LOGS/install.log" "taking over the install lock"'
"$SANDBOX/sleeper" 30 & lp=$!
mkdir "$AD/.lock" && echo "$lp" >"$AD/.lock/pid"
out=$(g set launchopts -x 2>&1) && rc=0 || rc=$?
check "a live owner's lock: refused, and the lock stays the owner's" eval '[ "$rc" != 0 ] && [ "$(cat "$AD/.lock/pid")" = "$lp" ] && [ "$(sett launchopts)" = -contenderA ]'
kill $lp 2>/dev/null; wait $lp 2>/dev/null; rm -rf "$AD/.lock"
g set launchopts -maploadinfo >/dev/null
# a fresh acquisition can't slip in between a contender's reading of the owner and its check:
# owner A holds the lock; contender B reads A's pid under the claim and pauses; A finishes, but
# unlocking needs the claim too, so A waits; a fresh contender C waits for the claim and is
# refused; B then finds A still running and is refused; A unlocks
P1="$SANDBOX/pauseA" P2="$SANDBOX/pauseB"
touch "$P1" "$P2"; rm -f "$P1.at" "$P2.at"
# (A's pid is the lock's: the app's gw2om.sh itself, not the wrapper)
GW2_ON_MAC_TEST_PAUSE="$P1" GW2_ON_MAC_TEST_PAUSE_AT=locked "$GW2OM" set launchopts -ownerA >"$SANDBOX/ownA.txt" 2>&1 & oa=$!
wait_file "$P1.at"
GW2_ON_MAC_TEST_PAUSE="$P2" GW2_ON_MAC_TEST_PAUSE_AT=lock-owner-read "$G" set launchopts -contenderB >"$SANDBOX/contB.txt" 2>&1 & ob=$!
check "owner A holds the lock; contender B has read A's pid under the claim (paused)" eval 'wait_file "$P2.at" && [ "$(cat "$AD/.lock/pid")" = "$oa" ] && "$APP/Contents/Resources/helpers/sessionlock" held "$LOGS/.lock-claim"'
rm -f "$P1"; sleep 0.5
check "  A, done, waits for the claim to unlock: the lock is still A's" eval 'kill -0 $oa 2>/dev/null && [ "$(cat "$AD/.lock/pid")" = "$oa" ]'
out=$(GW2_ON_MAC_LOCK_WAIT=1 "$G" set launchopts -freshC 2>&1) && rc=0 || rc=$?
check "  a fresh acquisition (C) waits for the claim and is refused: the lock still A's, nothing of C's" eval '[ "$rc" != 0 ] && echo "$out" | grep -q "Another $APP_NAME" && [ "$(cat "$AD/.lock/pid")" = "$oa" ] && [ "$(sett launchopts)" != -freshC ]'
rm -f "$P2"; wait $ob; rb=$?; wait $oa; ra=$?
check "  B, resumed, finds A still there and is refused; A unlocks and ends: its setting, no lock left" eval '[ "$rb" != 0 ] && has "$SANDBOX/contB.txt" "Another $APP_NAME" && [ "$ra" = 0 ] && [ "$(sett launchopts)" = -ownerA ] && [ ! -e "$AD/.lock" ]'
g set launchopts -maploadinfo >/dev/null
# an earlier version's manifest: the next Play brings it to this version, and the interface addon
# too (#415: an update from 0.2.1 brings the import bodies, here with a stand-in addon that has them
# alone at enabled=0, the components archive's back after)
sed -i '' -e 's/"version": "[^"]*"/"version": "0.2.0-dev.0"/' "$MF"
cp "$COMP/ui-scale/version.dll" "$SANDBOX/ui-dll.keep"
printf 'x\0gw2-on-mac ui-scale imports-only\0GW2_UI_SCALE_IMPORTS\0' >"$COMP/ui-scale/version.dll"
upd_addon() { [ "$(sett uiscale imports)" = off/on ] && same "$COMP/ui-scale/version.dll" "$GD/version.dll" && grep -qx enabled=0 "$GD/gw2-ui-scale.ini" && grep -qx imports=1 "$GD/gw2-ui-scale.ini"; }
out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1); started
check "an earlier version's manifest: Play brings it to this version" [ "$(plutil -extract version raw -o - "$MF")" = "$(st version)" ]
check "  the manifest names the engine's build" eval '[ "$(plutil -extract engine raw -o - "$MF")/$(plutil -extract engine_dxmt raw -o - "$MF")" = mach9-v0.8.1/1308b66e930 ]'
check "  the interface addon in the game folder for its import bodies, with the larger interface off" upd_addon
watch_done
for lost in "" "gw2-on-mac ui-scale, an earlier build"; do
  rm -f "$GD/version.dll"; [ -z "$lost" ] || echo "$lost" >"$GD/version.dll"
  out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1); started
  check "  ${lost:-the addon gone from the game folder}: the next Play of the same version puts this app's in" upd_addon
  watch_done
done
echo "another addon" >"$GD/version.dll"
GW2_ON_MAC_WATCH_GRACE=0 g play >/dev/null 2>&1; started
check "  another program's version.dll: Play leaves it" has "$GD/version.dll" "another addon"
watch_done
cp "$SANDBOX/ui-dll.keep" "$COMP/ui-scale/version.dll"
rm -f "$GD/version.dll" "$GD/gw2-ui-scale.ini"
# An update of the app over this install: a clone of it with a later version and other builds of its
# parts, run from its own folder
VA=$(st version) AC=$COMP AO=$GW2OM BR="$SANDBOX/app-b/${APP##*/}/Contents/Resources"
mkdir -p "$SANDBOX/app-b" && cp -Rp "$APP" "$SANDBOX/app-b/"
sed -i '' 's/^version=.*/version=99.0.0/' "$BR/app.properties"
sed -i '' "s/^commit: .*/commit: $(printf 'b%.0s' $(seq 40))/" "$BR/components/mullion/VERSION"
for f in mullion/aarch64-windows/d3d11.dll ntdll/ntdll.so macdrv/winemac.so kosmickrisp/libvulkan_kosmickrisp.dylib gw2steamclient/gw2steamclient.dll gw2steamclient/gw2steamclient.so; do
  [ ! -f "$BR/components/$f" ] || echo "the next version's" >>"$BR/components/$f"
done
engine_sums() { (cd "$ENG" && find . -type f -exec shasum -a 256 {} + | LC_ALL=C sort); }
parts_in() { dxgi_is mullion && ntdll_is $MYWINE && winemac_is $MYDRV && kk_is "$(kkb && echo mine || echo engine)" && steamclient_is; }
cp "$AD/settings.conf" "$SANDBOX/settings.a"; engine_sums >"$SANDBOX/engine.a"
COMP="$BR/components" GW2OM="$BR/gw2om.sh"
check "an update of the app: engine_sync=needs_sync, and status changes nothing" \
  eval '[ "$(st version installed installed_version engine_sync)" = "99.0.0/yes/$VA/needs_sync" ] && ! parts_in && [ "$(engine_sums)" = "$(cat "$SANDBOX/engine.a")" ]'
lock_up
out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1) && rc=0 || rc=$?
check "  a session of the version before holds its lock: the new version's helper sees it, and its Play refuses and changes nothing" \
  eval '"$BR/helpers/sessionlock" held "$AD/.session.lock" && [ "$rc" != 0 ] && echo "$out" | grep -q "^@error " && [ "$(engine_sums)" = "$(cat "$SANDBOX/engine.a")" ]'
lock_down
: >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1) && rc=0 || rc=$?; started
check "  Play puts its parts in by itself and starts the game: engine_sync=ok, the settings as they were" \
  eval '[ "$rc" = 0 ] && parts_in && grep -q "^wine .*Gw2-64.exe" "$STANDIN_LOG" && [ "$(st installed_version engine_sync)" = 99.0.0/ok ] && same "$AD/settings.conf" "$SANDBOX/settings.a"'
watch_done
COMP=$AC GW2OM=$AO
check "  the version before again: needs_sync, and its Play puts its own parts back" \
  eval '[ "$(st engine_sync)" = needs_sync ] && GW2_ON_MAC_WATCH_GRACE=0 g play >/dev/null 2>&1 && started && parts_in && [ "$(st installed_version engine_sync)" = "$VA/ok" ]'
watch_done
rm -rf "$SANDBOX/app-b"
echo "shader" >"$MULLION_CACHE/Gw2-64.exe/shaders.db"
mkdir -p "$CACHE/fork/dxmt/Gw2-64.exe" "$CACHE/dxmt/Gw2-64.exe"
check "reset-shaders empties Mullion's caches, and removes DXMT's of an earlier version" \
  eval 'g reset-shaders | grep -q "@done" && [ -z "$(find "$MULLION_CACHE" -type f)" ] && [ "$(ls "$MULLION_CACHE" | LC_ALL=C sort | tr "\n" "|")" = "CefHost.exe|Gw2-64.exe|steam|" ] && [ ! -e "$CACHE/fork" ] && [ ! -e "$CACHE/dxmt" ]'
check "  and leaves the per-user cache folder's dxmt/ alone" other_dxmt_kept
# The engine's archive from a browser, put into the downloads folder by hand: quarantined, and tar
# copies the attribute onto every file it unpacks; the app takes it off the whole engine
QA="$CACHE/downloads/engine.tar.xz"
xattr -w com.apple.quarantine "0083;6731f0a1;Safari;" "$QA"
mkdir -p "$SANDBOX/tar-check" && tar -xJf "$QA" -C "$SANDBOX/tar-check"
check "a quarantined archive: tar alone copies the attribute onto what it unpacks" sh -c "xattr -r '$SANDBOX/tar-check' | grep -q com.apple.quarantine"
# An app copied out of a DMG downloaded in a browser (a dev build: ad hoc signed, not notarized):
# its components are quarantined too, and Mullion's tree and version.dll are copied from them
qc() { find "$COMP/mullion" -type f; [ ! -d "$COMP/ntdll" ] || find "$COMP/ntdll" -type f; [ ! -d "$COMP/macdrv" ] || find "$COMP/macdrv" -type f; [ ! -d "$COMP/fex" ] || find "$COMP/fex" -type f; echo "$COMP/ui-scale/version.dll"; }
qc | while IFS= read -r f; do xattr -w com.apple.quarantine "0083;6731f0a1;Safari;" "$f"; done
cp -p "$COMP/ui-scale/version.dll" "$SANDBOX/cp-check"
check "quarantined components: cp -p alone copies the attribute" sh -c "xattr '$SANDBOX/cp-check' | grep -q com.apple.quarantine"
replace_during_start reinstall-engine
check "reinstall-engine from it: the verified download, unpacked again" eval '[ "$rc" = 0 ] && echo "$out" | grep -q "^@done" && echo "$out" | grep -q "using the verified download"'
check "  no file of the engine has the quarantine attribute (Mullion's tree, ntdll.so and winemac.so, copied from the components, included)" sh -c "! xattr -r '$ENG' | grep -q com.apple.quarantine"
check "  graphics=yes after it, the engine as it ships with Mullion in its tree, the ntdll.so and winemac.so Settings asks for and the engine's own FEX" \
  eval '[ "$(st graphics)" = yes ] && [ "$(engine_diff)" = "$SDK_DIFF" ] && dxgi_is mullion && ntdll_is $MYWINE && winemac_is $MYDRV && win32u_is engine && fex_is engine && kk_is $(kkb && echo mine || echo engine)'
if fexb; then
  check "  set fex mine from quarantined components: none of FEX's files in the engine has the attribute" \
    eval 'g set fex mine >/dev/null && fex_is mine && ! xattr -r "$FW" | grep -q com.apple.quarantine && g set fex engine >/dev/null && fex_is engine'
fi
check "  wine.app untouched through all of it" [ "$(wineapp_sums "$ENG")" = "$(wineapp_sums "$S")" ]
check "set uiscale on: the game folder's version.dll has no quarantine attribute" eval 'g set uiscale on >/dev/null && [ -f "$GD/version.dll" ] && ! xattr "$GD/version.dll" | grep -q com.apple.quarantine'
g set uiscale off >/dev/null
qc | while IFS= read -r f; do xattr -d com.apple.quarantine "$f"; done
rm -f "$SANDBOX/cp-check"
rm -rf "$SANDBOX/tar-check"
# An engine of another release, as an earlier version of the app left it (docs/adr/0016): its
# record of the archive is Mach9 0.3.1's. It counts as installed, and Play refuses, naming Repair.
# Repair replaces it, but not while the old engine's Wine runs, and a failed download keeps it.
OLD_SHA=90aff9a897ed0ff9aac44d0e06f0aecd3ee985afb38037f3f915451e51fa974e
for legacy in 0.7.0 0.4.0 0.3.1; do
  case "$legacy" in
    0.7.0) echo b161147e6e01605fc6245657f7b8875d249e3a03c0676191186a72c6a51a5fe9 >"$ENG/.gw2om-source"; ltitle="Mach9 0.7.0 · Wine 12.0-rc1" ;;
    0.4.0) echo 3b81aac9b93d5652872673b400769ec525f3bc2f1f7e2ec82c9f851d0a0db05d >"$ENG/.gw2om-source"; ltitle="Mach9 0.4.0 · Wine 11.21" ;;
    0.3.1) echo "$OLD_SHA" >"$ENG/.gw2om-source"; ltitle="Mach9 0.3.1 · Wine 11.21" ;;
  esac
  check "Mach9 $legacy's engine in place: installed=yes, engine_installed=old, engine_sync=needs_sync" [ "$(st installed engine_installed engine_sync)" = yes/old/needs_sync ]
  : >"$STANDIN_LOG"; out=$(g play 2>&1) && rc=0 || rc=$?
  check "  Play refuses, naming both engines and Repair, and starts no Wine" \
    eval '[ "$rc" != 0 ] && echo "$out" | grep -qxF "@error The engine here is $ltitle, and this version of $APP_NAME runs on Mach9 0.8.1 · Wine 12.0-rc2. Click Repair to put it in place." && ! grep -q "^wine " "$STANDIN_LOG"'
done
# Pre-0.8.0 layout (wine.app under lib/wine/aarch64-unix/, no top-level wine.app): status sees
# installed=yes, engine_installed=old and never treats the missing top-level wine.app as unsettled
mv "$ENG" "$SANDBOX/eng-081.keep"
mkdir -p "$ENG/bin" "$ENG/lib/wine/aarch64-unix/wine.app/Contents/MacOS"
printf '#!/bin/bash\n' >"$ENG/lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine"
chmod 755 "$ENG/lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine"
ln -s ../lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine "$ENG/bin/wine"
echo b161147e6e01605fc6245657f7b8875d249e3a03c0676191186a72c6a51a5fe9 >"$ENG/.gw2om-source"
out=$(CALL_LIMIT=15 g status 2>&1) && rc=0 || rc=$?
check "pre-0.8.0 engine layout (Mach9 0.7.0, no top-level wine.app): installed=yes, engine_installed=old, no failed recovery" \
  eval '[ "$rc" = 0 ] && [ "$(kv "$out" installed engine_installed)" = yes/old ] && ! echo "$out" | grep -q "recovery failed"'
rm -rf "$ENG" && mv "$SANDBOX/eng-081.keep" "$ENG"
echo 0000000000000000000000000000000000000000000000000000000000000000 >"$ENG/.gw2om-source"
check "an unknown engine build: installed=yes, engine_installed=other, engine_sync=needs_repair (explicit Repair)" [ "$(st installed engine_installed engine_sync)" = yes/other/needs_repair ]
: >"$STANDIN_LOG"; out=$(g play 2>&1) && rc=0 || rc=$?
check "  Play refuses an unknown engine, naming Repair" \
  eval '[ "$rc" != 0 ] && echo "$out" | grep -qxF "@error The engine here is another build of the engine, and this version of $APP_NAME runs on Mach9 0.8.1 · Wine 12.0-rc2. Click Repair to put it in place." && ! grep -q "^wine " "$STANDIN_LOG"'
rm -f "$ENG/.gw2om-source"
check "missing .gw2om-source: installed=yes, engine_installed=other" [ "$(st installed engine_installed)" = yes/other ]
echo "$OLD_SHA" >"$ENG/.gw2om-source"
server_up
out=$(g repair 2>&1) && rc=0 || rc=$?
check "  repair while the old engine's Wine runs: refused, the old engine kept" \
  eval '[ "$rc" != 0 ] && echo "$out" | grep -q "^@error " && [ "$(cat "$ENG/.gw2om-source")" = "$OLD_SHA" ] && [ "$(st engine_installed)" = old ]'
server_down
cp "$SANDBOX/sleeper" "$ENG/bin/steam.exe"
"$ENG/bin/steam.exe" 60 & sp=$!
sleep 0.3
check "  while 0.2.x's Windows Steam runs on the old engine: installed=yes, engine_installed=old, busy=steam" \
  [ "$(st installed engine_installed busy)" = yes/old/steam ]
out=$(g repair 2>&1) && rc=0 || rc=$?
check "  repair while 0.2.x's Windows Steam runs: refused naming it, the old engine kept" \
  eval '[ "$rc" != 0 ] && echo "$out" | grep -q "^@error The Windows Steam of an earlier version is still running" && [ "$(cat "$ENG/.gw2om-source")" = "$OLD_SHA" ] && [ "$(st engine_installed)" = old ]'
kill $sp 2>/dev/null || true; wait $sp 2>/dev/null || true
rm -f "$ENG/bin/steam.exe"
out=$(GW2_ON_MAC_ENGINE_URL="file://$SANDBOX/missing.tar.xz" g repair 2>&1) && rc=0 || rc=$?
check "  repair with a failed download: the old engine kept, and the error says so" \
  eval '[ "$rc" != 0 ] && echo "$out" | grep -q "^@error The download of the Wine engine.* The engine here, Mach9 0.3.1 · Wine 11.21, stays in place. Click Repair to try again.$" && [ "$(cat "$ENG/.gw2om-source")" = "$OLD_SHA" ] && [ -x "$ENG/bin/wine" ] && [ ! -e "$ENG.new" ]'
echo keep >"$AD/notes.new"
sed -i '' "s/$GW2_ON_MAC_ENGINE_SHA256/$OLD_SHA/g" "$MF"
old_intact() {
  [ "$(cat "$ENG/.gw2om-source")" = "$OLD_SHA" ] && [ -x "$ENG/bin/wine" ] &&
    [ "$(plutil -extract engine_sha256 raw -o - "$MF")" = "$OLD_SHA" ] && has "$AD/notes.new" keep && [ ! -e "$AD/.engine-swap" ]
}
out=$(GW2_ON_MAC_ENGINE_CHECKS=1 g repair 2>&1) && rc=0 || rc=$?
check "  failed verification keeps the old engine, manifest and notes" eval '[ "$rc" != 0 ] && has <(echo "$out") "does not match the expected build" && old_intact'
echo broken >"$CACHE/downloads/broken.tar.xz"
out=$(GW2_ON_MAC_ENGINE_URL=file:///broken.tar.xz GW2_ON_MAC_ENGINE_SHA256=$(shasum -a 256 "$CACHE/downloads/broken.tar.xz" | cut -d' ' -f1) g repair 2>&1) && rc=0 || rc=$?
check "  failed unpack keeps them too" eval '[ "$rc" != 0 ] && has <(echo "$out") "could not be unpacked" && old_intact'
rm -f "$CACHE/downloads/broken.tar.xz"
cut_repair() {
  local pid
  touch "$PAUSE"; rm -f "$PAUSE.at"
  GW2_ON_MAC_TEST_PAUSE="$PAUSE" GW2_ON_MAC_TEST_PAUSE_AT="$1" "$GW2OM" repair >"$SANDBOX/swap.txt" 2>&1 & pid=$!
  check "  Repair reaches $1 under the session lock" eval 'wait_at && "$LK" held "$AD/.session.lock"'
  kill -KILL "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; rm -f "$PAUSE" "$PAUSE.at"
}
cut_repair engine-aside
check "  killed between renames, status restores the old engine" eval '[ ! -e "$ENG" ] && [ "$(st installed engine_installed)" = yes/old ] && old_intact'
cut_repair engine-in-place
new_intact() {
  [ "$(cat "$ENG/.gw2om-source")" = "$GW2_ON_MAC_ENGINE_SHA256" ] && [ -x "$ENG/bin/wine" ] &&
    [ "$(plutil -extract engine_sha256 raw -o - "$MF")" = "$GW2_ON_MAC_ENGINE_SHA256" ] && has "$AD/notes.new" keep && [ ! -e "$AD/.engine-swap" ]
}
check "  killed after the second rename, status commits the matching manifest" \
  eval '[ -x "$ENG/bin/wine" ] && [ "$(plutil -extract engine_sha256 raw -o - "$MF")" = "$OLD_SHA" ] && [ "$(st installed engine_installed)" = yes/yes ] && new_intact'
echo "$OLD_SHA" >"$ENG/.gw2om-source"
sed -i '' "s/$GW2_ON_MAC_ENGINE_SHA256/$OLD_SHA/g" "$MF"
mv "$AD/mullion.conf" "$SANDBOX/saved.conf"; mkdir "$AD/mullion.conf"
out=$(g repair 2>&1) && rc=0 || rc=$?
rmdir "$AD/mullion.conf"; mv "$SANDBOX/saved.conf" "$AD/mullion.conf"
check "  a bottle settings failure after replacement keeps the new engine and matching manifest" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "mullion.conf is a folder" && new_intact'
rm -f "$AD/notes.new"
echo "stale old engine rule" >"$AD/compatdb.rules"
echo "$OLD_SHA" >"$ENG/.gw2om-source"
out=$(g repair 2>&1) && rc=0 || rc=$?
check "  repair once nothing runs: this app's engine replaces it, with my files and rules in it, saying so" \
  eval '[ "$rc" = 0 ] && echo "$out" | grep -qxF "The engine here is Mach9 0.3.1 · Wine 11.21; Mach9 0.8.1 · Wine 12.0-rc2 replaces it" && [ "$(st installed engine_installed)" = yes/yes ] && [ "$(engine_diff)" = "$SDK_DIFF" ] && dxgi_is mullion && ntdll_is $MYWINE && winemac_is $MYDRV && [ "$(cat "$AD/compatdb.rules")" = "$(g rules)" ]'
mkdir "$AD/.lock"
check "a second operation is refused while one runs (lock)" sh -c "'$G' repair 2>&1 | grep -q 'Another $APP_NAME'"
rmdir "$AD/.lock"
GW2_ON_MAC_ENGINE_CHECKS=1 "$G" play >"$SANDBOX/realwine.txt" 2>&1 || true
check "the real engine's Wine never runs in a sandbox" has "$SANDBOX/realwine.txt" "Refusing to run the real Wine"
