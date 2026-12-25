# shellcheck shell=bash disable=SC2034,SC2154
# watch-session: Steam quits after the game. Slice watch, group sessions.

section "Steam quits after the game (watch-session)"
# stand-in Steam and game: sleepers at the engine's paths (proc_list: steam, game), started apart
# from this shell (launchd reaps them), the Steam's pid in steam.pid for the stand-in wine
SP="$SANDBOX/steam.pid"
cp "$SANDBOX/sleeper" "$ENG/bin/steam.exe" && cp "$SANDBOX/sleeper" "$ENG/bin/Gw2-64.exe"
steam_up() { ( "$ENG/bin/steam.exe" 120 & echo $! >"$SP" ); sleep 0.2; }
steam_runs() { kill -0 "$(cat "$SP")" 2>/dev/null; }
steam_down() { kill "$(cat "$SP")" 2>/dev/null; rm -f "$SP"; sleep 0.2; }
game_up() { ( "$ENG/bin/Gw2-64.exe" 120 & echo $! >"$SANDBOX/game.pid" ); }
game_down() { kill "$(cat "$SANDBOX/game.pid")" 2>/dev/null; }
# a session: the game starts, runs, quits (it is ended even when the watcher doesn't see it)
game_session() { local r=0; game_up; wait_stage playing || r=1; game_down; [ $r = 0 ] && wait_stage grace; }
splay() { : >"$STANDIN_LOG"; g play >/dev/null 2>&1; started; watcher_up; }
sessions_reset
check "the Steam in the background is on, with a remembered login" [ "$(sett steambg steam_login quitsteam)" = on/yes/on ]

splay; steam_up
check "Play starts Steam in the background: session started_steam=yes steam_window=hidden quit_steam=yes" [ "$(sess route)/$(sess started_steam)/$(sess steam_window)/$(sess quit_steam)" = steam/yes/hidden/yes ]
check "  stage=waiting_game, the watcher's pid" eval '[ "$(sess stage)" = waiting_game ] && kill -0 "$(sess watcher_pid)"'
check "  stage=playing once Gw2-64.exe runs, grace once it quits" game_session
check "  the watcher ends with result=quit" eval 'watch_done && [ "$(sess result)" = quit ]'
check "  steam.exe -shutdown through the engine's Wine, in the bottle" eval 'has "$STANDIN_LOG" "^wine C:.*steam.exe -shutdown" && has "$STANDIN_LOG" "WINEPREFIX=$BOTTLE"'
check "  Steam is gone, with no wineserver -k" eval '! steam_runs && ! has "$STANDIN_LOG" "wineserver -k"'
check "  the timestamps" eval '[ -n "$(sess started)" ] && [ -n "$(sess game_started)" ] && [ -n "$(sess game_ended)" ] && [ -n "$(sess updated)" ]'
check "  install.log: the session under ---- session" eval 'has "$LOGS/install.log" " ---- session " && has "$LOGS/install.log" "session: Steam quit"'

splay; steam_up
game_session
game_up
check "a new Gw2-64.exe within the grace: playing again" wait_stage playing
check "  Steam still runs, no -shutdown yet" eval 'steam_runs && ! has "$STANDIN_LOG" "steam.exe -shutdown"'
game_down
check "  then it quits for good: Steam quits" eval 'watch_done && [ "$(sess result)" = quit ] && ! steam_runs'

steam_up; splay
check "Steam already running before Play: started_steam=no quit_steam=no" [ "$(sess started_steam)/$(sess quit_steam)" = no/no ]
game_session
check "  after the game: Steam left running, no -shutdown" eval 'watch_done && [ "$(sess result)" = left_running ] && steam_runs && ! has "$STANDIN_LOG" "steam.exe -shutdown"'
check "  and the log says why" has "$LOGS/install.log" "Steam stays open: Steam already ran before Play"
steam_down

g set quitsteam off >/dev/null
splay; steam_up
check "Quit Steam when the game quits off: quit_steam=no" [ "$(sess started_steam)/$(sess quit_steam)" = yes/no ]
game_session
check "  Steam left running" eval 'watch_done && [ "$(sess result)" = left_running ] && steam_runs && ! has "$STANDIN_LOG" "steam.exe -shutdown"'
steam_down
g set quitsteam on >/dev/null

