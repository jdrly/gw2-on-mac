# shellcheck shell=bash disable=SC2034,SC2154
# Uninstall, the ArenaNet route, a failed first install and Stop waiting. Slice uninstall, group
# addons.

. scripts/sandbox/reshade-fixture.sh
section "Uninstall"
GW2_ON_MAC_WATCH_GRACE=60 "$G" play >/dev/null 2>&1; started; watcher_up
wp=$(sess watcher_pid)
check "a session's watcher waits for the game" kill -0 "$wp"
mkdir -p "$CACHE/downloads" && echo x >"$CACHE/downloads/x"
# (what a staging of the game's own bundle cut short left goes too)
mkdir -p "$IA.new/Contents"; lsr_standin
printf 'future=on\nnot a setting\n' >>"$AD/settings.conf"
out=$(g uninstall 2>&1) && rc=0 || rc=$?
unset GW2_ON_MAC_LSREGISTER
check "uninstall exits 0, with lines in settings.conf this version doesn't know" [ "$rc" = 0 ]
check "the game's own bundle taken out of LaunchServices once, while it was still there, then removed" \
  eval '[ "$(lsr_calls)" = "-u $IA" ] && has "$LSR_LOG.held" "Info.plist.*AppIcon.icns.*Assets.car" && [ ! -e "$IA" ] && [ ! -e "$IA.new" ]'
check "the phases 1-3" [ "$(echo "$out" | grep '^@phase' | tr '\n' ' ')" = "@phase 1 @phase 2 @phase 3 " ]
check "the app's folder holds only the ReShade folder (engine, bottle with the game, settings, the session gone)" [ "$(ad_list)" = ReShade ]
check "  the ReShade folder stays with the player's preset, and uninstall names it" eval 'has "$RSF/Presets/Mine.ini" preset && echo "$out" | grep -qF "your ReShade presets and shaders in $RSF."'
check "  the session's watcher stopped" sh -c "! kill -0 $wp 2>/dev/null"
check "its caches are gone" eval '[ ! -e "$CACHE" ]'
check "the per-user cache folder's dxmt/ stays (another setup's)" other_dxmt_kept
check "the logs stay" [ -f "$LOGS/install.log" ]
check "status: not installed" [ "$(st installed engine_installed engine_sync)" = no/no/ ]
rm -rf "$AD"

section "ArenaNet route"
# (against ArenaNet's real certificates here, not the sandbox's)
SB_CAS=$GW2_ON_MAC_SIGNER_CAS; unset GW2_ON_MAC_SIGNER_CAS
if [ -f "$SIGNED_PE" ]; then
  cp -c "$SIGNED_PE" "$SANDBOX/Gw2Setup-64.exe"
  check "check-setup accepts a file signed by ArenaNet" sh -c "'$G' check-setup '$SANDBOX/Gw2Setup-64.exe' | grep -q '@done Gw2Setup-64.exe · signed by ArenaNet'"
  cp "$SANDBOX/Gw2Setup-64.exe" "$SANDBOX/changed.exe" && printf X | dd of="$SANDBOX/changed.exe" bs=1 seek=5000 conv=notrunc 2>/dev/null
  check "check-setup refuses a changed file" sh -c "'$G' check-setup '$SANDBOX/changed.exe' | grep -q 'changed after it was signed'"
  check "check-setup refuses a non-PE" sh -c "'$G' check-setup '$APP/Contents/Info.plist' | grep -q 'not a Windows program'"
  check "install arenanet with the changed file refused, nothing created" sh -c "! '$G' install arenanet '$SANDBOX/changed.exe' >/dev/null && [ ! -e '$AD/engine' ]"
  check "  and says why" sh -c "'$G' install arenanet '$SANDBOX/changed.exe' | grep -q '@error This file was changed'"
  : >"$STANDIN_LOG"
  out=$(g install arenanet "$SANDBOX/Gw2Setup-64.exe" 2>&1) && rc=0 || rc=$?
  check "install arenanet exits 0" [ "$rc" = 0 ]
  check "route=arenanet, stage=waiting_game" [ "$(st route account stage)" = arenanet/arenanet/waiting_game ]
  check "ArenaNet's installer started in the bottle" has "$STANDIN_LOG" "Gw2Setup-64.exe"
  GD2="$BOTTLE/drive_c/Program Files/Guild Wars 2"
  mkdir -p "$GD2" && echo "stand-in game" >"$GD2/Gw2-64.exe" && mkfile -n 2g "$GD2/Gw2.dat"
  check "game=yes once Gw2.dat has data" [ "$(st game)" = yes ]
  check "finish" sh -c "'$G' finish | grep -q '@done'"
  : >"$STANDIN_LOG"
  g set launchopts -maploadinfo >/dev/null
  g play >/dev/null 2>&1
  started
  check "play starts the game's own launcher with the launch options" has "$STANDIN_LOG" 'wine C:\\Program Files\\Guild Wars 2\\Gw2-64.exe -maploadinfo'
  watch_done
  echo 3b81aac9b93d5652872673b400769ec525f3bc2f1f7e2ec82c9f851d0a0db05d >"$ENG/.gw2om-source"
  check "ArenaNet install with Mach9 0.4.0's engine: installed=yes, engine_installed=old" \
    [ "$(st installed engine_installed route)" = yes/old/arenanet ]
  out=$(g repair 2>&1) && rc=0 || rc=$?
  check "  repair replaces Mach9 0.4.0 on the ArenaNet route" \
    eval '[ "$rc" = 0 ] && [ "$(st installed engine_installed route)" = yes/yes/arenanet ]'
  : >"$STANDIN_LOG"
  GW2_ON_MAC_WATCH_GRACE=0 g play >/dev/null 2>&1
  started
  check "  play runs ArenaNet's launcher on the replaced engine" has "$STANDIN_LOG" 'wine C:\\Program Files\\Guild Wars 2\\Gw2-64.exe -maploadinfo'
  watch_done
  check "uninstall" sh -c "'$G' uninstall | grep -q '@done'"
