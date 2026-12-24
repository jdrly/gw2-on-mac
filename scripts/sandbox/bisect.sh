# shellcheck shell=bash disable=SC2034,SC2154
# The Metal 4 bisect. Slice bisect, group addons.

section "A development build's Metal 4 bisect (bisect.conf, docs/adr/0034)"
# Plays of a development build on this install: a copy of the app's Resources whose app.properties
# says channel=dev (as res_copy makes them below), with its switches on. My DXMT fork's tree in the
# engine and the app's both name the two variables (both: Play would put the app's in otherwise),
# Metal 4, and after each Play the "game" leaves its DXMT log (dxlog). Everything back at the end.
sessions_reset
BR="$SANDBOX/res-bisect"
mkdir -p "$BR"
for f in "$APP/Contents/Resources"/*; do ln -s "$f" "$BR/${f##*/}"; done
rm -f "$BR/gw2om.sh" "$BR/app.properties"
cp "$APP/Contents/Resources/gw2om.sh" "$BR/gw2om.sh"
{ grep -v '^channel=' "$APP/Contents/Resources/app.properties"; echo channel=dev; } >"$BR/app.properties"
bdev() { GW2OM="$BR/gw2om.sh" GW2_ON_MAC_DEV_SWITCHES='' "$G" "$@"; }
BDCD="$COMP/dxmt/aarch64-windows" BDED="$ENG/lib/wine/dxgi/dxmt/aarch64-windows"
rm -rf "$SANDBOX/bdcd.keep" "$SANDBOX/bded.keep"
cp -Rp "$BDCD" "$SANDBOX/bdcd.keep"; cp -Rp "$BDED" "$SANDBOX/bded.keep"; cp -p "$AD/settings.conf" "$SANDBOX/bsettings.keep"
# bdxmt <names...>: replace every DLL in both DXMT trees so real DXMT builds (e.g.
# components-2026-12-14's 40d1aa60, which already names DXMT_MTL4_RENDER_FENCE_ALL_STAGES) and
# stand-in builds behave the same here, and dxmt_tree keeps seeing fork.
bdxmt() {
  local f
  for f in "$BDCD"/*.dll; do printf 'stand-in\n' >"$f"; done
  { printf 'x'; for f in "$@"; do printf '\0%s' "$f"; done; printf '\0'; } >"$BDCD/d3d11.dll"
  for f in "$BDCD"/*.dll; do cp -p "$f" "$BDED/${f##*/}"; done
}
bdxmt DXMT_MTL4_SERIALIZE DXMT_DEPENDENCY_COMPRESSION DXMT_MTL4_RENDER_FENCE_ALL_STAGES
# (from 0.2.3 on, the game's Metal 4 rule emits DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 whenever my
# DXMT fork names it, which stands the bisect aside; set it to =0 in dev-switches.conf while
# exercising the bisect plan itself, then remove that override below to verify the stand-aside
# behaviour)
printf 'version=33\nDXMT_MTL4_RENDER_FENCE_ALL_STAGES=0\n' >"$AD/dev-switches.conf"
g set metal 4 >/dev/null
# bplay: a Play of the development build, its watcher done (no Steam comes, so it gives up at its
# first look); what it printed in bplay.txt
bplay() { : >"$STANDIN_LOG"; GW2_ON_MAC_WATCH_GRACE=0 bdev play </dev/null >"$SANDBOX/bplay.txt" 2>&1; started; watch_done; }
# dxlog <froze|clean|short|metal3> [<the plan's variables in the process>]: the session's DXMT log,
# with Wine's CRLF. froze: a Device error line, as the tester's M2 Max wrote them, after 40 STATS
# lines; clean: 300 STATS lines, 10 minutes of frames; short: 299; metal3: 300 without the line of
# Metal 4 on. My fork's startup line names the variables: by default game_env's
# DXMT_DEPENDENCY_COMPRESSION=1, and the plan's entry and its Play's mark in the game's rule as the
# last Play wrote it.
dxlog() {
  local i=0 n=300 set=${2-}
  case "$1" in froze) n=40 ;; short) n=299 ;; esac
  if [ $# -lt 2 ]; then
    set=$(sed -n 1p "$AD/compatdb.rules" | tr ';' '\n' | sed -n 's/^env=\(DXMT_MTL4_SERIALIZE=\)/\1/p; s/^env=\(DXMT_DEPENDENCY_COMPRESSION=\)/\1/p; s/^env=\(DXMT_BISECT_PLAY=\)/\1/p' | tr '\n' ' ')
    case "$set" in DXMT_DEPENDENCY_COMPRESSION=*) ;; *) set="DXMT_DEPENDENCY_COMPRESSION=1 $set" ;; esac
  fi
  { echo "info:  GW2 fork v0.80-600-gda71546: DXMT_STATS=1 cpus=8 refresh=75"
    echo "info:  GW2 fork v0.80-600-gda71546 set: WINEMSYNC=1 DXMT_LOG_PATH=~/Library/Logs/GW2 on Mac arm64 DXMT_METAL4=1 $set"
    [ "$1" = metal3 ] || echo "info:  Metal 4: on (DXMT_METAL4=1, the default): this device's chunks go to an MTL4CommandQueue"
    while [ $i -lt $n ]; do echo "info:  STATS fps=75.0 ms=13.3/14.0 cb=1.0"; i=$((i + 1)); done
    [ "$1" != froze ] || echo 'err:   Device error at frame 3091 (chunk 3098, split-off buffer 1 of 2, split error 1, 0 not logged since the last line): Error Domain=MTL4CommandQueueErrorDomain Code=1 "(null)"'
  } | awk '{ printf "%s\r\n", $0 }' >"$LOGS/Gw2-64_d3d11.log"
}
bconf() { sed -n "s/^$1=//p" "$AD/bisect.conf" 2>/dev/null; }
# brule <entry>: the game's rule as Play wrote it has the entry, the plan's only one, and
# CefHost.exe's unsets it; brule none: the game's rule has none of the plan's entries
brule() {
  local n
  n=$(sed -n 1p "$AD/compatdb.rules" | grep -oE ';env=(DXMT_MTL4_SERIALIZE|DXMT_DEPENDENCY_COMPRESSION)=' | wc -l | tr -d ' ')
  if [ "$1" = none ]; then [ "$n" = 0 ]; return; fi
  [ "$n" = 1 ] && sed -n 1p "$AD/compatdb.rules" | grep -qE ";env=$1(;|\$)" && sed -n 2p "$AD/compatdb.rules" | grep -qE ";env=${1%%=*}=(;|\$)"
}
# The plan as #441 gives it (from v0.2.3-dev.3's release page), "<step> <outcome> <next>", and each
# step's entry (stop: DXMT_MTL4_SERIALIZE=1, which the rule keeps)
BPLAN="1 clean stop
1 froze 2
2 clean 3
2 froze 6
3 clean 4
3 froze stop
4 clean stop
4 froze 5
5 clean stop
5 froze stop
6 clean 7
6 froze 8
7 clean stop
7 froze stop
8 clean stop
8 froze stop"
bentry() {
  case "$1" in
    1) echo DXMT_DEPENDENCY_COMPRESSION=0 ;; 2) echo DXMT_MTL4_SERIALIZE=barriers ;; 3) echo DXMT_MTL4_SERIALIZE=exec ;;
    4) echo DXMT_MTL4_SERIALIZE=relays ;; 5) echo DXMT_MTL4_SERIALIZE=stages ;; 6) echo DXMT_MTL4_SERIALIZE=split,present ;;
    7) echo DXMT_MTL4_SERIALIZE=present ;; *) echo DXMT_MTL4_SERIALIZE=1 ;;
  esac
}
bplay
check "the first Play at Metal 4: step 1's DXMT_DEPENDENCY_COMPRESSION=0 in the game's rule, unset for CefHost.exe; bisect.conf at step 1 with the Play's time, the rule's mark, no outcome" \
  eval 'brule DXMT_DEPENDENCY_COMPRESSION=0 && [ "$(bconf step)" = 1 ] && bconf since | grep -qE "^[0-9]+\$" && sed -n 1p "$AD/compatdb.rules" | grep -qE ";env=DXMT_BISECT_PLAY=$(bconf since)(;|\$)" && ! grep -qE "^[1-8] " "$AD/bisect.conf"'
