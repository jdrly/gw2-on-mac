# shellcheck shell=bash disable=SC2034,SC2154
# My loader, Metal's cache and the game's own bundle. Slice loader, group settings.

# (alone, this group goes on from its own install as Collect Logs leaves it)
section "My loader and Metal's cache (components/loader, docs/adr/0033)"
[ -n "$FILES_KEY" ] || { echo "  skip   my loader (this app has no ntdll.so, winemac.so or FEX of mine to switch)"; return 0; }
# A stand-in of my loader in the clone (the stand-in engine's loader with a line of its own, in a
# bundle with my Info.plist and icon files), Metal's cache of the engine's loader in the per-user cache folder (a
# file in each of its two parts, and the gpuarchiver that stays), and the stand-in engine's loader
# known by its sha256, as the real one is by the pin
# (a slice's own install has played nothing, so it has no session to wait for)
[ ! -f "$AD/session" ] || watch_done
GW2_ON_MAC_ENGINE_LOADER_SHA256=$(shasum -a 256 "$S/$LOADER" | cut -d' ' -f1)
GW2_ON_MAC_ENGINE_WINEREALLOC_SHA256=$(shasum -a 256 "$S/$WINEREALLOC" | cut -d' ' -f1)
export GW2_ON_MAC_ENGINE_LOADER_SHA256 GW2_ON_MAC_ENGINE_WINEREALLOC_SHA256
WA="$ENG/wine.app" SA="$S/wine.app" ML="$COMP/loader/wine.app"
MR="$AD/metal-cache-moved"
mkdir -p "$ML/Contents/MacOS" "$ML/Contents/Frameworks" "$ML/Contents/Resources"
{ cat "$S/$LOADER"; echo "# my loader"; } >"$ML/Contents/MacOS/wine" && chmod 755 "$ML/Contents/MacOS/wine"
{ cat "$S/$WINEREALLOC"; echo "# my winerealloc"; } >"$ML/Contents/Frameworks/winerealloc.dylib"
cp "$ROOT/src/loader/Info.plist" "$ML/Contents/Info.plist"
echo "my Assets.car" >"$ML/Contents/Resources/Assets.car"; echo "my AppIcon.icns" >"$ML/Contents/Resources/AppIcon.icns"
# registered <n>: my loader in place was registered <n> times since the last lsr_clear, and nothing else
lsr_standin
registered() { [ "$(wc -l <"$LSR_LOG" | tr -d ' ')" = "$1" ] && [ "$(grep -cxF -e "-f $WA" "$LSR_LOG")" = "$1" ]; }
# lsregister_for <GW2_ON_MAC_ROOT>: the lsregister gw2om.sh would call there without the stand-in
lsregister_for() { (ROOT=$1; unset GW2_ON_MAC_LSREGISTER; eval "$(grep '^[^#]*LSREGISTER=' "$GW2OM")"; echo "$LSREGISTER"); }
# icon_is <value>: WINE_MAC_APP_ICON in the game's rule, unset again for CefHost.exe
icon_is() {
  local r
  r=$(g rules)
  [ "$(printf '%s\n' "$r" | sed -n 1p | tr ';' '\n' | grep '^env=WINE_MAC_APP_ICON=')" = "env=WINE_MAC_APP_ICON=$1" ] &&
    [ "$(printf '%s\n' "$r" | sed -n 2p | tr ';' '\n' | grep '^env=WINE_MAC_APP_ICON=')" = "env=WINE_MAC_APP_ICON=" ]
}
plist_is() { [ "$(plutil -extract "$1" raw -o - "$ROOT/src/loader/Info.plist")" = "$2" ]; }
check "my loader's Info.plist: the app's icon by both keys, and \"Guild Wars 2\" by every name" \
  eval 'plist_is CFBundleIconName AppIcon && plist_is CFBundleIconFile AppIcon.icns && plist_is CFBundleDisplayName "Guild Wars 2" && plist_is CFBundleName "Guild Wars 2" && plist_is LSHasLocalizedDisplayName true && grep -qxF "CFBundleDisplayName = \"Guild Wars 2\";" "$ROOT/src/loader/en.lproj/InfoPlist.strings"'
check "lsregister: macOS's own on a real install, none in a sandbox" \
  eval '[ -x "$(lsregister_for "")" ] && [ -z "$(lsregister_for "$SANDBOX")" ]'
