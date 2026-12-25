# shellcheck shell=bash disable=SC2034,SC2154
# What runs from the engine, and what waits for it. Slice steam, group sessions.

section "Busy checks (a sleeper at the engine's paths)"
# (the window still has the two rows of the Windows Steam: saved, and without a use)
: >"$STANDIN_LOG"; g set steambg off >/dev/null; g set quitsteam off >/dev/null; GW2_ON_MAC_WATCH_GRACE=0 g play >/dev/null 2>&1; started
check "set steambg off and quitsteam off: saved, and Play starts the game alone as before" \
  eval '[ "$(sett steambg quitsteam)" = off/off ] && [ "$(grep -c "^wine " "$STANDIN_LOG")" = 1 ] && has "$STANDIN_LOG" "Gw2-64.exe -provider Steam -maploadinfo$" && watch_done'
g set steambg on >/dev/null; g set quitsteam on >/dev/null
# (with ArenaNet's sign-in, which needs nothing from a Wine that still runs)
g set account arenanet >/dev/null
cp "$SANDBOX/sleeper" "$ENG/bin/leftover"
"$ENG/bin/leftover" 60 & lp=$!
sleep 0.3
check "busy=leftovers with an engine process and no wineserver" [ "$(st busy)" = leftovers ]
check "end-leftovers ends it" sh -c "'$G' end-leftovers | grep -q '@done'"
sleep 0.3
check "  gone" sh -c "! kill -0 $lp 2>/dev/null"
mv "$ENG/bin/wineserver" "$ENG/bin/wineserver.heat" && cp "$SANDBOX/sleeper" "$ENG/bin/wineserver"
"$ENG/bin/wineserver" 60 & sp=$!
sleep 0.3
check "busy=session with the engine's wineserver" [ "$(st busy)" = session ]
check "uninstall refused while it runs" sh -c "! '$G' uninstall >/dev/null 2>&1"
check "repair refused while it runs" sh -c "! '$G' repair >/dev/null 2>&1"
# (a bottle from an earlier 0.2 build: EmulateModeset=Y, and a value of mine for Gw2-64.exe only)
sed -i '' 's/^"EmulateModeset"="N"$/"EmulateModeset"="Y"/' "$BOTTLE/user.reg"
printf '\n[Software\\\\Wine\\\\AppDefaults\\\\Gw2-64.exe\\\\X11 Driver] 1700000000\n"EmulateModeset"="Y"\n' >>"$BOTTLE/user.reg"
check "set retina off while it runs: saved" sh -c "'$G' set retina off | grep -q 'after this session has ended' && [ \"\$('$G' settings | sed -n 's/^retina=//p')\" = off ]"
check "  but the registry waits (Wine reads it at the session's start)" reg "$ALL_MAC" RetinaMode y
check "  and EmulateModeset=Y from an earlier 0.2 build stays until then, as Gw2-64.exe's own does" \
  eval 'reg "$ALL_X11" EmulateModeset Y && reg "$GW2_X11" EmulateModeset Y'
! drv || check "set macdrv engine while it runs: saved, and the file waits (the session's processes have it loaded)" \
  eval '"$G" set macdrv engine | grep -q "after this session has ended" && [ "$(sett macdrv)" = engine ] && winemac_is mine && [ "$(st macdrv_ready)" = switch ]'
check "set rawmouse off while it runs: saved, for the next game start in the same session (the rules are written at each)" \
  eval '[ "$("$G" set rawmouse off)" = "@done rawmouse=off. It takes effect the next time the game starts." ] && [ "$(sett rawmouse)" = off ] && g set rawmouse on >/dev/null'
check "set nativefs on while it runs: refused, the setting and the registry kept" \
  eval '! "$G" set nativefs on >"$SANDBOX/nf.txt" 2>&1 && has "$SANDBOX/nf.txt" "^@error Quit Guild Wars 2 first: Fullscreen in its own Space" && [ "$(sett nativefs)" = off ] && nfreg n'
