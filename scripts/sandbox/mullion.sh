# shellcheck shell=bash disable=SC2034,SC2154
# Mullion in the place of my DXMT fork (docs/adr/0050). Slice mullion, group settings.

section "Mullion (set dxmt mullion)"
# No build carries it, so the area adds a stand-in components/mullion to the clone of the app and
# takes it out again at its end.
MU="$COMP/mullion" DXG="$ENG/lib/wine/dxgi" MUR="$SANDBOX/mullion"
mkdir -p "$MUR"
# tree_sums <dir>: its links with their targets and its files with their sha256
tree_sums() { (cd "$1" && { find . -type l -exec ls -l {} + | sed 's/.* \.\//.\//'; find . -type f -exec shasum -a 256 {} +; } | LC_ALL=C sort); }
# mullion_state <name>: the rules, the environment and the active tree, into $MUR/<name>.*
mullion_state() { g rules >"$MUR/$1.rules"; g env >"$MUR/$1.env"; tree_sums "$DXG/dxmt" >"$MUR/$1.tree"; }
same_state() { mullion_state "$2" && same "$MUR/$1.rules" "$MUR/$2.rules" && same "$MUR/$1.env" "$MUR/$2.env" && [ -s "$MUR/$1.tree" ] && same "$MUR/$1.tree" "$MUR/$2.tree"; }
make_mullion() { # <version>
  local f
  mkdir -p "$MU/aarch64-windows" "$MU/i386-windows" "$MU/aarch64-unix"
  for f in d3d11 dxgi d3d10core winemetal; do
    printf 'Mullion %s arm64x %s\0MULLION_STATS\0MULLION_HITCH_MS\0DXMT_STATS\0' "$1" "$f" >"$MU/aarch64-windows/$f.dll"
    echo "Mullion $1 i386 $f" >"$MU/i386-windows/$f.dll"
  done
  echo "Mullion $1 winemetal.so" >"$MU/aarch64-unix/winemetal.so"
  printf '%s\ncommit: %040d\nengine: Mach9 v0.8.1 (wine-v0.8.1-macos-arm64-dev.tar.xz, sha256 7f54d2cf4fe665c07b5ed93a7cbeb1057517bff7c07b75627af0eda7bb4140a9)\n' "$1" 0 >"$MU/VERSION"
  echo "LGPL" >"$MU/LICENSE"; echo "notices" >"$MU/NOTICES"
}
# mullion_in: the active tree is the engine's with every file of components/mullion over it
mullion_in() {
  local f
  for f in $(cd "$MU" && find . -type f); do same "$MU/$f" "$DXG/dxmt/$f" || return 1; done
  [ ! -L "$DXG/dxmt/aarch64-unix/winemetal.so" ] && [ -f "$DXG/dxmt/.gw2om-dxmt" ] &&
    same "$S/lib/wine/dxgi/dxmt/aarch64-windows/d3d10.dll" "$DXG/dxmt/aarch64-windows/d3d10.dll" &&
    diff -r "$S/lib/wine/dxgi/dxmt" "$DXG/dxmt.engine" >/dev/null &&
    same "$S/lib/wine/aarch64-unix/winemetal.so" "$ENG/lib/wine/aarch64-unix/winemetal.so"
}

mullion_state before
out=$(g set dxmt mullion 2>&1) && rc=0 || rc=$?
check "a build without Mullion: set dxmt mullion refused, saying so; the setting stays fork" \
  eval '[ "$rc" = 1 ] && [ "$out" = "@error This build of the app carries no Mullion." ] && [ "$(sett dxmt)" = fork ]'
make_mullion v0.80-1-g1111111
check "a build with it: the default is my fork, and its rules, environment and tree are byte for byte the same" \
  eval '[ "$(sett dxmt)" = fork ] && same_state before bundled && ! grep -q MULLION "$MUR/bundled.rules" "$MUR/bundled.env" && [ ! -e "$AD/mullion.conf" ]'
check "  and Mullion is no row of DEV_SWITCHES (docs/adr/0009)" \
  eval 'sed -n "/^DEV_SWITCHES=\"$/,/^\"$/p" "$GW2OM" | grep -q " dxmt " && ! sed -n "/^DEV_SWITCHES=\"$/,/^\"$/p" "$GW2OM" | grep -qi mullion'