g set steambg off >/dev/null
splay; steam_up
check "Steam's window shown (background off): steam_window=shown quit_steam=no" [ "$(sess steam_window)/$(sess quit_steam)" = shown/no ]
game_session
check "  Steam left running" eval 'watch_done && [ "$(sess result)" = left_running ] && steam_runs && ! has "$STANDIN_LOG" "steam.exe -shutdown"'
steam_down
g set steambg on >/dev/null

: >"$STANDIN_LOG"; GW2_ON_MAC_WATCH_TIMEOUT=2 "$G" play >/dev/null 2>&1; started; steam_up
check "Guild Wars 2 never appears (timeout): Steam left running" eval 'watch_done && [ "$(sess result)" = timeout ] && steam_runs && ! has "$STANDIN_LOG" "steam.exe -shutdown"'
check "  and the log says so" has "$LOGS/install.log" "Guild Wars 2 did not start within"
steam_down
splay
check "Steam never comes (closed before the game): result=steam_gone" eval 'watch_done && [ "$(sess result)" = steam_gone ]'

splay; steam_up
wp=$(sess watcher_pid)
splay
check "a second Play joins the session and keeps its watcher" [ "$(sess watcher_pid)/$(sess started_steam)/$(sess quit_steam)/$(sess replay)" = "$wp/yes/yes/1" ]
# (the watcher's own subshells carry its command line: only those whose parent isn't one count)
watchers() {
  ps -axo pid=,ppid=,command= | awk -v c="/bin/bash $GW2OM watch-session" '
    { x = $0; sub(/^ *[0-9]+ +[0-9]+ /, "", x) }
    index(x, c) == 1 { w[$1] = $2 }
    END { for (p in w) if (!(w[p] in w)) n++; print n + 0 }'
}
check "  one watcher runs" [ "$(watchers)" = 1 ]
check "  watch-session by hand: another watcher follows the session" sh -c "'$G' watch-session | grep -q '@done Another watcher follows this session'"
game_session
check "  Steam quits once" eval 'watch_done && [ "$(sess result)" = quit ] && [ "$(grep -c "steam.exe -shutdown" "$STANDIN_LOG")" = 1 ]'
check "watch-session by hand with no session: nothing to follow" sh -c "'$G' watch-session | grep -q '@done No session to follow'"

rm -f "$AD/compatdb.rules" "$PAUSE.at"
touch "$PAUSE" "$SANDBOX/play-waits"
GW2_ON_MAC_TEST_PAUSE="$PAUSE" GW2_ON_MAC_TEST_PAUSE_AT=rules-written "$GW2OM" install steam >"$SANDBOX/install-rules.txt" 2>&1 & ip=$!
check "Install wrote the first rules in a playable bottle" eval 'wait_at && [ -s "$AD/compatdb.rules" ]'
GW2_ON_MAC_TEST_PAUSE="$SANDBOX/play-waits" GW2_ON_MAC_TEST_PAUSE_AT=session-busy "$G" play >"$SANDBOX/play-rules.txt" 2>&1 & pp=$!
PAUSE="$SANDBOX/play-waits" check "  Play waits for Install before writing its own rules" wait_at
kill -TERM "$ip" 2>/dev/null; wait "$ip"; rc=$?
check "  Cancel removes the rules Install wrote" eval '[ "$rc" = 143 ] && [ ! -e "$AD/compatdb.rules" ]'
rm -f "$PAUSE" "$PAUSE.at" "$SANDBOX/play-waits" "$SANDBOX/play-waits.at"
wait "$pp"; rc=$?
check "  Play writes its rules after rollback" eval '[ "$rc" = 0 ] && [ -s "$AD/compatdb.rules" ] && [ "$(cat "$AD/compatdb.rules")" = "$(g rules)" ] && watch_done'

