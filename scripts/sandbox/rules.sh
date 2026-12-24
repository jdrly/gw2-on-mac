# shellcheck shell=bash disable=SC2034,SC2154
# The game's compatdb rules. Slice rules, group settings.

section "The game's compatdb rules (compatdb.rules)"
# The texts are pinned in scripts/compatdb-check/rules, which CI reads with Mach9 0.8.1's
# compatdb-core; there the sandbox's home is /Users/me. The rule's own DXMT entries of #418
# (DXMT_DEFAULTS) stay out of them: they go in while the build's DXMT tree names them, which a dev
# build's does and Checks' stand-in doesn't (the development build's section checks them, with trees
# of its own). On again at "Play".
export GW2_ON_MAC_DXMT_DEFAULTS=
FIX="$ROOT/scripts/compatdb-check/rules"
rules_are() { g rules | sed "s|$H|/Users/me|g; s|$APP|/Applications/$APP_NAME.app|g" | cmp -s - "$FIX/$1.rules"; }
# (line 3 of each: Mach9 0.8.1's built-in emulate_modeset=true taken back for every process,
# docs/adr/0008)
MODESET="exe=*;emulate_modeset=false"
# rules_l1 <name>: the pinned text with my FEX's FEX_DYNAMICL1CACHE=0 last in the game's rule and
# unset last for CefHost.exe (fex_entries: FEX's own option, in with my FEX in place, #418)
rules_l1() { [ "$(g rules | sed "s|$H|/Users/me|g" | tr "\n" "|")" = "$(head -1 "$FIX/$1.rules");env=FEX_DYNAMICL1CACHE=0|$(sed -n 2p "$FIX/$1.rules");env=FEX_DYNAMICL1CACHE=|$MODESET|" ]; }
# (the engine's own ntdll.so and winemac.so, so no WINE_HEAT_* or WINE_MACDRV_* entry, until the
# checks of my ntdll.so's and my Mac driver's switches below: launcher frames are in the rule
# whenever my driver is)
! mine || g set wine engine >/dev/null
! drv || g set macdrv engine >/dev/null
check "Mach9's loader in the engine: the game's icon is the app's own AppIcon.icns, then its name, its bundle and that one's id, all unset for CefHost.exe" rules_are app-icon
# (the other pinned texts have the name alone: the app's icons and the game's bundle are away until
# "Play", and without an icon the app doesn't make the bundle again)
mkdir "$SANDBOX/icons.away" && mv "$APP/Contents/Resources/AppIcon.icns" "$APP/Contents/Resources/Assets.car" "$IA" "$SANDBOX/icons.away/"
check "everything off: the cache path and Metal 3 (DXMT_METAL4=0) for the game, both taken away from CefHost.exe; display mode changes not faked in any process (exe=*;emulate_modeset=false)" \
  eval 'rules_are off && [ "$(g rules | grep -cxF "$MODESET")" = 1 ]'
