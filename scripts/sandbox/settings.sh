# shellcheck shell=bash disable=SC2034,SC2154
# The settings: defaults, every key, the environment they make. Slice settings, group settings.

section "Settings"
SET_OUT=$(g settings)
check "defaults: warm on, fastlocks on, ncpu 8, uiscale off, cinematic dialogue off" \
  [ "$(kv "$SET_OUT" warm fastlocks ncpu uiscale uiscale_cinema)" = on/on/8/off/off ]
check "  settings.conf of a fresh install: settings_version=4, fastlocks on, dxmt fork, wine, macdrv and fex mine" \
  eval 'grep -qx settings_version=4 "$AD/settings.conf" && grep -qx fastlocks=on "$AD/settings.conf" && grep -qx dxmt=fork "$AD/settings.conf" && grep -qx wine=mine "$AD/settings.conf" && grep -qx macdrv=mine "$AD/settings.conf" && grep -qx fex=mine "$AD/settings.conf"'

check "default: Steam in the background on" [ "$(kv "$SET_OUT" steambg)" = on ]
check "default: Quit Steam when the game quits on" [ "$(kv "$SET_OUT" quitsteam)" = on ]
check "settings: a state for each of the 29 keys" [ "$(printf '%s\n' "$SET_OUT" | grep -cE '^[a-z_]+_state=(ok|off:.+)$')" = 29 ]
# Launcher frames left Settings in #446 (docs/adr/0035): a settings.conf with its key reads as
# before, and the next write drops the line
cp "$AD/settings.conf" "$SANDBOX/settings.lf"
echo launcherframes=off >>"$AD/settings.conf"
check "  a settings.conf with launcherframes=off: read without error, no such setting, the line gone at the next write" \
  eval 'g settings >"$SANDBOX/lf-settings.txt" && ! grep -q "^launcherframes" "$SANDBOX/lf-settings.txt" && ! "$G" set launcherframes on >/dev/null 2>&1 && g set hud off >/dev/null && ! grep -q "^launcherframes=" "$AD/settings.conf"'
cp "$SANDBOX/settings.lf" "$AD/settings.conf"
# (greyed: the ones a later step brings, and those that need a file of mine this app hasn't, in
# SETTING_KEYS' order)
OFF=""
mine || OFF="${OFF}fastlocks "
# (the components archive's addon predates the launcher's size: docs/adr/0035)
LC_ALL=C grep -aqF 'gw2-on-mac ui-scale launcher-size' "$COMP/ui-scale/version.dll" || OFF="${OFF}launcher "
scale || OFF="${OFF}mousespeed "
mine || OFF="${OFF}wine jobwakes "
drv || OFF="${OFF}macdrv "
mine || OFF="${OFF}eventpool "
fexb || OFF="${OFF}fex "
check "  off: ${OFF:-none}" \
  [ "$(printf '%s\n' "$SET_OUT" | sed -n 's/^\([a-z_]*\)_state=off:.*/\1/p' | tr '\n' ' ')" = "$OFF" ]
if mine; then
  check "  wine=mine, jobwakes, eventpool and fastlocks on by default, all ok" \
    [ "$(kv "$SET_OUT" wine wine_state jobwakes jobwakes_state eventpool eventpool_state fastlocks fastlocks_state)" = mine/ok/on/ok/on/ok/on/ok ]
else
  check "  with their reasons; set wine engine and set jobwakes, eventpool and fastlocks refused" \
    eval '[ "$(kv "$SET_OUT" wine_state)" = "off:This build of the app has no Wine build of mine." ] && [ "$(kv "$SET_OUT" jobwakes_state)" = "off:Needs my Wine build, which this build of the app doesn'"'"'t have." ] && [ "$(kv "$SET_OUT" eventpool_state)" = "$(kv "$SET_OUT" jobwakes_state)" ] && [ "$(kv "$SET_OUT" fastlocks_state)" = "$(kv "$SET_OUT" jobwakes_state)" ] && ! "$G" set wine engine >/dev/null 2>&1 && ! "$G" set jobwakes off >/dev/null 2>&1 && ! "$G" set eventpool off >/dev/null 2>&1 && ! "$G" set fastlocks on >/dev/null 2>&1'
fi
if drv; then
  check "  macdrv=mine by default, ok; mousespeed=1" [ "$(kv "$SET_OUT" macdrv macdrv_state mousespeed)" = mine/ok/1 ]
  if scale; then
    check "  mousespeed ok" [ "$(kv "$SET_OUT" mousespeed_state)" = ok ]
  else
    check "  mousespeed greyed: my winemac.so's VERSION doesn't list its switch" \
      [ "$(kv "$SET_OUT" mousespeed_state)" = "off:My Mac driver in this app (jdrly/wine ${MYDRV_COMMIT:0:11}) doesn't have this switch." ]
  fi
else
  check "  with their reasons; set macdrv engine and set mousespeed 1.5 refused" \
    eval '[ "$(kv "$SET_OUT" macdrv_state)" = "off:This build of the app has no Mac driver of mine." ] && [ "$(kv "$SET_OUT" mousespeed_state)" = "off:Needs my Mac driver, which this build of the app doesn'"'"'t have." ] && ! "$G" set macdrv engine >/dev/null 2>&1 && ! "$G" set mousespeed 1.5 >/dev/null 2>&1'
fi
# fex: mine by default, ok with my FEX in the app. The checks after these start from the engine's
# own FEX (set fex engine here, and in fixture_install), as they did before mine was the default;
# a release's checks of the default and of a saved engine are with the release's install
if fexb; then
  check "  fex=mine by default, ok" [ "$(kv "$SET_OUT" fex fex_state)" = mine/ok ]
  g set fex engine >/dev/null
  check "  set fex engine: the engine's own FEX, saved in settings.conf" eval 'fex_is engine && [ "$(sett fex)" = engine ] && grep -qx fex=engine "$AD/settings.conf"'
else
  check "  fex=mine by default, greyed: no FEX of mine in this app" [ "$(kv "$SET_OUT" fex fex_state)" = "mine/off:This build carries no FEX of mine." ]
