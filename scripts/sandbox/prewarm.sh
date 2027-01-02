# shellcheck shell=bash disable=SC2034,SC2154
# Shaders prepared before a session (docs/adr/0061). Slice prewarm, group addons.

section "Preparing shaders before a session"
# (a newer build of Mullion that brings mullion-prewarm.exe; the extractor, which has tests of its own,
# is a stand-in here that logs what it was asked and writes the end of the stream)
sessions_reset
cp -Rp "$COMP/mullion" "$SANDBOX/mullion.keep"
sed -i.bak "s/^commit: .*/commit: $(printf %040d 7)/" "$COMP/mullion/VERSION" && rm -f "$COMP/mullion/VERSION.bak"
echo "stand-in prewarm" >"$COMP/mullion/aarch64-windows/mullion-prewarm.exe"
XT="$APP/Contents/Resources/helpers/gw2-shader-extract" XTLOG="$SANDBOX/extract.log"
mv "$XT" "$SANDBOX/extract.keep"
printf '#!/bin/bash\nprintf "%%s\\n" "$@" >"%s"\n[ ! -e "%s/extract.fails" ] || exit 1\nprintf end-of-stream\n' "$XTLOG" "$SANDBOX" >"$XT"; chmod 755 "$XT"
PSTAMP="$MULLION_CACHE/Gw2-64.exe/.prewarm-stamp" PDIR="$AD/prewarm" PWH="$ENG/bin/helper"
RDB="$MULLION_CACHE/Gw2-64.exe/recipes_d3d11.db"
# prewarms <line>...: what mullion-prewarm.exe does from here on
prewarms() { printf '%s\n' "$@" >"$SANDBOX/prewarm.sh"; }
PW_WHOLE='cat >"$(dirname "$STANDIN_LOG")/prewarm.in"; printf "@cache metal=m shader=s recipe=r airconv=1\r\n@progress 0 1204\r\n@progress 1204 1204\r\n"'
prewarms "$PW_WHOLE"
# (a helper that goes on until it is ended: a process of the engine, as Wine's own are)
PW_LONG='printf "@progress 3 1204\n"; "$(dirname "$0")/helper" 60 & cat >/dev/null; wait'
helper_file() { cp "$SANDBOX/sleeper" "$PWH"; }
# pplay: a Play to its end, its output in $out; ran: it asked for the shaders to be prepared
pplay() { : >"$STANDIN_LOG"; rm -f "$XTLOG" "$SANDBOX/prewarm.in"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1) && rc=0 || rc=$?; started; watch_done; }
ran() { echo "$out" | grep -qx "@step Preparing shaders" && grep -q "^wine .*/mullion-prewarm.exe" "$STANDIN_LOG"; }
game_started() { [ "$rc" = 0 ] && grep -q '^wine .*Gw2-64.exe -provider Steam' "$STANDIN_LOG"; }
# pplay_bg: a Play that goes on in the background, up to its helper; $pp is the backend itself
pplay_bg() { : >"$STANDIN_LOG"; GW2_ON_MAC_WATCH_GRACE=0 "$GW2OM" play >"$SANDBOX/prewarm.out" 2>&1 & pp=$!; local i=0; until pgrep -f "^$PWH " >/dev/null || [ $i -ge 100 ]; do sleep 0.1; i=$((i + 1)); done; }
helper_gone() { ! pgrep -f "^$PWH " >/dev/null && [ ! -e "$PDIR/play" ] && [ ! -e "$PDIR/skip" ]; }

rm -f "$RDB"
pplay
check "a build of Mullion with mullion-prewarm.exe goes into the engine; without a list of shaders the game just starts" \
  eval 'game_started && dxgi_is mullion && ! ran && [ ! -e "$PSTAMP" ]'
echo recipes >"$RDB"
pplay
check "with Mullion's recipes: Preparing shaders, their count, then the game" \
  eval 'game_started && ran && [ "$(echo "$out" | grep -e "^@step" -e "^@progress" | tail -3 | tr "\n" "|")" = "@step Preparing shaders|@progress shaders 1204 1204|@step Starting Guild Wars 2|" ]'
check "  the extractor gets the recipes and both game files, and its stream goes to the helper through the pipe" \
  eval '[ "$(tr "\n" "|" <"$XTLOG")" = "--recipes|$RDB|--index|$PDIR/index|$(st game_dir)/Gw2-64.exe|$(st game_dir)/Gw2.dat|" ] && [ "$(cat "$SANDBOX/prewarm.in")" = end-of-stream ]'