check "  session.env says the step, its value and the outcomes so far" grep -qxF "BISECT=step 1, DXMT_DEPENDENCY_COMPRESSION=0; outcomes so far: none" "$LOGS/session.env"
dxlog froze
"$APP/Contents/Resources/session-report.sh" >"$SANDBOX/breport.txt" 2>&1
check "  and the session report's header" grep -qxF "Metal 4 bisect (jdrly/dxmt#384): step 1, DXMT_DEPENDENCY_COMPRESSION=0; outcomes so far: none" "$SANDBOX/breport.txt"
bplay
check "the next Play reads that session's log: froze, so step 2's DXMT_MTL4_SERIALIZE=barriers, the outcome kept, install.log saying so" \
  eval 'brule DXMT_MTL4_SERIALIZE=barriers && [ "$(bconf step)" = 2 ] && grep -qE "^1 froze [0-9-]+ [0-9:]+\$" "$AD/bisect.conf" && grep -qF "Metal 4 bisect: step 1 (DXMT_DEPENDENCY_COMPRESSION=0) froze; next: step 2 (DXMT_MTL4_SERIALIZE=barriers)" "$LOGS/install.log"'
check "  session.env's line with the outcome" grep -qxF "BISECT=step 2, DXMT_MTL4_SERIALIZE=barriers; outcomes so far: 1 froze" "$LOGS/session.env"
dxlog short
bplay
check "a short session (299 STATS lines, under 10 minutes): step 2 again, the outcome kept" \
  eval 'brule DXMT_MTL4_SERIALIZE=barriers && [ "$(bconf step)" = 2 ] && grep -qxF "BISECT=step 2, DXMT_MTL4_SERIALIZE=barriers; outcomes so far: 1 froze, 2 short" "$LOGS/session.env"'