out=$(g set dxmt mullion 2>&1) && rc=0 || rc=$?
check "set dxmt mullion: its files over the engine's tree, the engine's own and my fork's next to it" \
  eval '[ "$rc" = 0 ] && mullion_in && [ "$(tree_sums "$DXG/dxmt.fork")" = "$(cat "$MUR/before.tree")" ] && [ "$(st graphics dxmt_tree mullion_version)" = yes/mullion/v0.80-1-g1111111 ] && has <(echo "$out") "^DXMT: Mullion (v0.80-1-g1111111) draws the game"'
check "  my fork's rows greyed with the reason, and set metal refused" \
  eval 'SET_OUT=$(g settings); w="off:Needs my DXMT fork, and Mullion is chosen."; [ "$(kv "$SET_OUT" metal_state metalfx_state warm_state vsync_state)" = "$w/$w/$w/$w" ] && ! "$G" set metal 4 >/dev/null 2>&1'
MU_DEBUG=$(sett debug)
g set debug off >/dev/null
printf '%s\n' "MULLION_CONFIG_FILE=$AD/mullion.conf" "MULLION_DIAG_PATH=$LOGS" MULLION_LOG_LEVEL=info "MULLION_LOG_PATH=$LOGS" \
  MULLION_RELEASE_POOL=1 MULLION_REMOTE_LAYER=1 "MULLION_SHADER_CACHE_PATH=$CACHE/mullion/steam" >"$MUR/env.want"
check "  Steam's environment: Mullion's variables, the remote layer among them, and no DXMT_ one it could fall back to" \
  eval 'g env >"$MUR/env"; grep "^MULLION_" "$MUR/env" | LC_ALL=C sort | cmp -s - "$MUR/env.want" && ! grep -q "^DXMT_" "$MUR/env"'
! mine || g set wine engine >/dev/null
! drv || g set macdrv engine >/dev/null
check "  the rules: the game's own cache and switches; CefHost.exe with a cache of its own and without the game's switches" \
  eval 'g rules | sed "s|$H|/Users/me|g; s|$APP|/Applications/$APP_NAME.app|g" | cmp -s - "$ROOT/scripts/compatdb-check/rules/mullion.rules"'
! mine || g set wine mine >/dev/null
! drv || g set macdrv mine >/dev/null
check "  each of the three shader caches is under mullion/, none is DXMT's" \
  eval '[ "$({ g env; g rules; } | tr ";" "\n" | sed -n "s/^\(env=\)\{0,1\}MULLION_SHADER_CACHE_PATH=//p" | LC_ALL=C sort | tr "\n" "|")" = "$CACHE/mullion/CefHost.exe|$CACHE/mullion/Gw2-64.exe|$CACHE/mullion/steam|" ]'
g set debug on >/dev/null
check "  Debug logging: MULLION_LOG_LEVEL=debug, still no DXMT_ variable" \
  eval 'g env >"$MUR/env"; grep -qx MULLION_LOG_LEVEL=debug "$MUR/env" && ! grep -q "^DXMT_" "$MUR/env"'
g set debug "$MU_DEBUG" >/dev/null
g set fpscap 60 >/dev/null
check "  mullion.conf: its three options and the frame cap" \
  eval '[ "$(grep -v "^#" "$AD/mullion.conf" | tr "\n" "|")" = "d3d11.sampleNaNToZero = False|d3d11.timestampQueries = False|dxgi.forceSDR = True|d3d11.preferredMaxFrameRate = 60|" ]'
g set fpscap off >/dev/null
check "  and none without a cap" eval 'has "$AD/mullion.conf" "^dxgi.forceSDR = True$" && ! grep -q preferredMaxFrameRate "$AD/mullion.conf"'

# (a development build's dev-switches.conf, edited by hand: a copy of the app's Resources whose
# channel is dev, as the area dev-switches makes them)
MRES="$SANDBOX/res-mullion"
mkdir -p "$MRES"
for f in "$APP/Contents/Resources"/*; do ln -s "$f" "$MRES/${f##*/}"; done
rm -f "$MRES/gw2om.sh" "$MRES/app.properties"
cp "$APP/Contents/Resources/gw2om.sh" "$MRES/"
{ grep -v '^channel=' "$APP/Contents/Resources/app.properties"; echo channel=dev; } >"$MRES/app.properties"
mdev() { GW2OM="$MRES/gw2om.sh" GW2_ON_MAC_DEV_SWITCHES='' "$G" rules | head -1 | tr ';' '\n' | sed -n -E '/^env=[A-Z]*_(STATS|NOPE|FOO)=/s/^env=//p' | tr '\n' ' '; }
printf 'version=999\nMULLION_STATS=0\nMULLION_NOPE=1\nDXMT_FOO=1\n' >"$AD/dev-switches.conf"
check "  hand-added dev switches: a MULLION_ one it names goes in, one it doesn't and a DXMT_ one stay out" \
  eval '[ "$(mdev)" = "MULLION_STATS=1 MULLION_STATS=0 " ]'