fi
# settings.conf's version (SETTINGS_RESETS): a file from before version 3, as 0.2.0 and 0.2.1
# wrote it, holds fastlocks=off; it reads on, the default since version 3, and the game's rule has
# the spin (with my ntdll.so in place). The next write keeps on
cp "$AD/settings.conf" "$SANDBOX/settings.fresh"
sed -i '' -e 's/^settings_version=.*/settings_version=2/' -e 's/^fastlocks=.*/fastlocks=off/' "$AD/settings.conf"
out=$(GW2_ON_MAC_DRY_RUN=1 g play 2>&1)
check "a settings.conf at settings_version 2 (0.2.1's) with fastlocks=off: fastlocks reads on, its spin in the game's rule" \
  eval 'SET_OUT=$(g settings); [ "$(kv "$SET_OUT" fastlocks)" = on ] && { ! mine || { g rules | head -1 | grep -q ";env=WINE_HEAT_SPIN=lock=20:game,event=30:game" && echo "$out" | grep -q "^\[dry-run\] rule exe=Gw2-64.exe;.*;env=WINE_HEAT_SPIN=lock=20:game,event=30:game"; }; }'
g set hud off >/dev/null
check "  the next write keeps that and writes settings_version=4" \
  eval 'grep -qx settings_version=4 "$AD/settings.conf" && grep -qx fastlocks=on "$AD/settings.conf"'
# (a file from before version 1 holds the fastlocks=on and coolworkers=3 the arm64 line wrote while
# both rows were greyed, or an off; coolworkers, no longer a key, is read by nothing. gamemode=on,
# which every file had until the key left in #269, the same)
sed -i '' -e '/^settings_version=/d' -e 's/^fastlocks=.*/fastlocks=off/' "$AD/settings.conf"
printf 'coolworkers=3\ngamemode=on\n' >>"$AD/settings.conf"
check "a settings.conf without settings_version, fastlocks=off, coolworkers=3 and gamemode=on: fastlocks reads on" \
  eval 'SET_OUT=$(g settings); [ "$(kv "$SET_OUT" fastlocks)" = on ] && ! echo "$SET_OUT" | grep -q -e coolworkers -e "^gamemode"'
g set hud off >/dev/null
check "  the next write keeps that, writes settings_version=4 and leaves coolworkers and gamemode out" \
  eval 'grep -qx settings_version=4 "$AD/settings.conf" && grep -qx fastlocks=on "$AD/settings.conf" && ! grep -q -e coolworkers -e gamemode "$AD/settings.conf"'
# a file at version 1 with the engine's own DXMT, ntdll.so and winemac.so chosen, from the rows
# version 2 took out of the window: fork, mine and mine, once
cp "$SANDBOX/settings.fresh" "$AD/settings.conf"
sed -i '' -e 's/^settings_version=.*/settings_version=1/' -e 's/^dxmt=.*/dxmt=engine/' -e 's/^wine=.*/wine=engine/' -e 's/^macdrv=.*/macdrv=engine/' "$AD/settings.conf"
echo coolworkers=off >>"$AD/settings.conf"
check "settings_version=1 with dxmt, wine and macdrv engine and a coolworkers line: read fork, mine, mine" \
  [ "$(sett dxmt wine macdrv)/$(st graphics)" = fork/mine/mine/yes ]
g set hud off >/dev/null
check "  the next write keeps them, writes settings_version=4 and leaves coolworkers out" \
  eval 'grep -qx settings_version=4 "$AD/settings.conf" && grep -qx dxmt=fork "$AD/settings.conf" && grep -qx wine=mine "$AD/settings.conf" && grep -qx macdrv=mine "$AD/settings.conf" && ! grep -q coolworkers "$AD/settings.conf"'
sed -i '' -e 's/^settings_version=.*/settings_version=3/' -e 's/^dxmt=.*/dxmt=engine/' "$AD/settings.conf"
g set hud off >/dev/null
check "  only once: dxmt=engine in a file at version 3 stays through later writes" \
  eval '[ "$(sett dxmt)" = engine ] && grep -qx dxmt=engine "$AD/settings.conf" && grep -qx settings_version=4 "$AD/settings.conf"'
cp "$SANDBOX/settings.fresh" "$AD/settings.conf"
if mine; then
  g set fastlocks off >/dev/null; g set hud off >/dev/null
  check "  set fastlocks off in a file at version 4: stays off through later writes" \
    eval '[ "$(sett fastlocks)" = off ] && grep -qx fastlocks=off "$AD/settings.conf" && grep -qx settings_version=4 "$AD/settings.conf"'
  g set fastlocks on >/dev/null
fi
check "  rawmouse ok" [ "$(sett rawmouse_state)" = ok ]
g set rawmouse off >/dev/null
check "  rawmouse off: mousespeed greyed, saying so first; set mousespeed 1.5 refused" \
  eval '[ "$(sett mousespeed_state)" = "off:Needs Raw mouse-look, which is off." ] && ! "$G" set mousespeed 1.5 >/dev/null 2>&1'
g set rawmouse on >/dev/null
SET_OUT=$(g settings)
check "  ok for the ones my DXMT fork brings back: metal, metalfx, warm, vsync; dxmt=fork and vsync on by default" \
  [ "$(kv "$SET_OUT" metal_state metalfx_state warm_state vsync_state dxmt vsync)" = ok/ok/ok/ok/fork/on ]
check "  metal: 4 by default, in settings.conf and status; set metal 5 refused" \
  eval '[ "$(kv "$SET_OUT" metal)/$(st metal)" = 4/4 ] && grep -qx metal=4 "$AD/settings.conf" && ! "$G" set metal 5 >/dev/null 2>&1'
# (a settings.conf from before the row: no metal= line)
sed -i '' '/^metal=/d' "$AD/settings.conf"
check "  a settings.conf without the key reads 4" eval '[ "$(sett metal)" = 4 ] && g rules | sed -n 1p | grep -q ";env=DXMT_METAL4=1"'
g set hud off >/dev/null
check "  and the next write adds metal=4" eval 'grep -qx metal=4 "$AD/settings.conf"'
# (metal=3, as Install and Repair wrote it into every file while 3 was the default, at
# settings_version 1 and 2: my choice, never reset. The checks below run at Metal 3; the compatdb
# rules' Metal 4 checks set 4.)
g set metal 3 >/dev/null
sed -i '' 's/^settings_version=.*/settings_version=1/' "$AD/settings.conf"
check "  metal=3 in a file at settings_version 1 reads 3" [ "$(sett metal)" = 3 ]
g set hud off >/dev/null
check "  and stays 3 through later writes" eval '[ "$(sett metal)" = 3 ] && grep -qx metal=3 "$AD/settings.conf" && grep -qx settings_version=4 "$AD/settings.conf"'
# (that write read fex as reset, mine, at version 1: back to the engine's own, set above)
! fexb || g set fex engine >/dev/null
out=$(g set coolworkers 5 2>&1) && rc=0 || rc=$?
check "set coolworkers 5: refused as an unknown setting" eval '[ "$rc" = 2 ] && [ "$out" = "@error Unknown setting: coolworkers=5" ]'
out=$(g set gamemode off 2>&1) && rc=0 || rc=$?
check "set gamemode off: refused as an unknown setting (the key left in #269)" eval '[ "$rc" = 2 ] && [ "$out" = "@error Unknown setting: gamemode=off" ]'
# (a greyed key: mousespeed while Raw mouse-look is off)
g set rawmouse off >/dev/null
sed -i '' 's/^mousespeed=.*/mousespeed=1.5/' "$AD/settings.conf"
g set hud off >/dev/null
check "  a greyed key keeps what settings.conf says (mousespeed=1.5 by hand while Raw mouse-look is off)" \
  eval 'SET_OUT=$(g settings); [ "$(kv "$SET_OUT" mousespeed)" = 1.5 ] && grep -qx mousespeed=1.5 "$AD/settings.conf" && [ "$(kv "$SET_OUT" mousespeed_state)" = "off:Needs Raw mouse-look, which is off." ]'