check "set arcdps on while it runs: refused, nothing placed" eval '! "$G" set arcdps on >"$SANDBOX/arc.txt" 2>&1 && has "$SANDBOX/arc.txt" "Quit Guild Wars 2 first" && [ ! -e "$STEAM/steamapps/common/Guild Wars 2/d3d11.dll" ]'
kill $sp 2>/dev/null || true; wait $sp 2>/dev/null || true
mv -f "$ENG/bin/wineserver.heat" "$ENG/bin/wineserver"
! drv || check "  once it has ended, the switch goes through" eval 'g set macdrv engine >/dev/null && winemac_is engine && g set macdrv mine >/dev/null && winemac_is mine'
: >"$STANDIN_LOG"; GW2_ON_MAC_WATCH_GRACE=0 g play >/dev/null 2>&1; started
check "  the next Play writes EmulateModeset=N" reg "$ALL_X11" EmulateModeset N
check "    and leaves Gw2-64.exe's own Y alone (two values in all)" \
  eval 'reg "$GW2_X11" EmulateModeset Y && [ "$(grep -c "^\"EmulateModeset\"=" "$BOTTLE/user.reg")" = 2 ]'
watch_done
if mine; then
  mv "$ENG/bin/wineserver" "$ENG/bin/wineserver.heat" && cp "$SANDBOX/sleeper" "$ENG/bin/wineserver"
  "$ENG/bin/wineserver" 60 & sp=$!
  sleep 0.3
  check "set wine engine while a session runs: saved, and my ntdll.so stays (every process of the session has it loaded)" \
    eval '"$G" set wine engine | grep -q "after this session has ended" && [ "$(sett wine)" = engine ] && ntdll_is mine && [ "$(st wine_ready)" = switch ] && { ! mmb || { mmdevapi_is mine && [ "$(st mmdevapi_ready)" = switch ]; }; }'
  kill $sp 2>/dev/null || true; wait $sp 2>/dev/null || true
  mv -f "$ENG/bin/wineserver.heat" "$ENG/bin/wineserver"
  : >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1); started
  check "  once it has ended, the next Play puts the engine's own in before Wine starts" \
    eval 'ntdll_is engine && mmdevapi_is engine && has "$LOGS/session.env" "^LIB_wine=ntdll.so engine $ENGINE_WINE " && has "$LOGS/session.env" "^LIB_mmdevapi=mmdevapi.dll engine $ENGINE_WINE $GW2_ON_MAC_ENGINE_MMDEVAPI_SHA256$"'
  watch_done
  g set wine mine >/dev/null
else
  skip "set wine engine while a session runs"
fi
if mmb; then
  mv "$MMDEVF" "$MMDEVF.new"
  mv "$ENG/bin/wineserver" "$ENG/bin/wineserver.heat" && cp "$SANDBOX/sleeper" "$ENG/bin/wineserver"
  "$ENG/bin/wineserver" 60 & sp=$!
  sleep 0.3
  : >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1) && rc=0 || rc=$?
  check "Play while the last session runs with a missing mmdevapi.dll (switch cut short): refused, no Wine started" \
    eval '[ "$rc" != 0 ] && echo "$out" | grep -qxF "@error The engine'\''s mmdevapi.dll is missing, a switch cut short. Wait a few seconds for the last session to end, then click Play again to finish it." && ! has "$STANDIN_LOG" "^wine " && [ "$(st mmdevapi_ready mmdevapi_file)" = switch/none ]'
  kill $sp 2>/dev/null || true; wait $sp 2>/dev/null || true
  mv -f "$ENG/bin/wineserver.heat" "$ENG/bin/wineserver"
  : >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1) && rc=0 || rc=$?; started
  check "  once it has ended, Play puts my mmdevapi.dll back before Wine starts" \
    eval '[ "$rc" = 0 ] && has "$STANDIN_LOG" "^wine " && mmdevapi_is mine && has "$LOGS/session.env" "^LIB_mmdevapi=mmdevapi.dll mine $MYMM_COMMIT "'
  watch_done
