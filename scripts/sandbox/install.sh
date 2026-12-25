# shellcheck shell=bash disable=SC2034,SC2154
# The dry runs, the macOS and engine checks, an install with a Steam account and a 0.2.x install through
# the Windows Steam after its update, from nothing. Slice install, group settings.

# --- Dry runs change nothing
section "Dry runs"
out=$(GW2_ON_MAC_DRY_RUN=1 g install steam 2>&1); rc=$?
check "dry-run install steam exits 0" [ "$rc" = 0 ]
check "dry-run install steam reaches phase 5, Steam asked first, the game from ArenaNet" \
  eval 'has <(echo "$out") "@phase 5" && [ "$(echo "$out" | grep -nE "gw2-steam-probe|Gw2Setup-64.exe, checked|wine .*Gw2-64.exe -image$" | cut -d: -f1 | wc -l | tr -d " ")" = 3 ] && ! echo "$out" | grep -qi "steam.exe\|steamsetup"'
check "dry-run prints the game's environment" has <(echo "$out") "WINEPREFIX=$BOTTLE"
check "  with Mullion, which goes into the engine" eval 'echo "$out" | grep -qxF "[dry-run]   MULLION_SHADER_CACHE_PATH=$MULLION_CACHE/steam" && echo "$out" | grep -qxF "[dry-run] Mullion ($(head -1 "$COMP/mullion/VERSION")) in the engine" && ! echo "$out" | grep -q "DXMT_"'
if mine; then
  check "  with my ntdll.so for the engine" has <(echo "$out") "^\[dry-run\] my ntdll.so (jdrly/wine ${MYWINE_COMMIT:0:11}) in the engine$"
else
  check "  with the engine's own ntdll.so (this app has none of mine)" has <(echo "$out") "^\[dry-run\] the engine's own ntdll.so (athei/wine $ENGINE_WINE) in the engine$"
fi
if mmb; then
  check "  with my mmdevapi.dll for the engine" has <(echo "$out") "^\[dry-run\] my mmdevapi.dll (jdrly/wine ${MYMM_COMMIT:0:11}) in the engine$"
else
  check "  with the engine's own mmdevapi.dll (this app has none of mine)" has <(echo "$out") "^\[dry-run\] the engine's own mmdevapi.dll (athei/wine $ENGINE_WINE) in the engine$"
fi
if drv; then
  check "  with my winemac.so for the engine" eval 'echo "$out" | grep -qxF "[dry-run] my winemac.so (jdrly/wine ${MYDRV_COMMIT:0:11}) in the engine"'
else
  check "  with the engine's own winemac.so (this app has none of mine)" has <(echo "$out") "^\[dry-run\] the engine's own winemac.so (athei/wine $ENGINE_WINE) in the engine$"
fi
if fexb; then
  check "  with my FEX for the engine (fex=mine by default)" has <(echo "$out") "^\[dry-run\] my FEX (jdrly/FEX ${MYFEX_COMMIT:0:11}) in the engine$"
else
  check "  with the engine's own FEX (this app has none of mine)" has <(echo "$out") "^\[dry-run\] the engine's own FEX (athei/FEX $ENGINE_FEX) in the engine$"
fi
check "  with the rules file and no WINE_COMPATDB" eval 'echo "$out" | grep -qxF "[dry-run]   WINE_COMPATDB_FILE=$AD/compatdb.rules" && ! echo "$out" | grep -q "WINE_COMPATDB="'
check "dry-run creates nothing" eval '[ -z "$(ad_list)" ] && [ ! -e "$CACHE" ]'
check "fresh status: not installed" [ "$(st installed)" = no ]
check "fresh status: no engine" [ "$(st engine_installed)" = no ]
check "fresh status: the engine's pins (Mach9 0.8.1: Wine and FEX commits)" \
  [ "$(st engine engine_wine engine_fex)" = mach9-v0.8.1/ba2c1c0c41e/a51beb137fe ]