sed -i '' 's/^mousespeed=.*/mousespeed=1/' "$AD/settings.conf"
g set rawmouse on >/dev/null
check "warm on: DXMT_WARM=all; off: none" sh -c "'$G' env | grep -qx DXMT_WARM=all && '$G' set warm off >/dev/null && ! '$G' env | grep -q DXMT_WARM && '$G' set warm on >/dev/null"
check "set metalfx on: DXMT_SUBSAMPLE_METALFX=1" sh -c "'$G' set metalfx on >/dev/null && '$G' env | grep -qx DXMT_SUBSAMPLE_METALFX=1 && '$G' set metalfx off >/dev/null && ! '$G' env | grep -q DXMT_SUBSAMPLE"
# the engine's own DXMT, and back (nothing runs: the tree swaps at once)
out=$(g set dxmt engine 2>&1) && rc=0 || rc=$?
check "set dxmt engine: the engine's own tree is the active one, mine waits next to it" \
  eval '[ "$rc" = 0 ] && dxgi_is engine && [ -f "$ENG/lib/wine/dxgi/dxmt.fork/.gw2om-dxmt" ] && [ "$(st graphics dxmt_tree)" = yes/engine ] && ! echo "$out" | grep -q Repair'
check "  it says which" has <(echo "$out") "^DXMT: the engine's own DXMT (athei/dxmt 1308b66e930) draws the game"
check "  warming, MetalFX, Metal and Vsync greyed with the reason; set warm, set metal and set vsync refused" \
  eval 'SET_OUT=$(g settings); [ "$(kv "$SET_OUT" warm_state)" = "off:Needs my DXMT fork, and the engine'"'"'s own DXMT is chosen." ] && [ "$(kv "$SET_OUT" metalfx_state)" = "$(kv "$SET_OUT" warm_state)" ] && [ "$(kv "$SET_OUT" metal_state)" = "$(kv "$SET_OUT" warm_state)" ] && [ "$(kv "$SET_OUT" vsync_state)" = "$(kv "$SET_OUT" warm_state)" ] && ! "$G" set warm off >/dev/null 2>&1 && ! "$G" set metal 4 >/dev/null 2>&1 && ! "$G" set vsync off >/dev/null 2>&1'
check "  none of the fork's variables in the environment" sh -c "! '$G' env | grep -qE 'DXMT_(CACHE_DIR|WARM|DEPENDENCY_COMPRESSION|SUBSAMPLE|STATS)'"
# (after the heat entries, my ntdll.so's and my Mac driver's, exactly FEX's that Debug logging adds: FEX_SILENTLOG with either
# ntdll.so, nothing with Debug logging off. The engine's own FEX is in place here, so never
# FEX_PROFILESTATS, #344)
fex_tail=""
[ "$(sett debug)" != on ] || fex_tail=";env=FEX_SILENTLOG=0"
check "  the game's shader cache: the engine's DXMT's own" has <(g rules) "^exe=Gw2-64.exe;env=DXMT_SHADER_CACHE_PATH=$DXMT_CACHE_ENGINE\(;env=WINE_[^;]*\)*$fex_tail$"
check "  wine.app untouched" [ "$(wineapp_sums "$ENG")" = "$(wineapp_sums "$S")" ]
out=$(g set dxmt fork 2>&1) && rc=0 || rc=$?
check "set dxmt fork: mine again, the engine's own kept as it ships" eval '[ "$rc" = 0 ] && dxgi_is fork && [ "$(st graphics dxmt_tree)" = yes/fork ] && ! echo "$out" | grep -q Repair'
check "  wine.app untouched" [ "$(wineapp_sums "$ENG")" = "$(wineapp_sums "$S")" ]
# My files go into the engine only when it is this app's and their records name its engine
# (engine_refusal). First an engine an earlier version of the app left: its record of the archive
# is Mach9 0.3.1's. Then my DXMT's VERSION without an engine: line, which counts as built for 0.3.1.
cp "$ENG/.gw2om-source" "$SANDBOX/gw2om-source.keep"
echo 90aff9a897ed0ff9aac44d0e06f0aecd3ee985afb38037f3f915451e51fa974e >"$ENG/.gw2om-source"
out=$(g set dxmt engine 2>&1) && rc=0 || rc=$?
check "Mach9 0.3.1's engine in place: set dxmt engine leaves the engine's files as they are, saying why" \
  eval '[ "$rc" = 0 ] && dxgi_is fork && echo "$out" | grep -qxF "@warn The engine here is Mach9 0.3.1 · Wine 11.21, and my files are built for Mach9 0.8.1 · Wine 12.0-rc2, so they stay out of it. Click Repair to put Mach9 0.8.1 · Wine 12.0-rc2 in place."'
cp "$SANDBOX/gw2om-source.keep" "$ENG/.gw2om-source"
cp "$COMP/dxmt/VERSION" "$SANDBOX/dxmt-VERSION.keep"
grep -v '^engine: ' "$SANDBOX/dxmt-VERSION.keep" >"$COMP/dxmt/VERSION"
out=$(g set dxmt engine 2>&1) && rc=0 || rc=$?
check "my DXMT's VERSION names no engine: set dxmt engine leaves my tree in place, saying why" \
  eval '[ "$rc" = 0 ] && [ -f "$ENG/lib/wine/dxgi/dxmt/.gw2om-dxmt" ] && [ -d "$ENG/lib/wine/dxgi/dxmt.engine" ] && echo "$out" | grep -qxF "@warn My DXMT fork in this app is built for Mach9 0.3.1 · Wine 11.21, not for Mach9 0.8.1 · Wine 12.0-rc2, so none of my files go into the engine."'