: >"$STANDIN_LOG"; GW2_ON_MAC_WATCH_GRACE=0 g play >/dev/null 2>&1; started
check "Play: Steam gets Mullion's variables and no DXMT_ one; session.env names Mullion and its build" \
  eval 'has "$STANDIN_LOG" "^  MULLION_REMOTE_LAYER=1$" && ! grep -q "^  DXMT_" "$STANDIN_LOG" && has "$LOGS/session.env" "^DXMT_TREE=mullion$" && has "$LOGS/session.env" "^MULLION=v0.80-1-g1111111$"'
watch_done
# (Mullion's own lines, as its tests/gw2/d3d11_stats.cpp has them: jdrly/gw2-on-mac#574)
cat >"$LOGS/Gw2-64_d3d11.log" <<'LOG'
info:  SESSION GW2 fork Mullion v0.80-1-g1111111 D3D11 FL11_1: DXMT_STATS=1 MULLION_STATS=1 MULLION_HITCH_MS=50 MULLION_GETDATA_SKIP_FLUSH=1 MULLION_LAYER_ALPHA=- MULLION_PIN_MODULE=1 MULLION_REMOTE_LAYER=1 MULLION_RELEASE_POOL=1 d3d11.timestampQueries=False d3d11.sampleNaNToZero=False cpus=8 refresh=120
info:  STATS fps=98.5 ms=10.2/40.0 cb=1.01 rp=20.0(+4.0 merged) clear=1.0 drawable=2.00/2.0 commit=0.50/0.5 sync=2.0x 1.00/1.0 stall=200 encode=1.00+3.10/24.0 latency=4.0/4.0 maxlatency=3 interval=1
info:  ENCODE enc=render:20.0,compute:5.0,blit:6.0,clear:1.0 merged=render:4.0,clear:2.0,resolve:1.0 prepare=1.00/1.0 flush=3.10/23.0
info:  COMPILE variants=3 air=1/1 built=1 failed=1 build=shader:13/10.0 pipeline:7/7.0 wait=3x 3.1/1.5 slow=1
info:  GPU gpuspan=6.00/8.0 gpugap=2.00/2.0 frames=2 incomplete=0 buffers=1.50 missing=0
info:  PRESENT presented=29.7/56.7/56.7 missed=2 starved=1 target=1x16.67 n=5 dropped=- unseen=1 nodrawable=1
info:  HITCH frame=2 ms=80.0 dxmt(ms/calls): commit=4.0/2 sync=30.0/2 present=4.0/1 presentwait=20.0/1
info:  STATS fps=60.5 ms=16.5/80.0 cb=1.01 rp=20.0(+4.0 merged) clear=1.0 drawable=2.00/2.0 commit=0.50/0.5 sync=2.0x 1.00/1.0 stall=200 encode=1.00+3.10/24.0 latency=4.0/4.0 maxlatency=3 interval=1
info:  GPU gpuspan=unavailable gpugap=unavailable frames=0 incomplete=1 buffers=2.00 missing=1
info:  PRESENT presented=- missed=- starved=- target=- n=0 dropped=- unseen=1 nodrawable=0
LOG
echo "crash in $H/Library/x of $HOME/y" >"$LOGS/Gw2-64.exe.flight"
"$APP/Contents/Resources/session-report.sh" >"$MUR/report.txt" 2>&1
sed -n '/^Mullion v/,$p' "$MUR/report.txt" >"$MUR/report.got"
cat >"$MUR/report.want" <<'WANT'
Mullion v0.80-1-g1111111 D3D11 FL11_1, 8 CPUs seen, display at 120 Hz

Frame rate: median 60.5, low (10th percentile) 60.5, min 60.5 fps (2 intervals)
Frame time: average 13.3 ms, the longest 80.0 ms
Per frame: 1.0 command buffers, 20.0 render passes; encode thread 4.10 ms
Hitches (frames over 50 ms): 1, the worst 80 ms
WANT
check "the session report reads Mullion's log: which Mullion ran, its frame rate, frame times and hitches" \
  eval 'has "$MUR/report.txt" "^DXMT that ran: Mullion, v0.80-1-g1111111$" && head -6 "$MUR/report.got" | diff "$MUR/report.want" -'