check "fresh status: gamemode=engine (the engine's loader)" [ "$(st gamemode)" = engine ]
check "fresh status: disk_free is a number" [ "$(st disk_free)" -gt 0 ]
out=$(env -u GW2_ON_MAC_ENGINE_URL -u GW2_ON_MAC_ENGINE_SHA256 -u GW2_ON_MAC_ENGINE_SIZE GW2_ON_MAC_DRY_RUN=1 "$G" install steam 2>&1)
check "dry-run without the stand-in: the real engine, Mach9 0.8.1 from athei/mach9" \
  has <(echo "$out") "^\[dry-run\] download https://github.com/athei/mach9/releases/download/v0.8.1/wine-v0.8.1-macos-arm64.tar.xz (114815804 bytes, sha256 8919bf14223fe977c82be975122d651f3c5d4e9508d28d2f9ad1a7598b933a25)"
check "  no WINE_COMPATDB, no WINEDLLPATH" eval '! echo "$out" | grep -q -e WINE_COMPATDB= -e WINEDLLPATH'
check "  and still nothing created" eval '[ -z "$(ad_list)" ] && [ ! -e "$CACHE" ]'

section "macOS and the engine's checks (nothing is left behind)"
FB01_DMG="https://github.com/jdrly/gw2-on-mac/releases/download/v0.1.4/GW2-on-Mac-0.1.4.dmg"
FB02_DMG="https://github.com/jdrly/gw2-on-mac/releases/download/v0.2.4/GW2-on-Mac-0.2.4.dmg"
out=$(GW2_ON_MAC_MACOS=27.0 GW2_ON_MAC_DRY_RUN=1 g install steam 2>&1) && rc=0 || rc=$?
check "  a dry-run install on macOS 27.0 goes ahead (no gate)" eval '[ "$rc" = 0 ] && has <(echo "$out") "@phase 4" && [ -z "$(ad_list)" ]'
check "status with MACOS_MIN=27.0: 26.0, 26.4 and 26.4.1 fall back to 0.1.4" \
  eval 'fb_ok=1; for v in 26.0 26.4 26.4.1; do o=$(GW2_ON_MAC_MACOS=$v "$G" status); [ "$(kv "$o" macos_ok macos_min fallback_version fallback_dmg rollback_version rollback_dmg)" = "no/27.0/0.1.4/$FB01_DMG/0.1.4/$FB01_DMG" ] || fb_ok=0; done; [ "$fb_ok" = 1 ]'
check "  26.5, 26.5.2, 26.7 and 26.10 fall back to 0.2.4 (Rollback stays 0.1.4)" \
  eval 'fb_ok=1; for v in 26.5 26.5.2 26.7 26.10; do o=$(GW2_ON_MAC_MACOS=$v "$G" status); [ "$(kv "$o" macos_ok macos_min fallback_version fallback_dmg rollback_version rollback_dmg)" = "no/27.0/0.2.4/$FB02_DMG/0.1.4/$FB01_DMG" ] || fb_ok=0; done; [ "$fb_ok" = 1 ]'