# Split runtime vs -dev pin: DXMT must match ENGINE_DEV_SHA256, not runtime ENGINE_SHA256 or an old engine
{ grep -v '^engine: ' "$SANDBOX/dxmt-VERSION.keep"; echo "engine: Mach9 v0.8.1 (wine-v0.8.1-macos-arm64.tar.xz, sha256 8919bf14223fe977c82be975122d651f3c5d4e9508d28d2f9ad1a7598b933a25)"; } >"$COMP/dxmt/VERSION"
out=$(g set dxmt engine 2>&1) && rc=0 || rc=$?
check "my DXMT's VERSION names the runtime archive instead of -dev: refused" \
  eval '[ "$rc" = 0 ] && [ -f "$ENG/lib/wine/dxgi/dxmt/.gw2om-dxmt" ] && echo "$out" | grep -qxF "@warn My DXMT fork in this app is built for Mach9 0.8.1 · Wine 12.0-rc2 (runtime archive), not for Mach9 0.8.1 · Wine 12.0-rc2 (dev archive), so none of my files go into the engine."'
{ grep -v '^engine: ' "$SANDBOX/dxmt-VERSION.keep"; echo "engine: Mach9 v0.7.0 (wine-v0.7.0-macos-arm64.tar.xz, sha256 b161147e6e01605fc6245657f7b8875d249e3a03c0676191186a72c6a51a5fe9)"; } >"$COMP/dxmt/VERSION"
out=$(g set dxmt engine 2>&1) && rc=0 || rc=$?
check "my DXMT's VERSION names Mach9 0.7.0: refused, naming Mach9 0.7.0" \
  eval '[ "$rc" = 0 ] && [ -f "$ENG/lib/wine/dxgi/dxmt/.gw2om-dxmt" ] && echo "$out" | grep -qxF "@warn My DXMT fork in this app is built for Mach9 0.7.0 · Wine 12.0-rc1, not for Mach9 0.8.1 · Wine 12.0-rc2, so none of my files go into the engine."'
cp "$SANDBOX/dxmt-VERSION.keep" "$COMP/dxmt/VERSION"
if mine; then
  cp "$COMP/ntdll/VERSION" "$SANDBOX/ntdll-VERSION.keep"
  { grep -v '^engine: ' "$SANDBOX/ntdll-VERSION.keep"; echo "engine: Mach9 v0.8.1 (wine-v0.8.1-macos-arm64-dev.tar.xz, sha256 7f54d2cf4fe665c07b5ed93a7cbeb1057517bff7c07b75627af0eda7bb4140a9)"; } >"$COMP/ntdll/VERSION"
  out=$(g set dxmt engine 2>&1) && rc=0 || rc=$?
  check "my ntdll's VERSION names the -dev archive instead of runtime: refused" \
    eval '[ "$rc" = 0 ] && [ -f "$ENG/lib/wine/dxgi/dxmt/.gw2om-dxmt" ] && echo "$out" | grep -qxF "@warn My ntdll.so in this app is built for Mach9 0.8.1 · Wine 12.0-rc2 (dev archive), not for Mach9 0.8.1 · Wine 12.0-rc2, so none of my files go into the engine."'
  cp "$SANDBOX/ntdll-VERSION.keep" "$COMP/ntdll/VERSION"
fi
check "  its VERSION back: the tree is mine as it was, and the engine's own swaps in again" \
  eval 'dxgi_is fork && g set dxmt engine >/dev/null && dxgi_is engine && g set dxmt fork >/dev/null && dxgi_is fork'
# A swap cut short (the Mac off, a kill): between its two renames there is no active tree, and
# during the copy an unfinished dxmt.fork.new; the next call puts the asked-for tree in
DX="$ENG/lib/wine/dxgi"
mv "$DX/dxmt" "$DX/dxmt.fork" && sed -i '' 's/^dxmt=.*/dxmt=engine/' "$AD/settings.conf"
check "cut short on the way to the engine's own (no active tree): graphics=switch" [ "$(st graphics dxmt_tree)" = switch/none ]
check "  the next set dxmt engine puts it in" eval 'g set dxmt engine >/dev/null && dxgi_is engine && [ "$(st graphics)" = yes ]'
mv "$DX/dxmt" "$DX/dxmt.engine" && sed -i '' 's/^dxmt=.*/dxmt=fork/' "$AD/settings.conf"
check "cut short on the way to mine (no active tree): graphics=switch" [ "$(st graphics dxmt_tree)" = switch/none ]
check "  the next set dxmt fork puts it in" eval 'g set dxmt fork >/dev/null && dxgi_is fork && [ "$(st graphics)" = yes ]'
g set dxmt engine >/dev/null && rm -rf "$DX/dxmt.fork" && mkdir -p "$DX/dxmt.fork.new/aarch64-windows" && echo half >"$DX/dxmt.fork.new/aarch64-windows/d3d11.dll"
check "cut short while making my tree (an unfinished dxmt.fork.new): set dxmt fork makes it again" \
  eval 'g set dxmt fork >/dev/null && dxgi_is fork && [ ! -e "$DX/dxmt.fork.new" ] && [ "$(st graphics)" = yes ]'
check "  the engine's own tree, its link's target and wine.app as they ship through all of it" \
  eval 'diff -r "$S/lib/wine/dxgi/dxmt" "$DX/dxmt.engine" >/dev/null && [ "$(wineapp_sums "$ENG")" = "$(wineapp_sums "$S")" ]'
