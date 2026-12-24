# shellcheck shell=bash disable=SC2034,SC2154
# arcdps alone (Settings › Interface). Slice arcdps, group settings.

section "arcdps (Settings › Interface)"
check "arcdps off by default: status arcdps=off, arcdps_state=off" [ "$(st arcdps arcdps_state)" = off/off ]
check "  settings say so too, and settings.conf has no arcdps key" eval '[ "$(sett arcdps arcdps_state)" = off/off ] && ! grep -q "^arcdps=" "$AD/settings.conf"'
out=$(g set arcdps on 2>&1) && rc=0 || rc=$?
check "set arcdps on: downloads it (with progress) and says so" eval '[ "$rc" = 0 ] && echo "$out" | grep -q "^@progress arcdps " && echo "$out" | grep -q "^@done arcdps is in the game folder"'
check "  d3d11.dll next to Gw2-64.exe is the published file" same "$ARCSRV/d3d11.dll" "$GD/d3d11.dll"
check "  arcdps=on, arcdps_state=on" [ "$(st arcdps arcdps_state)" = on/on ]
check "  nothing left in the downloads, no temporary file in the game folder" eval '[ ! -e "$CACHE/downloads/arcdps" ] && ! ls -a "$GD" | grep -q gw2om-new'
check "  and for rundll32.exe: d3d11 and dxgi native,builtin (arcdps's crash window and update)" rundll on
check "set arcdps on again: already there" sh -c "'$G' set arcdps on | grep -q 'already in the game folder'"
# arcdps updates itself: a newer arcdps (another hash) still counts as arcdps
printf 'self-updated\n' >>"$GD/d3d11.dll"
mkdir -p "$GD/addons/arcdps" && echo "[session]" >"$GD/addons/arcdps/arcdps.ini"
check "an arcdps that updated itself (another hash) is still on" [ "$(arcst)" = on ]
check "set arcdps off: d3d11.dll removed" sh -c "'$G' set arcdps off | grep -q '^@done arcdps is off' && [ ! -e '$GD/d3d11.dll' ]"
check "  its settings (addons/arcdps) stay" has "$GD/addons/arcdps/arcdps.ini" session
check "  arcdps_state=off" [ "$(arcst)" = off ]
check "  rundll32.exe's d3d11 and dxgi deleted" rundll off
check "arcdps x maybe refused (exit 2)" sh -c "'$G' set arcdps maybe >/dev/null; [ \$? = 2 ]"
# as dxgi.dll it counts too, and off removes it there
cp "$SANDBOX/pe/arcdps.dll" "$GD/dxgi.dll"
check "arcdps as dxgi.dll: on" [ "$(st arcdps arcdps_state)" = on/on ]
g set arcdps off >/dev/null 2>&1
check "  off removes that dxgi.dll" [ ! -e "$GD/dxgi.dll" ]
# another addon's d3d11.dll (Nexus): foreign, never touched
cp "$SANDBOX/pe/nexus.dll" "$GD/d3d11.dll"
ST_OUT=$(g status)
check "another addon's d3d11.dll (with arcdps's words outside its exports): arcdps_state=foreign, arcdps=off" [ "$(kv "$ST_OUT" arcdps_state arcdps)" = foreign/off ]
check "  arcdps_foreign names it" [ "$(kv "$ST_OUT" arcdps_foreign)" = d3d11.dll ]
g set rawmouse on >/dev/null
check "  rundll32.exe gets d3d11 and dxgi native,builtin for it too" rundll on
out=$(g set arcdps on 2>&1) && rc=0 || rc=$?
check "  set arcdps on refused, saying why, the file left alone" eval '[ "$rc" != 0 ] && echo "$out" | grep -q "^@error The game folder has another d3d11.dll" && same "$SANDBOX/pe/nexus.dll" "$GD/d3d11.dll"'
check "  set arcdps off leaves it alone too" sh -c "'$G' set arcdps off | grep -q 'stays as it is' && cmp -s '$SANDBOX/pe/nexus.dll' '$GD/d3d11.dll'"
mv "$GD/d3d11.dll" "$GD/dxgi.dll"
check "  another addon's dxgi.dll: foreign as well" eval '[ "$(arcst)" = foreign ] && ! "$G" set arcdps on >/dev/null 2>&1 && same "$SANDBOX/pe/nexus.dll" "$GD/dxgi.dll"'
rm -f "$GD/dxgi.dll"
g set rawmouse on >/dev/null
check "  gone: rundll32.exe's d3d11 and dxgi deleted" rundll off
# a real PE DLL with other exports (the app's own interface addon) is not arcdps either
cp "$UIREAL" "$GD/d3d11.dll"
check "a real d3d11.dll that isn't arcdps (the interface addon): foreign" [ "$(arcst)" = foreign ]
rm -f "$GD/d3d11.dll"
# the real arcdps, if my development workspace has a copy (only read)
ARCDPS_REAL="${ARCDPS_REAL:-$WS/work/arcdps/2026-11-08/d3d11.dll}"
if [ -f "$ARCDPS_REAL" ]; then
  cp "$ARCDPS_REAL" "$GD/d3d11.dll"
  check "the real arcdps (deltaconnected's d3d11.dll): on" [ "$(arcst)" = on ]
  rm -f "$GD/d3d11.dll"