fi
if drv; then
  mv "$ENG/bin/wineserver" "$ENG/bin/wineserver.heat" && cp "$SANDBOX/sleeper" "$ENG/bin/wineserver"
  "$ENG/bin/wineserver" 60 & sp=$!
  sleep 0.3
  check "set macdrv engine while a session runs: saved, and my winemac.so stays" \
    eval '"$G" set macdrv engine | grep -q "after this session has ended" && [ "$(sett macdrv)" = engine ] && winemac_is mine && [ "$(st macdrv_ready)" = switch ]'
  kill $sp 2>/dev/null || true; wait $sp 2>/dev/null || true
  mv -f "$ENG/bin/wineserver.heat" "$ENG/bin/wineserver"
  : >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1); started
  check "  once it has ended, the next Play puts the engine's own in before Wine starts" \
    eval 'winemac_is engine && has "$LOGS/session.env" "^LIB_macdrv=winemac.so engine $ENGINE_WINE "'
  watch_done
  g set macdrv mine >/dev/null
else
  skipdrv "set macdrv engine while a session runs"
fi
# An update from 0.2.0 while the last session still runs with the engine's own KosmicKrisp (it crashes the game
# on macOS 26, #339): Play refuses and starts no Wine; once it has ended, Play puts mine in
if kkb; then
  mv -f "$KKF.engine" "$KKF"
  mv "$ENG/bin/wineserver" "$ENG/bin/wineserver.heat" && cp "$SANDBOX/sleeper" "$ENG/bin/wineserver"
  "$ENG/bin/wineserver" 60 & sp=$!
  sleep 0.3
  : >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1) && rc=0 || rc=$?
  check "Play while the last session runs with the engine's own KosmicKrisp: refused, no Wine started" \
    eval '[ "$rc" != 0 ] && echo "$out" | grep -qxF "@error The last session still runs with the engine'"'"'s own KosmicKrisp, which crashes the game on macOS 26. Wait a few seconds for it to end, then click Play again to put mine in." && ! has "$STANDIN_LOG" "^wine " && kk_is engine && [ "$(st kosmickrisp_ready)" = switch ]'
  kill $sp 2>/dev/null || true; wait $sp 2>/dev/null || true
  mv -f "$ENG/bin/wineserver.heat" "$ENG/bin/wineserver"
  : >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1) && rc=0 || rc=$?; started
  check "  once it has ended, the next Play puts mine in before Wine starts" \
    eval '[ "$rc" = 0 ] && has "$STANDIN_LOG" "^wine " && kk_is mine && has "$LOGS/session.env" "^LIB_kosmickrisp=mine $MYKK_COMMIT "'
  watch_done