# My ntdll.so and the engine's own, and back (nothing runs: the file switches at once)
if mine; then
  out=$(g set wine engine 2>&1) && rc=0 || rc=$?
  check "set wine engine: the engine's own ntdll.so in place, nothing next to it" \
    eval '[ "$rc" = 0 ] && ntdll_is engine && [ "$(st wine_ready wine_file wine_commit)" = "yes/engine/$ENGINE_WINE" ] && ! echo "$out" | grep -q Repair'
  check "  it says which" has <(echo "$out") "^ntdll.so: the engine's own ntdll.so (athei/wine $ENGINE_WINE) is in the engine$"
  check "  job wakes greyed with the reason; set jobwakes refused" \
    eval '[ "$(sett jobwakes_state)" = "off:Needs my Wine build, and the engine'"'"'s own ntdll.so is chosen." ] && ! "$G" set jobwakes off >/dev/null 2>&1'
  check "  wine.app and the DXMT trees untouched" eval '[ "$(wineapp_sums "$ENG")" = "$(wineapp_sums "$S")" ] && dxgi_is fork'
  out=$(g set wine mine 2>&1) && rc=0 || rc=$?
  check "set wine mine: mine again, the engine's own next to it as it ships" \
    eval '[ "$rc" = 0 ] && ntdll_is mine && [ "$(st wine_ready wine_file wine_commit)" = "yes/mine/$MYWINE_COMMIT" ] && [ "$(sett jobwakes_state)" = ok ]'
  check "  wine.app untouched" [ "$(wineapp_sums "$ENG")" = "$(wineapp_sums "$S")" ]
  # A switch cut short: between the two renames on the way to mine no ntdll.so is there; an
  # unfinished copy (ntdll.so.new) may be left; an earlier build of mine may be in place
  mv "$NT/ntdll.so" "$NT/ntdll.so.new"
  check "cut short between the renames (no ntdll.so): wine_ready=switch" [ "$(st wine_ready wine_file)" = switch/none ]
  check "  the next set wine mine puts it in" eval 'g set wine mine >/dev/null && ntdll_is mine && [ "$(st wine_ready)" = yes ]'
  g set wine engine >/dev/null && mv "$NT/ntdll.so" "$NT/ntdll.so.engine" && echo half >"$NT/ntdll.so.new"
  sed -i '' 's/^wine=.*/wine=mine/' "$AD/settings.conf"
  check "cut short with an unfinished ntdll.so.new: set wine mine copies it again" \
    eval 'g set wine mine >/dev/null && ntdll_is mine && [ "$(st wine_ready)" = yes ]'
  echo "an earlier build of mine" >"$NT/ntdll.so"
  check "an earlier build of mine in place: wine_ready=switch, wine_file=other" [ "$(st wine_ready wine_file wine_commit)" = switch/other/ ]
  check "  set wine engine puts the engine's own back, set wine mine this build's" \
    eval 'g set wine engine >/dev/null && ntdll_is engine && g set wine mine >/dev/null && ntdll_is mine'
  check "  the engine's own ntdll.so and wine.app as they ship through all of it" \
    eval 'same "$S/lib/wine/aarch64-unix/ntdll.so" "$NT/ntdll.so.engine" && [ "$(wineapp_sums "$ENG")" = "$(wineapp_sums "$S")" ]'
else
  skip "set wine engine and mine, and the switches cut short"
fi
# My mmdevapi.dll: controlled by the wine setting, its switches cut short, and a build without the
# asset leaving (or restoring) the engine's own (#388)
if mmb; then
  out=$(g set wine engine 2>&1) && rc=0 || rc=$?
  check "set wine engine: the engine's own mmdevapi.dll back in place (i386 untouched), nothing next to it" \
    eval '[ "$rc" = 0 ] && mmdevapi_is engine && [ "$(st mmdevapi_ready mmdevapi_file mmdevapi_commit)" = "yes/engine/$ENGINE_WINE" ] && echo "$out" | grep -qxF "mmdevapi.dll: the engine'"'"'s own mmdevapi.dll (athei/wine $ENGINE_WINE) is in the engine"'
  out=$(g set wine mine 2>&1) && rc=0 || rc=$?
  check "set wine mine: my mmdevapi.dll back in place (mode 644), the engine's own next to it" \
    eval '[ "$rc" = 0 ] && mmdevapi_is mine && [ "$(st mmdevapi_ready mmdevapi_file mmdevapi_commit)" = "yes/mine/$MYMM_COMMIT" ] && echo "$out" | grep -qxF "mmdevapi.dll: my mmdevapi.dll (jdrly/wine ${MYMM_COMMIT:0:11}) is in the engine, the engine'"'"'s own kept next to it as mmdevapi.dll.engine"'
  mv "$MMDEVF" "$MMDEVF.new"
  check "cut short between the renames (no mmdevapi.dll): mmdevapi_ready=switch, mmdevapi_file=none" [ "$(st mmdevapi_ready mmdevapi_file)" = switch/none ]
  check "  the next set wine mine puts it in" eval 'g set wine mine >/dev/null && mmdevapi_is mine && [ "$(st mmdevapi_ready)" = yes ]'
  echo "an earlier mmdevapi.dll of mine" >"$MMDEVF"
  check "an earlier build of my mmdevapi.dll in place: mmdevapi_ready=switch, mmdevapi_file=other" [ "$(st mmdevapi_ready mmdevapi_file mmdevapi_commit)" = switch/other/ ]
  check "  set wine engine puts the engine's own back, set wine mine this build's" \
    eval 'g set wine engine >/dev/null && mmdevapi_is engine && g set wine mine >/dev/null && mmdevapi_is mine'
  # A build without the mmdevapi.dll asset: leaves (or puts back) the engine's own mmdevapi.dll
  mv "$COMP/mmdevapi" "$SANDBOX/mmdevapi.keep"
  check "a build without mmdevapi.dll over one with it: mmdevapi_bundled=no, mmdevapi_ready=switch, mmdevapi_file=other" \
    [ "$(st mmdevapi_bundled mmdevapi_ready mmdevapi_file)" = no/switch/other ]
  check "  applying engine files puts the engine's own mmdevapi.dll back while ntdll.so stays $MYWINE" \
    eval 'g set wine mine >/dev/null && mmdevapi_is engine && ntdll_is $MYWINE && [ "$(st mmdevapi_bundled mmdevapi_ready mmdevapi_file mmdevapi_commit)" = "no/yes/engine/$ENGINE_WINE" ]'
  mv "$SANDBOX/mmdevapi.keep" "$COMP/mmdevapi"
  g set wine mine >/dev/null
  check "  back to this app's build with mmdevapi.dll: mine in place again" eval 'mmdevapi_is mine && [ "$(st mmdevapi_ready)" = yes ]'
else
  skipmm "set wine engine and mine for mmdevapi.dll, and a build without the asset"
