# shellcheck shell=bash disable=SC2034,SC2154
# Mullion, the driver of every build: its tree in the engine, its options, and what earlier versions
# left (docs/adr/0054). Slice mullion, group addons.

section "Mullion in the engine (lib/wine/dxgi/dxmt)"
DXG="$ENG/lib/wine/dxgi"
MUV="$(sed -n 1p "$COMP/mullion/VERSION")"
# old_fork [engine]: the engine as 0.2.x left it with my DXMT fork in use, the engine's own next to
# it; with "engine", as it left it with the engine's own DXMT chosen
old_fork() {
  rm -rf "$DXG"
  mkdir -p "$DXG"
  cp -Rp "$S/lib/wine/dxgi/dxmt" "$DXG/dxmt.engine"
  cp -Rp "$S/lib/wine/dxgi/dxmt" "$DXG/dxmt.fork"
  local f
  for f in aarch64-windows/d3d11.dll i386-windows/d3d11.dll aarch64-unix/winemetal.so VERSION LICENSE COPYING.LIB; do
    rm -f "$DXG/dxmt.fork/$f"; echo "my fork's $f" >"$DXG/dxmt.fork/$f"
  done
  echo v0.80-492-g1dcb12d >"$DXG/dxmt.fork/.gw2om-dxmt"
  if [ "${1:-}" = engine ]; then mv "$DXG/dxmt.engine" "$DXG/dxmt"; else mv "$DXG/dxmt.fork" "$DXG/dxmt"; fi
}
dxg_sums() { (cd "$DXG" && { find . -type l -exec ls -l {} + | sed 's/.* \.\//.\//'; find . -type f -exec shasum -a 256 {} +; } | LC_ALL=C sort); }
# play_out: Play's output in $MUP, its exit status in rc
MUP="$SANDBOX/mullion-play.txt"
play_out() { : >"$STANDIN_LOG"; rc=0; GW2_ON_MAC_WATCH_GRACE=0 "$G" play >"$MUP" 2>&1 || rc=$?; [ "$rc" != 0 ] || { started; watch_done; }; }

check "after the install: Mullion's files over the engine's tree, the engine's own next to it" \
  eval 'dxgi_is mullion && [ "$(st graphics mullion_tree mullion_version)" = "yes/mullion/$MUV" ]'
for from in "" engine; do
  old_fork "$from"
  check "0.2.x's engine, $([ -n "$from" ] && echo "the engine's own DXMT chosen" || echo "my DXMT fork in use"): graphics=switch" \
    eval '[ "$(st graphics)" = switch ]'
  play_out
  check "  the next Play puts Mullion in, removes the fork's tree and starts the game" \
    eval '[ "$rc" = 0 ] && dxgi_is mullion && has "$MUP" "Mullion ($MUV) draws the game" && has "$STANDIN_LOG" "^wine "'
done
echo "Mullion v0.4-1-g1111111 $(printf %040d 1)" >"$DXG/dxmt/.gw2om-dxmt"; echo "an earlier build" >"$DXG/dxmt/aarch64-windows/d3d11.dll"
check "an earlier build of Mullion in the engine: graphics=switch, and Repair puts this app's in" \
  eval '[ "$(st graphics mullion_tree)" = switch/old ] && g repair >/dev/null 2>&1 && dxgi_is mullion'

# Files that aren't this app's Mullion: no session starts, until Repair
for bad in "d3d11.dll changed" "winemetal.so a link" "a file missing" "a file of no one's" "no mark"; do
  case "$bad" in
    "d3d11.dll changed") echo tampered >>"$DXG/dxmt/aarch64-windows/d3d11.dll" ;;
    "winemetal.so a link") rm -f "$DXG/dxmt/aarch64-unix/winemetal.so" && ln -s "$COMP/mullion/aarch64-unix/winemetal.so" "$DXG/dxmt/aarch64-unix/winemetal.so" ;;
    "a file missing") rm -f "$DXG/dxmt/i386-windows/dxgi.dll" ;;
    "a file of no one's") echo mine >"$DXG/dxmt/aarch64-windows/other.dll" ;;
    "no mark") rm -f "$DXG/dxmt/.gw2om-dxmt" ;;
  esac
  before=$(dxg_sums)
  play_out
  check "$bad: Play refused, asking for Repair, no Wine started, the tree as it was" \
    eval '[ "$rc" != 0 ] && [ "$(st graphics)" = other ] && has "$MUP" "^@error The engine.s Direct3D files aren.t this app.s Mullion. Click Repair.$" && ! has "$STANDIN_LOG" "^wine " && [ "$(dxg_sums)" = "$before" ]'
  g repair >"$SANDBOX/mullion-repair.txt" 2>&1
  check "  Repair puts Mullion in again" eval 'dxgi_is mullion && has "$SANDBOX/mullion-repair.txt" "^@done .* The game draws with Mullion ($MUV)"'