lsr_clear
MO="${USERCACHE}app.mach9.loader" MN="${USERCACHE}cz.jandrly.gw2onmac.game"
# metal_fixture <folder> <word>: Metal's two parts in it, a file in each saying <word>
metal_fixture() {
  mkdir -p "$1/com.apple.metal/16777235_355" "$1/com.apple.metalfe" &&
    echo "$2" >"$1/com.apple.metal/16777235_355/functions.data" && echo "$2" >"$1/com.apple.metalfe/modules.timestamp"
}
metal_fixture "$MO" warm
mkdir -p "$MO/com.apple.gpuarchiver/gpuarchiver-1" && echo old >"$MO/com.apple.gpuarchiver/gpuarchiver-1/PersistentState"
MI=$(stat -f %i "$MO/com.apple.metal")
# loader_is mine|engine: wine.app as the app leaves it, with Contents/SharedSupport as a real
# directory and no switch unfinished. mine: the app's components/loader/wine.app (outside
# SharedSupport), the engine's own next to it as wine.app.engine (without SharedSupport), Metal's
# cache moved
loader_is() {
  [ ! -e "$WA.copy" ] && [ ! -e "$WA.new" ] && [ ! -e "$WA.old" ] &&
    [ -d "$WA/Contents/SharedSupport/wine" ] && [ ! -L "$WA/Contents/SharedSupport" ] || return 1
  if [ "$1" = engine ]; then diff -r -x SharedSupport "$SA" "$WA" >/dev/null && [ ! -e "$WA.engine" ]; return; fi
  diff -r -x SharedSupport "$ML" "$WA" >/dev/null && [ ! -e "$WA.engine/Contents/SharedSupport" ] &&
    diff -r -x SharedSupport "$SA" "$WA.engine" >/dev/null && [ "$(tail -1 "$MR")" = moved ]
}
# engine_loader_back: the engine's own loader in place again with Contents/SharedSupport, by hand
engine_loader_back() { mv "$WA/Contents/SharedSupport" "$WA.engine/Contents/SharedSupport" && rm -rf "$WA" && mv "$WA.engine" "$WA"; }
check "the engine's own loader in place before, and the game's icon is the app's AppIcon.icns" \
  eval 'loader_is engine && icon_is "$APP/Contents/Resources/AppIcon.icns"'
out=$(GW2_ON_MAC_DRY_RUN=1 apply_files 2>&1)
check "  a dry run names my loader, and neither puts it in nor registers it" \
  eval 'echo "$out" | grep -qF "[dry-run] my loader (cz.jandrly.gw2onmac.game) into the engine" && loader_is engine && registered 0'
cp "$SANDBOX/sleeper" "$ENG/bin/leftover"
"$ENG/bin/leftover" 60 & lp=$!
sleep 0.3
apply_files >/dev/null 2>&1
check "a leftover process of the engine running: the loader and Metal's cache stay as they are" \
  eval 'loader_is engine && [ "$(stat -f %i "$MO/com.apple.metal")" = "$MI" ] && [ ! -e "$MN" ] && has "$LOGS/install.log" "The loader waits for the next start"'
kill $lp 2>/dev/null; wait $lp 2>/dev/null; rm -f "$ENG/bin/leftover"
out=$(apply_files 2>&1)
check "once nothing runs: my loader in the engine, the engine's own next to it as wine.app.engine, saying so" \
  eval 'loader_is mine && echo "$out" | grep -qxF "The loader: mine (cz.jandrly.gw2onmac.game, \"Guild Wars 2\") is in the engine, the engine'"'"'s own kept next to it as wine.app.engine"'
check "  registered in LaunchServices once, and the game's icon is the bundle's" eval 'registered 1 && icon_is bundle'
check "  Metal's cache renamed into cz.jandrly.gw2onmac.game (the same folder, by its inode), app.mach9.loader left with its gpuarchiver alone, the move recorded" \
  eval '[ "$(stat -f %i "$MN/com.apple.metal")" = "$MI" ] && has "$MN/com.apple.metalfe/modules.timestamp" warm && [ ! -e "$MO/com.apple.metal" ] && [ ! -e "$MO/com.apple.metalfe" ] && has "$MO/com.apple.gpuarchiver/gpuarchiver-1/PersistentState" old && [ "$(cat "$MR")" = "$(printf "mine\nmoved")" ]'