bplay
check "a Play with no log written since the last (no game ran): nothing judged" \
  eval '[ "$(bconf step)" = 2 ] && [ "$(grep -cE "^[1-8] " "$AD/bisect.conf")" = 2 ]'
dxlog metal3
bplay
check "a log without Metal 4 on (DXMT drew with Metal 3): doesn't count, step 2 again" \
  eval '[ "$(bconf step)" = 2 ] && grep -qE "^2 metal3 " "$AD/bisect.conf" && brule DXMT_MTL4_SERIALIZE=barriers'
dxlog clean
bdev set metal 3 >/dev/null
bplay
check "a Play at Metal 3 still reads the Metal 4 session before it (clean: step 3), and leaves the plan's entry out, since= empty, install.log saying why" \
  eval '[ "$(bconf step)" = 3 ] && brule none && [ -z "$(bconf since)" ] && grep -qF "Metal 4 bisect: step 3 (DXMT_MTL4_SERIALIZE=exec) stands aside, and this session doesn'"'"'t count: DXMT_MTL4_SERIALIZE=exec (the Metal row is at Metal 3)" "$LOGS/install.log"'
check "  session.env says so" grep -qxF "BISECT=step 3, DXMT_MTL4_SERIALIZE=exec (the Metal row is at Metal 3), so this session doesn't count; outcomes so far: 1 froze, 2 short, 2 metal3, 2 clean" "$LOGS/session.env"
dxlog froze
bdev set metal 4 >/dev/null
bplay
check "  the next Play at Metal 4 doesn't count that Metal 3 session: step 3, in the rule" \
  eval '[ "$(bconf step)" = 3 ] && [ "$(grep -cE "^[1-8] " "$AD/bisect.conf")" = 4 ] && brule DXMT_MTL4_SERIALIZE=exec'