check "  the helper: a prefix of its own, no sound, no Steam, the game's caches and options" \
  eval 'e=$(sed -n "/^wine .*prewarm.exe/,/^wine .*Gw2-64.exe/p" "$STANDIN_LOG" | sed "\$d"); for v in "WINEPREFIX=$PDIR/bottle" "WINEDLLOVERRIDES=winecoreaudio.drv=d;winemenubuilder.exe=d" MULLION_USE_DEFAULT_METAL_CACHE=1 "MULLION_SHADER_CACHE_PATH=$MULLION_CACHE/Gw2-64.exe" "MULLION_CONFIG_FILE=$AD/mullion.conf"; do echo "$e" | grep -qxF "  $v" || exit 1; done; ! echo "$e" | grep -qE "Steam|COMPATDB"'
check "  a stamp, the prefix kept for the next time, and no pipe or marker left" \
  eval 'has "$PSTAMP" "^macos=$(sw_vers -buildVersion)$" && has "$PSTAMP" "^seed=none$" && has "$PSTAMP" "^recipes=yes$" && [ -d "$PDIR/bottle" ] && [ "$(ls "$PDIR")" = bottle ]'
cp "$PSTAMP" "$SANDBOX/stamp.keep"; echo "more recipes" >>"$RDB"
pplay
check "the next Play, with more in the recipe database: straight to the game, no extractor, no helper" \
  eval 'game_started && ! ran && [ ! -e "$XTLOG" ] && ! echo "$out" | grep -q "^@step Starting" && same "$PSTAMP" "$SANDBOX/stamp.keep"'
for what in "macos=" "mac=" "mullion=" "loader=" "seed=" "game="; do
  sed "s/^$what.*/${what}before/" "$SANDBOX/stamp.keep" >"$PSTAMP"
  pplay
  check "  a stamp of another ${what%=}: prepared again" eval 'game_started && ran && same "$PSTAMP" "$SANDBOX/stamp.keep"'
done
touch -t 202601010000 "$(st game_dir)/Gw2.dat"
pplay
check "  the game's archive changed: prepared again, a new stamp" eval 'game_started && ran && ! same "$PSTAMP" "$SANDBOX/stamp.keep"'

mkdir -p "$COMP/shaders"; echo seed >"$COMP/shaders/seed.mulld11s"
pplay
check "a seed the app doesn't pin counts for nothing" eval 'game_started && ! ran'
GW2_ON_MAC_SHADER_SEED_SHA256="$(shasum -a 256 "$COMP/shaders/seed.mulld11s" | cut -d' ' -f1)"; export GW2_ON_MAC_SHADER_SEED_SHA256
mv "$RDB" "$SANDBOX/recipes.keep"
pplay
check "a pinned seed without recipes: the extractor and the helper get it" \
  eval 'game_started && ran && [ "$(sed -n 1,2p "$XTLOG" | tr "\n" "|")" = "--seed|$COMP/shaders/seed.mulld11s|" ] && grep "^wine .*prewarm.exe" "$STANDIN_LOG" | grep -qF -- "--seed Z:$(winf "$COMP/shaders/seed.mulld11s") --seed-sha256 $GW2_ON_MAC_SHADER_SEED_SHA256 --timeout" && has "$PSTAMP" "^seed=$GW2_ON_MAC_SHADER_SEED_SHA256$" && has "$PSTAMP" "^recipes=no$"'
echo tampered >>"$COMP/shaders/seed.mulld11s"; rm -f "$PSTAMP"
pplay
check "  one that isn't the pinned file never reaches the helper, and the game starts" \
  eval 'game_started && ! grep -q "prewarm.exe" "$STANDIN_LOG" && [ ! -e "$PSTAMP" ]'
mv "$SANDBOX/recipes.keep" "$RDB"
pplay
check "  with recipes too: they are prepared without it, and the stamp says there was no seed" \
  eval 'game_started && ran && ! grep -qe --seed "$XTLOG" && has "$PSTAMP" "^seed=none$"'
unset GW2_ON_MAC_SHADER_SEED_SHA256; rm -rf "$COMP/shaders"

