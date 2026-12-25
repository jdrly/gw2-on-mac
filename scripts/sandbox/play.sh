# shellcheck shell=bash disable=SC2034,SC2154
# Play with Steam. Slice play, group settings.

section "Play"
: >"$STANDIN_LOG"
out=$(WINE_HEAT_NO_AVX=1 g play 2>&1) && rc=0 || rc=$?
started
check "play exits 0" [ "$rc" = 0 ]
check "Steam -applaunch 1284210 with the launch options" has "$STANDIN_LOG" 'steam.exe -applaunch 1284210 -maploadinfo'
check "  with the rules file and Mullion's variables for Steam: no options, the cache Steam's own, and no other MULLION_ or DXMT_ variable" \
  eval 'grep -qxF "  WINE_COMPATDB_FILE=$AD/compatdb.rules" "$STANDIN_LOG" && [ "$(grep -E "^  (MULLION|DXMT)_" "$STANDIN_LOG" | LC_ALL=C sort -u | tr "\n" "|")" = "  MULLION_DIAG_PATH=$LOGS|  MULLION_LOG_LEVEL=$([ "$(sett debug)" = on ] && echo debug || echo info)|  MULLION_LOG_PATH=$LOGS|  MULLION_SHADER_CACHE_PATH=$MULLION_CACHE/steam|" ]'
check "  the engine's FEX drops inherited WINE_HEAT_NO_AVX even with disableavx in compatdb.local" \
  eval '! grep -q "WINE_HEAT_NO_AVX=" "$STANDIN_LOG" "$LOGS/session.env"'
check "  play wrote compatdb.rules before it: the rules and compatdb.local" eval '[ "$(cat "$AD/compatdb.rules")" = "$(g rules)" ] && grep -q FEX_HOSTFEATURES "$AD/compatdb.rules"'
check "  session.env records the engine, its commits, the settings, the environment and the rules" \
  eval 'has "$LOGS/session.env" "^ENGINE=mach9-v0.8.1$" && has "$LOGS/session.env" "^ENGINE_FEX=" && has "$LOGS/session.env" "^SETTING_hud=off$" && has "$LOGS/session.env" "^WINE_COMPATDB_FILE=" && [ "$(sed -n "s/^RULE=//p" "$LOGS/session.env")" = "$(cat "$AD/compatdb.rules")" ]'
check "  and which Mullion the session loads" \
  eval '[ "$(sed -n "s/^MULLION=//p" "$LOGS/session.env")" = "$(head -1 "$COMP/mullion/VERSION")" ] && has "$LOGS/session.env" "^MULLION_COMMIT=[0-9a-f]\{40\}$"'
# (WINE_HEAT_APFLG when my ntdll.so names it, docs/adr/0039; launcher frames after them, with my
# Mac driver: no row since #446)
apflg_tail=""
! apflg || apflg_tail=";env=WINE_HEAT_APFLG=1"
drv_tail=""
! drv || drv_tail=";env=WINE_MACDRV_SURFACE=copy,skip"
if mine; then
  check "  and which ntdll.so: mine, its commit and the sha256 of the file in the engine; its switches in the game's rule" \
    eval '[ "$(sed -n "s/^LIB_wine=//p" "$LOGS/session.env")" = "ntdll.so mine $MYWINE_COMMIT $(shasum -a 256 "$COMP/ntdll/ntdll.so" | cut -d" " -f1)" ] && grep -q "^RULE=exe=Gw2-64.exe;.*;env=WINE_HEAT_WAKE=one,skip;env=WINE_HEAT_EVPOOL=1$apflg_tail$drv_tail$" "$LOGS/session.env"'
else
  check "  and which ntdll.so: the engine's own, no WINE_HEAT_* in the rules" \
    eval '[ "$(sed -n "s/^LIB_wine=//p" "$LOGS/session.env")" = "ntdll.so engine $ENGINE_WINE $GW2_ON_MAC_ENGINE_NTDLL_SHA256" ] && ! grep -q WINE_HEAT_ "$LOGS/session.env"'
fi
if mmb; then
  check "  and which mmdevapi.dll: mine, its commit and the sha256 of the file in the engine" \
    eval '[ "$(sed -n "s/^LIB_mmdevapi=//p" "$LOGS/session.env")" = "mmdevapi.dll mine $MYMM_COMMIT $(shasum -a 256 "$COMP/mmdevapi/mmdevapi.dll" | cut -d" " -f1)" ]'
else
  check "  and which mmdevapi.dll: the engine's own, with its commit and sha256" \
    eval '[ "$(sed -n "s/^LIB_mmdevapi=//p" "$LOGS/session.env")" = "mmdevapi.dll engine $ENGINE_WINE $GW2_ON_MAC_ENGINE_MMDEVAPI_SHA256" ]'
fi
if drv; then
  check "  and which winemac.so: mine, its commit and the sha256 of the file in the engine; launcher frames in the game's rule" \
    eval '[ "$(sed -n "s/^LIB_macdrv=//p" "$LOGS/session.env")" = "winemac.so mine $MYDRV_COMMIT $(shasum -a 256 "$COMP/macdrv/winemac.so" | cut -d" " -f1)" ] && grep -qE "^RULE=exe=Gw2-64.exe;.*;env=WINE_MACDRV_SURFACE=copy,skip(;|$)" "$LOGS/session.env"'
else
  check "  and which winemac.so: the engine's own, no WINE_MACDRV_* in the rules" \
    eval '[ "$(sed -n "s/^LIB_macdrv=//p" "$LOGS/session.env")" = "winemac.so engine $ENGINE_WINE $GW2_ON_MAC_ENGINE_WINEMAC_SHA256" ] && ! grep -q WINE_MACDRV_ "$LOGS/session.env"'
fi
check "  and which FEX: the engine's own (fex=engine, set in Settings)" eval '[ "$(sed -n "s/^LIB_fex=//p" "$LOGS/session.env")" = engine ]'
check "  and Native fullscreen: SETTING_nativefs=off, no nativefs channel in its WINEDEBUG" \
  eval 'has "$LOGS/session.env" "^SETTING_nativefs=off$" && has "$LOGS/session.env" "^WINEDEBUG=" && ! grep -q "^WINEDEBUG=.*nativefs" "$LOGS/session.env"'
check "  and which KosmicKrisp: $(kkb && echo mine || echo "the engine's own"), with its commit and the sha256 of the file in the engine" \
  eval '[ "$(sed -n "s/^LIB_kosmickrisp=//p" "$LOGS/session.env")" = "$(kkb && echo "mine $MYKK_COMMIT" || echo "engine $ENGINE_MESA") $(shasum -a 256 "$KKF" | cut -d" " -f1)" ]'