else
  echo "  skip   the real arcdps (no $ARCDPS_REAL)"
fi
# a download that isn't the published file, a checksum that isn't one, no server
echo "something on the way" >>"$ARCSRV/d3d11.dll"
out=$(g set arcdps on 2>&1) && rc=0 || rc=$?
check "a download that doesn't match the published md5: refused, nothing placed" eval '[ "$rc" != 0 ] && echo "$out" | grep -q "^@error The arcdps download is not the file deltaconnected.com publishes" && [ ! -e "$GD/d3d11.dll" ] && [ ! -e "$CACHE/downloads/arcdps" ]'
cp "$SANDBOX/pe/nexus.dll" "$ARCSRV/d3d11.dll"; echo "$(md5 -q "$ARCSRV/d3d11.dll")  d3d11.dll" >"$ARCSRV/d3d11.dll.md5sum"
check "  a matching file that isn't arcdps: refused" eval '! "$G" set arcdps on >"$SANDBOX/arc.txt" 2>&1 && has "$SANDBOX/arc.txt" "is not arcdps" && [ ! -e "$GD/d3d11.dll" ]'
echo "<html>portal</html>" >"$ARCSRV/d3d11.dll.md5sum"
check "  a checksum that is a web page: refused" eval '! "$G" set arcdps on >"$SANDBOX/arc.txt" 2>&1 && has "$SANDBOX/arc.txt" "is not a checksum" && [ ! -e "$GD/d3d11.dll" ]'
check "  no server: refused, saying so" sh -c "! GW2_ON_MAC_ARCDPS_URL='file://$SANDBOX/nowhere' '$G' set arcdps on >'$SANDBOX/arc.txt' 2>&1 && grep -q 'Check your internet connection' '$SANDBOX/arc.txt' && [ ! -e '$GD/d3d11.dll' ]"
cp "$SANDBOX/pe/arcdps.dll" "$ARCSRV/d3d11.dll"; echo "$(md5 -q "$ARCSRV/d3d11.dll")  d3d11.dll" >"$ARCSRV/d3d11.dll.md5sum"
check "the base address can be changed only in a sandbox" sh -c "grep -q '^\[ -z \"\$ROOT\" \] || ARCDPS_URL=' '$GW2OM'"
check "dry run: says what it would download, places nothing" sh -c "GW2_ON_MAC_DRY_RUN=1 '$G' set arcdps on | grep -q 'dry-run.*deltaconnected\|dry-run.*d3d11.dll.md5sum' && [ ! -e '$GD/d3d11.dll' ]"
# while a Play holds the session's lock, nothing changes in the game folder
"$APP/Contents/Resources/helpers/sessionlock" hold "$AD/.session.lock" 30 & hp=$!
i=0; until "$APP/Contents/Resources/helpers/sessionlock" held "$AD/.session.lock" || [ $i -ge 50 ]; do sleep 0.1; i=$((i + 1)); done
check "set arcdps on while a Play holds the session's lock: refused, nothing placed" eval '! "$G" set arcdps on >"$SANDBOX/arc.txt" 2>&1 && has "$SANDBOX/arc.txt" "session is starting" && [ ! -e "$GD/d3d11.dll" ]'
kill $hp 2>/dev/null; wait $hp 2>/dev/null
rm -rf "$GD/addons"

