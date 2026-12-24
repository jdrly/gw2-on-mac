# shellcheck shell=bash disable=SC2034,SC2154
# ReShade alone. Slice reshade, group addons.

. scripts/sandbox/reshade-fixture.sh
section "ReShade (Settings › Interface)"
rm -f "$GD/d3d11.dll" "$GD/dxgi.dll"; rm -rf "$GD/addons"
check "ReShade off by default: reshade=off, reshade_state=off, version 6.8.0, the folder named" eval 'SET_OUT=$(g settings); [ "$(st reshade reshade_state reshade_version)/$(kv "$SET_OUT" reshade)" = off/off/6.8.0/off ] && [ "$(kv "$SET_OUT" reshade_folder)" = "$RSF" ]'
# what's in the way (arcdps works alongside ReShade in "arcdps and ReShade together" below)
cp "$SANDBOX/pe/arcdps.dll" "$GD/d3d11.dll"
check "  the together layout: reshade_state=off, no blocker" [ "$(st reshade_state reshade_blocker)" = off/ ]
cp "$SANDBOX/pe/nexus.dll" "$GD/d3d11.dll"; before=$(gdsnap)
check "another addon's d3d11.dll: blocked, refused, left alone" eval '[ "$(rsst)" = blocked ] && refused "another d3d11.dll (Nexus or another addon?)" && same "$SANDBOX/pe/nexus.dll" "$GD/d3d11.dll"'
rm -f "$GD/d3d11.dll"
# failed downloads and checks
before=$(gdsnap)
check "no server: refused (check the connection), nothing placed" refused "Check your internet connection" GW2_ON_MAC_RESHADE_URL="file://$SANDBOX/nowhere/ReShade_Setup_6.8.0.exe"
check "a web page instead of the installer: refused, saying so, nothing kept" eval 'refused "brought a web page instead of the file" GW2_ON_MAC_RESHADE_URL="file://$RSV/portal.exe" && [ ! -e "$CACHE/downloads/reshade/portal.exe" ]'
check "an installer that isn't the pinned one (its sha256): refused" refused "is not the file GW2 on Mac expects" GW2_ON_MAC_RESHADE_SHA256=0000000000000000000000000000000000000000000000000000000000000000
check "an installer whose zip has no ReShade64.dll: refused" refused "has no ReShade64.dll in it" GW2_ON_MAC_RESHADE_URL="file://$RSV/no64.exe" GW2_ON_MAC_RESHADE_SIZE="$(sz "$RSV/no64.exe")" GW2_ON_MAC_RESHADE_SHA256="$(sum "$RSV/no64.exe")"
check "a ReShade64.dll that isn't the pinned one: refused, not kept" eval 'refused "is not the ReShade 6.8.0 GW2 on Mac expects" GW2_ON_MAC_RESHADE_DLL_SHA256=0000000000000000000000000000000000000000000000000000000000000000 && [ ! -e "$CACHE/downloads/reshade/ReShade64.dll" ]'
check "a compiler download that isn't the pinned file: refused" refused "The download of Microsoft.s shader compiler is not the file" GW2_ON_MAC_COMPILER_SIZE=1
check "a pack with a file whose path climbs out (..): refused, nothing written outside" eval 'refused "SweetFX has a file whose path leaves its folder" GW2_ON_MAC_SWEETFX_URL="file://$RSV/dotdot.zip" && [ -z "$(find "$SANDBOX" -name evil.fx -not -path "$PK/*")" ]'
check "a pack with a link in it: refused" refused "SweetFX has a link in it" GW2_ON_MAC_SWEETFX_URL="file://$RSV/link.zip"
check "a pack over the unpacked size limit: refused" refused "Standard unpacks to more than" GW2_ON_MAC_PACK_LIMIT=10
check "a pack download that is a web page: refused" refused "The download of SweetFX brought a web page" GW2_ON_MAC_SWEETFX_URL="file://$RSV/portal.exe"
# on: everything downloaded (the game has no bin64/cef copy, so the compiler too)
rm -rf "$CACHE/downloads/reshade" "$GD/bin64"
out=$(g set reshade on 2>&1) && rc=0 || rc=$?
check "set reshade on: exits 0 and says so" eval '[ "$rc" = 0 ] && echo "$out" | grep -q "^@done ReShade 6.8.0 is in the game folder as d3d11.dll"'
check "  with progress for ReShade, the compiler (no bin64/cef copy) and both packs" eval 'for l in "ReShade" "Microsoft.s shader compiler" "ReShade.s standard effects" "SweetFX"; do echo "$out" | grep -q "^@progress $l [0-9]" || exit 1; done'
check "  the game folder: ReShade64.dll as d3d11.dll, fxc2's compiler, ReShade.ini with BasePath" eval 'same "$SANDBOX/pe/ReShade64.dll" "$GD/d3d11.dll" && same "$RSV/d3dcompiler_47.dll" "$GD/d3dcompiler_47.dll" && our_ini'
check "  the ReShade folder: Presets, Shaders, Textures, Screenshots and the starting ReShade.ini" eval '[ -d "$RSF/Presets" ] && [ -d "$RSF/Screenshots" ] && [ "$(cat "$RSF/ReShade.ini")" = "$RS_INI_WANT" ]'
check "  both packs: each Shaders and Textures folder's contents under the pack's name" eval 'same "$S1/Shaders/ReShade.fxh" "$RSF/Shaders/Standard/ReShade.fxh" && [ -f "$RSF/Shaders/Standard/Deband.fx" ] && [ -f "$RSF/Textures/Standard/FontAtlas.png" ] && [ -f "$RSF/Shaders/SweetFX/SweetFX/CAS.fx" ] && [ -f "$RSF/Shaders/SweetFX/SweetFX/SMAA.fxh" ] && [ -f "$RSF/Textures/SweetFX/SweetFX/AreaTex.png" ]'
check "  only effects and images: no README, LICENSE or notes.txt" eval '[ -z "$(find "$RSF" -name README.md -o -name LICENSE -o -name notes.txt)" ]'
check "  reshade=on, reshade_state=on, reshade_dll=d3d11.dll, no blocker" eval '[ "$(sett reshade)/$(st reshade_state reshade_dll reshade_blocker)" = on/on/d3d11.dll/ ] && grep -qx reshade=on "$AD/settings.conf"'
check "  d3dcompiler_47=native,builtin for Gw2-64.exe" compiler_rule on
check "  ReShade alone: rundll32.exe gets d3d11 and dxgi native,builtin" rundll on
check "  the checked ReShade64.dll and the compiler stay in the cache; no installer, zip or temporary file" eval 'same "$SANDBOX/pe/ReShade64.dll" "$CACHE/downloads/reshade/ReShade64.dll" && [ "$(ls -A "$CACHE/downloads/reshade" | LC_ALL=C sort | tr "\n" " ")" = "ReShade64.dll d3dcompiler_47.dll " ] && ! ls -a "$GD" | grep -q gw2om-new || { ls -lA "$CACHE/downloads/reshade" "$GD"; false; }'
check "  ReShade's effect cache folder is there" [ -d "$CACHE/reshade" ]
check "set reshade on again: already there" sh -c "'$G' set reshade on | grep -q 'already in the game folder (d3d11.dll)'"
echo "the player's preset" >"$RSF/Presets/Mine.ini"
out=$(g set reshade off 2>&1) && rc=0 || rc=$?
check "set reshade off: d3d11.dll, the compiler the app placed and ReShade.ini out of the game folder" eval '[ "$rc" = 0 ] && [ ! -e "$GD/d3d11.dll" ] && [ ! -e "$GD/d3dcompiler_47.dll" ] && [ ! -e "$GD/ReShade.ini" ]'
check "  the ReShade folder stays, and the @done line says where" eval 'has "$RSF/Presets/Mine.ini" preset && [ -f "$RSF/Shaders/Standard/ReShade.fxh" ] && echo "$out" | grep -qxF "@done ReShade is off: its d3d11.dll is out of the game folder. Your presets and shaders stay in $RSF."'
check "  reshade=off, reshade_state=off, the override deleted" eval '[ "$(sett reshade)/$(rsst)" = off/off ] && compiler_rule off'
check "  rundll32.exe's d3d11 and dxgi deleted" rundll off
# the game's own compiler (bin64/cef); the packs aren't downloaded again (Shaders has ReShade.fxh,
# and On brought SweetFX once)
mkdir -p "$GD/bin64/cef" && cp "$SANDBOX/pe/cef-compiler.dll" "$GD/bin64/cef/d3dcompiler_47.dll"
rm -f "$CACHE/downloads/reshade/d3dcompiler_47.dll"
out=$(GW2_ON_MAC_COMPILER_URL="file://$SANDBOX/nowhere/c.dll" GW2_ON_MAC_RESHADE_SHADERS_URL="file://$SANDBOX/nowhere/s.zip" GW2_ON_MAC_SWEETFX_URL="file://$SANDBOX/nowhere/f.zip" "$G" set reshade on 2>&1) && rc=0 || rc=$?
check "with the game's bin64/cef compiler: on, that copy next to Gw2-64.exe, nothing downloaded" eval '[ "$rc" = 0 ] && same "$GD/bin64/cef/d3dcompiler_47.dll" "$GD/d3dcompiler_47.dll" && ! echo "$out" | grep -q "^@progress"'
g set reshade off >/dev/null 2>&1
check "  off removes that copy; the game's own in bin64/cef stays" eval '[ ! -e "$GD/d3dcompiler_47.dll" ] && same "$SANDBOX/pe/cef-compiler.dll" "$GD/bin64/cef/d3dcompiler_47.dll"'
# the player's own compiler, with no other copy anywhere (no bin64/cef, none cached, no server)
echo "the player's compiler" >"$GD/d3dcompiler_47.dll"
mv "$GD/bin64" "$SANDBOX/bin64.keep"
check "a compiler the player put there: on leaves it as it is and downloads none" eval 'GW2_ON_MAC_COMPILER_URL="file://$SANDBOX/nowhere/c.dll" "$G" set reshade on >/dev/null 2>&1 && has "$GD/d3dcompiler_47.dll" "the player" && [ "$(rsst)" = on ] && [ ! -e "$CACHE/downloads/reshade/d3dcompiler_47.dll" ]'
check "  off leaves it too" eval '"$G" set reshade off >/dev/null 2>&1 && has "$GD/d3dcompiler_47.dll" "the player" && [ ! -e "$GD/d3d11.dll" ]'
rm -f "$GD/d3dcompiler_47.dll"; mv "$SANDBOX/bin64.keep" "$GD/bin64"
# a ReShade the app didn't place
cp "$SANDBOX/pe/reshade-addon.dll" "$GD/d3d11.dll"; before=$(gdsnap)
check "a ReShade the app didn't place (another build): reshade_state=foreign, reshade_dll=d3d11.dll" [ "$(st reshade_state reshade_dll reshade)" = foreign/d3d11.dll/off ]
check "  set reshade on refused, the file left alone, nothing added" eval '! "$G" set reshade on >"$SANDBOX/rs.txt" 2>&1 && grep -q "^@error The game folder has a ReShade that GW2 on Mac didn.t put there (d3d11.dll)" "$SANDBOX/rs.txt" && [ "$(gdsnap)" = "$before" ]'
check "  set reshade off: @done, the file left alone" eval '"$G" set reshade off | grep -q "^@done GW2 on Mac didn.t put the ReShade" && same "$SANDBOX/pe/reshade-addon.dll" "$GD/d3d11.dll"'
g set rawmouse on >/dev/null
check "  the override is written for it too" compiler_rule on
check "  set arcdps on refused, naming ReShade" eval '! "$G" set arcdps on >"$SANDBOX/arc.txt" 2>&1 && has "$SANDBOX/arc.txt" "has a ReShade that GW2 on Mac didn.t put there" && same "$SANDBOX/pe/reshade-addon.dll" "$GD/d3d11.dll"'
mv "$GD/d3d11.dll" "$GD/dxgi.dll"
check "  as dxgi.dll: foreign as well, reshade_dll=dxgi.dll" [ "$(st reshade_state reshade_dll)" = foreign/dxgi.dll ]
rm -f "$GD/dxgi.dll"
g set rawmouse on >/dev/null
check "  gone: the override deleted" compiler_rule off
g set reshade on >/dev/null 2>&1
# nothing changes while a session runs, or while a Play holds the session's lock
mv "$ENG/bin/wineserver" "$ENG/bin/wineserver.heat" && cp "$SANDBOX/sleeper" "$ENG/bin/wineserver"
"$ENG/bin/wineserver" 60 & sp=$!
sleep 0.3
before=$(gdsnap)
check "while a session runs: set reshade off and on refused, nothing changes" eval '! "$G" set reshade off >"$SANDBOX/rs.txt" 2>&1 && has "$SANDBOX/rs.txt" "Quit Guild Wars 2 and Steam first" && ! "$G" set reshade on >/dev/null 2>&1 && [ "$(gdsnap)" = "$before" ] && [ "$(sett reshade)" = on ]'
kill $sp 2>/dev/null || true; wait $sp 2>/dev/null || true
mv -f "$ENG/bin/wineserver.heat" "$ENG/bin/wineserver"
"$APP/Contents/Resources/helpers/sessionlock" hold "$AD/.session.lock" 30 & hp=$!
i=0; until "$APP/Contents/Resources/helpers/sessionlock" held "$AD/.session.lock" || [ $i -ge 50 ]; do sleep 0.1; i=$((i + 1)); done
check "while a Play holds the session's lock: set reshade off refused, nothing changes" eval '! "$G" set reshade off >"$SANDBOX/rs.txt" 2>&1 && has "$SANDBOX/rs.txt" "session is starting" && [ "$(gdsnap)" = "$before" ]'
kill $hp 2>/dev/null; wait $hp 2>/dev/null
check "dry run of on: places nothing" eval '"$G" set reshade off >/dev/null && GW2_ON_MAC_DRY_RUN=1 "$G" set reshade on | grep -q "would be in the game folder" && [ ! -e "$GD/d3d11.dll" ]'
# (Play, Repair and the caches)
g set reshade on >/dev/null 2>&1
rm -f "$GD/d3d11.dll" "$GD/d3dcompiler_47.dll" "$GD/ReShade.ini"   # (Steam's file check, a new bottle)
check "the files gone from the game folder: reshade=on, reshade_state=off" [ "$(st reshade reshade_state)" = on/off ]
: >"$STANDIN_LOG"
out=$(GW2_ON_MAC_WATCH_GRACE=0 GW2_ON_MAC_RESHADE_URL="file://$SANDBOX/nowhere/r.exe" GW2_ON_MAC_COMPILER_URL="file://$SANDBOX/nowhere/c.dll" "$G" play 2>&1); started
check "the next Play puts them back from the cache, without a download, and starts the game" eval 'same "$SANDBOX/pe/ReShade64.dll" "$GD/d3d11.dll" && same "$GD/bin64/cef/d3dcompiler_47.dll" "$GD/d3dcompiler_47.dll" && our_ini && ! echo "$out" | grep -q "^@progress" && has "$STANDIN_LOG" "^wine "'
check "  with the override" compiler_rule on
watch_done
# Collect Logs with ReShade on: what ReShade writes into its folder after a session (its log with
# Wine's Z:\ paths, cut at 5 MB, a line of binary bytes at its end), the current preset, a 20 MB
# file under Shaders; the session report from a DXMT log of that session
{ echo "FIRST LINE, cut away"; head -c 6000000 /dev/zero | tr '\0' '.' | fold -w 99
  printf '%s\n' "INFO | Initializing crosire's ReShade version '6.8.0.2091' (64-bit) loaded from 'C:\\Program Files (x86)\\Steam\\steamapps\\common\\Guild Wars 2\\d3d11.dll'" \
    "INFO | Loading effects from 'Z:$(winf "$RSF")\\Shaders\\Standard\\Deband.fx' and 'Z:\\Users\\$(id -un)\\Documents\\Mine.fx'"
  printf 'binary \001\002\377\376\0 end\n'; echo "LAST LINE"; } >"$RSF/ReShade.log"
