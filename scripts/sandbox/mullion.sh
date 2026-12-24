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
    echo "Mullion $1 arm64x $f" >"$MU/aarch64-windows/$f.dll"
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
  "MULLION_SHADER_CACHE_PATH=$CACHE/mullion/steam" >"$MUR/env.want"
check "  Steam's environment: Mullion's config, log, dump and cache paths, no other variable of it and no DXMT_ one it could fall back to" \
  eval 'g env >"$MUR/env"; grep "^MULLION_" "$MUR/env" | LC_ALL=C sort | cmp -s - "$MUR/env.want" && ! grep -q "^DXMT_" "$MUR/env"'
! mine || g set wine engine >/dev/null
! drv || g set macdrv engine >/dev/null
check "  the rules: the game's own cache and CefHost.exe's, and no switch of Mullion's" \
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
check "  mullion.conf: the frame cap and nothing else" \
  eval '[ "$(grep -v "^#" "$AD/mullion.conf")" = "d3d11.preferredMaxFrameRate = 60" ]'
g set fpscap off >/dev/null
check "  and no option without a cap" eval '[ -s "$AD/mullion.conf" ] && ! grep -q -v "^#" "$AD/mullion.conf"'

# (a development build's dev-switches.conf, edited by hand: a copy of the app's Resources whose
# channel is dev, as the area dev-switches makes them)
MRES="$SANDBOX/res-mullion"
mkdir -p "$MRES"
for f in "$APP/Contents/Resources"/*; do ln -s "$f" "$MRES/${f##*/}"; done
rm -f "$MRES/gw2om.sh" "$MRES/app.properties"
cp "$APP/Contents/Resources/gw2om.sh" "$MRES/"
{ grep -v '^channel=' "$APP/Contents/Resources/app.properties"; echo channel=dev; } >"$MRES/app.properties"
mdev() { GW2OM="$MRES/gw2om.sh" GW2_ON_MAC_DEV_SWITCHES='' "$G" rules | head -1 | tr ';' '\n' | sed -n -E '/^env=[A-Z]*_FOO=/s/^env=//p' | tr '\n' ' '; }
printf 'version=999\nMULLION_FOO=1\nDXMT_FOO=1\n' >"$AD/dev-switches.conf"
check "  a DXMT_ line added to dev-switches.conf stays out: Mullion would read it as MULLION_FOO" \
  eval '[ "$(mdev)" = "MULLION_FOO=1 " ]'

: >"$STANDIN_LOG"; GW2_ON_MAC_WATCH_GRACE=0 g play >/dev/null 2>&1; started
check "Play: Steam gets Mullion's variables and no DXMT_ one; session.env names Mullion and its build" \
  eval 'has "$STANDIN_LOG" "^  MULLION_SHADER_CACHE_PATH=$CACHE/mullion/steam$" && ! grep -q "^  DXMT_" "$STANDIN_LOG" && has "$LOGS/session.env" "^DXMT_TREE=mullion$" && has "$LOGS/session.env" "^MULLION=v0.80-1-g1111111$"'
watch_done
# (lines of jdrly/mullion 835880ef's log; the session is older than what it wrote)
cat >"$LOGS/Gw2-64_d3d11.log" <<LOG
info:  Found config file: $AD/mullion.conf
info:  Using feature level D3D_FEATURE_LEVEL_11_1
info:  shader cache: codegen 0123456789ab, macOS 27.2.0, version 29273397577908224
LOG
echo "crash in $H/Library/x of $HOME/y" >"$LOGS/Gw2-64.exe.flight"
echo "in $H/Library/x" >"$LOGS/mullion-4242.diag"; echo old >"$LOGS/mullion-4141.diag"
touch -t 202601020000 "$LOGS/session.env"; touch -t 202601010000 "$LOGS/mullion-4141.diag"
"$APP/Contents/Resources/session-report.sh" >"$MUR/report.txt" 2>&1
check "the session report: which Mullion ran, and what it doesn't measure said so, never a 0" \
  eval 'has "$MUR/report.txt" "^DXMT that ran: Mullion, v0.80-1-g1111111$" && has "$MUR/report.txt" "^Frame rate, frame times, hitches and compile waits: not measured" && ! grep -qE "^Frame rate: |^Hitches|my DXMT fork" "$MUR/report.txt"'
check "  its profile of this session named, with what reads it; an older one not" \
  eval 'has "$MUR/report.txt" "^Its profile: mullion-4242.diag, .*mullion-diag report" && ! grep -q 4141 "$MUR/report.txt"'
collect
check "Collect Logs: mullion.conf, Mullion's log, flight dump and profile, the home folder taken out of them" \
  eval 'same "$Z/mullion.conf" "$AD/mullion.conf" && has "$Z/logs/Gw2-64_d3d11.log" "shader cache: codegen" && has "$Z/logs/Gw2-64.exe.flight" "^crash in ~/Library/x of ~/y$" && has "$Z/logs/mullion-4242.diag" "^in ~/Library/x$" && no_home "$Z"'
check "  and its tree's mark and VERSION in system-info.txt" \
  eval 'has "$Z/system-info.txt" "DXMT tree dxmt: Mullion v0.80-1-g1111111," && has "$Z/system-info.txt" "^    commit: 0000000"'

mkdir -p "$CACHE/mullion/Gw2-64.exe" && echo shaders >"$CACHE/mullion/Gw2-64.exe/shaders_320.v1.db"
g reset-shaders >/dev/null 2>&1
check "reset-shaders empties Mullion's cache too" eval '[ -d "$CACHE/mullion/Gw2-64.exe" ] && [ -z "$(ls -A "$CACHE/mullion/Gw2-64.exe")" ]'

out=$(g set dxmt fork 2>&1) && rc=0 || rc=$?
check "set dxmt fork: my fork's tree, rules and environment again, byte for byte" eval '[ "$rc" = 0 ] && same_state before after && [ "$(st graphics)" = yes ]'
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
rm -f "$LOGS"/Gw2-64_d3d11.log* "$LOGS/Gw2-64.exe.flight" "$LOGS"/mullion-*.diag "$LOGS"/session.* "$LOGS"/wine.log*