check "  another DXMT setup's caches in the per-user cache folder untouched" other_dxmt_kept
mv "$COMP/loader" "$SANDBOX/loader.away"
apply_files >/dev/null 2>&1
out=$(g repair 2>&1) && rc=0 || rc=$?
mv "$SANDBOX/loader.away" "$COMP/loader"
check "an app without my loader (a dev build from GitHub's runners) keeps mine in place, through Repair too" eval '[ "$rc" = 0 ] && loader_is mine'
echo "# an earlier release's" >>"$WA/Contents/MacOS/wine"
metal_fixture "$MO" fresh
apply_files >/dev/null 2>&1
check "an earlier loader of mine in place: this app's replaces it, the engine's own stays next to it, Metal's cache where it was" \
  eval 'loader_is mine && has "$MO/com.apple.metal/16777235_355/functions.data" fresh && [ "$(stat -f %i "$MN/com.apple.metal")" = "$MI" ]'
# A loader of mine from before it had an icon: the same binary, without the icon's files and keys
rm "$WA/Contents/Resources/Assets.car" "$WA/Contents/Resources/AppIcon.icns"
plutil -remove CFBundleIconName "$WA/Contents/Info.plist"; plutil -remove CFBundleIconFile "$WA/Contents/Info.plist"
check "a loader of mine without an icon in place: the game's icon is the app's AppIcon.icns" icon_is "$APP/Contents/Resources/AppIcon.icns"
lsr_clear
apply_files >/dev/null 2>&1
check "  this app's replaces it, registered once, and the game's icon is the bundle's" \
  eval 'loader_is mine && [ -s "$WA/Contents/Resources/AppIcon.icns" ] && [ "$(plutil -extract CFBundleIconFile raw -o - "$WA/Contents/Info.plist")" = AppIcon.icns ] && registered 1 && icon_is bundle'
lsr_clear
apply_files >/dev/null 2>&1
check "  already in place: not registered again" eval 'loader_is mine && registered 0'
# A fresh engine: my loader goes in first, then my files into its SharedSupport, so none is ever
# written into Mach9's notarized bundle. ss_sums: every file of a bundle's SharedSupport with its sha256
ss_sums() { (cd "$1/Contents/SharedSupport" && find . -type f -exec shasum -a 256 {} + | LC_ALL=C sort); }
SAS=$(ss_sums "$SA")
engine_loader_back
rm -rf "$WA/Contents/SharedSupport" && cp -Rp "$SA/Contents/SharedSupport" "$WA/Contents/SharedSupport"
cp "$SANDBOX/sleeper" "$ENG/bin/leftover"
"$ENG/bin/leftover" 60 & lp=$!
sleep 0.3
apply_files >/dev/null 2>&1
kill $lp 2>/dev/null; wait $lp 2>/dev/null; rm -f "$ENG/bin/leftover"
check "a fresh engine and a leftover process of it: my files wait with my loader, and Mach9's bundle stays as it ships" \
  eval 'loader_is engine && [ "$(ss_sums "$WA")" = "$SAS" ] && has "$LOGS/install.log" "wait until my loader is in the engine"'
mkdir -p "$WA.engine/Contents" && echo "stray" >"$WA.engine/Contents/Info.plist"
: >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1) && rc=0 || rc=$?
check "  my loader can't go in (a stray wine.app.engine): Play says so, starts no Wine and writes nothing into Mach9's bundle" \
  eval '[ "$rc" != 0 ] && echo "$out" | grep -q "^@error $APP_NAME couldn.t finish putting its loader into the engine" && ! has "$STANDIN_LOG" "^wine " && [ "$(ss_sums "$WA")" = "$SAS" ]'
watch_done
rm -rf "$WA.engine"
P="$SANDBOX/pause-loader"
touch "$P"; rm -f "$P.at"
GW2_ON_MAC_TEST_PAUSE="$P" GW2_ON_MAC_TEST_PAUSE_AT=loader-after-sharedsupport "$GW2OM" set "$FILES_KEY" "$(sett "$FILES_KEY")" >"$SANDBOX/loader-cut.txt" 2>&1 & kp=$!
wait_file "$P.at"
kill -KILL $kp 2>/dev/null; wait $kp 2>/dev/null; rm -f "$P" "$P.at"
check "  killed in the loader's switch: SharedSupport in my bundle, none of my files in it yet" \
  eval '[ ! -e "$WA/Contents/SharedSupport" ] && [ "$(ss_sums "$WA.new")" = "$SAS" ] && registered 0'