# (the preset under a file name with the user's name, chosen in a ReShade.ini that starts with a
# UTF-8 BOM, as an editor may save it)
PRESET_FILE="$RSF/Presets/$(id -un) look.ini"
printf '[Deband.fx]\nIterations=4\n; from Z:%s\\Downloads\n\nTechniques=Deband@Deband.fx\n' "$(winf "$H")" >"$PRESET_FILE"
cp "$RSF/ReShade.ini" "$SANDBOX/ReShade.ini.keep"
# setpreset <PresetPath>: ReShade.ini with that PresetPath, after a BOM
setpreset() { { printf '\357\273\277'; P=$1 awk '/^PresetPath=/ { $0 = "PresetPath=" ENVIRON["P"] } { print }' "$SANDBOX/ReShade.ini.keep"; } >"$RSF/ReShade.ini"; }
setpreset ".\\Presets\\$(id -un) look.ini"
head -c 20000000 /dev/urandom >"$RSF/Shaders/big.bin"
printf 'info:  GW2 fork v0.80-441-ge02a4d6: DXMT_STATS=1 cpus=8 refresh=60\ninfo:  STATS fps=60.0 ms=16.7/24.8 cb=1.1 rp=31.7(+0.0 merged) encode=0.23+1.03/10.3\n' >"$LOGS/Gw2-64_d3d11.log"
collect
check "Collect Logs with ReShade on: ReShade.log, ReShade.ini, the current preset and the names under Shaders" \
  eval 'for f in ReShade.log ReShade.ini preset.ini shaders.txt; do [ -f "$Z/reshade/$f" ] || exit 1; done'