fi
# My winemac.so and the engine's own, and back, apart from ntdll.so (nothing runs: it switches at
# once)
if drv; then
  out=$(g set macdrv engine 2>&1) && rc=0 || rc=$?
  check "set macdrv engine: the engine's own winemac.so in place, nothing next to it, ntdll.so as it was" \
    eval '[ "$rc" = 0 ] && winemac_is engine && ntdll_is $MYWINE && [ "$(st macdrv_ready macdrv_file macdrv_commit wine_file)" = "yes/engine/$ENGINE_WINE/$MYWINE" ] && ! echo "$out" | grep -q Repair'
  check "  it says which" eval 'echo "$out" | grep -qxF "$(drvsays engine)" && win32u_is engine'
  check "  mouse-look speed greyed with the reason; set mousespeed refused" \
    eval '[ "$(sett mousespeed_state)" = "off:Needs my Mac driver, and the engine'"'"'s own winemac.so is chosen." ] && ! "$G" set mousespeed 1.5 >/dev/null 2>&1'
  out=$(g set macdrv mine 2>&1) && rc=0 || rc=$?
  check "set macdrv mine: mine again, the engine's own next to it as it ships, ntdll.so as it was" \
    eval '[ "$rc" = 0 ] && winemac_is mine && ntdll_is $MYWINE && [ "$(st macdrv_ready macdrv_file macdrv_commit)" = "yes/mine/$MYDRV_COMMIT" ] && { ! scale || [ "$(sett mousespeed_state)" = ok ]; }'
  if mine; then
    check "set wine engine and back: my winemac.so stays through both" \
      eval 'g set wine engine >/dev/null && ntdll_is engine && winemac_is mine && g set wine mine >/dev/null && ntdll_is mine && winemac_is mine'
  fi
  mv "$NT/winemac.so" "$NT/winemac.so.new"
  check "cut short between the renames (no winemac.so): macdrv_ready=switch" \
    [ "$(CALL_LIMIT=15 st macdrv_ready macdrv_file)" = "switch/none" ]
  check "  the next set macdrv mine puts it in" eval 'g set macdrv mine >/dev/null && winemac_is mine && [ "$(st macdrv_ready)" = yes ]'
  echo "an earlier build of mine" >"$NT/winemac.so"
  check "an earlier build of mine in place: macdrv_ready=switch, macdrv_file=other" \
    [ "$(st macdrv_ready macdrv_file macdrv_commit)" = "switch/other/" ]
  check "  set macdrv engine puts the engine's own back, set macdrv mine this build's" \
    eval 'g set macdrv engine >/dev/null && winemac_is engine && g set macdrv mine >/dev/null && winemac_is mine'
  check "  the engine's own winemac.so and wine.app as they ship through all of it" \
    eval 'same "$S/lib/wine/aarch64-unix/winemac.so" "$NT/winemac.so.engine" && [ "$(wineapp_sums "$ENG")" = "$(wineapp_sums "$S")" ]'
  mv "$NT/win32u.so" "$NT/win32u.so.engine"
  echo "an earlier build of mine" >"$NT/win32u.so"
  check "a build without win32u.so over one with it: a mix (this build's winemac.so, the earlier build's win32u.so)" \
    [ "$(st macdrv_file macdrv_ready win32u_file)" = mix/switch/other ]
  out=$(g set macdrv mine 2>&1) && rc=0 || rc=$?
  check "  set macdrv mine: my winemac.so alone, the engine's own win32u.so back in place, nothing next to it" \
    eval '[ "$rc" = 0 ] && winemac_is mine && win32u_is engine && [ "$(st macdrv_file macdrv_ready win32u_file)" = mine/yes/engine ]'
else
  skipdrv "set macdrv engine and mine, and restoration of the engine's win32u.so"
fi
# My FEX and the engine's own, and back (nothing runs: the three files switch at once). The way
# there is three copies, then six renames; the way back three renames
FEXLEFT() { find "$FW" \( -name 'xtajit64.dll.*' -o -name 'libarm64ecfex.*.*' \) | LC_ALL=C sort; }
if fexb; then
  out=$(g set fex mine 2>&1) && rc=0 || rc=$?
  check "set fex mine: my FEX's three files in the engine, the engine's own next to each as <file>.engine" \
    eval '[ "$rc" = 0 ] && fex_is mine && [ "$(st fex fex_ready fex_file fex_commit fex_build)" = "mine/yes/mine/$MYFEX_COMMIT/$MYFEX_COMMIT" ] && ! echo "$out" | grep -q Repair'
  check "  it says so" has <(echo "$out") "^FEX: my FEX (jdrly/FEX ${MYFEX_COMMIT:0:11}) is in the engine, the engine's own kept next to each of its three files as <file>.engine$"
  check "  ntdll.so, winemac.so, the DXMT trees and wine.app as they were" \
    eval 'ntdll_is $MYWINE && winemac_is $MYDRV && dxgi_is fork && [ "$(wineapp_sums "$ENG")" = "$(wineapp_sums "$S")" ]'
  out=$(g set fex engine 2>&1) && rc=0 || rc=$?
  check "set fex engine: the engine's own three files with the pinned hashes, nothing left over" \
    eval '[ "$rc" = 0 ] && fex_is engine && [ -z "$(FEXLEFT)" ] && [ "$(st fex_ready fex_file fex_commit)" = "yes/engine/$ENGINE_FEX" ] &&
      [ "$(shasum -a 256 "$FW/aarch64-windows/xtajit64.dll" "$FW/aarch64-windows/libarm64ecfex.dll" "$FW/aarch64-unix/libarm64ecfex.so" | cut -d" " -f1 | tr "\n" " ")" = "$GW2_ON_MAC_ENGINE_FEX_DLL_SHA256 $GW2_ON_MAC_ENGINE_FEX_DLL_SHA256 $GW2_ON_MAC_ENGINE_FEX_SO_SHA256 " ]'
  check "  it says which" has <(echo "$out") "^FEX: the engine's own FEX (athei/FEX $ENGINE_FEX) is in the engine$"
  # A switch cut short (a kill, the Mac off) after any of its renames, done here by hand in the
  # switch's order, with the setting already saved: the next switch finishes it. fex_cut <to> <n>:
  # the way to <to> from the other, cut after its first <n> renames (to mine after the copies)
  fex_cut() {
    local f i=0
    sed -i '' "s/^fex=.*/fex=$1/" "$AD/settings.conf"
    if [ "$1" = mine ]; then
      for f in $FEXF; do cp -p "$(fex_src_of "$f")" "$FW/$f.new"; done
      for f in $FEXF; do
        [ $i -lt "$2" ] || return 0; mv "$FW/$f" "$FW/$f.engine"; i=$((i + 1))
        [ $i -lt "$2" ] || return 0; mv "$FW/$f.new" "$FW/$f"; i=$((i + 1))
      done
    else
      for f in $FEXF; do [ $i -lt "$2" ] || return 0; mv -f "$FW/$f.engine" "$FW/$f"; i=$((i + 1)); done
    fi
  }
  for n in 0 1 2 3 4 5; do
    fex_cut mine $n
    want=mix; [ $n != 0 ] || want=engine
    check "cut short on the way to mine after $n of 6 renames: fex_file=$want, fex_ready=switch; set fex mine finishes it$([ $n = 0 ] || echo ", saying so")" \
      eval '[ "$(st fex_file fex_ready)" = "$want/switch" ] && out=$(g set fex mine 2>&1) && fex_is mine && [ -z "$(FEXLEFT | grep "\.new$")" ] && { [ $n = 0 ] || echo "$out" | grep -q "^FEX: the engine.s FEX files are a mix of my FEX and the engine.s own, a switch cut short; finishing the switch to my FEX"; }'
    g set fex engine >/dev/null
  done
  # the other way after a cut on the way to mine: set fex engine puts the engine's own back and
  # removes the copies that switch made
  for n in 0 1 2 3 4 5; do
    fex_cut mine $n
    check "cut short on the way to mine after $n of 6 renames, then set fex engine: the engine's own, nothing left over" \
      eval 'g set fex engine >/dev/null && fex_is engine && [ -z "$(FEXLEFT)" ]'
  done
  for n in 1 2; do
    g set fex mine >/dev/null
    fex_cut engine $n
    check "cut short on the way back after $n of 3 renames: a mix; set fex engine finishes it, nothing left over" \
      eval '[ "$(st fex_file fex_ready)" = "mix/switch" ] && g set fex engine >/dev/null && fex_is engine && [ -z "$(FEXLEFT)" ]'
  done
  # an earlier build of mine (an older version of the app's) in place of all three
  g set fex mine >/dev/null
  for f in $FEXF; do echo "an earlier build of mine" >"$FW/$f"; done
  check "an earlier build of my FEX in place: fex_file=other, fex_ready=switch; set fex mine puts this build's in" \
    eval '[ "$(st fex_file fex_ready fex_commit)" = other/switch/ ] && g set fex mine >/dev/null && fex_is mine'
  g set fex engine >/dev/null
  check "  the engine's own FEX and wine.app as they ship through all of it" eval 'fex_is engine && [ -z "$(FEXLEFT)" ] && [ "$(wineapp_sums "$ENG")" = "$(wineapp_sums "$S")" ]'