apply_files >/dev/null 2>&1
check "  the next start finishes it: my files in my loader's SharedSupport, Mach9's bundle next to it without one" \
  eval 'loader_is mine && dxgi_is mullion && [ "$(st kosmickrisp_ready)" = yes ]'
check "  and registers it, once" registered 1
# From the engine's loader once more (Repair unpacked the engine again, say), with Metal's cache
# under the engine's id again (another Mach9 app used it): the move is recorded, so nothing moves
engine_loader_back
apply_files >/dev/null 2>&1
check "the switch again after the move is recorded: my folder isn't renamed aside, and nothing of the cache moves" \
  eval 'loader_is mine && [ ! -e "$MN.0.1" ] && [ "$(stat -f %i "$MN/com.apple.metal")" = "$MI" ] && has "$MO/com.apple.metal/16777235_355/functions.data" fresh'
# From the engine's loader with a cz.jandrly.gw2onmac.game folder that isn't mine (0.1.x's Game
# Mode bundle had that id, and there is no record): killed once the folder is recorded as mine,
# before it is made
rm -rf "$MO/com.apple.metal" "$MO/com.apple.metalfe" "$MN" "$MR"
engine_loader_back
metal_fixture "$MN" "from 0.1"
metal_fixture "$MO" warm
MI=$(stat -f %i "$MO/com.apple.metal")
P="$SANDBOX/pause-loader"
touch "$P"; rm -f "$P.at"
GW2_ON_MAC_TEST_PAUSE="$P" GW2_ON_MAC_TEST_PAUSE_AT=metal-recorded "$GW2OM" set "$FILES_KEY" "$(sett "$FILES_KEY")" >"$SANDBOX/loader-cut.txt" 2>&1 & kp=$!
wait_file "$P.at"
kill -KILL $kp 2>/dev/null; wait $kp 2>/dev/null; rm -f "$P" "$P.at"
check "a cache move killed once its folder is recorded as mine: my loader in, 0.1.x's folder aside as cz.jandrly.gw2onmac.game.0.1, the new folder not made yet, the cache not moved" \
  eval 'diff -r -x SharedSupport "$ML" "$WA" >/dev/null && [ -d "$WA/Contents/SharedSupport/wine" ] && [ ! -L "$WA/Contents/SharedSupport" ] && [ "$(cat "$MR")" = mine ] && has "$MN.0.1/com.apple.metal/16777235_355/functions.data" "from 0.1" && [ ! -e "$MN" ] && [ "$(stat -f %i "$MO/com.apple.metal")" = "$MI" ]'
: >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1); started
check "  the next Play finishes it before Wine starts: the cache moved into my folder, the game started, 0.1.x's folder kept" \
  eval 'loader_is mine && has "$STANDIN_LOG" "^wine " && [ "$(stat -f %i "$MN/com.apple.metal")" = "$MI" ] && has "$MN.0.1/com.apple.metal/16777235_355/functions.data" "from 0.1"'
watch_done
# Killed right after moving Contents/SharedSupport into wine.app.new (before renaming wine.app aside):
# wine.app exists WITHOUT SharedSupport while wine.app.new HAS SharedSupport; loader_mend MUST NOT
# delete wine.app.new and MUST finish the switch with SharedSupport intact
engine_loader_back
touch "$P"; rm -f "$P.at"
GW2_ON_MAC_TEST_PAUSE="$P" GW2_ON_MAC_TEST_PAUSE_AT=loader-after-sharedsupport "$GW2OM" set "$FILES_KEY" "$(sett "$FILES_KEY")" >"$SANDBOX/loader-cut.txt" 2>&1 & kp=$!
wait_file "$P.at"
kill -KILL $kp 2>/dev/null; wait $kp 2>/dev/null; rm -f "$P" "$P.at"
check "a switch killed right after moving SharedSupport: wine.app without SharedSupport, wine.app.new holding SharedSupport" \
  eval '[ -d "$WA" ] && [ ! -e "$WA/Contents/SharedSupport" ] && [ -d "$WA.new/Contents/SharedSupport/wine" ] && [ ! -L "$WA.new/Contents/SharedSupport" ] && diff -r -x SharedSupport "$ML" "$WA.new" >/dev/null'
