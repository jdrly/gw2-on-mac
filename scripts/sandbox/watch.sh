# shellcheck shell=bash disable=SC2034,SC2154
# watch-session: the session followed to its end, and Plays that join it. Slice watch, group sessions.

section "The session's watcher (watch-session)"
splay() { : >"$STANDIN_LOG"; g play "$@" >/dev/null 2>&1; started; watcher_up; }
# wine_is <n>: Wine started that often, always for the game, and nobody ended the bottle's Wine
wine_is() { [ "$(grep -c "^wine " "$STANDIN_LOG")" = "$1" ] && [ "$(grep -c "^wine .*Gw2-64.exe -provider Steam" "$STANDIN_LOG")" = "$1" ] && ! has "$STANDIN_LOG" "^wineserver"; }
sc_mine() { reg "$REG_STEAM" SteamClientDll64 "$SC_DATA"; }
sc_none() { noreg "$REG_STEAM" SteamClientDll64 && [ ! -e "$AD/steamclient-was" ]; }
# rules_after_set: a setting's change writes the rules again (the mark goes). overlay: the game's rule
# has Steam's overlay
rules_after_set() { echo "# before the change" >>"$AD/compatdb.rules" && g set uiscale_size "$(sett uiscale_size)" >/dev/null && ! grep -q "^# before the change" "$AD/compatdb.rules"; }
overlay() { grep "^exe=Gw2-64.exe;" "$AD/compatdb.rules" | grep -q "env=WINE_MAC_STEAM_OVERLAY=1\(;\|$\)"; }
sessions_reset
# (the player's own Steam for Mac, which no session ends)
mkdir -p "$SANDBOX/Applications/Steam.app/Contents/MacOS" && cp "$SANDBOX/sleeper" "$SANDBOX/Applications/Steam.app/Contents/MacOS/steam_osx"
"$SANDBOX/Applications/Steam.app/Contents/MacOS/steam_osx" 1200 & steam=$!

splay --buy-gems
check "Play: stage=waiting_game, the sign-in and the overlay, the watcher's pid" \
  eval '[ "$(sess stage)/$(sess sign_in)/$(sess buy_gems)" = waiting_game/steam/yes ] && kill -0 "$(sess watcher_pid)"'
server_up
check "  a setting changed meanwhile keeps the overlay in the game's rule, and in no setting" \
  eval 'overlay && rules_after_set && overlay && ! grep -qi "overlay\|gems" "$AD/settings.conf"'
check "  stage=playing once Gw2-64.exe runs, grace once it quits" game_session
check "  then ending: the bottle's Wine still runs, and the registry value stays with it" eval 'wait_stage ending && sc_mine'
server_down
check "  Wine has ended: the value goes back, result=quit" eval 'watch_done && [ "$(sess result)" = quit ] && sc_none'
check "  the game was the only start, Wine ended by itself, and the player's Steam runs on" eval 'wine_is 1 && kill -0 $steam'
check "  a setting changed after the session: no overlay any more" eval 'overlay && rules_after_set && ! overlay'
check "  the timestamps" eval '[ -n "$(sess started)" ] && [ -n "$(sess game_started)" ] && [ -n "$(sess game_ended)" ] && [ -n "$(sess updated)" ]'
check "  install.log: the session under ---- session" has "$LOGS/install.log" " ---- session .* sign_in=steam buy_gems=yes"

splay; server_up
game_session
check "Wine that doesn't end: the watcher gives up on it, the value stays" eval 'watch_done && [ "$(sess result)" = quit ] && sc_mine && [ -e "$AD/steamclient-was" ]'
server_down
splay
game_session
check "  the next session puts it back as it was before both" eval 'watch_done && sc_none'

# (Wine back just before the watcher takes the lock: it has user.reg again)
touch "$PAUSE"; rm -f "$PAUSE.at"
GW2_ON_MAC_TEST_PAUSE="$PAUSE" GW2_ON_MAC_TEST_PAUSE_AT=session-over splay
game_session; wait_at; server_up; rm -f "$PAUSE" "$PAUSE.at"
check "Wine starts again as the session ends: the registry value stays with it, and what was there before is kept" \
  eval 'watch_done && sc_mine && [ -e "$AD/steamclient-was" ]'
server_down

splay
game_session
game_up
check "a new Gw2-64.exe within the grace: playing again" wait_stage playing
game_down
check "  then it quits for good: the session ends" eval 'watch_done && [ "$(sess result)" = quit ] && wine_is 1'

: >"$STANDIN_LOG"; GW2_ON_MAC_WATCH_TIMEOUT=2 "$G" play >/dev/null 2>&1; started; server_up
check "Guild Wars 2 never appears while Wine runs: timeout" eval 'watch_done && [ "$(sess result)" = timeout ]'
check "  and the log says so" has "$LOGS/install.log" "Guild Wars 2 did not start within"
server_down
splay
check "the game never comes and no Wine runs: result=no_game, the value back" eval 'watch_done && [ "$(sess result)" = no_game ] && sc_none'