printf 'exe=Gw2-64.exe;env=DXMT_MTL4_SERIALIZE=split\n' >"$AD/compatdb.local"
bplay
check "a compatdb.local line that sets DXMT_MTL4_SERIALIZE: the plan's entry out of the app's rule, that line in compatdb.rules after it, since= empty, install.log saying why" \
  eval '[ -z "$(bconf since)" ] && ! bdev rules | sed -n 1p | grep -q DXMT_MTL4_SERIALIZE && [ "$(tail -1 "$AD/compatdb.rules")" = "exe=Gw2-64.exe;env=DXMT_MTL4_SERIALIZE=split" ] && grep -qF "this session doesn'"'"'t count: DXMT_MTL4_SERIALIZE=exec (compatdb.local sets DXMT_MTL4_SERIALIZE or DXMT_DEPENDENCY_COMPRESSION, and its line wins)" "$LOGS/install.log"'
rm -f "$AD/compatdb.local"
echo DXMT_MTL4_SERIALIZE=split >>"$AD/dev-switches.conf"
check "  a dev-switches.conf line too: that line in the rule, not the plan's" \
  eval 'bdev rules | sed -n 1p | grep -qE ";env=DXMT_MTL4_SERIALIZE=split(;|\$)" && ! bdev rules | sed -n 1p | grep -q DXMT_MTL4_SERIALIZE=exec'
grep -vx DXMT_MTL4_SERIALIZE=split "$AD/dev-switches.conf" >"$AD/dev-switches.conf.new" && mv "$AD/dev-switches.conf.new" "$AD/dev-switches.conf"
# compatdb.local as compatdb reads it, at step 1 (bdev rules: the rules a Play would write)
# (a Play at 5 put the step in; a rule written after the line came, Show Steam's say, loses the mark too)
printf 'step=1\nsince=5\n' >"$AD/bisect.conf"
blocal() { printf '%s\n' "$1" >"$AD/compatdb.local"; bdev rules | sed -n 1p | grep -q ';env=DXMT_DEPENDENCY_COMPRESSION=0'; }
bmark() { bdev rules | sed -n 1p | grep -qE ';env=DXMT_BISECT_PLAY=5(;|$)'; }
check "  at step 1, a compatdb.local line of mine with DXMT_MTL4_SERIALIZE (it hides the freeze step 1 looks for): step 1 stands aside, without the Play's mark" \
  eval '! blocal "exe=Gw2-64.exe;env=DXMT_MTL4_SERIALIZE=1" && ! bmark'
check "  a rule in upper case, and an entry without a value, which unsets the variable, at the end of a CRLF line: stands aside" \
  eval '! blocal "EXE=gw2-64.exe;ENV=DXMT_MTL4_SERIALIZE=1" && ! blocal "exe=Gw2-64.exe;env=DXMT_DEPENDENCY_COMPRESSION$(printf "\r")"'
check "  a rule for every program (exe=*) and one for GW2's Steam app: stands aside" \
  eval '! blocal "exe=*;env=DXMT_DEPENDENCY_COMPRESSION=0" && ! blocal "exe=steam:1284210;env=DXMT_MTL4_SERIALIZE=1"'