g set metal 4 >/dev/null
# (Metal 4's present, DXMT_MTL4_PRESENT=mtl3: in the rule only while my fork's tree in the engine
# names it. The app's build may or may not, so the tree's DLLs give way to one without the name,
# then to one with it, and come back after; status to a file, for grep)
MTREE="$ENG/lib/wine/dxgi/dxmt/aarch64-windows"
rm -rf "$SANDBOX/mtree.keep" && cp -Rp "$MTREE" "$SANDBOX/mtree.keep"
for f in "$MTREE"/*.dll; do echo "an earlier build" >"$f"; done
g status >"$SANDBOX/m-status.txt" 2>&1
check "Metal 4 with a fork that doesn't name DXMT_MTL4_PRESENT: DXMT_METAL4=1 alone for the game, unset for CefHost.exe; status says why the present stays out" \
  eval 'rules_are metal4 && grep -qx "metal_present=" "$SANDBOX/m-status.txt" && grep -qxF "metal_present_out=DXMT_MTL4_PRESENT=mtl3 (my DXMT fork doesn'"'"'t have it)" "$SANDBOX/m-status.txt"'
printf 'x\0DXMT_MTL4_PRESENT\0' >"$MTREE/d3d11.dll"
g status >"$SANDBOX/m-status.txt" 2>&1
check "  one that names it: DXMT_MTL4_PRESENT=mtl3 right after DXMT_METAL4=1, unset for CefHost.exe; status says it's in" \
  eval 'rules_are metal4-present && grep -qx "metal_present=DXMT_MTL4_PRESENT=mtl3" "$SANDBOX/m-status.txt" && grep -qx "metal_present_out=" "$SANDBOX/m-status.txt"'
# (the present's fences, jdrly/dxmt#358: in the rule with that present, while the tree names them
# too, in every build, docs/adr/0028; and all-stage render fences, jdrly/dxmt#384, docs/adr/0039,
# right after at Metal 4 while the tree names them)
printf 'x\0DXMT_MTL4_PRESENT\0DXMT_MTL4_PRESENT_FENCES\0' >"$MTREE/d3d11.dll"
check "  one that names DXMT_MTL4_PRESENT_FENCES too: DXMT_MTL4_PRESENT_FENCES=1 right after the present, unset for CefHost.exe" \
  eval '[ "$(g rules | sed "s|$H|/Users/me|g" | tr "\n" "|")" = "$(head -1 "$FIX/metal4-present.rules");env=DXMT_MTL4_PRESENT_FENCES=1|$(sed -n 2p "$FIX/metal4-present.rules");env=DXMT_MTL4_PRESENT_FENCES=|$MODESET|" ]'
printf 'x\0DXMT_MTL4_PRESENT\0DXMT_MTL4_PRESENT_FENCES\0DXMT_MTL4_RENDER_FENCE_ALL_STAGES\0' >"$MTREE/d3d11.dll"
check "  one that names DXMT_MTL4_RENDER_FENCE_ALL_STAGES too: DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 right after DXMT_MTL4_PRESENT_FENCES=1, unset for CefHost.exe" \
  eval '[ "$(g rules | sed "s|$H|/Users/me|g" | tr "\n" "|")" = "$(head -1 "$FIX/metal4-present.rules");env=DXMT_MTL4_PRESENT_FENCES=1;env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1|$(sed -n 2p "$FIX/metal4-present.rules");env=DXMT_MTL4_PRESENT_FENCES=;env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=|$MODESET|" ]'
g set metal 3 >/dev/null
g status >"$SANDBOX/m-status.txt" 2>&1
check "  at Metal 3: none of the three, and status says why" \
  eval 'rules_are off && grep -qxF "metal_present_out=DXMT_MTL4_PRESENT=mtl3 (the Metal row is at Metal 3)" "$SANDBOX/m-status.txt"'
g set metal 4 >/dev/null
rm -rf "$MTREE" && cp -Rp "$SANDBOX/mtree.keep" "$MTREE"
# (the app's own tree again, which may name them: the rule ends either way)
out=$(GW2_ON_MAC_DRY_RUN=1 g play 2>&1)
check "  a dry run of Play prints the game's rule with it" eval 'echo "$out" | grep -qxF "[dry-run] rule $(g rules | head -1)" && echo "$out" | grep -qE "^\[dry-run\] rule exe=Gw2-64.exe;.*;env=DXMT_METAL4=1(;env=DXMT_MTL4_PRESENT=mtl3(;env=DXMT_MTL4_PRESENT_FENCES=1)?)?(;env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1)?$"'
printf 'exe=Gw2-64.exe;env=DXMT_METAL4=0\n' >"$AD/compatdb.local"
check "  a compatdb.local line comes after the rules, so its DXMT_METAL4=0 is the last word" \
  eval 'R=$(g rules); [ "$(printf "%s\n" "$R" | sed -n 4p)" = "exe=Gw2-64.exe;env=DXMT_METAL4=0" ] && printf "%s\n" "$R" | sed -n 1p | grep -qE ";env=DXMT_METAL4=1(;env=DXMT_MTL4_PRESENT=mtl3(;env=DXMT_MTL4_PRESENT_FENCES=1)?)?(;env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1)?$"'
rm -f "$AD/compatdb.local"
g set dxmt engine >/dev/null
check "  the engine's own DXMT: no DXMT_METAL4 in the rules" rules_are engine-dxmt
g set dxmt fork >/dev/null; g set metal 3 >/dev/null
check "Metal 3 again: DXMT_METAL4=0" rules_are off
g set vsync off >/dev/null
check "Vsync off: DXMT_DISPLAY_SYNC=0 for the game after DXMT_METAL4, unset for CefHost.exe" \
  eval 'rules_are vsync-off && ! g env | grep -q DXMT_DISPLAY_SYNC'
g set dxmt engine >/dev/null
check "  with the engine's own DXMT: none, the row greyed" eval 'rules_are engine-dxmt && [ "$(sett vsync_state)" = "off:Needs my DXMT fork, and the engine'"'"'s own DXMT is chosen." ]'
g set dxmt fork >/dev/null; g set vsync on >/dev/null
check "  Vsync on again: the rules as before" rules_are off
g set hud on >/dev/null
check "the HUD on: metal_hud=true for the game, false for CefHost.exe" rules_are hud
g set hud off >/dev/null; g set uiscale on >/dev/null
check "the larger interface on: version native first" rules_are addon
g set hud on >/dev/null; cp "$SANDBOX/pe/arcdps.dll" "$GD/d3d11.dll"
check "the HUD and the larger interface on, arcdps in the game folder: d3d11 and dxgi native first too, for the game and for rundll32.exe (arcdps's crash window)" rules_are hud-addon-arcdps
rm -f "$GD/version.dll"
check "  the addon's version.dll missing: the override stays (n,b loads Wine's own)" rules_are hud-addon-arcdps
cp "$SANDBOX/pe/nexus.dll" "$GD/d3d11.dll"
check "  another addon's d3d11.dll (Nexus): native first as well, for the game and for rundll32.exe" \
  eval 'R=$(g rules); printf "%s\n" "$R" | grep "^exe=Gw2-64.exe;metal_hud=true;dll_overrides=d3d11,dxgi=n,b;" >/dev/null && [ "$(printf "%s\n" "$R" | tail -1)" = "exe=rundll32.exe;dll_overrides=d3d11,dxgi=n,b" ]'
g set hud off >/dev/null; g set uiscale off >/dev/null; rm -f "$GD/d3d11.dll"
check "  all off again, with no rule for rundll32.exe" rules_are off
cp "$SANDBOX/pe/reshade-addon.dll" "$GD/d3d11.dll"
check "a ReShade in the game folder: d3d11 and dxgi native first, d3dcompiler_47 too (Microsoft's compiler next to Gw2-64.exe), and rundll32.exe's line" \
  rules_are reshade
rm -f "$GD/d3d11.dll"
g set rawmouse off >/dev/null
check "raw mouse-look off: gcmouse=false for the game, nothing for CefHost.exe" \
  eval 'R=$(g rules); [ "$(printf "%s\n" "$R" | head -1)" = "exe=Gw2-64.exe;gcmouse=false;env=DXMT_SHADER_CACHE_PATH=$DXMT_CACHE;env=WINE_MAC_APP_NAME=Guild Wars 2;env=DXMT_METAL4=0" ] && [ "$(printf "%s\n" "$R" | sed -n 2p)" = "exe=CefHost.exe;env=DXMT_SHADER_CACHE_PATH=;env=WINE_MAC_APP_NAME=;env=DXMT_METAL4=" ]'
g set hud on >/dev/null
check "  and the HUD on: after exe, before metal_hud (Key::ALL's order)" rules_are rawmouse-off-hud
g set hud off >/dev/null; g set rawmouse on >/dev/null
check "raw mouse-look on: the rules as before" rules_are off
g set dxmt engine >/dev/null
check "the engine's own DXMT: the game's shader cache is that DXMT's own" rules_are engine-dxmt
g set dxmt fork >/dev/null
g set debug on >/dev/null
check "Debug logging with the engine's ntdll.so: FEX_SILENTLOG=0 for the game, unset for CefHost.exe, and no FEX_PROFILESTATS (my ntdll.so reads the counters)" \
  rules_are debug-engine
g set debug off >/dev/null
check "  Debug logging off: neither" rules_are off
# FEX's first code buffer at 128 MB (#112, docs/adr/0028): FEX_INITIALCODEBUFFERMB=128 in the
# game's rule while my FEX is in place and its VERSION names the switch, in every build, unset for
# CefHost.exe, then FEX_DYNAMICL1CACHE=0, which needs no name (#418); nothing with a VERSION that
# doesn't but that, and nothing with the engine's own FEX (the staged VERSION back after)
if fexb; then
  cp "$COMP/fex/VERSION" "$SANDBOX/fex-VERSION.keep"
  fex_cb() { # yes|no: my FEX's VERSION names FEX_INITIALCODEBUFFERMB on its switches: line
    { grep -v '^switches:' "$SANDBOX/fex-VERSION.keep"; if [ "$1" = yes ]; then echo "switches: FEX_INITIALCODEBUFFERMB"; else echo "switches:"; fi; } >"$COMP/fex/VERSION"
  }
  fex_cb yes
  check "FEX's first code buffer, the engine's own FEX in place, my VERSION naming it: no FEX_INITIALCODEBUFFERMB" rules_are off
  g set fex mine >/dev/null
  check "  my FEX in place: FEX_INITIALCODEBUFFERMB=128 for the game, then FEX_DYNAMICL1CACHE=0, both unset for CefHost.exe" \
    eval '[ "$(g rules | sed "s|$H|/Users/me|g" | tr "\n" "|")" = "$(head -1 "$FIX/off.rules");env=FEX_INITIALCODEBUFFERMB=128;env=FEX_DYNAMICL1CACHE=0|$(sed -n 2p "$FIX/off.rules");env=FEX_INITIALCODEBUFFERMB=;env=FEX_DYNAMICL1CACHE=|$MODESET|" ]'
  fex_cb no
  check "  my FEX whose VERSION doesn't name it: FEX_DYNAMICL1CACHE=0 alone" rules_l1 off
  g set fex engine >/dev/null
  cp "$SANDBOX/fex-VERSION.keep" "$COMP/fex/VERSION"
else
  skipfex "FEX_INITIALCODEBUFFERMB=128 with my FEX"
fi
# My ntdll.so's switches (HEAT_SWITCHES): after the cache path, taken away from CefHost.exe again
if mine; then
  # dry_rule: the game's rule a dry run of Play prints, which has to be the rules' first line
  dry_rule() { GW2_ON_MAC_DRY_RUN=1 g play 2>&1 | sed -n 's/^\[dry-run\] rule \(exe=Gw2-64\.exe;.*\)/\1/p'; }
  g set wine mine >/dev/null; g set jobwakes off >/dev/null; g set eventpool off >/dev/null; g set fastlocks off >/dev/null
  # WINE_HEAT_APFLG=1 (#463, docs/adr/0039): always in with my ntdll.so when its switches: line
  # names it (no switches: line is no). Check it directly against the staged VERSION, then strip it
  # from the temporary VERSION while matching the pinned pre-#463 .rules texts below, and restore
  # the staged VERSION right before "Play".
  cp "$COMP/ntdll/VERSION" "$SANDBOX/ntdll-VERSION.real"
  if apflg; then
    check "my ntdll.so whose VERSION names WINE_HEAT_APFLG, every switch row off: WINE_HEAT_APFLG=1 alone for the game, unset for CefHost.exe" \
      eval '[ "$(g rules | sed "s|$H|/Users/me|g" | tr "\n" "|")" = "$(head -1 "$FIX/off.rules");env=WINE_HEAT_APFLG=1|$(sed -n 2p "$FIX/off.rules");env=WINE_HEAT_APFLG=|$MODESET|" ]'
  fi
  grep -v '^switches:' "$SANDBOX/ntdll-VERSION.real" >"$COMP/ntdll/VERSION"
  check "  an ntdll.so VERSION without a switches: line: no WINE_HEAT_APFLG" rules_are off
  sed 's/ WINE_HEAT_APFLG//g; s/^switches:WINE_HEAT_APFLG/switches:/' "$SANDBOX/ntdll-VERSION.real" >"$COMP/ntdll/VERSION"
  check "my ntdll.so without WINE_HEAT_APFLG on switches:, every switch off: no WINE_HEAT_* entry, not even WINE_HEAT_MSYNC_UNREG (#105)" rules_are off
  # (with my FEX in place too: the FEX my ntdll.so's sampler may read, from my FEX's VERSION, only
  # for an ntdll.so whose VERSION names it on its switches: line; no line, an empty one or one
  # without it is no. WINE_HEAT_MSYNC_UNREG on that line, as an ntdll.so from before #104 has it,
  # adds nothing. My FEX's VERSION naming FEX_INITIALCODEBUFFERMB alone of the rule's own FEX
  # switches, checked above, and the staged VERSIONs back after)
  if fexb; then
    FEXID=$(sed -n 's/^libarm64ecfex\.dll: build id \([0-9a-f]\{32\}\) age \([0-9]\{1,\}\), SizeOfImage \(0x[0-9a-f]\{1,\}\)$/\1:\2:\3/p' "$COMP/fex/VERSION")
    fex_cb yes
    cp "$COMP/ntdll/VERSION" "$SANDBOX/ntdll-VERSION.prof"
    nt_switches() { { grep -v '^switches:' "$SANDBOX/ntdll-VERSION.prof"; [ "$1" = none ] || echo "switches:${1#-}"; } >"$COMP/ntdll/VERSION"; }
    g set fex mine >/dev/null
    nt_switches " WINE_HEAT_MSYNC_UNREG WINE_HEAT_PROF_FEX"
    check "  and my FEX in place, my ntdll.so's VERSION naming it: WINE_HEAT_PROF_FEX=<build id>:<age>:<SizeOfImage> after it, before my FEX's FEX_INITIALCODEBUFFERMB=128 and FEX_DYNAMICL1CACHE=0, unset for CefHost.exe" \
      eval '[ -n "$FEXID" ] && [ "$(g rules | sed "s|$H|/Users/me|g" | tr "\n" "|")" = "$(head -1 "$FIX/off.rules");env=WINE_HEAT_PROF_FEX=$FEXID;env=FEX_INITIALCODEBUFFERMB=128;env=FEX_DYNAMICL1CACHE=0|$(sed -n 2p "$FIX/off.rules");env=WINE_HEAT_PROF_FEX=;env=FEX_INITIALCODEBUFFERMB=;env=FEX_DYNAMICL1CACHE=|$MODESET|" ]'
    for sw in none - " WINE_HEAT_MSYNC_UNREG"; do
      nt_switches "$sw"
      check "  an ntdll.so VERSION with $([ "$sw" = none ] && echo "no switches: line" || { [ "$sw" = - ] && echo "an empty switches: line" || echo "a switches: line without it"; }): no WINE_HEAT_PROF_FEX" \
        eval '! g rules | grep -q WINE_HEAT_PROF_FEX'
    done
    nt_switches " WINE_HEAT_MSYNC_UNREG WINE_HEAT_PROF_FEX"
    g set wine engine >/dev/null
    check "  my FEX with the engine's own ntdll.so: no WINE_HEAT_PROF_FEX" eval '! g rules | grep -q WINE_HEAT_PROF_FEX'
    g set wine mine >/dev/null; g set fex engine >/dev/null
    check "  the engine's own FEX with my ntdll.so: none either" rules_are off
    cp "$SANDBOX/ntdll-VERSION.prof" "$COMP/ntdll/VERSION"
    cp "$SANDBOX/fex-VERSION.keep" "$COMP/fex/VERSION"
  fi
  g set jobwakes on >/dev/null
  check "job wakes on: WINE_HEAT_WAKE=one,skip for the game, unset for CefHost.exe" rules_are jobwakes
  check "  a dry run of Play prints the game's rule with it" eval '[ "$(dry_rule)" = "$(g rules | head -1)" ]'
  g set debug on >/dev/null
  check "  with Debug logging: the counters too, written to the logs folder, and FEX's messages; not FEX's counters, with the engine's own FEX (#344)" rules_are jobwakes-debug
  # (FEX's counters, FEX_PROFILESTATS=1, only with my FEX in place and profilestats-slots on its
  # VERSION's fixes: line: the engine's own FEX faults at its 37th thread with it on macOS (#344).
  # No line, an empty one or one without it is no. The staged VERSION back after; a
  # WINE_HEAT_PROF_FEX the staged files may add is left out of the comparison, and so are the
  # FEX_INITIALCODEBUFFERMB=128 that my FEX's VERSION adds and FEX_DYNAMICL1CACHE=0, checked above;
  # the VERSION names no other of the rule's own FEX switches here)
  if fexb; then
    fex_cb yes
    cp "$COMP/fex/VERSION" "$SANDBOX/fex-VERSION.fixes"
    fex_fixes() { { grep -v '^fixes:' "$SANDBOX/fex-VERSION.fixes"; [ "$1" = none ] || echo "fixes:${1#-}"; } >"$COMP/fex/VERSION"; }
    fex_fixes " profilestats-slots"
    check "  my FEX in the app naming profilestats-slots, the engine's own in place: still no FEX_PROFILESTATS" rules_are jobwakes-debug
    g set fex mine >/dev/null
    check "  and my FEX in place, its VERSION naming profilestats-slots: FEX's counters too, FEX_PROFILESTATS=1 before FEX_SILENTLOG=0, unset for CefHost.exe" \
      eval '[ "$(g rules | sed "s|$H|/Users/me|g; s/;env=WINE_HEAT_PROF_FEX=[^;]*//; s/;env=FEX_INITIALCODEBUFFERMB=[^;]*//; s/;env=FEX_DYNAMICL1CACHE=[^;]*//")" = "$(cat "$FIX/jobwakes-debug-fex.rules")" ]'
    for fx in none - " other-fix"; do
      fex_fixes "$fx"
      check "  my FEX whose VERSION has $([ "$fx" = none ] && echo "no fixes: line" || { [ "$fx" = - ] && echo "an empty fixes: line" || echo "a fixes: line without it"; }): no FEX_PROFILESTATS" \
        eval 'R=$(g rules); ! printf "%s\n" "$R" | grep -q FEX_PROFILESTATS && printf "%s\n" "$R" | head -1 | sed "s/;env=FEX_INITIALCODEBUFFERMB=[^;]*//; s/;env=FEX_DYNAMICL1CACHE=[^;]*//" | grep -q ";env=WINE_HEAT_LOG=[^;]*;env=FEX_SILENTLOG=0$"'
    done
    cp "$SANDBOX/fex-VERSION.keep" "$COMP/fex/VERSION"
    g set fex engine >/dev/null
  fi
  g set debug off >/dev/null
  check "  Debug logging off again: neither of FEX's variables" eval 'rules_are jobwakes && ! g rules | grep -q FEX_'
  g set jobwakes off >/dev/null; g set eventpool on >/dev/null
  check "event pool on: WINE_HEAT_EVPOOL=1 for the game, unset for CefHost.exe" rules_are eventpool
  g set eventpool off >/dev/null; g set fastlocks on >/dev/null
  check "fast locks on: WINE_HEAT_SPIN=lock=20:game,event=30:game for the game, unset for CefHost.exe" rules_are fastlocks
  g set jobwakes on >/dev/null; g set eventpool on >/dev/null
  check "all three on: each entry, in the table's order" rules_are heat-all
  # A VERSION with a switches: line (switch_in_file): an entry whose variable it doesn't name stays
  # out, and its row is greyed. The app reads the first switches: line, so the narrowed line
  # replaces any the VERSION has. Twice: from the staged VERSION as it is (the stand-in's line or the
  # dev build's, without WINE_HEAT_MSYNC_UNREG since #104), and from that VERSION with the line of
  # dev.11's 8752da04c30, which still names it. Neither rule has the entry. The staged VERSION back
  # after
  cp "$COMP/ntdll/VERSION" "$SANDBOX/ntdll-VERSION.keep"
  for from in "the staged VERSION" "dev.11's VERSION"; do
    if [ "$from" = "the staged VERSION" ]; then cp "$SANDBOX/ntdll-VERSION.keep" "$SANDBOX/ntdll-VERSION.from"
    else
      { grep -v '^switches:' "$SANDBOX/ntdll-VERSION.keep"
        echo "switches: WINE_HEAT_COUNT WINE_HEAT_EVPOOL WINE_HEAT_EXE WINE_HEAT_LOG WINE_HEAT_MSYNC_UNREG WINE_HEAT_PROF WINE_HEAT_PROF_HZ WINE_HEAT_PROF_THREADS WINE_HEAT_SPIN WINE_HEAT_SPIN_PAUSE WINE_HEAT_WAKE"; } >"$SANDBOX/ntdll-VERSION.from"
    fi
    { grep -v '^switches:' "$SANDBOX/ntdll-VERSION.from"
      echo "switches: WINE_HEAT_COUNT WINE_HEAT_EXE WINE_HEAT_LOG WINE_HEAT_MSYNC_UNREG WINE_HEAT_WAKE"; } >"$COMP/ntdll/VERSION"
    check "from $from, a VERSION that lists WINE_HEAT_WAKE and WINE_HEAT_MSYNC_UNREG only: event pool and fast locks stay out" rules_are jobwakes
    check "  event pool and fast locks greyed, saying so; set refused" \
      eval 'SET_OUT=$(g settings); [ "$(kv "$SET_OUT" jobwakes_state)" = ok ] && [ "$(kv "$SET_OUT" eventpool_state)" = "off:My Wine build in this app (jdrly/wine ${MYWINE_COMMIT:0:11}) doesn'"'"'t have this switch." ] && [ "$(kv "$SET_OUT" fastlocks_state)" = "$(kv "$SET_OUT" eventpool_state)" ] && ! "$G" set fastlocks off >/dev/null 2>&1'
    cp "$SANDBOX/ntdll-VERSION.from" "$COMP/ntdll/VERSION"
    check "  $from again: all three" rules_are heat-all
  done
  cp "$SANDBOX/ntdll-VERSION.keep" "$COMP/ntdll/VERSION"
  g set debug on >/dev/null; g set wine engine >/dev/null
  check "wine engine, every switch and Debug logging on: no WINE_HEAT_* nor FEX_PROFILESTATS in the rules, FEX_SILENTLOG=0 alone" rules_are debug-engine
  g set debug off >/dev/null; g set wine mine >/dev/null; g set jobwakes off >/dev/null; g set eventpool off >/dev/null; g set fastlocks off >/dev/null
