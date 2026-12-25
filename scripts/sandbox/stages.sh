# shellcheck shell=bash disable=SC2034,SC2154
# The session's stages. Slice stages, group sessions.

section "The session's stages (session-status: stand-in processes)"
sessions_reset
# the game's process is a sleeper at the engine's path; the watcher is a sleeper named gw2om.sh
# holding the session's lock (as watch-session does), its session file written here
ss() { g session-status | sed -n "s/^$1=//p"; }
now=$(date +%s) T0=$((now - 60))
session_file() { { echo "sign_in=steam"; echo "buy_gems="; echo "watcher_pid=$wp"; echo "stage=$1"; echo "started=$T0"
  echo "replay=0"; echo "game_started=${GS:-}"; echo "requests=0"; echo "updated=$now"; } >"$AD/session"; }
# (the session's lock is a file with a kernel flock: the app's helper holds it; the stand-in
# watcher's command line is "gw2om.sh watch-session", as watcher_proc looks for)
rm -rf "$AD/.session.lock" && mkdir -p "$SANDBOX/watcher" && : >"$AD/session.req"
"$APP/Contents/Resources/helpers/sessionlock" hold "$AD/.session.lock" 120 & lp=$!
printf '#!/bin/bash\nsleep 120 & wait\n' >"$SANDBOX/watcher/gw2om.sh" && chmod 755 "$SANDBOX/watcher/gw2om.sh"
"$SANDBOX/watcher/gw2om.sh" watch-session & wp=$!
sleep 0.3
rm -f "$LOGS/Gw2-64_d3d11.log"
# (no session file, no watcher: the last Play's session.env is recent, so a start is under way)
rm -f "$AD/session"
check "after play, nothing up yet, no watcher: starting_game (from session.env)" [ "$(ss stage)" = starting_game ]
session_file waiting_game
check "the watcher waits for the game: starting_game, no Steam of the bottle's for the window" eval '[ "$(ss stage)/$(ss steam)/$(ss quit_steam)" = starting_game/none/no ]'
check "  elapsed since the session's start" eval 'e=$(ss elapsed); [ "$e" -ge 60 ] && [ "$e" -le 65 ]'
check "  status: session=live (the window picks it up when it opens)" [ "$(st session)" = live ]
check "  a Play that joined the session (--since its time): elapsed from then" eval 'e=$(g session-status --since $((now - 5)) | sed -n "s/^elapsed=//p"); [ "$e" -ge 5 ] && [ "$e" -le 10 ]'
check "  an earlier --since than the session's start: from the start" eval 'e=$(g session-status --since $((now - 900)) | sed -n "s/^elapsed=//p"); [ "$e" -ge 60 ] && [ "$e" -le 65 ]'
session_file "done"
check "  the watcher's session done: session=none, stage=none" eval '[ "$(st session)/$(ss stage)" = none/none ]'
session_file waiting_game
cp "$SANDBOX/sleeper" "$ENG/bin/Gw2-64.exe"
"$ENG/bin/Gw2-64.exe" 120 & gp=$!
sleep 0.3
check "Gw2-64.exe up, no Mullion log yet: starting_game, game=yes" eval '[ "$(ss stage)/$(ss game)" = starting_game/yes ]'
printf 'info:  Found config file: x\ninfo:  Using feature level D3D_FEATURE_LEVEL_11_1\n' >"$LOGS/Gw2-64_d3d11.log"
touch -t "$(date -r $((T0 - 600)) '+%Y%m%d%H%M.%S')" "$LOGS/Gw2-64_d3d11.log"
check "  a Mullion log from before the session doesn't count" [ "$(ss stage)" = starting_game ]
touch "$LOGS/Gw2-64_d3d11.log"
check "Mullion's device is there: playing, with the game's pid" eval '[ "$(ss stage)/$(ss game_pid)" = "playing/$gp" ]'
check "  game_elapsed from the game process (the watcher hasn't seen it yet)" eval 'e=$(ss game_elapsed); [ -n "$e" ] && [ "$e" -le 5 ]'
GS=$(($(date +%s) - 72)) session_file playing
check "  game_elapsed from the watcher's game_started" eval 'e=$(ss game_elapsed); [ "$e" -ge 72 ] && [ "$e" -le 75 ]'
kill $gp 2>/dev/null; wait $gp 2>/dev/null
session_file grace
check "the game quit, the watcher's grace: stage=none, watching=yes, session=live" eval '[ "$(ss stage)/$(ss closing)/$(ss game)/$(ss watching)/$(st session)" = none/no/no/yes/live ]'
"$ENG/bin/Gw2-64.exe" 120 & gp=$!
sleep 0.3
check "  the game back within the grace: playing again" eval '[ "$(ss stage)/$(ss game)" = playing/yes ]'
kill $gp 2>/dev/null; wait $gp 2>/dev/null
rm -f "$ENG/bin/Gw2-64.exe"
session_file ending
check "the bottle's Wine ending: over for the window" eval '[ "$(ss stage)/$(ss watching)/$(st session)" = none/no/none ]'
: >"$STANDIN_LOG"
check "show-steam, until the window's button goes: an answer, nothing started" eval 'g show-steam | grep -q "^@done" && [ ! -s "$STANDIN_LOG" ] && [ ! -s "$AD/session.req" ]'
session_file waiting_game
# (its sleep first: a TERM ends the stand-in's bash, not the sleep it waits on)
pkill -P $wp; kill $wp 2>/dev/null; wait $wp 2>/dev/null
check "a dead watcher's unfinished session is over" eval '[ "$(ss stage)/$(ss watching)/$(st session)" = none/no/none ]'
kill $lp 2>/dev/null; wait $lp 2>/dev/null
rm -rf "$AD/session" "$AD/session.req" "$AD/.session.lock" "$LOGS/Gw2-64_d3d11.log"