check "  a rule for CefHost.exe only: the step goes in, with the Play's mark" eval 'blocal "exe=CefHost.exe;env=DXMT_MTL4_SERIALIZE=1" && bmark'
rm -f "$AD/compatdb.local"
# A launch between two Plays, which rotates the session's log: a Play of a release that never
# reaches the game, then one whose game writes its own clean log, with the step's entry from a
# compatdb.local line but without the dev Play's mark
printf 'step=2\nsince=\n' >"$AD/bisect.conf"
bplay
dxlog froze
grep -v '^channel=' "$APP/Contents/Resources/app.properties" >"$BR/app.properties"
bplay
bplay
dxlog clean "DXMT_DEPENDENCY_COMPRESSION=1 DXMT_MTL4_SERIALIZE=barriers"
{ grep -v '^channel=' "$APP/Contents/Resources/app.properties"; echo channel=dev; } >"$BR/app.properties"
bplay
check "a release's Plays between: the next Play finds step 2's frozen log among the rotated ones, not the release's clean one, and moves to step 6" \
  eval '[ "$(bconf step)" = 6 ] && grep -qE "^2 froze " "$AD/bisect.conf" && ! grep -qE "^2 clean " "$AD/bisect.conf"'
dxlog clean "DXMT_DEPENDENCY_COMPRESSION=1 DXMT_MTL4_SERIALIZE=1 DXMT_BISECT_PLAY=$(bconf since)"
bplay
check "  a session whose startup line has another DXMT_MTL4_SERIALIZE (a line of the player's won): doesn't count, step 6 again" \
  eval '[ "$(bconf step)" = 6 ] && [ "$(grep -cE "^[1-8] " "$AD/bisect.conf")" = 1 ]'
# Every branch of the plan: bisect.conf at the step, a log of the outcome with the step's entry, a
# Play
btable() {
  local s o n e bad=""
  while read -r s o n; do
    printf 'step=%s\nsince=1\n' "$s" >"$AD/bisect.conf"
    if [ "$s" = 1 ]; then e=DXMT_DEPENDENCY_COMPRESSION=0; else e="DXMT_DEPENDENCY_COMPRESSION=1 $(bentry "$s")"; fi
    e="$e DXMT_BISECT_PLAY=1"
    dxlog "$o" "$e"
    bplay
    if [ "$(bconf step)" = "$n" ] && brule "$(bentry "$n")" && grep -qE "^$s $o [0-9-]+ [0-9:]+\$" "$AD/bisect.conf" &&
      { [ "$n" = stop ] || bconf since | grep -qE '^[0-9]+$'; }; then :; else bad="$bad $s-$o"; fi
  done <<EOF
$BPLAN
EOF
  [ -z "$bad" ] || { echo "wrong after:$bad"; return 1; }
}
check "every branch of the plan, from a log that froze and one that ran clean: the next step and its entry in the game's rule, or the end with DXMT_MTL4_SERIALIZE=1" btable
dxlog froze
bplay
check "the plan's end: nothing judged any more, DXMT_MTL4_SERIALIZE=1 in the rule, since= empty" \
  eval '[ "$(bconf step)" = stop ] && [ "$(grep -cE "^[1-8] " "$AD/bisect.conf")" = 1 ] && [ -z "$(bconf since)" ] && brule DXMT_MTL4_SERIALIZE=1'
dxlog clean
"$APP/Contents/Resources/session-report.sh" >"$SANDBOX/breport.txt" 2>&1
check "  session.env and the session report say where it ended" \
  eval 'grep -qxF "BISECT=ended after 8 froze; the game'"'"'s rule keeps DXMT_MTL4_SERIALIZE=1" "$LOGS/session.env" && grep -qxF "Metal 4 bisect (jdrly/dxmt#384): ended after 8 froze; the game'"'"'s rule keeps DXMT_MTL4_SERIALIZE=1" "$SANDBOX/breport.txt"'