rm -f "$AD/compatdb.rules"; touch "$PAUSE" "$SANDBOX/play-writes"
GW2_ON_MAC_TEST_PAUSE="$PAUSE" GW2_ON_MAC_TEST_PAUSE_AT=locked "$GW2OM" install steam >"$SANDBOX/install-busy.txt" 2>&1 & ip=$!
check "Install paused before claiming the rules" wait_at
GW2_ON_MAC_TEST_PAUSE="$SANDBOX/play-writes" GW2_ON_MAC_TEST_PAUSE_AT=rules-written "$G" play >"$SANDBOX/play-first.txt" 2>&1 & pp=$!
PAUSE="$SANDBOX/play-writes" check "  Play wrote the rules first" wait_at
cp "$AD/compatdb.rules" "$SANDBOX/play.rules"
: >"$STANDIN_LOG"; rm -f "$PAUSE" "$PAUSE.at"; wait "$ip"; rc=$?
check "  Install refuses without removing Play's rules or stopping Wine" \
  eval '[ "$rc" = 1 ] && has "$SANDBOX/install-busy.txt" "^@error A game session" && same "$SANDBOX/play.rules" "$AD/compatdb.rules" && ! has "$STANDIN_LOG" "wineserver -k"'
rm -f "$SANDBOX/play-writes" "$SANDBOX/play-writes.at"
wait "$pp"; rc=$?
check "  Play finishes its start" eval '[ "$rc" = 0 ] && watch_done'

for retry in waiting_game playing; do
  : >"$STANDIN_LOG"; touch "$PAUSE" "$SANDBOX/steam.autostart"
  GW2_ON_MAC_TEST_PAUSE="$PAUSE" GW2_ON_MAC_TEST_PAUSE_AT=before-watcher "$GW2OM" play >"$SANDBOX/handoff.txt" 2>&1 & pp=$!
  check "Before retry ($retry), Play started Steam and wrote the session without a watcher" \
    eval 'wait_at && steam_runs && has "$STANDIN_LOG" "steam.exe .* -applaunch" && [ "$(sess stage)/$(sess started_steam)/$(sess quit_steam)/$(sess watcher_pid)" = waiting_game/yes/yes/ ]'
  kill -KILL "$pp" 2>/dev/null; wait "$pp" 2>/dev/null; rc=$?
  rm -f "$PAUSE" "$PAUSE.at" "$SANDBOX/steam.autostart"
  check "  Play died with Steam still running" eval '[ "$rc" = 137 ] && steam_runs && [ "$(watchers)" = 0 ]'
  if [ "$retry" = playing ]; then game_up; check "  the game is already running" [ "$(st busy)" = game ]; fi
  : >"$STANDIN_LOG"
  g play >/dev/null; rc=$?; watcher_up
  check "  one new watcher follows the game without claiming Steam" \
    eval '[ "$rc" = 0 ] && watcher_runs && [ "$(watchers)" = 1 ] && [ "$(sess started_steam)/$(sess quit_steam)/$(sess steam_window)" = no/no/hidden ] && wait_stage "$retry"'
  if [ "$retry" = playing ]; then
    check "  no second launch" [ ! -s "$STANDIN_LOG" ]
    game_down
  else
    check "  the game starts and quits" game_session
  fi
  check "  the session ends and leaves Steam open" \
    eval 'watch_done && [ "$(sess result)" = left_running ] && [ -n "$(sess game_ended)" ] && steam_runs && ! has "$STANDIN_LOG" "steam.exe -shutdown"'
  steam_down
done

# Raw mouse-look switched between two game starts with Steam still open: the Play that joins the
# session records its own rules in session.env (the session report names the mouse from them), and
# keeps the rest of the session's record
rules_recorded() { [ "$(sed -n 's/^RULE=//p' "$LOGS/session.env")" = "$(cat "$AD/compatdb.rules")" ]; }
splay; steam_up
t0=$(sed -n 's/^STARTED=//p' "$LOGS/session.env")
g set rawmouse off >/dev/null; splay
check "rawmouse off, then a Play that joins the session: its rule with gcmouse=false in session.env" \
  eval '[ "$(sess replay)" = 1 ] && rules_recorded && has "$LOGS/session.env" "^RULE=exe=Gw2-64.exe;gcmouse=false;"'
check "  the rest as the session started (STARTED, SETTING_rawmouse=on)" \
  eval '[ "$(sed -n "s/^STARTED=//p" "$LOGS/session.env")" = "$t0" ] && has "$LOGS/session.env" "^SETTING_rawmouse=on$"'