exec 6>>"$AD/.session.lock"
check "  I hold the session lock" "$LK" take 6
out=$(exec 6>&-; CALL_LIMIT=15 g status 2>&1) && rc=0 || rc=$?
check "  status with busy lock leaves wine.app.new and SharedSupport untouched and says installed=no" \
  eval '[ "$rc" = 0 ] && has <(echo "$out") "recovery.*busy" && [ "$(kv "$out" installed)" = no ] && [ -d "$WA.new/Contents/SharedSupport/wine" ]'
exec 6>&-
chmod u-w "${WA%/*}"
out=$(CALL_LIMIT=15 g status 2>&1) && rc=0 || rc=$?
chmod u+w "${WA%/*}"
check "  a failed rename never deletes wine.app.new holding SharedSupport" \
  eval '[ "$rc" = 0 ] && has <(echo "$out") "recovery failed" && [ "$(kv "$out" installed)" = no ] && [ -d "$WA.new/Contents/SharedSupport/wine" ]'
check "  status finishes it (recover), preserves SharedSupport as a real dir and says installed" \
  eval 'out=$(CALL_LIMIT=15 g status) && [ "$(kv "$out" installed)" = yes ] && loader_is mine && dxgi_is mullion'
# Same interruption when upgrading an earlier loader of mine (mine -> app): wine.app.old goes,
# wine.app.engine stays untouched, SharedSupport preserved
echo "# an earlier release's" >>"$WA/Contents/MacOS/wine"
touch "$P"; rm -f "$P.at"
GW2_ON_MAC_TEST_PAUSE="$P" GW2_ON_MAC_TEST_PAUSE_AT=loader-after-sharedsupport "$GW2OM" set "$FILES_KEY" "$(sett "$FILES_KEY")" >"$SANDBOX/loader-cut.txt" 2>&1 & kp=$!
wait_file "$P.at"
kill -KILL $kp 2>/dev/null; wait $kp 2>/dev/null; rm -f "$P" "$P.at"
check "upgrading my earlier loader killed right after moving SharedSupport: status finishes it and preserves SharedSupport" \
  eval '[ -d "$WA" ] && [ ! -e "$WA/Contents/SharedSupport" ] && [ -d "$WA.new/Contents/SharedSupport/wine" ] && out=$(CALL_LIMIT=15 g status) && [ "$(kv "$out" installed)" = yes ] && loader_is mine && dxgi_is mullion'
# Killed between the loader's two renames: wine.app isn't there, and bin/wine leads nowhere
engine_loader_back
touch "$P"; rm -f "$P.at"
GW2_ON_MAC_TEST_PAUSE="$P" GW2_ON_MAC_TEST_PAUSE_AT=loader-between-renames "$GW2OM" set "$FILES_KEY" "$(sett "$FILES_KEY")" >"$SANDBOX/loader-cut.txt" 2>&1 & kp=$!
wait_file "$P.at"
kill -KILL $kp 2>/dev/null; wait $kp 2>/dev/null; rm -f "$P" "$P.at"
check "a switch killed between the loader's two renames: no wine.app, my copy whole as wine.app.new with SharedSupport" \
  eval '[ ! -e "$WA" ] && [ -d "$WA.new/Contents/SharedSupport/wine" ] && diff -r -x SharedSupport "$ML" "$WA.new" >/dev/null'
mv "$ENG/bin" "$ENG/bin.link" && mkdir "$ENG/bin"
cp "$SANDBOX/sleeper" "$ENG/bin/wine"
exec 6>>"$AD/.session.lock"
check "  I hold the session lock" "$LK" take 6
out=$(exec 6>&-; CALL_LIMIT=15 g status 2>&1) && rc=0 || rc=$?
check "  status reports a busy lock promptly and leaves the loader pending" \
  eval '[ "$rc" = 0 ] && has <(echo "$out") "recovery.*busy" && [ "$(kv "$out" installed)" = no ] && [ ! -e "$WA" ] && [ -d "$WA.new/Contents/SharedSupport/wine" ]'