fi
# A mix of my Mac driver's two files and the engine's own (a switch cut short): Play refuses it
# while the last session runs, finishes the switch once it has ended, and refuses one it can't finish
if drv; then
  mv "$NT/win32u.so" "$NT/win32u.so.engine"
  echo "an earlier build of mine" >"$NT/win32u.so"
  # (the way back to the engine's own, cut after its first rename: the engine's winemac.so, my
  # win32u.so)
  sed -i '' 's/^macdrv=.*/macdrv=engine/' "$AD/settings.conf"
  mv -f "$NT/winemac.so.engine" "$NT/winemac.so"
  mv "$ENG/bin/wineserver" "$ENG/bin/wineserver.heat" && cp "$SANDBOX/sleeper" "$ENG/bin/wineserver"
  "$ENG/bin/wineserver" 60 & sp=$!
  sleep 0.3
  : >"$STANDIN_LOG"; out=$(g play 2>&1) && rc=0 || rc=$?
  check "a mix of my Mac driver's two files while the last session runs: Play refuses, saying how to finish it, and starts nothing" \
    eval '[ "$rc" != 0 ] && echo "$out" | grep -qxF "@error The engine'"'"'s winemac.so and win32u.so are a mix of mine and its own, a switch cut short. Wait a few seconds for the last session to end, then click Play again to finish it." && ! has "$STANDIN_LOG" "^wine " && [ "$(st win32u_file)" = other ]'
  kill $sp 2>/dev/null || true; wait $sp 2>/dev/null || true
  mv -f "$ENG/bin/wineserver.heat" "$ENG/bin/wineserver"
  : >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1); started
  check "  once it has ended, Play finishes the switch to the engine's own pair before Wine starts" \
    eval 'winemac_is engine && win32u_is engine && has "$LOGS/session.env" "^LIB_win32u=win32u.so engine $GW2_ON_MAC_ENGINE_WIN32U_SHA256$" && has "$STANDIN_LOG" "^wine "'
  watch_done
  # An earlier version of the app cut short between its pair's renames: its winemac.so next to the
  # engine's own win32u.so, which nothing can tell from an earlier build without win32u.so. While
  # the last session runs, Play refuses it; once it has ended, Play puts this build's driver in
  sed -i '' 's/^macdrv=.*/macdrv=mine/' "$AD/settings.conf"
  mv "$NT/winemac.so" "$NT/winemac.so.engine" && echo "an earlier build of mine" >"$NT/winemac.so"
  mv "$ENG/bin/wineserver" "$ENG/bin/wineserver.heat" && cp "$SANDBOX/sleeper" "$ENG/bin/wineserver"
  "$ENG/bin/wineserver" 60 & sp=$!
  sleep 0.3
  : >"$STANDIN_LOG"; out=$(g play 2>&1) && rc=0 || rc=$?
  check "an earlier build's winemac.so next to the engine's own win32u.so while the last session runs: macdrv_file=other, Play refuses and starts nothing" \
    eval '[ "$(st macdrv_file macdrv_ready)" = other/switch ] && [ "$rc" != 0 ] && echo "$out" | grep -qxF "@error The engine'"'"'s winemac.so is another build of mine, and nothing proves its win32u.so is that build'"'"'s. Wait a few seconds for the last session to end, then click Play again to put this build'"'"'s in." && ! has "$STANDIN_LOG" "^wine "'
  kill $sp 2>/dev/null || true; wait $sp 2>/dev/null || true
  mv -f "$ENG/bin/wineserver.heat" "$ENG/bin/wineserver"
  : >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1); started
  check "  once it has ended, Play puts this build's driver in before Wine starts" \
    eval 'winemac_is mine && win32u_is engine && has "$STANDIN_LOG" "^wine "'
  watch_done
  g set macdrv engine >/dev/null
  # one it can't finish: my win32u.so over the engine's own, which is nowhere else
  echo "an earlier build of mine" >"$NT/win32u.so"
  : >"$STANDIN_LOG"; out=$(g play 2>&1) && rc=0 || rc=$?
  check "my win32u.so next to the engine's own winemac.so, the engine's win32u.so gone: macdrv_ready=other, Play refuses and starts nothing" \
    eval '[ "$(st macdrv_ready macdrv_file)" = other/mix ] && [ "$rc" != 0 ] && echo "$out" | grep -qxF "@error The engine'"'"'s winemac.so and win32u.so are a mix of mine and its own. Click Repair." && ! has "$STANDIN_LOG" "^wine "'
  out=$(g repair 2>&1) && rc=0 || rc=$?
  check "  repair unpacks the engine again and puts the engine's own pair in, as macdrv=engine asks" \
    eval '[ "$rc" = 0 ] && echo "$out" | grep -q "unpacking the engine again" && winemac_is engine && win32u_is engine && [ "$(st macdrv_ready)" = yes ]'
  watch_done
  g set macdrv mine >/dev/null
else
  skipdrv "a mix of my Mac driver's two files, which Play refuses or finishes"