g set rawmouse on >/dev/null; splay
check "  rawmouse on again, another Play: the rule without it" eval 'rules_recorded && ! grep -q gcmouse "$LOGS/session.env"'
g set rawmouse off >/dev/null; : >"$STANDIN_LOG"
check "  rawmouse off, then Show Steam (no game start): the record keeps the running game's rule" \
  eval 'g show-steam >/dev/null && started && has "$STANDIN_LOG" "steam.exe steam://open/main" && ! grep -q gcmouse "$LOGS/session.env"'
g set rawmouse on >/dev/null
game_session
check "  Steam left open after the game (its window was shown)" eval 'watch_done && [ "$(sess result)" = left_running ] && steam_runs'
steam_down

# Steam restarts itself while it starts (an update): a new steam.exe without a request stays the
# session's (the bottle's Steam starts only through Play)
splay; steam_up
steam_down; steam_up
game_session
check "Steam restarting itself before the game (a new pid, no request) stays the session's: it quits" eval 'watch_done && [ "$(sess result)" = quit ] && ! steam_runs'

# Show Steam (lane B) asks the watcher: Steam's window shown, so Steam stays open
splay; steam_up
echo shown >>"$AD/session.req"
check "a shown request: applied by the watcher (requests=1, steam_window=shown, quit_steam=no)" eval 'i=0; while [ "$(sess requests)" != 1 ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done; [ "$(sess steam_window)/$(sess quit_steam)" = shown/no ]'
game_session
check "  Steam left open after the game" eval 'watch_done && [ "$(sess result)" = left_running ] && steam_runs && ! has "$STANDIN_LOG" "steam.exe -shutdown"'
steam_down

# Steam quits during the game; Play in the grace starts it again: that Play's Steam (a 4 s grace)
: >"$STANDIN_LOG"; GW2_ON_MAC_WATCH_GRACE=4 "$G" play >/dev/null 2>&1; started; watcher_up; steam_up
game_up; wait_stage playing
steam_down; game_down; wait_stage grace
# (Steam once the watcher has the join, not once the Play returns: the grace runs from the join,
# and the Play still has its checks to do)
: >"$STANDIN_LOG"; "$G" play >/dev/null 2>&1 & jp=$!
i=0; until [ "$(sess replay)" = 1 ] || [ $i -ge 50 ]; do sleep 0.1; i=$((i + 1)); done; steam_up; wait $jp
check "Play in the grace after Steam quit: joins (replay=1), its own Steam (started_steam=yes quit_steam=yes)" eval '[ "$(sess replay)/$(sess started_steam)/$(sess quit_steam)" = 1/yes/yes ] && wait_stage waiting_game'
game_session
check "  its game quits: that Steam quits" eval 'watch_done && [ "$(sess result)" = quit ] && ! steam_runs'

# Play in the grace, and its game only after the grace: the watcher waits for that Play's game
# instead of quitting Steam. The grace is 6 s, at least 5 s as the watcher counts whole seconds.
# The Play starts as soon as the grace does and returns once the watcher has its join. On my
# runners, a settings change and a joining Play with its checks took 1.9 s at most.
: >"$STANDIN_LOG"; GW2_ON_MAC_WATCH_GRACE=6 "$G" play >/dev/null 2>&1; started; watcher_up; steam_up
game_session
check "Play in the grace: joins (replay=1)" eval 'g play >/dev/null 2>&1 && [ "$(sess replay)" = 1 ]'
check "  past the grace, the watcher waits for the game again: no -shutdown, Steam runs" eval 'wait_stage waiting_game && steam_runs && ! has "$STANDIN_LOG" "steam.exe -shutdown"'
game_session
check "  then that game quits: Steam quits" eval 'watch_done && [ "$(sess result)" = quit ] && ! steam_runs'

# Play in the grace, and its game starts within the grace: once it quits, Steam quits
: >"$STANDIN_LOG"; GW2_ON_MAC_WATCH_GRACE=4 "$G" play >/dev/null 2>&1; started; watcher_up; steam_up
game_session; splay
game_session
check "Play and its game within the grace: after that game, Steam quits" eval 'watch_done && [ "$(sess result)" = quit ] && [ "$(sess replay)" = 1 ] && ! steam_runs'