exec 6>&-
rm -rf "${ENG:?}/bin" && mv -f "$ENG/bin.link" "$ENG/bin"
chmod u-w "${WA%/*}"
out=$(CALL_LIMIT=15 g status 2>&1) && rc=0 || rc=$?
chmod u+w "${WA%/*}"
check "  a failed rename is reported and leaves the whole copy for another try" \
  eval '[ "$rc" = 0 ] && has <(echo "$out") "recovery failed" && [ "$(kv "$out" installed)" = no ] && [ -d "$WA.new/Contents/SharedSupport/wine" ]'
check "  status finishes it (recover) and says installed" eval 'out=$(CALL_LIMIT=15 g status) && [ "$(kv "$out" installed)" = yes ] && loader_is mine && dxgi_is mullion'
# Contents/SharedSupport lost, with no wine.app or with one without it: nothing to finish the switch
# with, so every bundle stays where and as it is
mv "$WA/Contents/SharedSupport" "$SANDBOX/ss.away"
cp -Rp "$WA" "$WA.new"; cp -Rp "$WA" "$WA.old"
bundles() { (cd "$ENG" && find wine.app* -type f -exec shasum -a 256 {} + | LC_ALL=C sort); }
before=$(bundles)
out=$(CALL_LIMIT=15 g status 2>&1) && rc=0 || rc=$?
check "Contents/SharedSupport in no bundle: status says the recovery failed, and removes none of them" \
  eval '[ "$rc" = 0 ] && has <(echo "$out") "recovery failed" && [ -d "$WA.new" ] && [ -d "$WA.old" ] && [ "$(bundles)" = "$before" ]'
for b in new old engine; do
  mv "$WA" "$SANDBOX/wa.away"
  for x in new old engine; do [ "$x" = "$b" ] || mv "$WA.$x" "$SANDBOX/wa.$x"; done
  before=$(bundles)
  out=$(CALL_LIMIT=15 g status 2>&1) && rc=0 || rc=$?
  check "  no wine.app, and wine.app.$b alone: it stays under its name" \
    eval '[ "$rc" = 0 ] && has <(echo "$out") "recovery failed" && [ ! -e "$WA" ] && [ -n "$before" ] && [ "$(bundles)" = "$before" ]'
  [ ! -e "$WA" ] || mv "$WA" "$WA.$b"
  for x in new old engine; do [ "$x" = "$b" ] || mv "$SANDBOX/wa.$x" "$WA.$x"; done
  mv "$SANDBOX/wa.away" "$WA"
done
rm -rf "$WA.new" "$WA.old"; mv "$SANDBOX/ss.away" "$WA/Contents/SharedSupport"
check "  with it back: whole again" loader_is mine
# A leftover non-engine wine.app.engine in the way: loader_switch stops BEFORE moving
# Contents/SharedSupport into wine.app.new, never stranding SharedSupport in .new
engine_loader_back
mkdir -p "$WA.engine/Contents" && echo "stray" >"$WA.engine/Contents/Info.plist"
apply_files >/dev/null 2>&1
check "a stray wine.app.engine in the way: SharedSupport stays in wine.app, wine.app.new removed, nothing stranded" \
  eval '[ -d "$WA/Contents/SharedSupport/wine" ] && [ ! -L "$WA/Contents/SharedSupport" ] && [ ! -e "$WA.new" ] && has "$WA.engine/Contents/Info.plist" stray && has "$LOGS/install.log" "already there"'
rm -rf "$WA.engine"
apply_files >/dev/null 2>&1
check "  once the stray wine.app.engine is gone: the switch succeeds cleanly" loader_is mine
# A copy cut short (wine.app.copy) goes, and the switch is done afresh
engine_loader_back
mkdir -p "$WA.copy/Contents" && echo "half a copy" >"$WA.copy/Contents/Info.plist"
apply_files >/dev/null 2>&1
check "a copy of my loader cut short (wine.app.copy): it goes, and the switch is done afresh" loader_is mine
# cz.jandrly.gw2onmac.game and its .0.1 both there, and no record: the cache stays, my loader uses it
rm -f "$MR"
engine_loader_back
metal_fixture "$MO" again
apply_files >/dev/null 2>&1
check "cz.jandrly.gw2onmac.game and its .0.1 both there, not mine by a record: my loader goes in, Metal's cache stays in app.mach9.loader, and the log says why" \
  eval 'loader_is mine && has "$MO/com.apple.metal/16777235_355/functions.data" again && [ "$(stat -f %i "$MN/com.apple.metal")" = "$MI" ] && has "$LOGS/install.log" "are both there already, so the cache stays in"'