else
  out=$(g set fex mine 2>&1) && rc=0 || rc=$?
  check "no FEX of mine in this app: set fex mine refused, saying so; the engine's files untouched" \
    eval '[ "$rc" != 0 ] && [ "$out" = "@error This build carries no FEX of mine." ] && [ "$(sett fex_state)" = "off:This build carries no FEX of mine." ] && fex_is engine'
  sed -i '' 's/^fex=.*/fex=mine/' "$AD/settings.conf"
  g set dxmt engine >/dev/null; g set dxmt fork >/dev/null
  check "  fex=mine in settings.conf by hand: the engine's own stays through the engine's switches" eval 'fex_is engine && [ "$(st fex_ready fex_file)" = yes/engine ]'
  sed -i '' 's/^fex=.*/fex=engine/' "$AD/settings.conf"
fi
check "set ncpu all: no WINENCPU" sh -c "'$G' set ncpu all >/dev/null && ! '$G' env | grep -q WINENCPU"
MAXC=$(sysctl -n hw.logicalcpu)
# (GitHub's runners have 3 CPUs, too few for the checks of 6 and 8)
if [ "$MAXC" -ge 6 ]; then check "set ncpu 6: WINENCPU=6" sh -c "'$G' set ncpu 6 >/dev/null && '$G' env | grep -qx WINENCPU=6"; else echo "  skip   set ncpu 6 (this Mac has $MAXC CPUs)"; fi
check "settings: cpus=$MAXC (the Mac's logical CPUs)" [ "$(sett cpus)" = "$MAXC" ]
check "set ncpu 2 (the fewest): WINENCPU=2" sh -c "'$G' set ncpu 2 >/dev/null && '$G' env | grep -qx WINENCPU=2"
check "set ncpu 7 (steps of 1)" sh -c "[ $MAXC -lt 7 ] || '$G' set ncpu 7 >/dev/null"
check "set ncpu $MAXC (every CPU, by number): WINENCPU=$MAXC" sh -c "'$G' set ncpu $MAXC >/dev/null && '$G' env | grep -qx WINENCPU=$MAXC"
check "ncpu 1 refused" sh -c "'$G' set ncpu 1 >/dev/null; [ \$? = 2 ]"
check "ncpu $((MAXC + 1)) (more than the Mac has) refused" sh -c "'$G' set ncpu $((MAXC + 1)) >/dev/null; [ \$? = 2 ]"
if [ "$MAXC" -ge 8 ]; then check "ncpu 8 again" g set ncpu 8; else echo "  skip   ncpu 8 again (this Mac has $MAXC CPUs)"; fi
check "set fpscap 60: dxmt.conf caps at 60" sh -c "'$G' set fpscap 60 >/dev/null && grep -q 'd3d11.preferredMaxFrameRate = 60' '$AD/dxmt.conf'"
check "set fpscap off: no cap" sh -c "'$G' set fpscap off >/dev/null && ! grep -q preferredMaxFrameRate '$AD/dxmt.conf'"
# (and with my winemac.so, its channel for Gw2-64.exe)
check "set debug on: DXMT_LOG_LEVEL=debug, DXMT_STATS=1 and Wine's errors$(! drv || echo ", and my Mac driver's macsurface for Gw2-64.exe")" \
  eval 'g set debug on >/dev/null && ENV_OUT=$(g env) && printf "%s\n" "$ENV_OUT" | grep -qx DXMT_LOG_LEVEL=debug && printf "%s\n" "$ENV_OUT" | grep -qx DXMT_STATS=1 && [ "$(printf "%s\n" "$ENV_OUT" | grep ^WINEDEBUG=)" = "WINEDEBUG=$WINEDEBUG_ON" ]'
if drv; then
  check "  with macdrv engine: Wine's errors only" sh -c "'$G' set macdrv engine >/dev/null && [ \"\$('$G' env | grep ^WINEDEBUG=)\" = WINEDEBUG=err+all,fixme-all ] && '$G' set macdrv mine >/dev/null"
fi
check "set debug off: none of them" \
  eval 'g set debug off >/dev/null && ENV_OUT=$(g env) && ! printf "%s\n" "$ENV_OUT" | grep -q -e DXMT_LOG_LEVEL -e DXMT_STATS && [ "$(printf "%s\n" "$ENV_OUT" | grep ^WINEDEBUG=)" = WINEDEBUG=-all ]'