# Mullion's build is tens of MB, and the stand-in's files are a few bytes: with 44 MB of random
# bytes more in d3d11.dll, in the component and the engine's tree alike, one Play and one status
# each compare the engine's tree with the component and the engine's own tree once (a cmp on PATH
# counts the files compared), and two Plays at once (below) still meet: the joining one waits about
# 3.6 s for the first one's watcher (join_session)
MT="$ENG/lib/wine/dxgi/dxmt"
cp -p "$COMP/mullion/aarch64-windows/d3d11.dll" "$SANDBOX/d3d11.keep"
head -c 46137344 /dev/urandom >>"$COMP/mullion/aarch64-windows/d3d11.dll"
cp "$COMP/mullion/aarch64-windows/d3d11.dll" "$MT/aarch64-windows/d3d11.dll"
mkdir -p "$SANDBOX/cmp-bin"
printf '#!/bin/bash\necho "$3" >>"%s/cmp.log"\nexec /usr/bin/cmp "$@"\n' "$SANDBOX" >"$SANDBOX/cmp-bin/cmp"
chmod 755 "$SANDBOX/cmp-bin/cmp"
# compared <gw2om.sh's arguments>: the files that command compared in the engine's active tree, and
# once is every file of that tree but its mark
compared() { : >"$SANDBOX/cmp.log"; PATH="$SANDBOX/cmp-bin:$PATH" "$G" "$@" >/dev/null 2>&1; grep -cF "$ENG/lib/wine/dxgi/dxmt/" "$SANDBOX/cmp.log"; }
once=$(find "$MT" -type f ! -name .gw2om-dxmt | wc -l | tr -d ' ')
: >"$STANDIN_LOG"; n=$(compared play); started; watcher_up; steam_up
check "Mullion at its real size (44 MB): Play compares the engine's tree with it once" [ "$n" = "$once" ]
game_session; watch_done
check "  status once" [ "$(compared status)" = "$once" ]

# two Plays at once: one watcher, the other joins. The Play that joins compares the engine's tree
# with Mullion after its join, while the watcher's grace for Steam already runs: on the dev build's
# runner, with my real build and the file above (88 MB), it returned 2 s after its join. Here a cmp
# on PATH, only for these two Plays, makes the joined Play's comparison (replay=1 in the session)
# take 4 s longer on any runner. So the stand-in Steam comes once the first Play's watcher runs,
# not once both Plays have returned. The watcher looks every second here (WATCH_POLL=1): the
# joining Play looks for the first one's watcher (WATCH_POLL * 3 + 3) * 10 times, 0.1 s apart
# (join_session), 36 times at the suite's 0.2 s and 60 at 1 s, and the first Play took 3 s to its
# watcher on the dev build's runner.
mkdir -p "$SANDBOX/slow-bin"
printf '#!/bin/bash\ncase "$3" in */dxmt/aarch64-windows/d3d11.dll) ! grep -qx replay=1 "%s/session" || sleep 4 ;; esac\nexec /usr/bin/cmp "$@"\n' "$AD" >"$SANDBOX/slow-bin/cmp"
chmod 755 "$SANDBOX/slow-bin/cmp"
: >"$STANDIN_LOG"
PATH="$SANDBOX/slow-bin:$PATH" GW2_ON_MAC_WATCH_POLL=1 "$G" play >/dev/null 2>&1 & p1=$!
PATH="$SANDBOX/slow-bin:$PATH" GW2_ON_MAC_WATCH_POLL=1 "$G" play >/dev/null 2>&1 & p2=$!
started; watcher_up; steam_up; wait $p1 $p2
check "two Plays at once: one watcher, the other joined" eval '[ "$(watchers)" = 1 ] && watcher_runs && [ "$(sess replay)" = 1 ]'
game_session
check "  Steam quits once" eval 'watch_done && [ "$(sess result)" = quit ] && [ "$(grep -c "steam.exe -shutdown" "$STANDIN_LOG")" = 1 ]'
cp -p "$SANDBOX/d3d11.keep" "$COMP/mullion/aarch64-windows/d3d11.dll"; cp -p "$SANDBOX/d3d11.keep" "$MT/aarch64-windows/d3d11.dll"; rm -rf "$SANDBOX/slow-bin"
check "the usual build again, in the component and the engine's tree" eval 'dxgi_is mullion && [ "$(st mullion_tree)" = mullion ]'