fi
if fexb; then
  mv "$ENG/bin/wineserver" "$ENG/bin/wineserver.heat" && cp "$SANDBOX/sleeper" "$ENG/bin/wineserver"
  "$ENG/bin/wineserver" 60 & sp=$!
  sleep 0.3
  check "set fex mine while a session runs: saved, and the engine's own FEX stays (the session's processes have it loaded)" \
    eval '"$G" set fex mine | grep -q "after this session has ended" && [ "$(sett fex)" = mine ] && fex_is engine && [ "$(st fex_ready)" = switch ]'
  kill $sp 2>/dev/null || true; wait $sp 2>/dev/null || true
  mv -f "$ENG/bin/wineserver.heat" "$ENG/bin/wineserver"
  : >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1); started
  check "  once it has ended, the next Play puts my FEX in before Wine starts, and says so" \
    eval 'fex_is mine && echo "$out" | grep -q "^FEX: my FEX (jdrly/FEX ${MYFEX_COMMIT:0:11}) is in the engine, the engine.s own kept next to each" && has "$STANDIN_LOG" "^wine "'
  check "  the session's record: LIB_fex=mine, its commit and the sha256 of xtajit64.dll in the engine" \
    eval '[ "$(sed -n "s/^LIB_fex=//p" "$LOGS/session.env")" = "mine $MYFEX_COMMIT $(shasum -a 256 "$COMP/fex/aarch64-windows/libarm64ecfex.dll" | cut -d" " -f1)" ]'
  printf 'info:  Using feature level D3D_FEATURE_LEVEL_11_1\n' >"$LOGS/Gw2-64_d3d11.log"
  out=$("$APP/Contents/Resources/session-report.sh" 2>&1)
  check "  the session report's FEX that ran names my commit, as the record does" \
    has <(echo "$out") "^FEX that ran: my FEX, jdrly/FEX ${MYFEX_COMMIT:0:11} (xtajit64.dll sha256 $(shasum -a 256 "$COMP/fex/aarch64-windows/libarm64ecfex.dll" | cut -c1-12))$"
  rm -f "$LOGS/Gw2-64_d3d11.log"
  watch_done
  # a mix that can't be finished (the engine's own xtajit64.dll gone, mine in its place, the other
  # two the engine's): Play refuses before anything starts
  g set fex engine >/dev/null
  cp "$(fex_src_of aarch64-windows/xtajit64.dll)" "$FW/aarch64-windows/xtajit64.dll"
  : >"$STANDIN_LOG"; out=$(g play 2>&1) && rc=0 || rc=$?
  check "a mix of my FEX and the engine's own with one of its files gone: fex_ready=other, Play refuses and starts nothing" \
    eval '[ "$(st fex_ready fex_file)" = other/mix ] && [ "$rc" != 0 ] && echo "$out" | grep -qxF "@error The engine'"'"'s FEX files are a mix of mine and its own. Click Repair." && ! has "$STANDIN_LOG" "^wine "'
  out=$(g repair 2>&1) && rc=0 || rc=$?
  check "  repair unpacks the engine again and puts the engine's own FEX in, as fex=engine asks" \
    eval '[ "$rc" = 0 ] && echo "$out" | grep -q "unpacking the engine again" && fex_is engine && [ "$(st fex_ready)" = yes ] && [ "$(engine_diff)" = "$SDK_DIFF" ]'
  watch_done
else
  skipfex "set fex mine while a session runs, and a mix Play refuses"