check "  none of them, nor the reports, holds the home folder or the user name; nor does a name in the zip" \
  eval 'no_home "$Z/reshade" "$Z/system-info.txt" "$Z/session-report.txt" && ! unzip -Z1 "$zip" | grep -qiw "$(id -un)"'
check "  the Z:\\ paths kept, from ~ on; the preset's techniques kept" eval 'grep -qxF "IntermediateCachePath=Z:~\\Library\\Caches\\$APP_FOLDER\\reshade" "$Z/reshade/ReShade.ini" && has "$Z/reshade/preset.ini" "^Techniques=Deband@Deband.fx$"'
check "  ReShade.log: its last 5 MB, the binary line and the last line in, the first out" \
  eval 'head -1 "$Z/reshade/ReShade.log" | grep -qxF "[GW2 on Mac: only the last 5 MB of ReShade.log]" && has "$Z/reshade/ReShade.log" "^LAST LINE" && has "$Z/reshade/ReShade.log" "^binary " && ! has "$Z/reshade/ReShade.log" "FIRST LINE" && [ "$(stat -f %z "$Z/reshade/ReShade.log")" -lt 5100000 ]'
check "  shaders.txt names the files, the 20 MB one too; no file of Shaders in the zip" \
  eval 'grep -qxF "Standard/Deband.fx" "$Z/reshade/shaders.txt" && grep -qxF "big.bin" "$Z/reshade/shaders.txt" && [ "$(find "$Z/reshade" -type f | wc -l | tr -d " ")" = 4 ] && [ "$(stat -f %z "$zip")" -lt 3000000 ]'