splay; server_up
wp=$(sess watcher_pid)
splay
check "a second Play joins the session and keeps its watcher" [ "$(sess watcher_pid)/$(sess replay)" = "$wp/1" ]
# (the watcher's own subshells carry its command line: only those whose parent isn't one count)
watchers() {
  ps -axo pid=,ppid=,command= | awk -v c="/bin/bash $GW2OM watch-session" '
    { x = $0; sub(/^ *[0-9]+ +[0-9]+ /, "", x) }
    index(x, c) == 1 { w[$1] = $2 }
    END { for (p in w) if (!(w[p] in w)) n++; print n + 0 }'
}
check "  one watcher runs" [ "$(watchers)" = 1 ]
check "  watch-session by hand: another watcher follows the session" sh -c "'$G' watch-session | grep -q '@done Another watcher follows this session'"
g set account arenanet >/dev/null; out=$(g play 2>&1) && rc=0 || rc=$?
check "  a Play that signs in the other way can't join it, and the watcher doesn't wait for its game" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error The last session, with the other way to sign in" && [ "$(sess replay)" = 1 ]'
g set account steam >/dev/null
game_session; server_down
check "  the session ends once" eval 'watch_done && [ "$(sess result)" = quit ] && sc_none'
check "watch-session by hand with no session: nothing to follow" sh -c "'$G' watch-session | grep -q '@done No session to follow'"

rm -f "$AD/compatdb.rules" "$PAUSE.at"
touch "$PAUSE" "$SANDBOX/play-waits"
GW2_ON_MAC_TEST_PAUSE="$PAUSE" GW2_ON_MAC_TEST_PAUSE_AT=rules-written "$GW2OM" install arenanet "$SETUP" >"$SANDBOX/install-rules.txt" 2>&1 & ip=$!
check "Install wrote the first rules in a playable bottle" eval 'wait_at && [ -s "$AD/compatdb.rules" ]'
GW2_ON_MAC_TEST_PAUSE="$SANDBOX/play-waits" GW2_ON_MAC_TEST_PAUSE_AT=session-busy "$G" play >"$SANDBOX/play-rules.txt" 2>&1 & pp=$!
PAUSE="$SANDBOX/play-waits" check "  Play waits for Install before writing its own rules" wait_at
kill -TERM "$ip" 2>/dev/null; wait "$ip"; rc=$?
check "  Cancel removes the rules Install wrote" eval '[ "$rc" = 143 ] && [ ! -e "$AD/compatdb.rules" ]'
rm -f "$PAUSE" "$PAUSE.at" "$SANDBOX/play-waits" "$SANDBOX/play-waits.at"
wait "$pp"; rc=$?
check "  Play writes its rules after rollback" eval '[ "$rc" = 0 ] && [ -s "$AD/compatdb.rules" ] && [ "$(cat "$AD/compatdb.rules")" = "$(g rules)" ] && watch_done'

rm -f "$AD/compatdb.rules"; touch "$PAUSE" "$SANDBOX/play-writes"
GW2_ON_MAC_TEST_PAUSE="$PAUSE" GW2_ON_MAC_TEST_PAUSE_AT=locked "$GW2OM" install arenanet "$SETUP" >"$SANDBOX/install-busy.txt" 2>&1 & ip=$!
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
sed -i '' 's/^route=.*/route=steam/' "$AD/state"; g set account steam >/dev/null

# (a Play killed between the game's start and its watcher)
for retry in waiting_game playing; do
  : >"$STANDIN_LOG"; touch "$PAUSE"
  GW2_ON_MAC_TEST_PAUSE="$PAUSE" GW2_ON_MAC_TEST_PAUSE_AT=before-watcher "$GW2OM" play >"$SANDBOX/handoff.txt" 2>&1 & pp=$!
  check "Before retry ($retry), Play started the game and wrote the session without a watcher" \
    eval 'wait_at && started && wine_is 1 && [ "$(sess stage)/$(sess sign_in)/$(sess watcher_pid)" = waiting_game/steam/ ]'
  kill -KILL "$pp" 2>/dev/null; wait "$pp" 2>/dev/null; rc=$?
  rm -f "$PAUSE" "$PAUSE.at"
  server_up
  check "  Play died with the bottle's Wine still running" eval '[ "$rc" = 137 ] && [ "$(watchers)" = 0 ] && sc_mine'
  if [ "$retry" = playing ]; then game_up; check "  the game is already running" [ "$(st busy)" = game ]; fi
  : >"$STANDIN_LOG"
  g play >/dev/null; rc=$?; watcher_up
  check "  one new watcher follows the game" eval '[ "$rc" = 0 ] && watcher_runs && [ "$(watchers)" = 1 ] && [ "$(sess sign_in)" = steam ] && wait_stage "$retry"'
  if [ "$retry" = playing ]; then
    check "  no second launch" [ ! -s "$STANDIN_LOG" ]
    game_down
  else
    check "  the game starts and quits" game_session
  fi
  server_down
  check "  the session ends and the registry value goes back" eval 'watch_done && [ "$(sess result)" = quit ] && [ -n "$(sess game_ended)" ] && sc_none'
done