fi
cp "$SANDBOX/sleeper" "$ENG/bin/Gw2-64.exe"
"$ENG/bin/Gw2-64.exe" 60 & gp=$!
sleep 0.3
check "busy=game with a Gw2-64.exe of the engine running, game_pid its pid" eval '[ "$(st busy game_pid)" = "game/$gp" ]'
check "play brings it up instead of starting another" sh -c "'$G' play | grep -q 'already running'"
check "reset-shaders refused while the game runs" sh -c "! '$G' reset-shaders >/dev/null 2>&1"
check "set nativefs on refused while the game runs, the setting kept" eval '! "$G" set nativefs on >/dev/null 2>&1 && [ "$(sett nativefs)" = off ]'
rm -f "$SANDBOX/vmmap.args"
out=$(g vmmap 2>&1)
vf=${out#@done }
check "vmmap while the game runs: one vmmap of the game's pid, into the logs folder" \
  eval '[ "$(cat "$SANDBOX/vmmap.args" 2>/dev/null)" = "$gp" ] && [ "$(dirname "$vf")" = "$LOGS" ] && [ -f "$vf" ] && case "${vf##*/}" in vmmap-*.txt) ;; *) false ;; esac'
check "  its first line: the pid, the seconds since the game started, how long vmmap took" \
  eval 'head -1 "$vf" | grep -qE "^Gw2-64\.exe pid $gp, running [0-9]+ s, vmmap took [0-9.]+ s \(the game stood still for at most that long\)$"'
check "  then the header through the peak, the three rwx/rwx regions, and the summary to its end" \
  eval '[ "$(sed -n 2p "$vf")" = "Process:         Gw2-64.exe [70549]" ] && grep -q "^Physical footprint (peak):  9.0G$" "$vf" &&
    [ "$(grep -c " rwx/rwx " "$vf")" = 3 ] && [ "$(tail -1 "$vf" | cut -c1-30)" = "TOTAL, minus reserved VM space" ]'
check "  and no other region, nor the legend" eval '! grep -qE "(r--|rw-|---)/r|^Idle exit|^==== (regions|Legend)" "$vf"'
cp -p "$LOGS/session.env" "$SANDBOX/session.env.keep"
touch -t 202601010000 "$LOGS/session.env"
[ -f "$LOGS/Gw2-64_d3d11.log" ] || printf 'info:  Using feature level D3D_FEATURE_LEVEL_11_1\n' >"$LOGS/Gw2-64_d3d11.log"
check "  the session report: the footprint, three buffers by size, two discards" \
  has <("$APP/Contents/Resources/session-report.sh" 2>&1) "^vmmap at [0-9.]* min (${vf##*/}): footprint 8.4G, peak 9.0G; code buffers 16M full, 32M full, 64M 25.4M resident; FEX has thrown its code away 2 times$"
rm -f "$vf" "$SANDBOX/vmmap.args"
# (vmmap regions under 16 MB are suspend scratch buffers, not FEX code buffers; code_buffer_moves
# in the pid's request log up to the vmmap's time wins over the buffer count, jdrly/gw2-on-mac#486)
cat >"$LOGS/vmmap-64k.txt" <<'EOF'
Gw2-64.exe pid 18522, running 324 s, vmmap took 2.121 s (the game stood still for at most that long)
Physical footprint:         8.9G
Physical footprint (peak):  10.8G
Untagged                 7feb4c5d0000-7feb4c5e0000 [   64K     0K     0K    16K] rwx/rwx SM=PRV
Untagged                 7febb0000000-7febb0010000 [   64K     0K     0K    16K] rwx/rwx SM=PRV
Untagged                 7febb2ff0000-7febb3000000 [   64K    16K    16K     0K] rwx/rwx SM=PRV
Untagged                 7febb3200000-7febb3210000 [   64K     0K     0K    16K] rwx/rwx SM=PRV
Untagged                 7febb6c60000-7febb6c70000 [   64K     0K     0K    16K] rwx/rwx SM=PRV
Untagged                 7fecb0620000-7fecb0630000 [   64K     0K     0K    16K] rwx/rwx SM=PRV
Untagged                 7fecb0630000-7fecb0640000 [   64K    16K    16K     0K] rwx/rwx SM=PRV
Untagged                 7fef70060000-7fef70070000 [   64K     0K     0K    16K] rwx/rwx SM=PRV
Untagged                 7feff6b40000-7feffeb3f000 [128.0M  52.8M  52.8M  5504K] rwx/rwx SM=PRV
EOF
out=$("$APP/Contents/Resources/session-report.sh" 2>&1)
check "  eight 64K suspend scratch buffers and one 128M buffer: 0 discards, scratch buffers counted separately" \
  has <(echo "$out") "^vmmap at 5\.4 min (vmmap-64k\.txt): footprint 8\.9G, peak 10\.8G; code buffers 128M 52\.8M resident; 8 suspend scratch buffers of 64K; FEX has thrown its code away 0 times$"
printf 'requests thread 063c from 0.0 to 5.0 time 1796561364\nfex jit_ms 1.000 code_buffer_moves 2\n' >"$LOGS/heat-requests-999.log"
out=$("$APP/Contents/Resources/session-report.sh" 2>&1)
check "  a request log for another pid is ignored" \
  has <(echo "$out") "^vmmap at 5\.4 min (vmmap-64k\.txt): footprint 8\.9G, peak 10\.8G; code buffers 128M 52\.8M resident; 8 suspend scratch buffers of 64K; FEX has thrown its code away 0 times$"
rm -f "$LOGS/vmmap-64k.txt" "$LOGS/heat-requests-999.log"
cat >"$LOGS/vmmap-2buf.txt" <<'EOF'
Gw2-64.exe pid 18522, running 324 s, vmmap took 1.500 s (the game stood still for at most that long)
Physical footprint:         8.4G
Physical footprint (peak):  9.0G
Untagged                 7fea91b90000-7fea93b8f000 [ 32.0M  24.8M  24.8M  7392K] rwx/rwx SM=PRV
Untagged                 7feffdb40000-7feffeb3f000 [ 16.0M  9280K  9280K  7100K] rwx/rwx SM=PRV
EOF
out=$("$APP/Contents/Resources/session-report.sh" 2>&1)
check "  a 16M and a 32M buffer with no request log: thrown away once" \
  has <(echo "$out") "^vmmap at 5\.4 min (vmmap-2buf\.txt): footprint 8\.4G, peak 9\.0G; code buffers 16M full, 32M 24\.8M resident; FEX has thrown its code away once$"
printf 'requests thread 063c from 0.0 to 5.0 time 1796561364\nfex jit_ms 1.000 code_buffer_moves 0\nrequests thread 063c from 1195.0 to 1200.0 time 1796562564\nfex jit_ms 1.000 code_buffer_moves 1\n' >"$LOGS/heat-requests-18522.log"
out=$("$APP/Contents/Resources/session-report.sh" 2>&1)
check "  code_buffer_moves 0 before the vmmap (ignoring a later move): 0 times even with two buffers" \
  has <(echo "$out") "^vmmap at 5\.4 min (vmmap-2buf\.txt): footprint 8\.4G, peak 9\.0G; code buffers 16M full, 32M 24\.8M resident; FEX has thrown its code away 0 times$"
printf 'requests thread 063c from 0.0 to 5.0 time 1796561364\nfex jit_ms 1.000 code_buffer_moves 1\nrequests thread 0580 from 0.0 to 5.0 time 1796561364\nfex jit_ms 1.000 code_buffer_moves 1\n' >"$LOGS/heat-requests-18522.log"
out=$("$APP/Contents/Resources/session-report.sh" 2>&1)
check "  two threads each moving once to a new buffer: once, not 2 times" \
  has <(echo "$out") "^vmmap at 5\.4 min (vmmap-2buf\.txt): footprint 8\.4G, peak 9\.0G; code buffers 16M full, 32M 24\.8M resident; FEX has thrown its code away once$"
printf 'requests thread 063c from 5.0 to 10.0 time 1796561369\nfex jit_ms 1.000 code_buffer_moves 1\n' >>"$LOGS/heat-requests-18522.log"
out=$("$APP/Contents/Resources/session-report.sh" 2>&1)
check "  one thread moving twice across blocks: 2 times" \
  has <(echo "$out") "^vmmap at 5\.4 min (vmmap-2buf\.txt): footprint 8\.4G, peak 9\.0G; code buffers 16M full, 32M 24\.8M resident; FEX has thrown its code away 2 times$"
rm -f "$LOGS/vmmap-2buf.txt" "$LOGS/heat-requests-18522.log"
zip=$("$APP/Contents/Resources/collect-logs.sh" "$SANDBOX/zip" 2>>"$SANDBOX/collect.err" | tail -1)
rm -rf "$SANDBOX/unzipped" && mkdir -p "$SANDBOX/unzipped" && (cd "$SANDBOX/unzipped" && unzip -q "$zip")
Z="$SANDBOX/unzipped/$(basename "$zip" .zip)"
check "Collect Logs while the game runs: a vmmap of the game, in the logs folder and in the zip, and its line in the report" \
  eval '[ "$(cat "$SANDBOX/vmmap.args" 2>/dev/null)" = "$gp" ] && vf=$(ls "$LOGS"/vmmap-*.txt) && [ -f "$Z/logs/${vf##*/}" ] &&
    has "$Z/session-report.txt" "^vmmap at .*; FEX has thrown its code away 2 times$"'
rm -f "$LOGS"/vmmap-*.txt "$SANDBOX/vmmap.args"
: >"$SANDBOX/vmmap.hang"
t0=$(date +%s)
out=$(GW2_ON_MAC_VMMAP_TIMEOUT=1 g vmmap 2>&1) && rc=0 || rc=$?
t1=$(date +%s)
vf=$(ls "$LOGS"/vmmap-*.txt 2>/dev/null | head -1)
check "a vmmap that hangs: ended after the deadline, the command fails and the file says why" \
  eval '[ "$rc" != 0 ] && [ $((t1 - t0)) -lt 10 ] && echo "$out" | grep -q "^@error vmmap hadn.t finished after 1 s" &&
    [ "$(sed -n 2p "$vf")" = "vmmap failed: it hadn'"'"'t finished after 1 s, so it was ended" ]'
check "  the hanging stand-in is gone" sh -c "! ps -axww -o args= | grep -q '^sleep 60$'"
rm -f "$LOGS"/vmmap-*.txt "$SANDBOX/vmmap.args" "$SANDBOX/vmmap.hang"
mv -f "$SANDBOX/session.env.keep" "$LOGS/session.env"
kill $gp 2>/dev/null || true; wait $gp 2>/dev/null || true
rm -f "$ENG/bin/Gw2-64.exe"
check "busy=none again" [ "$(st busy)" = none ]
# another app's Guild Wars 2 (0.1.x's, a Mach9.app's): a Gw2-64.exe outside this engine
mkdir -p "$SANDBOX/other" && cp "$SANDBOX/sleeper" "$SANDBOX/other/Gw2-64.exe"
"$SANDBOX/other/Gw2-64.exe" 60 & op=$!
sleep 0.3
: >"$STANDIN_LOG"
out=$(g play 2>&1) && rc=0 || rc=$?
check "a Gw2-64.exe of another app running: play refuses, starts nothing" \
  eval '[ "$rc" != 0 ] && echo "$out" | grep -qxF "@error Guild Wars 2 is running in another app. Quit it first." && [ ! -s "$STANDIN_LOG" ] && [ "$(st busy game_pid)" = none/ ]'
check "  vmmap leaves it alone: it isn't this app's game" \
  eval '[ "$(g vmmap)" = "@done Guild Wars 2 isn'"'"'t running, so there is no vmmap to take." ] && [ ! -e "$SANDBOX/vmmap.args" ] && ! ls "$LOGS" | grep -q "^vmmap-"'
kill $op 2>/dev/null || true; wait $op 2>/dev/null || true
# (a Windows Steam of 0.2.x, open while the app was updated)
cp "$SANDBOX/sleeper" "$ENG/bin/steam.exe"
"$ENG/bin/steam.exe" 60 & op=$!
sleep 0.3
: >"$STANDIN_LOG"
out=$(g play 2>&1) && rc=0 || rc=$?
check "an earlier version's Windows Steam still open: Play refuses, starts nothing and leaves it" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error The Windows Steam of an earlier version is still running" && [ ! -s "$STANDIN_LOG" ] && kill -0 $op && [ "$(st busy)" = steam ]'
kill $op 2>/dev/null || true; wait $op 2>/dev/null || true
rm -f "$ENG/bin/steam.exe"
g set account steam >/dev/null