check "  its share of the hitches, the encode thread's waits and the GPU's time" \
  eval 'grep -q "^  Mullion.s time in them: .*sync 30 ms" "$MUR/report.got" && grep -qF "Mullion'"'"'s encode thread waited 3 times, about 3 ms in all, the longest 1.5 ms" "$MUR/report.got" && grep -qx "GPU: 6.00 ms a frame on average" "$MUR/report.got"'
check "  what it didn't measure is no 0, and nothing is said of Metal 4" \
  eval 'grep -qxF "Presentation: presented-to-display 29.7/56.7/56.7 ms (avg/p95/max), 2 missed, 1 starved, dropped not measured" "$MUR/report.got" && ! grep -qE "Metal 4|DXMT.s" "$MUR/report.got"'
printf 'info:  GW2 fork v0.80-441-ge02a4d6: DXMT_STATS=1 cpus=8 refresh=60\ninfo:  STATS fps=70.0 ms=16.7/24.8 cb=1.1 rp=31.7(+0.0 merged) encode=0.23+1.03/10.3\n' >"$MUR/fork.log"
check "  --compare puts it next to a log of my fork" \
  eval '"$APP/Contents/Resources/session-report.sh" --compare "$MUR/fork.log" "$LOGS/Gw2-64_d3d11.log" >"$MUR/compare.txt" && [ "$(awk "\$1 == \"fps_median\" { print \$2, \$3 }" "$MUR/compare.txt")" = "70.0 60.5" ]'
collect
check "Collect Logs: mullion.conf, Mullion's log and flight dump, the home folder taken out of them" \
  eval 'same "$Z/mullion.conf" "$AD/mullion.conf" && has "$Z/logs/Gw2-64_d3d11.log" "GW2 fork Mullion" && has "$Z/logs/Gw2-64.exe.flight" "^crash in ~/Library/x of ~/y$" && no_home "$Z"'
check "  and its tree's mark and VERSION in system-info.txt" \
  eval 'has "$Z/system-info.txt" "DXMT tree dxmt: Mullion v0.80-1-g1111111," && has "$Z/system-info.txt" "^    commit: 0000000"'

mkdir -p "$CACHE/mullion/Gw2-64.exe" && echo shaders >"$CACHE/mullion/Gw2-64.exe/shaders_320.v1.db"
g reset-shaders >/dev/null 2>&1
check "reset-shaders empties Mullion's cache too" eval '[ -d "$CACHE/mullion/Gw2-64.exe" ] && [ -z "$(ls -A "$CACHE/mullion/Gw2-64.exe")" ]'

out=$(g set dxmt fork 2>&1) && rc=0 || rc=$?
check "set dxmt fork: my fork's tree, rules and environment again, byte for byte" eval '[ "$rc" = 0 ] && same_state before after && [ "$(st graphics)" = yes ]'
check "  and dev-switches.conf's MULLION_ lines stay out of its rule" eval '! mdev | grep -q MULLION'
# Another build of Mullion in the app, then an app without it (an older build, or a later one that
# dropped it), with Mullion still in the engine
g set dxmt mullion >/dev/null
make_mullion v0.80-2-g2222222
check "a newer Mullion in the app: graphics=switch, and the rules stay Mullion's until the tree is replaced" \
  eval '[ "$(st graphics dxmt_tree)" = switch/oldmullion ] && has <(g rules) "^exe=Gw2-64.exe;env=MULLION_SHADER_CACHE_PATH="'
: >"$STANDIN_LOG"; GW2_ON_MAC_WATCH_GRACE=0 g play >/dev/null 2>&1; started; watch_done
check "  the next Play puts it in" eval 'mullion_in && [ "$(st graphics dxmt_tree)" = yes/mullion ]'
rm -rf "$MU"
check "an app without Mullion: the setting reads fork and graphics=switch" [ "$(st dxmt graphics dxmt_tree)" = fork/switch/oldmullion ]
: >"$STANDIN_LOG"; GW2_ON_MAC_WATCH_GRACE=0 g play >/dev/null 2>&1; started; watch_done
check "  the next Play puts my fork back, byte for byte" eval 'same_state before healed && has "$LOGS/session.env" "^DXMT_TREE=fork$"'
# (what the areas after this one start from)
rm -rf "$DXG/dxmt.mullion" "$AD/mullion.conf" "$AD/dev-switches.conf" "$MRES"
rm -f "$LOGS"/Gw2-64_d3d11.log* "$LOGS/Gw2-64.exe.flight" "$LOGS"/session.* "$LOGS"/wine.log*