# When DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 is active in the game's regular Metal 4 rule (#479,
# docs/adr/0039) and the DXMT fork names it, the bisect stands aside at every step and at stop (so
# a finished bisect does not force DXMT_MTL4_SERIALIZE=1, and step 1 does not re-arm), and
# bisect_ran refuses any log whose startup line ran with it. Overriding it to =0 in compatdb.local
# or dev-switches.conf lets the bisect run again; exe=* in compatdb.local does not override the
# game's rule.
printf 'version=33\n' >"$AD/dev-switches.conf"
bplay
dxlog clean "DXMT_DEPENDENCY_COMPRESSION=1 DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1"
"$APP/Contents/Resources/session-report.sh" >"$SANDBOX/breport.txt" 2>&1
check "DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 active in the game's rule at stop: bisect stands aside (no DXMT_MTL4_SERIALIZE=1), rule has DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1, log and session report say why" \
  eval 'brule none && sed -n 1p "$AD/compatdb.rules" | grep -qE ";env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1(;|\$)" && sed -n 2p "$AD/compatdb.rules" | grep -qE ";env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=(;|\$)" && [ "$(bconf step)" = stop ] && [ -z "$(bconf since)" ] && grep -qF "Metal 4 bisect: the plan'"'"'s end (DXMT_MTL4_SERIALIZE=1) stands aside: DXMT_MTL4_SERIALIZE=1 (DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 is active in the game'"'"'s rule)" "$LOGS/install.log" && grep -qxF "BISECT=ended after 8 froze; not in the game'"'"'s rule: DXMT_MTL4_SERIALIZE=1 (DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 is active in the game'"'"'s rule)" "$LOGS/session.env" && grep -qxF "Metal 4 bisect (jdrly/dxmt#384): ended after 8 froze; not in the game'"'"'s rule: DXMT_MTL4_SERIALIZE=1 (DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 is active in the game'"'"'s rule)" "$SANDBOX/breport.txt"'
rm -f "$AD/bisect.conf"
bplay
dxlog clean "DXMT_DEPENDENCY_COMPRESSION=1 DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1"
"$APP/Contents/Resources/session-report.sh" >"$SANDBOX/breport.txt" 2>&1
check "  at step 1: bisect stands aside (no DXMT_DEPENDENCY_COMPRESSION=0, no Play mark), bisect.conf stays at step 1 with since= empty, log and session report say why" \
  eval 'brule none && ! grep -q DXMT_BISECT_PLAY "$AD/compatdb.rules" && sed -n 1p "$AD/compatdb.rules" | grep -qE ";env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1(;|\$)" && [ "$(bconf step)" = 1 ] && [ -z "$(bconf since)" ] && ! grep -qE "^[1-8] " "$AD/bisect.conf" && grep -qF "Metal 4 bisect: step 1 (DXMT_DEPENDENCY_COMPRESSION=0) stands aside, and this session doesn'"'"'t count: DXMT_DEPENDENCY_COMPRESSION=0 (DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 is active in the game'"'"'s rule)" "$LOGS/install.log" && grep -qxF "BISECT=step 1, DXMT_DEPENDENCY_COMPRESSION=0 (DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 is active in the game'"'"'s rule), so this session doesn'"'"'t count; outcomes so far: none" "$LOGS/session.env" && grep -qxF "Metal 4 bisect (jdrly/dxmt#384): step 1, DXMT_DEPENDENCY_COMPRESSION=0 (DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 is active in the game'"'"'s rule), so this session doesn'"'"'t count; outcomes so far: none" "$SANDBOX/breport.txt"'
printf 'step=2\nsince=99\n' >"$AD/bisect.conf"
dxlog froze "DXMT_DEPENDENCY_COMPRESSION=1 DXMT_MTL4_SERIALIZE=barriers DXMT_BISECT_PLAY=99 DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1"
bplay
check "  a log whose startup line ran with DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 does not count or advance bisect.conf" \
  eval '[ "$(bconf step)" = 2 ] && [ -z "$(bconf since)" ] && ! grep -qE "^[1-8] " "$AD/bisect.conf"'
printf 'step=1\nsince=5\n' >"$AD/bisect.conf"
check "  overridden off in compatdb.local (Gw2-64.exe =0, uppercase CRLF, steam:1284210 =0): bisect runs again with Play mark" \
  eval 'blocal "exe=Gw2-64.exe;env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=0" && bmark && blocal "EXE=gw2-64.exe;ENV=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=0$(printf "\r")" && bmark && blocal "exe=steam:1284210;env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=0" && bmark'