check "  27.0 and 27.2 pass with MACOS_MIN=27.0 (no fallback)" \
  [ "$(for v in 27.0 27.2; do o=$(GW2_ON_MAC_MACOS=$v "$G" status); kv "$o" macos_ok macos_min fallback_version fallback_dmg; done | tr '\n' /)" = yes/27.0///yes/27.0/// ]
out=$(GW2_ON_MAC_MACOS=26.5 g install steam 2>&1) && rc=0 || rc=$?
check "install on macOS 26.5 with MACOS_MIN=27.0: refused, naming 27.0, 26.5 and 0.2.4" \
  eval '[ "$rc" != 0 ] && echo "$out" | grep -qxF "@error $APP_NAME needs macOS 27.0 or later for its Wine engine. This Mac has macOS 26.5. Update macOS in System Settings › General › Software Update, then try again. Or use $APP_NAME 0.2.4 on this macOS." && [ ! -e "$ENG" ] && [ ! -e "$AD/state" ]'
out=$(GW2_ON_MAC_MACOS=26.4.1 g install steam 2>&1) && rc=0 || rc=$?
check "install on macOS 26.4.1 with MACOS_MIN=27.0: refused, naming 27.0, 26.4.1 and 0.1.4" \
  eval '[ "$rc" != 0 ] && echo "$out" | grep -qxF "@error $APP_NAME needs macOS 27.0 or later for its Wine engine. This Mac has macOS 26.4.1. Update macOS in System Settings › General › Software Update, then try again. Or use $APP_NAME 0.1.4 on this macOS." && [ ! -e "$ENG" ] && [ ! -e "$AD/state" ]'
# With the checks on (as outside a sandbox), against the stand-in's own files: the real engine's
# Wine never runs in a sandbox, and these installs stop at the engine
LOADER_SHA=$(shasum -a 256 "$S/$LOADER" | cut -d' ' -f1)
WINEREALLOC_SHA=$(shasum -a 256 "$S/$WINEREALLOC" | cut -d' ' -f1)
NTDLL_SHA=$(shasum -a 256 "$S/lib/wine/aarch64-unix/ntdll.so" | cut -d' ' -f1)
: >"$STANDIN_LOG"
mkdir -p "$AD"
echo keep >"$AD/notes.new"
out=$(GW2_ON_MAC_ENGINE_CHECKS=1 GW2_ON_MAC_ENGINE_LOADER_SHA256=$(echo "another loader" | shasum -a 256 | cut -d' ' -f1) \
  GW2_ON_MAC_ENGINE_WINEREALLOC_SHA256="$WINEREALLOC_SHA" GW2_ON_MAC_ENGINE_NTDLL_SHA256="$NTDLL_SHA" "$G" install steam 2>&1) && rc=0 || rc=$?
check "a loader that isn't the expected one: refused, no engine, no Wine started" \
  eval '[ "$rc" != 0 ] && echo "$out" | grep -qxF "@error The unpacked Wine engine does not match the expected build." && [ ! -e "$ENG" ] && [ ! -e "$ENG.new" ] && [ ! -s "$STANDIN_LOG" ]'
check "  rollback keeps my notes and removes its staging folder" eval 'has "$AD/notes.new" keep && [ ! -e "$AD/.engine-swap" ]'
rm -f "$AD/notes.new"
out=$(GW2_ON_MAC_ENGINE_CHECKS=1 GW2_ON_MAC_ENGINE_LOADER_SHA256="$LOADER_SHA" \
  GW2_ON_MAC_ENGINE_WINEREALLOC_SHA256=$(echo "another winerealloc" | shasum -a 256 | cut -d' ' -f1) \
  GW2_ON_MAC_ENGINE_NTDLL_SHA256="$NTDLL_SHA" "$G" install steam 2>&1) && rc=0 || rc=$?
check "a winerealloc.dylib that isn't the expected one: refused, no engine, no Wine started" \
  eval '[ "$rc" != 0 ] && echo "$out" | grep -qxF "@error The unpacked Wine engine does not match the expected build." && [ ! -e "$ENG" ] && [ ! -s "$STANDIN_LOG" ]'
out=$(GW2_ON_MAC_ENGINE_CHECKS=1 GW2_ON_MAC_ENGINE_LOADER_SHA256="$LOADER_SHA" GW2_ON_MAC_ENGINE_WINEREALLOC_SHA256="$WINEREALLOC_SHA" GW2_ON_MAC_ENGINE_NTDLL_SHA256="$NTDLL_SHA" "$G" install steam 2>&1) && rc=0 || rc=$?
check "the expected hashes, but wine.app isn't signed by Mach9's team: refused the same way" \
  eval '[ "$rc" != 0 ] && echo "$out" | grep -qxF "@error The unpacked Wine engine does not match the expected build." && [ ! -e "$ENG" ] && [ ! -s "$STANDIN_LOG" ]'
check "  nothing left of those installs but the two verified downloads and the log" \
  eval '[ -z "$(ad_list)" ] && [ "$(ls "$CACHE/downloads" | LC_ALL=C sort | tr "\n" " ")" = "Gw2Setup-64.exe engine.tar.xz " ]'
rm -rf "$CACHE"

# --- Steam for Mac: every answer of the helper, and no install without it
section "Steam for Mac"
# says_steam <exit code> <reason> <status> <in the reason>: what steam-status makes of the helper's answer
says_steam() {
  local o
  probe "$1" "$2"; o=$(g steam-status)
  [ "$(kv "$o" steam_status)" = "$3" ] && has <(kv "$o" steam_reason) "$4"
}
check "steam-status: ready" says_steam 0 ok ok "Steam is ready"
check "  it asks for a preflight alone" [ "$(sort -u "$SANDBOX/probe.args")" = "--preflight --allow-breakpad-crlf-exception" ]
check "  status names it too" [ "$(st steam_status account)" = ok/steam ]
check "  Steam missing, not finished setting up, not running, nobody signed in, without the game" \
  eval 'says_steam 10 app_missing_or_not_canonical not_installed "Install it from" && says_steam 10 library_missing not_running "Open Steam" && says_steam 13 steam_not_running not_running "Open Steam" && says_steam 16 not_logged_on not_signed_in "Sign in there" && says_steam 17 not_subscribed not_subscribed "have Guild Wars 2"'
check "  a Steam Valve didn't sign: untrusted; one it can't use or that is updating: error" \
  eval 'says_steam 10 signature_invalid untrusted "Install Steam again" && says_steam 10 changed_during_check error "updating itself" && says_steam 12 interface_missing error "interface_missing"'
check "  a Steam that doesn't answer the helper: quit it and open it again" says_steam 24 worker_timeout error "Steam didn.t answer"
touch "$SANDBOX/probe.hang"
t0=$(date +%s); out=$(st steam_status)
check "  a helper that hangs: status gives up on it after 3 s" eval '[ "$out" = error ] && [ $(($(date +%s) - t0)) -lt 20 ]'
rm -f "$SANDBOX/probe.hang"
probe 16 not_logged_on; : >"$STANDIN_LOG"
out=$(g install steam 2>&1) && rc=0 || rc=$?
check "install steam with nobody signed in: refused, saying so, nothing downloaded or created" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error Nobody is signed in to Steam\." && [ -z "$(ad_list)" ] && [ ! -s "$STANDIN_LOG" ] && [ ! -e "$CACHE/downloads" ]'
probe 0

# --- Steam account
section "Install with a Steam account"
# (a file in the downloads folder under the engine's name that isn't the engine, as a player may
# put there by hand: named in the window, moved aside, and the engine downloaded)
mkdir -p "$CACHE/downloads" && echo "not the engine" >"$CACHE/downloads/engine.tar.xz"
WRONG_SHA=$(shasum -a 256 "$CACHE/downloads/engine.tar.xz" | cut -d' ' -f1)
ENGINE_BYTES=$(echo "$GW2_ON_MAC_ENGINE_SIZE" | sed -e :a -e 's/^\([0-9]\{1,\}\)\([0-9]\{3\}\)/\1,\2/;ta')   # (with thousands commas)
# (and compatdb variables the app may have inherited, which the install's Wine calls drop)
out=$(WINE_HEAT_NO_AVX=stale WINE_COMPATDB='exe=*;dxgi=wined3d' WINE_COMPATDB_FILE=/tmp/x WINE_LARGE_ADDRESS_AWARE=1 WINE_PROF_SERVICE=1 g install steam 2>&1) && rc=0 || rc=$?
check "install steam exits 0" [ "$rc" = 0 ]
check "the wrong file in the downloads: the window names it, its size and sha256 against the engine's" eval 'echo "$out" | grep -qxF "@warn engine.tar.xz in $CACHE/downloads is not the Wine engine. It has 15 bytes and a sha256 starting ${WRONG_SHA:0:12}, the Wine engine has $ENGINE_BYTES bytes and a sha256 starting ${GW2_ON_MAC_ENGINE_SHA256:0:12}. $APP_NAME renamed your file to engine.tar.xz.wrong and downloads the Wine engine itself."'
check "  moved aside as engine.tar.xz.wrong, then the engine downloaded" eval 'has "$CACHE/downloads/engine.tar.xz.wrong" "not the engine" && echo "$out" | grep -q "^Downloading Wine engine from"'
check "the phases 1-5 in order" [ "$(echo "$out" | grep '^@phase' | tr '\n' ' ')" = "@phase 1 @phase 2 @phase 3 @phase 4 @phase 5 " ]
check "@progress lines for the engine" has <(echo "$out") "@progress Wine engine"
check "installed=yes" [ "$(st installed)" = yes ]
check "engine_installed=yes" [ "$(st engine_installed)" = yes ]
check "graphics=yes: Mullion" [ "$(st graphics mullion_tree)" = yes/mullion ]
check "  status names its build, release and commit" eval 'ST_OUT=$(g status); [ "$(kv "$ST_OUT" mullion_version)" = "$(head -1 "$COMP/mullion/VERSION")" ] && [ "$(kv "$ST_OUT" mullion_commit)" = "$(sed -n "s/^commit: //p" "$COMP/mullion/VERSION")" ] && [ -n "$(kv "$ST_OUT" mullion_release)" ] && head -1 "$COMP/mullion/VERSION" | grep -qF "v$(kv "$ST_OUT" mullion_release)" && ! echo "$ST_OUT" | grep -qi -e dxmt -e "^metal"'
check "  the install says so" has <(echo "$out") "^Mullion ($(head -1 "$COMP/mullion/VERSION")) draws the game$"
check "  the tree in use is Mullion's, the engine's own next to it as it ships" dxgi_is mullion
if mine; then
  check "my ntdll.so in the engine, the engine's own next to it as ntdll.so.engine" ntdll_is mine
  check "  status names it, its commit and its Wine release" [ "$(st wine wine_ready wine_file wine_commit wine_build wine_release)" = "mine/yes/mine/$MYWINE_COMMIT/$MYWINE_COMMIT/12.0-rc2" ]
  check "  the install says so" has <(echo "$out") "^ntdll.so: my ntdll.so (jdrly/wine ${MYWINE_COMMIT:0:11}) is in the engine, the engine's own kept next to it as ntdll.so.engine$"
else
  check "no ntdll.so of mine in this app: the engine's own stays in place" ntdll_is engine
  check "  status names it and the engine's Wine" [ "$(st wine_ready wine_file wine_commit wine_build wine_release)" = "yes/engine/$ENGINE_WINE//" ]
fi
if mmb; then
  check "my mmdevapi.dll in the engine (mode 644, i386 untouched), the engine's own next to it as mmdevapi.dll.engine" mmdevapi_is mine
  check "  status names it and its commit" [ "$(st mmdevapi_bundled mmdevapi_ready mmdevapi_file mmdevapi_commit mmdevapi_build)" = "yes/yes/mine/$MYMM_COMMIT/$MYMM_COMMIT" ]
  check "  the install says so" has <(echo "$out") "^mmdevapi.dll: my mmdevapi.dll (jdrly/wine ${MYMM_COMMIT:0:11}) is in the engine, the engine's own kept next to it as mmdevapi.dll.engine$"
else
  check "no mmdevapi.dll of mine in this app: the engine's own stays in place" mmdevapi_is engine
  check "  status names it and the engine's Wine" [ "$(st mmdevapi_bundled mmdevapi_ready mmdevapi_file mmdevapi_commit mmdevapi_build)" = "no/yes/engine/$ENGINE_WINE/" ]
fi
if drv; then
  check "my winemac.so in the engine, the engine's own next to it as winemac.so.engine" winemac_is mine
  check "  the engine's own win32u.so stays in place" eval 'win32u_is engine && [ "$(st win32u_file)" = engine ]'
  check "  status names it, its commit and its Wine release" [ "$(st macdrv macdrv_ready macdrv_file macdrv_commit macdrv_build macdrv_release)" = "mine/yes/mine/$MYDRV_COMMIT/$MYDRV_COMMIT/12.0-rc2" ]
  check "  the install says so" eval 'echo "$out" | grep -qxF "$(drvsays mine)"'
else
  check "no winemac.so of mine in this app: the engine's own stays in place" winemac_is engine
  check "  status names it and the engine's Wine" [ "$(st macdrv_ready macdrv_file macdrv_commit macdrv_build macdrv_release)" = "yes/engine/$ENGINE_WINE//" ]
fi
if fexb; then
  check "my FEX in place (fex=mine by default), the engine's own next to each of its three files as <file>.engine" fex_is mine
  check "  status names it and its commit" [ "$(st fex fex_ready fex_file fex_commit fex_build)" = "mine/yes/mine/$MYFEX_COMMIT/$MYFEX_COMMIT" ]
  check "  the install says so" has <(echo "$out") "^FEX: my FEX (jdrly/FEX ${MYFEX_COMMIT:0:11}) is in the engine, the engine's own kept next to each of its three files as <file>.engine$"
else
  check "no FEX of mine in this app: the engine's own stays in place, nothing next to it" fex_is engine
  check "  status names it and the engine's FEX commit" [ "$(st fex fex_ready fex_file fex_commit fex_build)" = "mine/yes/engine/$ENGINE_FEX/" ]
  check "  the install says nothing of FEX (nothing switched)" eval '! echo "$out" | grep -q "^FEX:"'
fi
if kkb; then
  check "my KosmicKrisp in the engine, the engine's own next to it as libvulkan_kosmickrisp.dylib.engine" kk_is mine
  check "  status names it and its commit" [ "$(st kosmickrisp_ready kosmickrisp_file kosmickrisp_commit kosmickrisp_build)" = "yes/mine/$MYKK_COMMIT/$MYKK_COMMIT" ]
  check "  the install says so" has <(echo "$out") "^KosmicKrisp: my KosmicKrisp (jdrly/mesa ${MYKK_COMMIT:0:11}) is in the engine, the engine's own kept next to it as libvulkan_kosmickrisp.dylib.engine$"
else
  check "no KosmicKrisp of mine in this app: the engine's own stays in place" kk_is engine
  check "  status names it and the engine's Mesa" [ "$(st kosmickrisp_ready kosmickrisp_file kosmickrisp_commit kosmickrisp_build)" = "yes/engine/$ENGINE_MESA/" ]
fi
check "gamemode=engine" [ "$(st gamemode)" = engine ]
check "route=steam, account=steam, finished with the game" [ "$(st route account stage game)" = steam/steam/finished/yes ]
check "  the game is ArenaNet's client and what it downloaded, in Program Files" \
  eval 'same "$SETUP" "$AG/Gw2-64.exe" && [ "$(stat -f %z "$AG/Gw2.dat")" = 53687091200 ] && [ "$(st game_dir)" = "$AG" ] && [ "$(images)" = 2 ]'
check "  no Windows Steam: none in the bottle, none downloaded or started" \
  eval '[ ! -e "$STEAM" ] && ! ls "$CACHE/downloads" | grep -qi steam && ! grep -qi "steam.exe\|steamsetup" "$STANDIN_LOG"'
check "my gw2steamclient in place, and nothing about it in the registry before a Play" \
  eval 'steamclient_is && ! grep -q SteamClientDll64 "$BOTTLE/user.reg" && [ ! -e "$AD/steamclient-was" ]'
check "the engine is the stand-in as it ships (no files removed inside wine.app)" [ "$(engine_diff)" = "$SDK_DIFF" ]
check "  and its KosmicKrisp is $(kkb && echo mine || echo "the engine's own")" kk_is "$(kkb && echo mine || echo engine)"
check "  wine.app's loader files have the stand-in's hashes and SharedSupport is a real directory" \
  eval '[ "$(wineapp_sums "$ENG")" = "$(wineapp_sums "$S")" ] && [ -d "$ENG/wine.app/Contents/SharedSupport/wine" ] && [ ! -L "$ENG/wine.app/Contents/SharedSupport" ]'
check "  bin, lib, share and bin/wine still link into wine.app" \
  eval '[ "$(readlink "$ENG/bin")" = wine.app/Contents/SharedSupport/wine/bin ] && [ "$(readlink "$ENG/lib")" = wine.app/Contents/SharedSupport/wine/lib ] && [ "$(readlink "$ENG/share")" = wine.app/Contents/SharedSupport/wine/share ] && [ "$(readlink "$ENG/bin/wine")" = ../../../MacOS/wine ] && [ "$(readlink "$ENG/lib/wine/aarch64-unix/wine")" = ../../../../../MacOS/wine ]'
check "  no Game Mode bundle (the engine's loader is the Game Mode app)" [ ! -e "$AD/gamemode" ]
check "RetinaMode=y in the bottle" reg "$ALL_MAC" RetinaMode y
check "MonitorBelowHousing=n in the bottle, Native fullscreen off (docs/adr/0042)" reg "$ALL_MAC" MonitorBelowHousing n
check "EmulateModeset=N (0.1.x's behaviour, not Mach9's launcher's Y: #90)" reg "$ALL_X11" EmulateModeset N
check "ShowCrashDialog=dword:0" eval 'regsec "Software\\\\\\\\Wine\\\\\\\\WineDbg" | grep -qx "\"ShowCrashDialog\"=dword:00000000"'
check "  for Gw2-64.exe (AppDefaults) only NativeFullscreen=n, Native fullscreen off (docs/adr/0032), and no raw mouse-look values" \
  eval 'reg "$GW2_MAC" NativeFullscreen n && [ "$(grep -c "AppDefaults.*Gw2-64" "$BOTTLE/user.reg")" = 1 ] && [ "$(grep -c "^\"NativeFullscreen\"=" "$BOTTLE/user.reg")" = 1 ] && ! grep -q RawMouse "$BOTTLE/user.reg"'
avx_env=""
if mine && fexb && grep '^switches:' "$COMP/ntdll/VERSION" | grep -qw WINE_HEAT_NO_AVX &&
    grep '^switches:' "$COMP/fex/VERSION" | grep -qw FEX_HOSTFEATURES=disableavx; then
  avx_env="WINE_HEAT_NO_AVX=1|"
  check "Wine hides AVX from wineboot through the download and records it in session.env" \
    eval '[ "$(grep -cx "  WINE_HEAT_NO_AVX=1" "$STANDIN_LOG")" = "$(grep -c "^wine " "$STANDIN_LOG")" ] && grep -qx WINE_HEAT_NO_AVX=1 "$LOGS/session.env"'
fi
check "wineboot gets only the bottle settings and the active AVX switch" \
  eval '[ "$(awk "/^wine wineboot/ { f = 1; next } /^[^ ]/ { f = 0 } f" "$STANDIN_LOG" | sed "s/^  //" | tr "\n" "|")" = "USER=crossover|WINEDEBUG=-all|WINEDLLOVERRIDES=winemenubuilder.exe=d|WINEMSYNC=1|WINEPREFIX=$BOTTLE|${avx_env}" ]'
check "  every Wine start of the install as the bottle's user, crossover (its folder in users/)" \
  eval 'every_wine_as crossover && [ -d "$BOTTLE/drive_c/users/crossover" ] && [ -d "$BOTTLE/drive_c/users/Default" ]'
check "  no inherited compatdb variable reached any of the install's Wine starts (the game's have the app's rules file)" \
  sh -c "! grep -q -e WINE_COMPATDB= -e WINE_LARGE_ADDRESS_AWARE -e WINE_PROF_SERVICE '$STANDIN_LOG' && [ \"\$(grep WINE_COMPATDB_FILE '$STANDIN_LOG' | sort -u)\" = '  WINE_COMPATDB_FILE=$AD/compatdb.rules' ]"
check "  without WINEDLLPATH" sh -c "! grep -q WINEDLLPATH '$STANDIN_LOG'"
check "logs/session.env written" has "$LOGS/session.env" "SETTING_metalfx=off"
check "the manifest" has "$AD/install-manifest.json" '"route": "steam"'
check "install.log" has "$LOGS/install.log" "install steam"
# (0.1.x's file name and bundle id, so a 0.1.x install takes 0.2 as its update, and the id the
# app starts Sparkle for: with another one updates stay off, silently; ADR 0018)
check "the app is $APP_NAME.app with id cz.jandrly.gw2onmac, the one Updates.swift starts Sparkle for" \
  eval '[ "${APP##*/}" = "$APP_NAME.app" ] && [ "$(plutil -extract CFBundleIdentifier raw "$APP/Contents/Info.plist")" = cz.jandrly.gw2onmac ] && grep -qE "^ *static let appBundleID *= *\"cz\\.jandrly\\.gw2onmac\"" "$ROOT/src/native/Updates.swift"'
# (the app's own three folders and nothing else in Library, so it never shares one with another
# build of the app, such as 0.1.x)
check "only the app's folders in Library: $APP_FOLDER" eval '[ "$(cd "$H/Library" && ls -d */* | tr "\n" "|")" = "Application Support/$APP_FOLDER|Caches/$APP_FOLDER|Logs/$APP_FOLDER|" ]'
check "  status reads the install from there, the folder of every install before" [ "$(st app_dir)" = "$AD" ]

section "0.2.x's install through the Windows Steam"
from_02x
check "it stays where it is: the game found in Steam's folder, and the account is Steam's" \
  [ "$(st game game_dir account stage)" = "yes/$GD/steam/finished" ]
m="$STEAM/steamapps/appmanifest_1284210.acf"
sed -i '' 's/"4"/"1026"/' "$m"
check "game=no with Steam's record of an unfinished download, and its bytes" [ "$(st game game_bytes game_total)" = no/21400000000/58900000000 ]
mkfile -n 5g "$GD/Gw2.dat"
check "  with the whole game there, the record of an update Steam never made doesn't matter" [ "$(st game)" = yes ]
sed -i '' 's/^stage=.*/stage=waiting_game/' "$AD/state"
check "  but a first download that waited for the Windows Steam isn't the game" [ "$(st stage game)" = waiting_game/no ]
out=$(g play 2>&1) && rc=0 || rc=$?
check "  Play refuses it and sends it back to Install" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error Guild Wars 2 isn.t complete yet\. Install it with your Steam account" && [ "$(st stage game)" = none/no ] && ! g finish >/dev/null 2>&1'
sed -i '' 's/^stage=.*/stage=image/' "$AD/state"
check "  paused while Install completes it: the bytes are the game's, not Steam's old record's" [ "$(st game game_bytes game_total)" = no/5368709120/ ]
: >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g install steam 2>&1) && rc=0 || rc=$?
check "  Install completes it in that folder" \
  eval '[ "$rc" = 0 ] && [ "$(st stage game game_dir)" = "finished/yes/$GD" ] && [ "$(stat -f %z "$GD/Gw2.dat")" = 53687091200 ] && [ ! -e "$AG" ]'
from_02x; rm -f "$GD/Gw2.dat"
out=$(g finish 2>&1) && rc=0 || rc=$?
check "finish exits 0" [ "$rc" = 0 ]
check "  phase 5" has <(echo "$out") "@phase 5"
check "stage=finished" [ "$(st stage)" = finished ]
check "Mullion's cache folders" [ "$(ls "$MULLION_CACHE" 2>/dev/null | LC_ALL=C sort | tr '\n' '|')" = "Blish HUD.exe|CefHost.exe|Gw2-64.exe|steam|" ]