else
  echo "  skip (no $SIGNED_PE)"
fi
export GW2_ON_MAC_SIGNER_CAS="$SB_CAS"

section "A failed first install leaves nothing behind"
GW2_ON_MAC_ARENANET_URL="https://localhost:$TLS/gone.exe" "$G" install steam >"$SANDBOX/failed.txt" 2>&1 && rc=0 || rc=$?
check "install fails at ArenaNet's download" eval '[ "$rc" != 0 ] && has "$SANDBOX/failed.txt" "@error The download from ArenaNet failed"'
check "the engine, bottle, settings, state and manifest it made are gone" sh -c "[ ! -e '$AD/engine' ] && [ ! -e '$AD/bottle' ] && [ ! -e '$AD/settings.conf' ] && [ ! -e '$AD/state' ] && [ ! -e '$AD/install-manifest.json' ]"
check "no lock left" [ ! -e "$AD/.lock" ]
check "nothing else left in the app's folder, mullion.conf neither" [ -z "$(ad_list)" ]
# a folder or a link where mullion.conf goes: refused before the write, and it stays as it was
mkdir -p "$AD/mullion.conf" && echo mine >"$AD/mullion.conf/sentinel"
out=$(g install steam 2>&1) && rc=0 || rc=$?
check "a folder at mullion.conf: refused, the folder as it was, nothing else left" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error $AD/mullion.conf is a folder or a link" && [ "$(ls -A "$AD/mullion.conf")" = sentinel ] && [ "$(ad_list)" = mullion.conf ]'
rm -rf "$AD/mullion.conf"
ln -s "$SANDBOX/mullion-elsewhere.conf" "$AD/mullion.conf"
out=$(g install steam 2>&1) && rc=0 || rc=$?
check "a link at mullion.conf to nothing: refused, the link as it was, nothing where it leads" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error $AD/mullion.conf is a folder or a link" && [ "$(readlink "$AD/mullion.conf")" = "$SANDBOX/mullion-elsewhere.conf" ] && [ ! -e "$SANDBOX/mullion-elsewhere.conf" ] && [ "$(ad_list)" = mullion.conf ]'
rm -f "$AD/mullion.conf"
# Cancel once the start of ArenaNet's dropped installer wrote the game's rules (phase 4): they go too
RP="$SANDBOX/pause-rules"
touch "$RP"
GW2_ON_MAC_TEST_PAUSE="$RP" GW2_ON_MAC_TEST_PAUSE_AT=rules-written "$GW2OM" install arenanet "$SETUP" >"$SANDBOX/cancelled.txt" 2>&1 & ip=$!
i=0; until [ -e "$RP.at" ] || [ $i -ge 600 ]; do sleep 0.1; i=$((i + 1)); done
at=no; [ ! -e "$RP.at" ] || at=yes
kill -TERM "$ip"; wait "$ip"; rc=$?; rm -f "$RP" "$RP.at"
check "Cancel after the installer's start wrote the rules: the install stops, nothing left, compatdb.rules neither" \
  eval '[ "$at" = yes ] && [ "$rc" != 0 ] && has "$SANDBOX/cancelled.txt" "^@phase 4" && [ -z "$(ad_list)" ]'
# rules that appear once this install has started (another start wrote them): its failure before
# its own launch keeps them
LP="$SANDBOX/pause-lock"
touch "$LP"; rm -f "$CACHE/downloads/Gw2Setup-64.exe"
GW2_ON_MAC_ARENANET_URL="https://localhost:$TLS/gone.exe" GW2_ON_MAC_TEST_PAUSE="$LP" GW2_ON_MAC_TEST_PAUSE_AT=locked g install steam >"$SANDBOX/rules-kept.txt" 2>&1 & lp=$!
i=0; until [ -e "$LP.at" ] || [ $i -ge 100 ]; do sleep 0.1; i=$((i + 1)); done
echo "rules of another start" >"$AD/compatdb.rules"; rm -f "$LP"; wait "$lp"; rc=$?; rm -f "$LP.at"
check "rules written after this install started: its failure at ArenaNet's download keeps them, and only them" \
  eval '[ "$rc" != 0 ] && has "$SANDBOX/rules-kept.txt" "@error The download from ArenaNet failed" && [ "$(cat "$AD/compatdb.rules")" = "rules of another start" ] && [ "$(ad_list)" = compatdb.rules ]'
rm -f "$AD/compatdb.rules"

section "Stop waiting keeps the engine and the bottle"
g install arenanet "$SETUP" >/dev/null 2>&1
check "stop-waiting" sh -c "'$G' stop-waiting | grep -q '@done'"
check "  stage=none, engine and bottle stay" [ "$(st stage installed)" = none/yes ]
g uninstall >/dev/null 2>&1