else
  out=$(GW2_ON_MAC_DRY_RUN=1 g play 2>&1)
  check "no ntdll.so of mine, job wakes on by default: no WINE_HEAT_* in the rules or in a dry run of Play" \
    eval 'rules_are off && ! echo "$out" | grep -q WINE_HEAT_'
fi
# My Mac driver's switches (rows of HEAT_SWITCHES too): the same place, by its own file (with the
# engine's own ntdll.so, but where a check needs mine). Launcher frames have no row since #446
# (docs/adr/0035): their entry is in whenever my driver is and has the switch
! mine || g set wine engine >/dev/null
if drv; then
  g set macdrv mine >/dev/null
  check "my Mac driver: launcher frames, WINE_MACDRV_SURFACE=copy,skip, for the game, unset for CefHost.exe" rules_are launcherframes
  if mine; then
    g set wine mine >/dev/null; g set jobwakes on >/dev/null; g set debug on >/dev/null
    check "  with my ntdll.so, job wakes and Debug logging: both files' switches in the table's order, then the counters (not FEX's, with the engine's own FEX)" rules_are launcherframes-jobwakes-debug
    g set debug off >/dev/null; g set jobwakes off >/dev/null; g set wine engine >/dev/null
  fi
  # Mouse-look speed: a factor other than 1 is an entry with the value, after launcher frames'. With
  # a VERSION whose switches: line names it (switch_in_file), as the staged driver may be a build from
  # before it; the staged VERSION back at the end
  cp "$COMP/macdrv/VERSION" "$SANDBOX/macdrv-VERSION.keep"
  drv_switches() { { grep -v '^switches:' "$SANDBOX/macdrv-VERSION.keep"; echo "switches: $*"; } >"$COMP/macdrv/VERSION"; }
  drv_switches WINE_MACDRV_MOUSE_SCALE
  check "a VERSION that doesn't list WINE_MACDRV_SURFACE: launcher frames out, no WINE_MACDRV_* in the rules" rules_are off
  drv_switches WINE_MACDRV_MOUSE_SCALE WINE_MACDRV_SURFACE
  g set mousespeed 1.5 >/dev/null
  check "mouse-look speed 1.5: WINE_MACDRV_MOUSE_SCALE=1.5 for the game after WINE_MACDRV_SURFACE, in the table's order, unset for CefHost.exe" rules_are mousespeed
  out=$(GW2_ON_MAC_DRY_RUN=1 g play 2>&1)
  check "  a dry run of Play prints the game's rule with it" eval 'echo "$out" | grep -qxF "[dry-run] rule $(g rules | head -1)" && echo "$out" | grep -q "^\[dry-run\] rule exe=Gw2-64.exe;.*;env=WINE_MACDRV_SURFACE=copy,skip;env=WINE_MACDRV_MOUSE_SCALE=1.5$"'
  g set rawmouse off >/dev/null
  check "  raw mouse-look off: no WINE_MACDRV_MOUSE_SCALE in the rules, launcher frames stay" \
    eval 'R=$(g rules); ! printf "%s\n" "$R" | grep -q WINE_MACDRV_MOUSE && printf "%s\n" "$R" | head -1 | grep -q ";env=WINE_MACDRV_SURFACE=copy,skip$"'
  g set rawmouse on >/dev/null
  # A build from before the factor names WINE_MACDRV_SURFACE alone
  drv_switches WINE_MACDRV_SURFACE
  check "a VERSION that lists WINE_MACDRV_SURFACE only: mouse-look speed greyed, saying so, set refused, its entry out" \
    eval 'SET_OUT=$(g settings); [ "$(kv "$SET_OUT" mousespeed_state)" = "off:My Mac driver in this app (jdrly/wine ${MYDRV_COMMIT:0:11}) doesn'"'"'t have this switch." ] && ! "$G" set mousespeed 2 >/dev/null 2>&1 && rules_are launcherframes'
  drv_switches WINE_MACDRV_MOUSE_SCALE WINE_MACDRV_SURFACE
  check "  one that lists WINE_MACDRV_MOUSE_SCALE too: ok, and the entry back" eval '[ "$(sett mousespeed_state)" = ok ] && rules_are mousespeed'
  g set mousespeed 1 >/dev/null
  check "mouse-look speed 1: launcher frames alone in the rules" rules_are launcherframes
  g set mousespeed 1.5 >/dev/null; g set macdrv engine >/dev/null
  check "macdrv engine with mouse-look speed 1.5: no WINE_MACDRV_* in the rules" rules_are off
  check "  mouse-look speed greyed, saying why" eval '[ "$(sett mousespeed_state)" = "off:Needs my Mac driver, and the engine'"'"'s own winemac.so is chosen." ]'
  if mine; then
    g set wine mine >/dev/null; g set jobwakes on >/dev/null
    check "  and my ntdll.so's switches stay, apart from it" rules_are jobwakes
    g set jobwakes off >/dev/null; g set wine engine >/dev/null
  fi
  g set macdrv mine >/dev/null; g set mousespeed 1 >/dev/null
  cp "$SANDBOX/macdrv-VERSION.keep" "$COMP/macdrv/VERSION"