done
# The app's own components changed after the build: nothing of them goes in
old_fork
mv "$COMP/mullion" "$SANDBOX/mullion.keep"
before=$(dxg_sums)
play_out
check "an app without Mullion's files: Play refused, no Wine started, the engine's trees as they were" \
  eval '[ "$rc" != 0 ] && has "$MUP" "^@error " && ! has "$STANDIN_LOG" "^wine " && [ "$(dxg_sums)" = "$before" ]'
mv "$SANDBOX/mullion.keep" "$COMP/mullion"
# A folder next to the tree that isn't the app's: never removed
echo "someone's" >"$DXG/dxmt.fork.note"; mkdir -p "$DXG/dxmt.fork"; echo "someone's" >"$DXG/dxmt.fork/notes.txt"
play_out
check "files the app doesn't know in dxmt.fork: Mullion goes in, that folder stays" \
  eval '[ "$rc" = 0 ] && [ "$(st graphics)" = yes ] && has "$DXG/dxmt.fork/notes.txt" someone && has "$DXG/dxmt.fork.note" someone && has "$LOGS/install.log" "dxmt.fork stays: it holds files"'
rm -rf "$DXG/dxmt.fork" "$DXG/dxmt.fork.note"

# Cut short: before Mullion's tree comes in, and between the two renames
P="$SANDBOX/pause-mullion"
for at in driver-built driver-aside; do
  for from in "" engine; do
    old_fork "$from"
    touch "$P"; rm -f "$P.at"
    GW2_ON_MAC_TEST_PAUSE="$P" GW2_ON_MAC_TEST_PAUSE_AT=$at "$GW2OM" play >"$SANDBOX/mullion-cut.txt" 2>&1 & kp=$!
    wait_file "$P.at"
    kill -KILL $kp 2>/dev/null || true; wait $kp 2>/dev/null || true; rm -f "$P" "$P.at"
    check "killed at $at, from ${from:-my fork}: Mullion isn't in yet, its tree waits whole next to it" \
      eval '[ "$(st graphics)" = switch ] && [ -f "$DXG/dxmt.mullion.new/.gw2om-dxmt" ] && { [ "$at" = driver-built ] || [ ! -e "$DXG/dxmt" ]; }'
    play_out
    check "  the next Play finishes it and starts the game" eval '[ "$rc" = 0 ] && dxgi_is mullion && has "$STANDIN_LOG" "^wine "'
  done
done

# Mullion's mark in the engine's own tree, as after a swap by hand: an answer, and no call of
# driver_tree in itself
cp -p "$DXG/dxmt/.gw2om-dxmt" "$DXG/dxmt.engine/.gw2om-dxmt"
check "Mullion's mark in dxmt.engine: status says other, for Repair, without running out of processes" \
  eval '[ "$("$GW2OM" status 2>"$SANDBOX/mullion-status.txt" | sed -n "s/^graphics=//p")" = other ] && ! grep -qi fork "$SANDBOX/mullion-status.txt"'
rm -f "$DXG/dxmt.engine/.gw2om-dxmt"

# The last session's Wine still there after the update: it runs on the old tree, so nothing changes under
# it (with ArenaNet's sign-in, which needs nothing from that Wine)
g set account arenanet >/dev/null
old_fork
before=$(dxg_sums)
mv "$ENG/bin/wineserver" "$ENG/bin/wineserver.keep" && cp "$SANDBOX/sleeper" "$ENG/bin/wineserver"
"$ENG/bin/wineserver" 300 & sp=$!
play_out
check "Wine still there on an earlier version's driver: Play refused, asking to wait, the trees as they were" \
  eval '[ "$rc" != 0 ] && has "$MUP" "^@error .*Wait a few seconds for it to end" && ! has "$STANDIN_LOG" "^wine " && [ "$(dxg_sums)" = "$before" ]'
kill $sp 2>/dev/null || true; wait $sp 2>/dev/null || true
mv -f "$ENG/bin/wineserver.keep" "$ENG/bin/wineserver"
play_out
check "  Wine gone: Mullion goes in, and the game starts" eval '[ "$rc" = 0 ] && dxgi_is mullion'
g set account steam >/dev/null

section "Mullion's options and the retired settings"
# conf: mullion.conf without its comments, its lines joined by |
conf() { grep -v '^#' "$AD/mullion.conf" | tr '\n' '|'; }
g set metalfx off >/dev/null
for cap in 30 45 60 90 120; do
  g set fpscap $cap >/dev/null
  check "mullion.conf at a cap of $cap" [ "$(conf)" = "d3d11.preferredMaxFrameRate = $cap|" ]
done
g set metalfx on >/dev/null
check "  with MetalFX: the cap and the interface's upscaling, nothing else" [ "$(conf)" = "d3d11.preferredMaxFrameRate = 120|d3d11.metalSpatialUpscale = True|" ]
g set fpscap off >/dev/null
check "  no cap: the upscaling alone" [ "$(conf)" = "d3d11.metalSpatialUpscale = True|" ]
g set metalfx off >/dev/null
check "  neither: no option" eval '[ -s "$AD/mullion.conf" ] && [ -z "$(conf)" ]'
check "a cap of 40 refused" eval '! "$G" set fpscap 40 >/dev/null 2>&1 && [ "$(sett fpscap)" = off ]'
rm -f "$AD/mullion.conf"; echo "someone's" >"$SANDBOX/other.conf"; ln -s "$SANDBOX/other.conf" "$AD/mullion.conf"
check "mullion.conf a link: Play refused, the file behind it as it was" \
  eval '! GW2_ON_MAC_WATCH_GRACE=0 "$G" play >"$MUP" 2>&1 && has "$MUP" "^@error .*mullion.conf is a folder or a link" && has "$SANDBOX/other.conf" "^someone.s$" && [ -L "$AD/mullion.conf" ]'