# A cache move that can't be done (app.mach9.loader's parts can't leave it): Play starts no Wine
rm -rf "$MN" "$MN.0.1" "$MR" "$MO/com.apple.metal" "$MO/com.apple.metalfe"
engine_loader_back
metal_fixture "$MO" stuck
chmod 555 "$MO"
: >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1) && rc=0 || rc=$?
check "a cache move that can't be done: Play says so and starts no Wine" \
  eval '[ "$rc" != 0 ] && echo "$out" | grep -q "^@error $APP_NAME couldn.t finish putting its loader into the engine" && ! has "$STANDIN_LOG" "^wine " && has "$MO/com.apple.metal/16777235_355/functions.data" stuck'
watch_done
chmod 755 "$MO"
: >"$STANDIN_LOG"; out=$(GW2_ON_MAC_WATCH_GRACE=0 g play 2>&1); started
check "  once it can: the next Play moves it, and the game starts" eval 'loader_is mine && has "$STANDIN_LOG" "^wine " && has "$MN/com.apple.metal/16777235_355/functions.data" stuck'
watch_done
engine_loader_back
rm -rf "$COMP/loader" "$MO" "$MN" "$MN.0.1" "$MR"
unset GW2_ON_MAC_ENGINE_LOADER_SHA256 GW2_ON_MAC_ENGINE_WINEREALLOC_SHA256 GW2_ON_MAC_LSREGISTER
check "the engine's own loader back by hand for the checks after these" eval 'loader_is engine && [ "$(wineapp_sums "$ENG")" = "$(wineapp_sums "$S")" ]'

section "The game's own bundle (Guild Wars 2.app, docs/adr/0045)"
# identity_key <key> <value>: its Info.plist says so. staged: it is whole, and was registered once,
# with its Info.plist and both icons there already, and nothing else was
identity_key() { [ "$(plutil -extract "$1" raw -o - "$IA/Contents/Info.plist")" = "$2" ]; }
staged() { identity_is && [ "$(lsr_calls)" = "-f $IA" ] && has "$LSR_LOG.held" "Info.plist.*AppIcon.icns.*Assets.car"; }
# identity_rule <NAME=value>...: the game's rule has exactly these WINE_MAC_APP_* entries but the
# icon's, in this order, and CefHost.exe's unsets each
identity_rule() {
  local r want="" unset="" e
  for e; do want="$want|env=WINE_MAC_APP_$e" unset="$unset|env=WINE_MAC_APP_${e%%=*}="; done
  r=$(g rules | tr ';' '\n' | grep -e '^exe=' -e '^env=WINE_MAC_APP_' | grep -v '^env=WINE_MAC_APP_ICON=' | tr '\n' '|')
  case "$r" in "exe=Gw2-64.exe$want|exe=CefHost.exe$unset|exe=*|"*) ;; *) echo "    the rules: $r"; return 1 ;; esac
}
check "in the app's folder since the install, with the app's icons" identity_is
check "  its Info.plist: an id of its own, the name three times over, both icons, a game with Game Mode, nothing to run" \
  eval 'plutil -lint "$IA/Contents/Info.plist" >/dev/null && identity_key CFBundleName "Guild Wars 2" && identity_key CFBundleDisplayName "Guild Wars 2" && identity_key CFBundlePackageType APPL && identity_key CFBundleShortVersionString 0 && identity_key CFBundleVersion 0 && identity_key CFBundleIconName AppIcon && identity_key CFBundleIconFile AppIcon.icns && identity_key LSApplicationCategoryType public.app-category.games && identity_key LSSupportsGameMode true && identity_key GCSupportsGameMode true && ! grep -q CFBundleExecutable "$IA/Contents/Info.plist"'