else
  sed -i '' -e 's/^mousespeed=.*/mousespeed=1.5/' "$AD/settings.conf"
  out=$(GW2_ON_MAC_DRY_RUN=1 g play 2>&1)
  check "no winemac.so of mine, mouse-look speed 1.5 in settings.conf: no WINE_MACDRV_* in the rules or in a dry run of Play" \
    eval 'rules_are off && ! echo "$out" | grep -q WINE_MACDRV_'
  sed -i '' -e 's/^mousespeed=.*/mousespeed=1/' "$AD/settings.conf"
fi
! mine || g set wine mine >/dev/null
# A home with odd characters, in a fresh root: its settings.conf (the engine's ntdll.so, winemac.so and
# FEX, Debug logging off, at settings_version 4 so neither is reset, and Metal 3, so no tree's names
# count) is all there is in it
ODD="$SANDBOX/a%b;c$(printf '\t')d é"
ODD_CONF="$ODD/home/Library/Application Support/$APP_FOLDER/settings.conf"
mkdir -p "${ODD_CONF%/*}" && printf 'settings_version=4\nwine=engine\nmacdrv=engine\nfex=engine\ndebug=off\nmetal=3\n' >"$ODD_CONF"
odd_rules_are() { GW2_ON_MAC_ROOT="$ODD" "$G" rules | sed "s|$SANDBOX/a%25b%3Bc%09d é/home|/Users/a%25b%3Bc%09d é|g" | cmp -s - "$FIX/$1.rules"; }
odd_only_conf() { [ "$(cd "$ODD" && find . | LC_ALL=C sort | tr '\n' '|')" = ".|./home|./home/Library|./home/Library/Application Support|./home/Library/Application Support/$APP_FOLDER|./home/Library/Application Support/$APP_FOLDER/settings.conf|" ]; }
check "a home with %, ; and a tab: escaped as %XX, the é as it is" eval 'odd_rules_are escaped && odd_only_conf'
if mine; then
  printf 'settings_version=4\nmacdrv=engine\nfex=engine\njobwakes=on\neventpool=off\nfastlocks=off\ndebug=on\nmetal=3\n' >"$ODD_CONF"
  check "  with job wakes and Debug logging on: the logs folder escaped the same way" eval 'odd_rules_are escaped-heat && odd_only_conf'