# the lock is the kernel's (flock): a lock file a dead watcher left holds nothing
echo "left behind" >"$AD/.session.lock"
splay
check "a lock file left behind doesn't block: a new session (replay=0)" eval 'watcher_runs && [ "$(sess replay)" = 0 ]'
watch_done

# the lock held, but no watcher answers (a stuck holder): Play doesn't start the game (fails closed)
"$APP/Contents/Resources/helpers/sessionlock" hold "$AD/.session.lock" 30 & hp=$!
sleep 0.3
: >"$STANDIN_LOG"
"$G" play >"$SANDBOX/stuck.txt" 2>&1 && rc=0 || rc=$?
check "the session's lock held without an answer: Play refuses and starts nothing" eval '[ "$rc" != 0 ] && has "$SANDBOX/stuck.txt" "@error $APP_NAME.s last session did not answer" && ! has "$STANDIN_LOG" "^wine "'
check "  neither replacement stops Wine or keeps the install lock after a refused session lock" \
  eval '! g repair >/dev/null && ! g reinstall-engine >/dev/null && [ ! -e "$AD/.lock" ] && [ ! -s "$STANDIN_LOG" ]'
kill $hp 2>/dev/null; wait $hp 2>/dev/null

check "helpers/sessionlock is bundled and signed" eval '[ -x "$LK" ] && codesign --verify "$LK" 2>/dev/null'
watch_done
g set retina on >/dev/null   # (off since the Busy checks; back off below)
mv "$LK" "$SANDBOX/sessionlock.aside"
: >"$STANDIN_LOG"
for op in play show-steam repair reinstall-engine; do
  check "  without it: $op refuses, no Wine start or cleanup" \
    eval '! "$G" "$op" >"$SANDBOX/nolock.txt" 2>&1 && has "$SANDBOX/nolock.txt" "^@error .*session helper is missing" && [ ! -s "$STANDIN_LOG" ]'
done
"$G" set retina off >"$SANDBOX/nolock-set.txt" 2>&1
check "  a setting is saved, its registry write waits for the helper" eval 'has "$SANDBOX/nolock-set.txt" "^@done" && [ "$(sett retina)" = off ] && reg "$ALL_MAC" RetinaMode y && has "$SANDBOX/nolock-set.txt" "registry settings wait for it"'
mv "$SANDBOX/sessionlock.aside" "$LK"
check "  with it back, the next write applies it" eval '"$G" set retina off >/dev/null && reg "$ALL_MAC" RetinaMode n'

# a Steam that ignores -shutdown: wineserver -k (a stand-in wineserver that ends it)
touch "$SANDBOX/steam.stubborn"
mv "$ENG/bin/wineserver" "$SANDBOX/wineserver.heat"
printf '#!/bin/bash\necho "wineserver $*" >>"$STANDIN_LOG"\n[ "$1" != -k ] || kill "$(cat "%s")" 2>/dev/null\nexit 0\n' "$SP" >"$ENG/bin/wineserver" && chmod 755 "$ENG/bin/wineserver"
splay; steam_up
game_session
wait_stage closing_steam; "$G" play >"$SANDBOX/closing.txt" 2>&1
check "Play while Steam is quitting is refused" has "$SANDBOX/closing.txt" "@error Steam is quitting"
check "Steam ignores -shutdown: wineserver -k for the bottle after the wait" eval 'watch_done && [ "$(sess result)" = killed ] && has "$STANDIN_LOG" "steam.exe -shutdown" && has "$STANDIN_LOG" "^wineserver -k" && ! steam_runs'
mv -f "$SANDBOX/wineserver.heat" "$ENG/bin/wineserver"
rm -f "$SANDBOX/steam.stubborn" "$ENG/bin/steam.exe" "$ENG/bin/Gw2-64.exe"
check "busy=none after the sessions" [ "$(st busy)" = none ]