g set retina off >/dev/null; check "set retina off: RetinaMode=n" reg "$ALL_MAC" RetinaMode n
g set retina on >/dev/null; check "set retina on: RetinaMode=y" reg "$ALL_MAC" RetinaMode y
check "  one value (not added twice)" [ "$(grep -c '^"RetinaMode"=' "$BOTTLE/user.reg")" = 1 ]
# Native fullscreen (docs/adr/0032): NativeFullscreen for Gw2-64.exe alone and MonitorBelowHousing
# for the whole bottle (docs/adr/0042), both y while on, and my Mac driver's nativefs channel for
# Gw2-64.exe in the game's WINEDEBUG, with and without Debug logging
check "nativefs off by default, not greyed" [ "$(sett nativefs nativefs_state)" = off/ok ]
# (a value the bottle's other registry settings would write back, EmulateModeset=Y, stays as it is)
sed -i '' 's/^"EmulateModeset"="N"$/"EmulateModeset"="Y"/' "$BOTTLE/user.reg"
cp "$BOTTLE/user.reg" "$SANDBOX/user.reg.nf" && cp "$AD/settings.conf" "$SANDBOX/settings.nf"
check "set nativefs on: NativeFullscreen=y for Gw2-64.exe and MonitorBelowHousing=y for the bottle, each once; nothing else in user.reg (EmulateModeset=Y kept) or settings.conf changed" \
  eval 'g set nativefs on >/dev/null && nfreg y &&
    diff <(grep -v -e "^\"NativeFullscreen\"=" -e "^\"MonitorBelowHousing\"=" "$SANDBOX/user.reg.nf") <(grep -v -e "^\"NativeFullscreen\"=" -e "^\"MonitorBelowHousing\"=" "$BOTTLE/user.reg") >/dev/null &&
    diff <(grep -v "^nativefs=" "$SANDBOX/settings.nf") <(grep -v "^nativefs=" "$AD/settings.conf") >/dev/null && grep -qx nativefs=on "$AD/settings.conf"'
check "  the game's WINEDEBUG takes my Mac driver's nativefs channel for Gw2-64.exe, without Debug logging" \
  eval '[ "$(g env | grep ^WINEDEBUG=)" = WINEDEBUG=-all,Gw2-64.exe:warn+nativefs ]'
check "  and with it, after its channels" \
  eval 'g set debug on >/dev/null && [ "$(g env | grep ^WINEDEBUG=)" = "WINEDEBUG=$WINEDEBUG_ON,Gw2-64.exe:warn+nativefs" ] && g set debug off >/dev/null'
check "set nativefs off: NativeFullscreen=n and MonitorBelowHousing=n, each once, no nativefs channel" \
  eval 'g set nativefs off >/dev/null && nfreg n && [ "$(g env | grep ^WINEDEBUG=)" = WINEDEBUG=-all ]'
check "  and EmulateModeset=Y still there after set nativefs off" reg "$ALL_X11" EmulateModeset Y
sed -i '' 's/^"EmulateModeset"="Y"$/"EmulateModeset"="N"/' "$BOTTLE/user.reg"
rm -f "$SANDBOX/user.reg.nf" "$SANDBOX/settings.nf"
# (a bottle from a build before MonitorBelowHousing, with Native fullscreen on: the app's next write
# of the registry settings adds it, here through set retina)
g set nativefs on >/dev/null && sed -i '' '/^"MonitorBelowHousing"=/d' "$BOTTLE/user.reg"
check "  a bottle with nativefs on and no MonitorBelowHousing gets y with the other registry settings" \
  eval '! grep -q MonitorBelowHousing "$BOTTLE/user.reg" && g set retina on >/dev/null && nfreg y'
g set nativefs off >/dev/null && sed -i '' 's/^"MonitorBelowHousing"="n"$/"MonitorBelowHousing"="y"/' "$BOTTLE/user.reg"
check "  and with nativefs off a leftover y goes back to n" \
  eval 'reg "$ALL_MAC" MonitorBelowHousing y && g set retina on >/dev/null && nfreg n'
check "status: gamemode=engine (nothing to switch)" [ "$(st gamemode)" = engine ]
check "settings: rawmouse=on, mousespeed=1 by default" [ "$(sett rawmouse mousespeed)" = on/1 ]
check "  no physkeys setting (refused, exit 2; not in the settings)" sh -c "'$G' set physkeys on >/dev/null; [ \$? = 2 ] && ! '$G' settings | grep -q '^physkeys='"
check "  nothing of the mouse in the registry (this engine reads the mouse itself)" sh -c "! grep -q RawMouse '$BOTTLE/user.reg'"
check "mousespeed 4 refused (exit 2)" sh -c "'$G' set mousespeed 4 >/dev/null; [ \$? = 2 ]"
# A Play holds the session's lock from before it starts Wine (and its watcher for the session): a
# setting saved meanwhile leaves user.reg alone, and a Play can't start while a registry write
# holds the lock (the same flock, one holder at a time)
"$APP/Contents/Resources/helpers/sessionlock" hold "$AD/.session.lock" 30 & hp=$!
i=0; until "$APP/Contents/Resources/helpers/sessionlock" held "$AD/.session.lock" || [ $i -ge 50 ]; do sleep 0.1; i=$((i + 1)); done
check "set retina off while a Play holds the session's lock: saved" sh -c "'$G' set retina off | grep -q '@done' && [ \"\$('$G' settings | sed -n 's/^retina=//p')\" = off ]"
check "  but the registry is left alone" reg "$ALL_MAC" RetinaMode y
check "  and the lock is still the Play's" "$APP/Contents/Resources/helpers/sessionlock" held "$AD/.session.lock"
check "set nativefs on while a Play holds the session's lock: refused, the setting and the registry kept" \
  eval '! "$G" set nativefs on >"$SANDBOX/nf.txt" 2>&1 && has "$SANDBOX/nf.txt" "^@error Quit Guild Wars 2 and Steam first: Native fullscreen" && [ "$(sett nativefs)" = off ] && nfreg n'
kill $hp 2>/dev/null; wait $hp 2>/dev/null
check "  once it's free, a setting writes the registry and lets the lock go" sh -c "'$G' set retina off >/dev/null && ! '$APP/Contents/Resources/helpers/sessionlock' held '$AD/.session.lock'"
check "  RetinaMode=n" reg "$ALL_MAC" RetinaMode n
g set retina on >/dev/null
check "set launchopts -maploadinfo" g set launchopts "-maploadinfo"
check "launchopts with a ; refused" sh -c "! '$G' set launchopts '-x; rm -rf /' >/dev/null"
check "unknown value refused (exit 2)" sh -c "'$G' set fpscap 45 >/dev/null; [ \$? = 2 ]"
check "unknown key refused" sh -c "! '$G' set colour red >/dev/null"
check "settings.conf has every key and settings_version" [ "$(grep -c '=' "$AD/settings.conf")" = 32 ]