check "  the game's rule names it, and CefHost.exe's unsets all three" identity_rule "NAME=Guild Wars 2" "BUNDLE=$IA" BUNDLE_ID=cz.jandrly.gw2onmac.gw2
lsr_standin
apply_files >/dev/null 2>&1
check "  already this app's: not made or registered again" eval 'identity_is && [ -z "$(lsr_calls)" ]'
rm -rf "$IA"
out=$(GW2_ON_MAC_DRY_RUN=1 apply_files 2>&1)
check "gone: a dry run names it, and neither makes nor registers it" \
  eval 'echo "$out" | grep -qF "[dry-run] $IA (cz.jandrly.gw2onmac.gw2) with the app" && [ ! -e "$IA" ] && [ ! -e "$IA.new" ] && [ -z "$(lsr_calls)" ]'
check "  the game's rule has its name alone" identity_rule "NAME=Guild Wars 2"
apply_files >/dev/null 2>&1
check "  the next change of the engine's files makes it, registered once, its icons in it by then" staged
# (each way it can differ, and each command that puts it right)
echo "<!-- an earlier release's -->" >>"$IA/Contents/Info.plist"; lsr_clear
apply_files >/dev/null 2>&1
check "another Info.plist: made again, and registered again" eval 'staged && ! grep -q earlier "$IA/Contents/Info.plist"'
echo more >>"$IA/Contents/Resources/Assets.car"; lsr_clear
g repair >/dev/null 2>&1
check "  another Assets.car: Repair does it" staged
rm "$IA/Contents/Resources/AppIcon.icns"; lsr_clear
: >"$STANDIN_LOG"; GW2_ON_MAC_WATCH_GRACE=0 g play >/dev/null 2>&1; started
check "  no AppIcon.icns: Play does it, before the game's rules are written" eval 'staged && has "$AD/compatdb.rules" ";env=WINE_MAC_APP_BUNDLE=$IA;"'
watch_done
g set account arenanet >/dev/null; server_up
echo more >>"$IA/Contents/Resources/AppIcon.icns"; lsr_clear
g play >/dev/null 2>&1
check "  another AppIcon.icns, with the last session's Wine still there: Play does it too" staged
server_down
watch_done
g set account steam >/dev/null
# killed once it is in place, before it is registered
rm -rf "$IA"; lsr_clear
P="$SANDBOX/pause-identity"
touch "$P"; rm -f "$P.at"
GW2_ON_MAC_TEST_PAUSE="$P" GW2_ON_MAC_TEST_PAUSE_AT=identity-in-place "$GW2OM" set "$FILES_KEY" "$(sett "$FILES_KEY")" >/dev/null 2>&1 & kp=$!
wait_file "$P.at"
kill -KILL $kp 2>/dev/null; wait $kp 2>/dev/null; rm -f "$P" "$P.at"
check "killed between its rename and its registration: whole, and not registered" eval '[ -s "$IA/Contents/Resources/AppIcon.icns" ] && [ -d "$IA.old" ] && [ -z "$(lsr_calls)" ]'
apply_files >/dev/null 2>&1
check "  the next change registers it" staged
# an app with one of the two icon files, then with neither
mkdir "$SANDBOX/icons.away" && mv "$APP/Contents/Resources/Assets.car" "$SANDBOX/icons.away/"
apply_files >/dev/null 2>&1
check "an app with AppIcon.icns alone: the bundle has that one, and names only that one" \
  eval '[ "$(ls "$IA/Contents/Resources")" = AppIcon.icns ] && identity_key CFBundleIconFile AppIcon.icns && ! grep -q CFBundleIconName "$IA/Contents/Info.plist"'
mv "$APP/Contents/Resources/AppIcon.icns" "$SANDBOX/icons.away/"; rm -rf "$IA"; lsr_clear
apply_files >/dev/null 2>&1
check "an app with no icon: no bundle, nothing registered, and the game's rule has its name alone" \
  eval '[ ! -e "$IA" ] && [ ! -e "$IA.new" ] && [ -z "$(lsr_calls)" ] && identity_rule "NAME=Guild Wars 2"'
mv "$SANDBOX/icons.away/Assets.car" "$SANDBOX/icons.away/AppIcon.icns" "$APP/Contents/Resources/" && rmdir "$SANDBOX/icons.away"
apply_files >/dev/null 2>&1
check "  with the icons back: made and registered" staged
unset GW2_ON_MAC_LSREGISTER