# Direct mouse input switched between two game starts of one session: the Play that joins the
# session records its own rules in session.env (the session report names the mouse from them), and
# keeps the rest of the session's record
rules_recorded() { [ "$(sed -n 's/^RULE=//p' "$LOGS/session.env")" = "$(cat "$AD/compatdb.rules")" ]; }
splay; server_up
t0=$(sed -n 's/^STARTED=//p' "$LOGS/session.env")
g set rawmouse off >/dev/null; splay --buy-gems
check "rawmouse off, then a Play that joins the session: its rule with gcmouse=false in session.env" \
  eval '[ "$(sess replay)" = 1 ] && rules_recorded && has "$LOGS/session.env" "^RULE=exe=Gw2-64.exe;gcmouse=false;"'
check "  its overlay too; the rest as the session started (STARTED, SETTING_rawmouse=on)" \
  eval 'has "$LOGS/session.env" "^BUY_GEMS=on$" && [ "$(sed -n "s/^STARTED=//p" "$LOGS/session.env")" = "$t0" ] && has "$LOGS/session.env" "^SETTING_rawmouse=on$"'
check "  a setting changed after it keeps that Play's overlay" eval 'rules_after_set && overlay'
g set rawmouse on >/dev/null; splay
check "  rawmouse on again, another Play: the rule without it, and no overlay" \
  eval 'rules_recorded && ! grep -q -e gcmouse -e STEAM_OVERLAY=1 "$LOGS/session.env" && has "$LOGS/session.env" "^BUY_GEMS=off$"'
check "  a setting changed now brings none back" eval 'rules_after_set && ! overlay'
game_session; server_down; watch_done

# Play in the grace, and its game only after the grace: the watcher waits for that Play's game
# instead of ending the session. The grace is 6 s, at least 5 s as the watcher counts whole seconds.
# The Play starts as soon as the grace does and returns once the watcher has its join. On my
# runners, a settings change and a joining Play with its checks took 1.9 s at most.
: >"$STANDIN_LOG"; GW2_ON_MAC_WATCH_GRACE=6 "$G" play >/dev/null 2>&1; started; watcher_up; server_up
game_session
check "Play in the grace: joins (replay=1)" eval 'g play >/dev/null 2>&1 && [ "$(sess replay)" = 1 ]'
check "  past the grace, the watcher waits for the game again" wait_stage waiting_game
game_session; server_down
check "  then that game quits: the session ends" eval 'watch_done && [ "$(sess result)" = quit ]'

# Play in the grace, and its game starts within the grace: once it quits, the session ends
: >"$STANDIN_LOG"; GW2_ON_MAC_WATCH_GRACE=4 "$G" play >/dev/null 2>&1; started; watcher_up; server_up
game_session; splay
game_session; server_down
check "Play and its game within the grace: after that game, the session ends" eval 'watch_done && [ "$(sess result)" = quit ] && [ "$(sess replay)" = 1 ]'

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
: >"$STANDIN_LOG"; n=$(compared play); started; watcher_up
check "Mullion at its real size (44 MB): Play compares the engine's tree with it once" [ "$n" = "$once" ]
game_session; watch_done
check "  status once" [ "$(compared status)" = "$once" ]

# two Plays at once: one watcher, the other joins. The Play that joins compares the engine's tree
# with Mullion after its join, while the watcher's grace for the game already runs: on the dev build's
# runner, with my real build and the file above (88 MB), it returned 2 s after its join. Here a cmp
# on PATH, only for these two Plays, makes the joined Play's comparison (replay=1 in the session)
# take 4 s longer on any runner. So the bottle's Wine comes up once the first Play's watcher runs,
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
started; watcher_up; server_up; wait $p1 $p2
check "two Plays at once: one watcher, the other joined" eval '[ "$(watchers)" = 1 ] && watcher_runs && [ "$(sess replay)" = 1 ]'
game_session
server_down
check "  the game starts for each, and the session ends once" eval 'watch_done && [ "$(sess result)" = quit ] && [ "$(grep -c "^wine .*Gw2-64.exe" "$STANDIN_LOG")" = 2 ]'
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
for op in play repair reinstall-engine; do
  check "  without it: $op refuses, no Wine start or cleanup" \
    eval '! "$G" "$op" >"$SANDBOX/nolock.txt" 2>&1 && has "$SANDBOX/nolock.txt" "^@error .*session helper is missing" && [ ! -s "$STANDIN_LOG" ]'
done
"$G" set retina off >"$SANDBOX/nolock-set.txt" 2>&1
check "  a setting is saved, its registry write waits for the helper" eval 'has "$SANDBOX/nolock-set.txt" "^@done" && [ "$(sett retina)" = off ] && reg "$ALL_MAC" RetinaMode y && has "$SANDBOX/nolock-set.txt" "registry settings wait for it"'
mv "$SANDBOX/sessionlock.aside" "$LK"
check "  with it back, the next write applies it" eval '"$G" set retina off >/dev/null && reg "$ALL_MAC" RetinaMode n'

kill $steam 2>/dev/null; wait $steam 2>/dev/null
rm -rf "$ENG/bin/Gw2-64.exe" "$SANDBOX/Applications"
check "busy=none after the sessions" [ "$(st busy)" = none ]