check "  system-info: ReShade on, 6.8.0 as d3d11.dll, the compiler's sha256, the folder" \
  eval 'grep -qxF "ReShade: on, 6.8.0 as d3d11.dll; arcdps off" "$Z/system-info.txt" && grep -qxF "  d3dcompiler_47.dll next to Gw2-64.exe: sha256 $(sum "$GD/d3dcompiler_47.dll")" "$Z/system-info.txt" && grep -qF "look.ini, in reshade/preset.ini" "$Z/system-info.txt" && has "$Z/system-info.txt" "d3d11.dll addon: ReShade"'
check "  the session report's ReShade line matches reshade_state and the compiler's sha256" \
  eval 'ST_OUT=$(g status); grep -qxF "ReShade at the start: $(kv "$ST_OUT" reshade_state), $(kv "$ST_OUT" reshade_version) as $(kv "$ST_OUT" reshade_dll); arcdps $(kv "$ST_OUT" arcdps)" "$Z/session-report.txt" && grep -qxF "  d3dcompiler_47.dll next to Gw2-64.exe: sha256 $(sum "$GD/d3dcompiler_47.dll")" "$Z/session-report.txt" && [ "$(kv "$ST_OUT" reshade_state)" = on ]'
# a preset outside the ReShade folder (an absolute Z:\ path) stays out
echo "zz secret preset" >"$SANDBOX/secret-preset.ini"
setpreset "Z:$(winf "$SANDBOX")\\secret-preset.ini"
collect
check "a PresetPath outside the ReShade folder: that file is not collected, system-info says so" \
  eval 'grep -q "^PresetPath=Z:.*secret-preset.ini" "$RSF/ReShade.ini" && [ ! -e "$Z/reshade/preset.ini" ] && ! grep -rq "zz secret preset" "$Z" && grep -qF "preset outside the ReShade folder, not collected" "$Z/system-info.txt"'