check "  exe=* =0 in compatdb.local does not override the game's rule: bisect still stands aside" \
  eval '! blocal "exe=*;env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=0" && ! bmark'
rm -f "$AD/compatdb.local"
printf 'version=33\nDXMT_MTL4_RENDER_FENCE_ALL_STAGES=0\n' >"$AD/dev-switches.conf"
check "  set to =0 in dev-switches.conf: bisect runs again with Play mark" \
  eval 'bdev rules | sed -n 1p | grep -q ";env=DXMT_DEPENDENCY_COMPRESSION=0" && bmark'
check "  with =0 in dev-switches.conf, active via compatdb.local (Gw2-64.exe, uppercase CRLF, exe=steam:1284210): stands aside without Play mark" \
  eval '! blocal "exe=Gw2-64.exe;env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1" && ! bmark && ! blocal "EXE=gw2-64.exe;ENV=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1$(printf "\r")" && ! blocal "exe=steam:1284210;env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1" && ! bmark'
bplay
check "  and compatdb.local stand-aside logs and records compatdb.local as the reason" \
  eval 'grep -qF "DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 is active in compatdb.local" "$LOGS/install.log" && grep -qF "DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 is active in compatdb.local" "$LOGS/session.env"'
printf 'step=1\nsince=5\n' >"$AD/bisect.conf"
check "  compatdb.local for CefHost.exe only while dev-switches.conf has =0: bisect still runs with Play mark" \
  eval 'blocal "exe=CefHost.exe;env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1" && bmark'
rm -f "$AD/compatdb.local"
printf 'version=33\nDXMT_MTL4_RENDER_FENCE_ALL_STAGES=1\n' >"$AD/dev-switches.conf"
bplay
check "  explicitly set to =1 in dev-switches.conf: stands aside and records dev-switches.conf as the reason" \
  eval 'brule none && grep -qF "DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 is active in dev-switches.conf" "$LOGS/install.log" && grep -qF "DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 is active in dev-switches.conf" "$LOGS/session.env"'
printf 'version=33\n' >"$AD/dev-switches.conf"
bdxmt DXMT_MTL4_SERIALIZE DXMT_DEPENDENCY_COMPRESSION
rm -f "$AD/bisect.conf"
bplay
check "  with an older DXMT fork that does not name DXMT_MTL4_RENDER_FENCE_ALL_STAGES: bisect still runs" \
  eval 'brule DXMT_DEPENDENCY_COMPRESSION=0 && ! grep -q DXMT_MTL4_RENDER_FENCE_ALL_STAGES "$AD/compatdb.rules" && [ "$(bconf step)" = 1 ] && bconf since | grep -qE "^[0-9]+\$"'
# A release: the copy's app.properties without a channel line, with a bisect.conf a development
# build left at step 2
grep -v '^channel=' "$APP/Contents/Resources/app.properties" >"$BR/app.properties"
printf 'step=2\nsince=1\n' >"$AD/bisect.conf"
cp -p "$AD/bisect.conf" "$SANDBOX/bisect.keep"
dxlog froze
bplay
check "a release build's Play: bisect.conf as it was, none of the plan's entries in the rule, no BISECT line in session.env" \
  eval 'same "$AD/bisect.conf" "$SANDBOX/bisect.keep" && brule none && ! grep -q "^BISECT=" "$LOGS/session.env"'
rm -f "$AD/bisect.conf" "$AD/dev-switches.conf"
rm -rf "$BDCD" "$BDED" && cp -Rp "$SANDBOX/bdcd.keep" "$BDCD" && cp -Rp "$SANDBOX/bded.keep" "$BDED"
cp -p "$SANDBOX/bsettings.keep" "$AD/settings.conf"
rm -rf "$BR"