rm -f "$PSTAMP"; mkdir "$PDIR/play"
pplay
check "a marker that can't be written: no helper starts, and the game does" eval 'game_started && ! ran && [ ! -e "$PSTAMP" ]'
rmdir "$PDIR/play"

for what in "the helper" "the extractor" "the time"; do
  prewarms "$PW_WHOLE"; rm -f "$PSTAMP"
  case "$what" in
    "the helper") prewarms "$PW_WHOLE; exit 3" ;;
    "the extractor") touch "$SANDBOX/extract.fails" ;;
    "the time") helper_file; prewarms "$PW_LONG"; export GW2_ON_MAC_PREWARM_LIMIT=1 ;;
  esac
  pplay
  check "$what fails: the game starts all the same, with no stamp, no helper and no half-made prefix left" \
    eval 'game_started && ran && [ ! -e "$PSTAMP" ] && helper_gone && [ ! -e "$PDIR/bottle" ]'
  rm -f "$SANDBOX/extract.fails" "$PWH"; unset GW2_ON_MAC_PREWARM_LIMIT
done

# While they are prepared
helper_file; prewarms "$PW_LONG"
check "skip-prewarm with nothing to skip: done, and nothing changes" eval 'g skip-prewarm | grep -q "^@done " && [ ! -e "$PDIR/skip" ]'
pplay_bg
check "while shaders are prepared, status says so, not a session" [ "$(st busy)" = prewarm ]
check "  nothing changes under it: no second Play, Repair, Reset shader caches or End leftovers" \
  eval 'for c in play repair reset-shaders end-leftovers; do o=$(g $c 2>&1) && exit 1; echo "$o" | grep -q "^@error " || exit 1; done; pgrep -f "^$PWH " >/dev/null && kill -0 "$pp"'
check "  a setting that needs the game closed waits" sh -c "! '$G' set arcdps on >/dev/null 2>&1"
check "  Skip, twice" eval 'g skip-prewarm | grep -q "^@done " && g skip-prewarm | grep -q "^@done "'
wait "$pp" && rc=0 || rc=$?
out=$(cat "$SANDBOX/prewarm.out"); started; watch_done
check "  ends only the helper: the same Play starts the game, and no stamp is left" \
  eval 'game_started && echo "$out" | grep -qx "@progress shaders 3 1204" && echo "$out" | grep -q "^@done " && helper_gone && [ ! -e "$PSTAMP" ]'
pplay_bg; kill "$pp"; wait "$pp" 2>/dev/null; rc=$?
check "a Play ended while it prepares: its helper goes with it, and no game starts" \
  eval '[ "$rc" = 143 ] && helper_gone && ! grep -q "^wine .*Gw2-64.exe -provider" "$STANDIN_LOG" && [ "$(st busy)" = none ]'
pplay_bg; kill -KILL "$pp"; wait "$pp" 2>/dev/null
check "one that is killed leaves a marker that counts for nothing" eval '[ -e "$PDIR/play" ] && [ "$(st busy)" != prewarm ]'
prewarms "$PW_WHOLE"
# (its wineserver, which takes a while to end)
mv "$ENG/bin/wineserver" "$SANDBOX/wineserver.keep"; cp "$SANDBOX/sleeper" "$ENG/bin/wineserver"
( "$ENG/bin/wineserver" 4 & )
pplay
check "  the next Play waits for its Wine to end, clears it away, prepares the shaders and starts the game" \
  eval 'game_started && ran && helper_gone && [ -e "$PSTAMP" ] && ! pgrep -f "^$ENG/bin/wineserver " >/dev/null'
mv -f "$SANDBOX/wineserver.keep" "$ENG/bin/wineserver"
g reset-shaders >/dev/null 2>&1
check "Reset shader caches takes the stamp too" [ ! -e "$PSTAMP" ]

# (as it was: the next areas go on from this install)
rm -rf "$COMP/mullion" "$PWH" "$PDIR"; mv "$SANDBOX/mullion.keep" "$COMP/mullion"; mv -f "$SANDBOX/extract.keep" "$XT"
pplay
check "a build of Mullion without mullion-prewarm.exe again: out of the engine, and the game starts as before" \
  eval 'game_started && ! ran && dxgi_is mullion && [ ! -e "$ENG/lib/wine/dxgi/dxmt/aarch64-windows/mullion-prewarm.exe" ]'