mv -f "$SANDBOX/ReShade.ini.keep" "$RSF/ReShade.ini"; rm -f "$RSF/Shaders/big.bin" "$RSF/ReShade.log" "$PRESET_FILE" "$SANDBOX/secret-preset.ini"
rm -f "$GD/d3d11.dll" "$GD/d3dcompiler_47.dll" "$GD/ReShade.ini"; rm -rf "$CACHE/downloads/reshade" "$GD/bin64"
: >"$STANDIN_LOG"
out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1); started
check "Play without the cache: the game starts without ReShade, and Play says why" eval 'echo "$out" | grep -q "^@warn ReShade.s files are not in the cache" && [ ! -e "$GD/d3d11.dll" ] && [ ! -e "$GD/d3dcompiler_47.dll" ] && ! echo "$out" | grep -q "^@progress" && has "$STANDIN_LOG" "^wine "'
check "  and without the override" compiler_rule off
watch_done
out=$(g repair 2>&1) && rc=0 || rc=$?
check "Repair downloads them again and puts them back" eval '[ "$rc" = 0 ] && echo "$out" | grep -q "^@progress ReShade " && same "$SANDBOX/pe/ReShade64.dll" "$GD/d3d11.dll" && same "$RSV/d3dcompiler_47.dll" "$GD/d3dcompiler_47.dll" && our_ini && same "$SANDBOX/pe/ReShade64.dll" "$CACHE/downloads/reshade/ReShade64.dll"'
check "  with the override, and the player's preset still there" eval 'compiler_rule on && has "$RSF/Presets/Mine.ini" preset'
rm -f "$GD/d3d11.dll"
check "Repair puts a missing file back from the cache" eval '"$G" repair >/dev/null 2>&1 && same "$SANDBOX/pe/ReShade64.dll" "$GD/d3d11.dll"'
echo "compiled" >"$CACHE/reshade/reshade-1234.cso"
check "reset-shaders empties ReShade's cache too, and keeps its folder" eval '"$G" reset-shaders | grep -q "DXMT.s and ReShade.s caches" && [ -d "$CACHE/reshade" ] && [ ! -e "$CACHE/reshade/reshade-1234.cso" ]'

