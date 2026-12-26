# shellcheck shell=bash disable=SC2034,SC2154
# arcdps and ReShade together. Slice addons, group addons.

. scripts/sandbox/reshade-fixture.sh
section "arcdps and ReShade together"
# The layout (addon_dll): alone, each is d3d11.dll; with both in, ReShade is d3d11.dll and arcdps
# addons/arcdps/chain/d3d11.dll, which ReShade loads itself through the [PROXY] keys of the ReShade
# folder's ReShade.ini. who <file>: whose it is; lay: d3d11.dll's and the chain file's; keys: the
# EnableProxyLibrary value in [PROXY] ("1 at <path>" for a wrong ProxyLibrary); keys_ok: on exactly
# when ReShade and arcdps are both in place, and one [PROXY] section at most
CH=addons/arcdps/chain/d3d11.dll
PX="C:$(printf '/%s' "${GD#"$BOTTLE/drive_c/"}/$CH" | tr / '\\')"
who() {
  if [ ! -e "$GD/$1" ]; then echo -
  elif same "$SANDBOX/pe/ReShade64.dll" "$GD/$1"; then echo reshade
  elif has "$GD/$1" "arcdps build"; then echo arcdps
  else echo other
  fi
}
lay() { echo "$(who d3d11.dll) $(who "$CH")"; }
keys() {
  PX=$PX LC_ALL=C awk '{ sub(/\r$/, "") } /^[ \t]*\[/ { s = $0; next }
    s == "[PROXY]" && /^EnableProxyLibrary=/ { e = substr($0, 20) } s == "[PROXY]" && /^ProxyLibrary=/ { p = substr($0, 14) }
    END { if (e == "1" && p != ENVIRON["PX"]) e = "1 at " p; print e }' "$RSF/ReShade.ini" 2>/dev/null
}
keys_ok() {
  local k n
  k=$(keys) n=$(grep -c '^\[PROXY\]' "$RSF/ReShade.ini" 2>/dev/null || true)
  [ "${n:-0}" -le 1 ] || return 1
  if [ "$(lay)" = "reshade arcdps" ]; then [ "$k" = 1 ]; else case "$k" in 1*) return 1 ;; esac; fi
}
# places: the three places' files (to show nothing there changed)
places() { for f in d3d11.dll dxgi.dll "$CH"; do [ ! -e "$GD/$f" ] || shasum "$GD/$f"; done; }
# switches <addon> <on|off> <d3d11.dll's> <the chain file's>...: each set exits 0, leaves that
# layout, and the keys match it
switches() {
  while [ $# -ge 4 ]; do
    "$G" set "$1" "$2" >"$SANDBOX/both.txt" 2>&1 || { echo "    set $1 $2 failed: $(tail -1 "$SANDBOX/both.txt")"; return 1; }
    [ "$(lay)" = "$3 $4" ] || { echo "    after set $1 $2: $(lay), not $3 $4"; return 1; }
    keys_ok && [ ! -e "$GD/dxgi.dll" ] || { echo "    after set $1 $2: keys '$(keys)' with $(lay)"; return 1; }
    shift 4
  done
}
# with both off, no addon file, ReShade.ini or temporary file is left, and the keys are off
none_left() { [ ! -e "$GD/d3d11.dll" ] && [ ! -e "$GD/dxgi.dll" ] && [ ! -e "$GD/$CH" ] && [ ! -e "$GD/ReShade.ini" ] && [ -z "$(find "$GD" -name '*gw2om-new')" ] && [ "$(keys)" != 1 ]; }
g set reshade off >/dev/null 2>&1; rm -f "$GD/d3d11.dll" "$GD/dxgi.dll"; rm -rf "$GD/addons"
check "arcdps on, ReShade on, arcdps off, ReShade off" switches arcdps on arcdps - reshade on reshade arcdps arcdps off reshade - reshade off - -
check "  neither file left, keys off" none_left
check "arcdps on, ReShade on, ReShade off, arcdps off" switches arcdps on arcdps - reshade on reshade arcdps reshade off arcdps - arcdps off - -
check "  neither file left, keys off" none_left
check "ReShade on, arcdps on, arcdps off, ReShade off" switches reshade on reshade - arcdps on reshade arcdps arcdps off reshade - reshade off - -
check "  neither file left, keys off" none_left
check "ReShade on, arcdps on, ReShade off, arcdps off" switches reshade on reshade - arcdps on reshade arcdps reshade off arcdps - arcdps off - -
check "  neither file left, reshade=off, keys off" eval 'none_left && [ "$(sett reshade)" = off ]'
out=$(g set arcdps on 2>&1); out2=$(g set reshade on 2>&1)
check "both on: ReShade d3d11.dll, arcdps at the chain path, and @done says ReShade loads arcdps" eval '[ "$(lay)" = "reshade arcdps" ] && echo "$out2" | grep -qx "@done ReShade 6.8.0 is in the game folder as d3d11.dll. It loads the next time the game starts. ReShade loads arcdps itself now, so both load."'
check "  the ReShade folder's ReShade.ini: EnableProxyLibrary=1, ProxyLibrary=the chain file as C:\\" eval 'grep -qxF "EnableProxyLibrary=1" "$RSF/ReShade.ini" && grep -qxF "ProxyLibrary=$PX" "$RSF/ReShade.ini" && [ "$(keys)" = 1 ] && has "$LOGS/install.log" "ReShade.ini: \[PROXY\] EnableProxyLibrary=1"'
check "  status: arcdps on at the chain path with no foreign file, reshade_state=on with no blocker" eval '[ "$(st arcdps arcdps_state arcdps_dll arcdps_foreign reshade_state reshade_blocker reshade_dll)" = "on/on/$CH//on//d3d11.dll" ]'
check "  rundll32.exe gets d3d11 and dxgi native,builtin" rundll on
check "  settings say the same, and addons_layout=together" eval '[ "$(sett arcdps_state arcdps_dll reshade_state reshade addons_layout)" = "on/$CH/on/on/together" ]'
check "  set arcdps on and set reshade on again: already there, nothing moves" eval '"$G" set arcdps on | grep -qF "already in the game folder ($CH)" && "$G" set reshade on | grep -q "already in the game folder (d3d11.dll)" && [ "$(lay)" = "reshade arcdps" ] && keys_ok'
out=$(g set reshade off 2>&1)
check "ReShade off: @done says arcdps is d3d11.dll again; keys off" eval 'echo "$out" | grep -q "^@done ReShade is off: its d3d11.dll is out of the game folder. arcdps is d3d11.dll again." && [ "$(lay)" = "arcdps -" ] && [ "$(keys)" = 0 ]'
g set reshade on >/dev/null 2>&1; g set arcdps off >/dev/null 2>&1
out=$(g set arcdps on 2>&1)
check "arcdps on next to ReShade: downloaded straight to the chain path, keys on, and @done says so" eval 'echo "$out" | grep -qxF "@done arcdps is in the game folder ($CH from deltaconnected.com). It loads the next time the game starts, and from then on it updates itself. ReShade loads arcdps itself now, so both load." && [ "$(lay)" = "reshade arcdps" ] && keys_ok'
# the already-there answers put the keys right too
cp "$RSF/ReShade.ini" "$SANDBOX/rs.ini.keep"
grep -v -e '^EnableProxyLibrary=' "$SANDBOX/rs.ini.keep" >"$RSF/ReShade.ini"
check "  keys gone, both in: set arcdps on (already there) turns them on" eval '"$G" set arcdps on | grep -q "already in the game folder" && [ "$(keys)" = 1 ] && keys_ok'
sed 's/^EnableProxyLibrary=1/EnableProxyLibrary=0/' "$SANDBOX/rs.ini.keep" >"$RSF/ReShade.ini"
check "  keys off, both in: set reshade on (already there) turns them on" eval '"$G" set reshade on | grep -q "already in the game folder" && [ "$(keys)" = 1 ] && keys_ok'

# Play puts the keys right before the start, without a download: keys off with both files in (the
# ini rewritten without them), keys on with no arcdps at their path
nodl() { GW2_ON_MAC_RESHADE_URL="file://$SANDBOX/nowhere/r.exe" GW2_ON_MAC_COMPILER_URL="file://$SANDBOX/nowhere/c.dll" GW2_ON_MAC_ARCDPS_URL="file://$SANDBOX/nowhere" "$G" "$@"; }
cp "$RSF/ReShade.ini" "$SANDBOX/rs.ini.keep"
grep -v -e '^\[PROXY\]' -e '^EnableProxyLibrary=' -e '^ProxyLibrary=' "$SANDBOX/rs.ini.keep" >"$RSF/ReShade.ini"
: >"$STANDIN_LOG"
out=$(GW2_ON_MAC_WATCH_GRACE=0 nodl play 2>&1); started
check "keys gone, both files in: the next Play turns them on, and the game starts" eval '[ "$(keys)" = 1 ] && keys_ok && [ "$(lay)" = "reshade arcdps" ] && ! echo "$out" | grep -q "^@progress" && has "$STANDIN_LOG" "^wine "'
watch_done
rm -f "$GD/$CH"
: >"$STANDIN_LOG"
out=$(GW2_ON_MAC_WATCH_GRACE=0 nodl play 2>&1); started
check "keys on, arcdps gone from the chain path: the next Play turns them off, and the game starts with ReShade" eval '[ "$(keys)" = 0 ] && [ "$(lay)" = "reshade -" ] && has "$STANDIN_LOG" "^wine "'
watch_done

# The ini edit: the two keys and nothing else, byte for byte (CRLF, [PROXY] between other sections
# as ReShade sorts them, another key there, a ProxyLibrary in another section, no last line break);
# a missing [PROXY] goes at the end with the file's line ends
g set arcdps off >/dev/null 2>&1; g set arcdps on >/dev/null 2>&1
printf '[GENERAL]\r\nPresetPath=.\\Presets\\Mine.ini\r\nProxyLibrary=elsewhere.dll\r\n\r\n[OVERLAY]\r\nTutorialProgress=4\r\n\r\n[PROXY]\r\nEnableProxyLibrary=0\r\n;ProxyLibrary=commented\r\nKeepMe=1\r\n\r\n[SCREENSHOT]\r\nSavePath=.\\Screenshots\\Caf\303\251' >"$RSF/ReShade.ini"
printf '[GENERAL]\r\nPresetPath=.\\Presets\\Mine.ini\r\nProxyLibrary=elsewhere.dll\r\n\r\n[OVERLAY]\r\nTutorialProgress=4\r\n\r\n[PROXY]\r\nProxyLibrary=%s\r\nEnableProxyLibrary=1\r\n;ProxyLibrary=commented\r\nKeepMe=1\r\n\r\n[SCREENSHOT]\r\nSavePath=.\\Screenshots\\Caf\303\251' "$PX" >"$SANDBOX/ini.want"
check "the keys go on at Repair: two keys in [PROXY] and nothing else, byte for byte (cmp)" eval '"$G" repair >/dev/null 2>&1 && cmp "$SANDBOX/ini.want" "$RSF/ReShade.ini"'
printf '[GENERAL]\r\nPresetPath=.\\Presets\\Mine.ini\r\nProxyLibrary=elsewhere.dll\r\n\r\n[OVERLAY]\r\nTutorialProgress=4\r\n\r\n[PROXY]\r\nProxyLibrary=%s\r\nEnableProxyLibrary=0\r\n;ProxyLibrary=commented\r\nKeepMe=1\r\n\r\n[SCREENSHOT]\r\nSavePath=.\\Screenshots\\Caf\303\251' "$PX" >"$SANDBOX/ini.want"
check "  and off at set arcdps off: EnableProxyLibrary=0 and nothing else (cmp)" eval '"$G" set arcdps off >/dev/null 2>&1 && cmp "$SANDBOX/ini.want" "$RSF/ReShade.ini" && [ "$(lay)" = "reshade -" ]'
printf '[GENERAL]\r\nPresetPath=.\\Presets\\Mine.ini\r\n\r\n[SCREENSHOT]\r\nSavePath=.\\Screenshots\r\n' >"$RSF/ReShade.ini"
printf '[GENERAL]\r\nPresetPath=.\\Presets\\Mine.ini\r\n\r\n[SCREENSHOT]\r\nSavePath=.\\Screenshots\r\n[PROXY]\r\nEnableProxyLibrary=1\r\nProxyLibrary=%s\r\n' "$PX" >"$SANDBOX/ini.want"
check "  no [PROXY] yet: one at the end, CRLF, at set arcdps on (cmp)" eval '"$G" set arcdps on >/dev/null 2>&1 && cmp "$SANDBOX/ini.want" "$RSF/ReShade.ini"'
check "  and the same again changes nothing: one [PROXY]" eval '"$G" repair >/dev/null 2>&1 && cmp "$SANDBOX/ini.want" "$RSF/ReShade.ini"'
rm -f "$RSF/ReShade.ini"
check "  no ReShade.ini at all: the starting one is written first, then the keys" eval '"$G" repair >/dev/null 2>&1 && grep -q "^IntermediateCachePath=Z:" "$RSF/ReShade.ini" && keys_ok && [ "$(keys)" = 1 ]'
cp "$SANDBOX/rs.ini.keep" "$RSF/ReShade.ini"; g repair >/dev/null 2>&1

# arcdps updates itself. If it writes the game folder's d3d11.dll (over ReShade's) while ReShade
# loads it: the next Play keeps the newest arcdps at the chain path, puts ReShade back from the
# cache, the keys on; if the newer one is already the chain file, the other goes
cp "$SANDBOX/pe/arcdps.dll" "$SANDBOX/pe/arcdps-new.dll" && printf 'arcdps build 20261114 (stand-in)\n' >>"$SANDBOX/pe/arcdps-new.dll"
touch -t 202611010000 "$GD/$CH"; cp "$SANDBOX/pe/arcdps-new.dll" "$GD/d3d11.dll"
check "arcdps's update over ReShade's d3d11.dll: both arcdps, reshade_state=off" eval '[ "$(lay)" = "arcdps arcdps" ] && [ "$(st arcdps_state arcdps_foreign reshade_state)" = on//off ]'
: >"$STANDIN_LOG"
out=$(GW2_ON_MAC_WATCH_GRACE=0 nodl play 2>&1); started
check "  the next Play: the newer arcdps at the chain path, ReShade back as d3d11.dll, keys on, the game starts" eval '[ "$(lay)" = "reshade arcdps" ] && same "$SANDBOX/pe/arcdps-new.dll" "$GD/$CH" && keys_ok && has "$STANDIN_LOG" "^wine "'
check "  the log says what it found and which arcdps stayed" has "$LOGS/install.log" "arcdps: in the game folder as d3d11.dll and $CH (it updated itself); keeping the newer d3d11.dll"
watch_done
cp "$SANDBOX/pe/arcdps.dll" "$GD/d3d11.dll"; touch -t 202611010000 "$GD/d3d11.dll"; cp "$SANDBOX/pe/arcdps-new.dll" "$SANDBOX/pe/arcdps-newer.dll"; printf 'newer\n' >>"$SANDBOX/pe/arcdps-newer.dll"; cp "$SANDBOX/pe/arcdps-newer.dll" "$GD/$CH"
: >"$STANDIN_LOG"
out=$(GW2_ON_MAC_WATCH_GRACE=0 nodl play 2>&1); started
check "  an older arcdps as d3d11.dll, the newer at the chain path: Play keeps the chain file, ReShade back" eval '[ "$(lay)" = "reshade arcdps" ] && same "$SANDBOX/pe/arcdps-newer.dll" "$GD/$CH" && keys_ok'
watch_done
rm -f "$GD/$CH"; cp "$SANDBOX/pe/arcdps-new.dll" "$GD/d3d11.dll"
: >"$STANDIN_LOG"
out=$(GW2_ON_MAC_WATCH_GRACE=0 nodl play 2>&1); started
check "  arcdps only as d3d11.dll (the chain file gone): Play moves it to the chain path, ReShade back" eval '[ "$(lay)" = "reshade arcdps" ] && same "$SANDBOX/pe/arcdps-new.dll" "$GD/$CH" && keys_ok'
watch_done
mv "$CACHE/downloads/reshade/ReShade64.dll" "$SANDBOX/rs64.keep"; cp "$SANDBOX/pe/arcdps-new.dll" "$GD/d3d11.dll"
: >"$STANDIN_LOG"
out=$(GW2_ON_MAC_WATCH_GRACE=0 nodl play 2>&1); started
check "  without ReShade in the cache: Play says so, arcdps stays as d3d11.dll alone, keys off, the game starts" eval 'echo "$out" | grep -q "^@warn ReShade.s files are not in the cache" && [ "$(lay)" = "arcdps -" ] && keys_ok && has "$STANDIN_LOG" "^wine "'
watch_done
mv "$SANDBOX/rs64.keep" "$CACHE/downloads/reshade/ReShade64.dll"; g repair >/dev/null 2>&1

# A development build of 0.1.4 left arcdps as dxgi.dll next to ReShade: the next Play moves it to
# the chain path and turns the keys on
check "  (back to both on)" eval '[ "$(lay)" = "reshade arcdps" ] && keys_ok'
mv "$GD/$CH" "$GD/dxgi.dll"; rm -rf "$GD/addons/arcdps/chain"; mkdir -p "$GD/addons/arcdps" && echo "the player's arcdps settings" >"$GD/addons/arcdps/arcdps.ini"
check "arcdps as dxgi.dll next to ReShade (a development build): arcdps on, ReShade on" eval '[ "$(st arcdps_state arcdps_dll reshade_state)" = on/dxgi.dll/on ]'
: >"$STANDIN_LOG"
out=$(GW2_ON_MAC_WATCH_GRACE=0 nodl play 2>&1); started
check "  the next Play: arcdps at the chain path, no dxgi.dll, keys on, its settings stay, the game starts" eval '[ "$(lay)" = "reshade arcdps" ] && keys_ok && has "$GD/addons/arcdps/arcdps.ini" "the player" && has "$LOGS/install.log" "arcdps: dxgi.dll renamed to $CH" && has "$STANDIN_LOG" "^wine "'
watch_done
# Collect Logs with both in, after that session
echo "info:  Using feature level D3D_FEATURE_LEVEL_11_1" >"$LOGS/Gw2-64_d3d11.log"
collect
check "  Collect Logs: system-info names ReShade as d3d11.dll and arcdps at the chain path" \
  eval 'has "$Z/system-info.txt" "^  d3d11.dll addon: ReShade, " && has "$Z/system-info.txt" "^  $CH addon: arcdps, " && grep -qxF "ReShade: on, 6.8.0 as d3d11.dll; arcdps on as $CH" "$Z/system-info.txt"'
check "  the session report: ReShade and arcdps on as that session started, arcdps at the chain path" grep -qxF "ReShade at the start: on, 6.8.0 as d3d11.dll; arcdps on as $CH" "$Z/session-report.txt"
check "  addon-files.txt names ReShade's d3d11.dll and arcdps at the chain path" eval 'grep -qE " d3d11.dll\$" "$Z/game-logs/addon-files.txt" && grep -qE " $CH\$" "$Z/game-logs/addon-files.txt"'

# another program's file at any of the three places blocks both switches, named, and is never
# touched (nor is arcdps renamed next to it)
g set arcdps off >/dev/null 2>&1; g set reshade off >/dev/null 2>&1; rm -rf "$GD/addons"
for at in dxgi.dll "$CH"; do
  mkdir -p "$GD/addons/arcdps/chain"; cp "$SANDBOX/pe/nexus.dll" "$GD/$at"; cp "$SANDBOX/pe/arcdps.dll" "$GD/d3d11.dll"; before=$(places)
  check "Nexus as $at, arcdps as d3d11.dll: set reshade on refused, naming $at, nothing changes" eval '! "$G" set reshade on >"$SANDBOX/rs.txt" 2>&1 && has "$SANDBOX/rs.txt" "^@error The game folder has another $at (Nexus" && [ "$(places)" = "$before" ] && keys_ok'
  echo "reshade=on" >>"$AD/settings.conf"
  check "  Repair with reshade=on: ReShade stays out, saying so; nothing renamed or removed" eval 'out=$("$G" repair 2>&1); echo "$out" | grep -q "^@warn ReShade stays out of the game folder. The game folder has another $at" && [ "$(places)" = "$before" ] && keys_ok'
  g set reshade off >/dev/null 2>&1; rm -f "$GD/d3d11.dll"; before=$(places)
  check "  arcdps out: set arcdps on refused, naming $at, nothing changes" eval '! "$G" set arcdps on >"$SANDBOX/arc.txt" 2>&1 && has "$SANDBOX/arc.txt" "^@error The game folder has another $at (Nexus" && [ "$(places)" = "$before" ]'
  rm -f "$GD/$at"
done
cp "$SANDBOX/pe/nexus.dll" "$GD/d3d11.dll"; cp "$SANDBOX/pe/arcdps.dll" "$GD/$CH"; before=$(places)
check "Nexus as d3d11.dll, arcdps at the chain path: ReShade blocked by d3d11.dll alone" eval '[ "$(st arcdps_state arcdps_foreign reshade_state reshade_blocker)" = on/d3d11.dll/blocked/d3d11.dll ]'
check "  set reshade on refused, naming d3d11.dll; Repair renames nothing; keys off" eval '! "$G" set reshade on >"$SANDBOX/rs.txt" 2>&1 && has "$SANDBOX/rs.txt" "^@error The game folder has another d3d11.dll (Nexus" && "$G" repair >/dev/null 2>&1 && [ "$(places)" = "$before" ] && [ "$(keys)" != 1 ]'
rm -f "$GD/d3d11.dll"; rm -rf "$GD/addons"
# (an addons folder that is a link: the files there are the other folder's)
mkdir -p "$SANDBOX/addons.shared/arcdps/chain"; cp "$SANDBOX/pe/nexus.dll" "$SANDBOX/addons.shared/arcdps/chain/d3d11.dll"
ln -s "$SANDBOX/addons.shared" "$GD/addons"
check "Nexus at the chain path of a linked addons folder: not counted, so ReShade isn't blocked and goes in" \
  eval '[ "$(st arcdps_state arcdps_foreign reshade_state reshade_blocker)" = off//off/ ] && g set reshade on >/dev/null 2>&1 && [ "$(st reshade_state)" = on ] && same "$SANDBOX/pe/nexus.dll" "$SANDBOX/addons.shared/arcdps/chain/d3d11.dll"'
g set reshade off >/dev/null 2>&1; rm -f "$GD/addons"; rm -rf "$SANDBOX/addons.shared"
g set reshade on >/dev/null 2>&1; cp "$SANDBOX/pe/nexus.dll" "$GD/dxgi.dll"; before=$(places)
check "Nexus as dxgi.dll next to ReShade: set arcdps on refused, naming dxgi.dll, nothing changes" eval '! "$G" set arcdps on >"$SANDBOX/arc.txt" 2>&1 && has "$SANDBOX/arc.txt" "^@error The game folder has another dxgi.dll (Nexus" && [ "$(places)" = "$before" ]'
rm -f "$GD/dxgi.dll"; g set reshade off >/dev/null 2>&1

# a failed step is undone: ReShade's DLL can't go in; ReShade's ini can't be written (at On of
# either switch, and at arcdps's Off); the script killed after the rename leaves arcdps working
g set arcdps on >/dev/null 2>&1
touch "$PAUSE"; rm -f "$PAUSE.at"
GW2_ON_MAC_TEST_PAUSE="$PAUSE" GW2_ON_MAC_TEST_PAUSE_AT=arcdps-moved "$G" set reshade on >"$SANDBOX/rs.txt" 2>&1 & ra=$!
check "ReShade on with arcdps in: arcdps at the chain path before ReShade's DLL goes in, keys still off" eval 'wait_at && [ "$(lay)" = "- arcdps" ] && [ "$(keys)" != 1 ]'
chmod 000 "$CACHE/downloads/reshade/ReShade64.dll"
rm -f "$PAUSE"; wait $ra; rc=$?
chmod 644 "$CACHE/downloads/reshade/ReShade64.dll"
check "  ReShade's DLL can't go in: refused, saying so, arcdps back as d3d11.dll, keys off, no temporary file" eval '[ "$rc" != 0 ] && has "$SANDBOX/rs.txt" "^@error GW2 on Mac couldn.t put ReShade into the game folder as d3d11.dll" && [ "$(lay)" = "arcdps -" ] && same "$SANDBOX/pe/arcdps.dll" "$GD/d3d11.dll" && keys_ok && [ -z "$(find "$GD" -name "*gw2om-new")" ]'
check "  reshade=off, arcdps_state=on" eval '[ "$(sett reshade)/$(arcst)" = off/on ]'
chmod 555 "$RSF"
check "ReShade's ini can't be written: set reshade on refused, saying so; ReShade out, arcdps back as d3d11.dll" eval '! "$G" set reshade on >"$SANDBOX/rs.txt" 2>&1 && has "$SANDBOX/rs.txt" "^@error GW2 on Mac couldn.t change ReShade.s settings .*, so ReShade stays out of the game folder" && [ "$(lay)" = "arcdps -" ] && keys_ok'
chmod 755 "$RSF"; g set arcdps off >/dev/null 2>&1; g set reshade on >/dev/null 2>&1; chmod 555 "$RSF"
check "  set arcdps on next to ReShade: refused, saying so; arcdps out again" eval '! "$G" set arcdps on >"$SANDBOX/arc.txt" 2>&1 && has "$SANDBOX/arc.txt" "^@error GW2 on Mac couldn.t change ReShade.s settings .*, so arcdps stays out" && [ "$(lay)" = "reshade -" ] && keys_ok && [ -z "$(find "$GD" -name "*gw2om-new")" ]'
chmod 755 "$RSF"; g set arcdps on >/dev/null 2>&1; chmod 555 "$RSF"; before=$(places)
check "  with both in, set arcdps off and set reshade off: refused, saying so; nothing changes, keys still on" eval '! "$G" set arcdps off >"$SANDBOX/arc.txt" 2>&1 && has "$SANDBOX/arc.txt" "so arcdps stays in" && ! "$G" set reshade off >"$SANDBOX/rs.txt" 2>&1 && has "$SANDBOX/rs.txt" "so ReShade stays in" && [ "$(places)" = "$before" ] && [ "$(keys)" = 1 ]'
rm -f "$GD/$CH"
: >"$STANDIN_LOG"
out=""; out=$(nodl play 2>&1) || true
check "  keys on, arcdps gone, the ini unwritable: Play refuses to start, saying why" eval '! echo "$out" | grep -q "^@done" && echo "$out" | grep -q "^@error GW2 on Mac couldn.t change ReShade.s settings .*the game would have no Direct3D 11" && ! has "$STANDIN_LOG" "^wine "'
chmod 755 "$RSF"; g repair >/dev/null 2>&1
check "  Repair, with the ini writable again: keys off, ReShade alone" eval '[ "$(lay)" = "reshade -" ] && [ "$(keys)" = 0 ]'
# both in, the keys on at an old path (ReShade reads 2 as on, and the first of a repeated key), the
# ini unwritable: Play refuses; Repair with the ini writable puts the keys right
g set arcdps on >/dev/null 2>&1
cp "$RSF/ReShade.ini" "$SANDBOX/ini.good"
OLDPX='C:\old bottle\addons\arcdps\chain\d3d11.dll'
for how in 1 2 "1 then 0"; do
  OLDPX=$OLDPX HOW=$how awk '/^EnableProxyLibrary=/ { print "EnableProxyLibrary=" substr(ENVIRON["HOW"], 1, 1); if (ENVIRON["HOW"] == "1 then 0") print "EnableProxyLibrary=0"; next }
    /^ProxyLibrary=/ { print "ProxyLibrary=" ENVIRON["OLDPX"]; next } { print }' "$SANDBOX/ini.good" >"$RSF/ReShade.ini"
  chmod 555 "$RSF"; : >"$STANDIN_LOG"
  out=""; out=$(nodl play 2>&1) || true
  check "  both in, EnableProxyLibrary=$how at an old path, the ini unwritable: Play refuses to start" eval 'grep -qxF "ProxyLibrary=$OLDPX" "$RSF/ReShade.ini" && ! echo "$out" | grep -q "^@done" && echo "$out" | grep -q "the game would have no Direct3D 11" && ! has "$STANDIN_LOG" "^wine "'
  chmod 755 "$RSF"
done
g repair >/dev/null 2>&1
check "  Repair, with the ini writable again: keys on at the chain file" eval '[ "$(lay)" = "reshade arcdps" ] && keys_ok && [ "$(keys)" = 1 ]'
g set arcdps off >/dev/null 2>&1; g set reshade off >/dev/null 2>&1

check "  then the switches work as usual" switches arcdps on arcdps - reshade on reshade arcdps reshade off arcdps -
touch "$PAUSE"; rm -f "$PAUSE.at"
# (the app's gw2om.sh itself: killing G would end only the wrapper)
GW2_ON_MAC_TEST_PAUSE="$PAUSE" GW2_ON_MAC_TEST_PAUSE_AT=arcdps-moved "$GW2OM" set reshade on >"$SANDBOX/rs.txt" 2>&1 & ra=$!
wait_at; kill -9 $ra 2>/dev/null; wait $ra 2>/dev/null; rm -f "$PAUSE" "$PAUSE.at"
check "killed after the rename: arcdps at the chain path, ReShade off, keys off" eval '[ "$(lay)" = "- arcdps" ] && [ "$(st arcdps_state reshade_state)/$(sett reshade)" = on/off/off ] && keys_ok'
g set rawmouse on >/dev/null
check "  arcdps only at the chain path: rundll32.exe gets d3d11 and dxgi native,builtin" rundll on
check "  Repair moves arcdps back to d3d11.dll" eval '"$G" repair >/dev/null 2>&1 && [ "$(lay)" = "arcdps -" ] && keys_ok'
check "  then ReShade on and off work as usual" switches reshade on reshade arcdps reshade off arcdps - arcdps off - -
g set reshade off >/dev/null 2>&1
check "  and neither file is left, nor rundll32.exe's overrides" eval 'none_left && rundll off'
# nothing changes while a session runs
g set arcdps on >/dev/null 2>&1
mv "$ENG/bin/wineserver" "$ENG/bin/wineserver.heat" && cp "$SANDBOX/sleeper" "$ENG/bin/wineserver"
"$ENG/bin/wineserver" 60 & sp=$!
sleep 0.3
before=$(places)
check "while a session runs: set reshade on refused, arcdps not moved" eval '! "$G" set reshade on >"$SANDBOX/rs.txt" 2>&1 && has "$SANDBOX/rs.txt" "Quit Guild Wars 2 first" && [ "$(places)" = "$before" ]'
kill $sp 2>/dev/null || true; wait $sp 2>/dev/null || true
mv -f "$ENG/bin/wineserver.heat" "$ENG/bin/wineserver"
g set arcdps off >/dev/null 2>&1; rm -rf "$GD/addons"