rm -f "$AD/mullion.conf"
for k in dxmt metal warm vsync; do
  cp "$AD/settings.conf" "$SANDBOX/mullion-settings"
  check "set $k: refused, saying it is no longer a setting, settings.conf as it was" \
    eval 'rc=0; "$G" set $k on >"$MUP" 2>&1 || rc=$?; [ "$rc" = 2 ] && has "$MUP" "^@error $k is no longer a setting: " && same "$AD/settings.conf" "$SANDBOX/mullion-settings" && ! g settings | grep -q "^$k="'
done

# 0.2.x's files, updated in place: read as they are, written back without the retired keys by the
# next real change; dxmt.conf goes only when it is the one the app wrote
cp "$AD/settings.conf" "$SANDBOX/mullion-settings"
{ grep -v -e '^fpscap=' -e '^hud=' "$SANDBOX/mullion-settings"; printf '%s\n' fpscap=60 dxmt=engine metal=3 warm=off vsync=off fpscap=40 hud=on hud=nonsense; } >"$AD/settings.conf"
cp "$AD/settings.conf" "$SANDBOX/mullion-02x"
check "0.2.x's settings.conf (dxmt, metal, warm, vsync, a cap of 40 after one of 60, an unknown value): read as a cap of 45, the unknown value as its default, the file untouched" \
  eval '[ "$(sett fpscap hud)" = 45/off ] && g status >/dev/null && same "$AD/settings.conf" "$SANDBOX/mullion-02x"'
printf '# DXMT options for Guild Wars 2, written by %s from its settings (DXMT_CONFIG_FILE).\nd3d11.preferredMaxFrameRate = 40\n' "$APP_NAME" >"$AD/dxmt.conf"
g repair >/dev/null 2>&1
check "  Repair: the retired keys gone, a cap of 45 in settings.conf and mullion.conf, the generated dxmt.conf gone" \
  eval 'grep -qx fpscap=45 "$AD/settings.conf" && ! grep -qE "^(dxmt|metal|warm|vsync)=" "$AD/settings.conf" && grep -qx settings_version=4 "$AD/settings.conf" && [ "$(grep -c "^fpscap=" "$AD/settings.conf")" = 1 ] && [ "$(conf)" = "d3d11.preferredMaxFrameRate = 45|" ] && [ ! -e "$AD/dxmt.conf" ]'
cp "$AD/settings.conf" "$SANDBOX/mullion-02x"; cp "$AD/mullion.conf" "$SANDBOX/mullion-conf"
g repair >/dev/null 2>&1
check "  a second Repair changes neither file" eval 'same "$AD/settings.conf" "$SANDBOX/mullion-02x" && same "$AD/mullion.conf" "$SANDBOX/mullion-conf"'
printf '# DXMT options for Guild Wars 2, written by %s from its settings (DXMT_CONFIG_FILE).\nd3d11.maxFeatureLevel = 11_0\n' "$APP_NAME" >"$AD/dxmt.conf"
g repair >/dev/null 2>&1
check "  a dxmt.conf I edited stays" has "$AD/dxmt.conf" maxFeatureLevel
rm -f "$AD/dxmt.conf"; ln -s "$SANDBOX/other.conf" "$AD/dxmt.conf"
g repair >/dev/null 2>&1
check "  one that is a link stays, and so does the file behind it" eval '[ -L "$AD/dxmt.conf" ] && has "$SANDBOX/other.conf" "^someone.s$"'
rm -f "$AD/dxmt.conf"
rm -f "$AD/settings.conf"
check "no settings.conf: the defaults, no cap and MetalFX as this build starts" [ "$(sett fpscap)" = off ]
cp "$SANDBOX/mullion-settings" "$AD/settings.conf"
g set fpscap off >/dev/null

check "helpers/gw2-shader-extract is bundled and signed" \
  eval 'x="$APP/Contents/Resources/helpers/gw2-shader-extract"; [ -x "$x" ] && codesign --verify "$x" 2>/dev/null'
check "each process's shader cache is a folder of its own under $APP_FOLDER/mullion" \
  eval '[ "$({ g env; g rules; } | tr ";" "\n" | sed -n "s/^\(env=\)\{0,1\}MULLION_SHADER_CACHE_PATH=//p" | LC_ALL=C sort | tr "\n" "|")" = "$MULLION_CACHE/CefHost.exe|$MULLION_CACHE/Gw2-64.exe|$MULLION_CACHE/steam|" ]'