fi
rm -rf "$ODD"
printf 'exe=Gw2-64.exe;env=FEX_HOSTFEATURES=disableavx\n' >"$AD/compatdb.local"
check "compatdb.local is appended as it is" eval 'R=$(g rules); [ "$(printf "%s\n" "$R" | tail -1)" = "exe=Gw2-64.exe;env=FEX_HOSTFEATURES=disableavx" ] && [ "$(printf "%s\n" "$R" | wc -l | tr -d " ")" = 4 ]'
# a dry run of play with every setting of 0.1.x's environment on in settings.conf
cp "$AD/settings.conf" "$SANDBOX/settings.keep"
sed -i '' -e 's/^metalfx=.*/metalfx=on/' -e 's/^hud=.*/hud=on/' -e 's/^debug=.*/debug=on/' "$AD/settings.conf"
out=$(GW2_ON_MAC_DRY_RUN=1 g play 2>&1)
check "dry-run play: the bottle's user, the engine's variables, the app's files, my DXMT fork's switches and the CPUs, nothing else" \
  eval '[ "$(echo "$out" | sed -n "s/^\[dry-run\]   //p" | grep -v ^WINENCPU= | tr "\n" "|")" = "USER=crossover|WINEPREFIX=$BOTTLE|WINEDEBUG=$WINEDEBUG_ON|WINEDLLOVERRIDES=winemenubuilder.exe=d|WINEMSYNC=1|DXMT_CONFIG_FILE=$AD/dxmt.conf|DXMT_LOG_PATH=$LOGS|WINE_COMPATDB_FILE=$AD/compatdb.rules|DXMT_CACHE_DIR=$CACHE/fork|DXMT_DEPENDENCY_COMPRESSION=1|DXMT_WARM=all|DXMT_SUBSAMPLE_METALFX=1|DXMT_LOG_LEVEL=debug|DXMT_STATS=1|" ] && echo "$out" | grep -q "^\[dry-run\]   WINENCPU="'
check "  none of 0.1.x's Wine variables in the environment (my ntdll.so's switches are in the rules)" \
  eval '! echo "$out" | sed -n "s/^\[dry-run\]   //p" | grep -qE "WINE_HEAT_|ROSETTA_X87_PATH|WINEDLLPATH|WINE_COMPATDB=|MTL_HUD"'
cp "$SANDBOX/settings.keep" "$AD/settings.conf"
# (job wakes and the event pool on again, their defaults, for the sessions below; fast locks stays
# off, as the checks of my ntdll.so's switches leave it)
! mine || { g set jobwakes on >/dev/null; g set eventpool on >/dev/null; }

! mine || [ ! -f "$SANDBOX/ntdll-VERSION.real" ] || cp "$SANDBOX/ntdll-VERSION.real" "$COMP/ntdll/VERSION"
unset GW2_ON_MAC_DXMT_DEFAULTS
check "no icon in the app: the game's own bundle was never made in all that" [ ! -e "$IA" ]
mv "$SANDBOX/icons.away/AppIcon.icns" "$SANDBOX/icons.away/Assets.car" "$APP/Contents/Resources/" && mv "$SANDBOX/icons.away/Guild Wars 2.app" "$IA" && rmdir "$SANDBOX/icons.away"
