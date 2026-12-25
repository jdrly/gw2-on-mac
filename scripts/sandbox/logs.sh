# shellcheck shell=bash disable=SC2034,SC2154
# Collect Logs and the session report. Slice logs, group settings.

section "Collect Logs (redaction and the leak check)"
profiles="$SANDBOX/profiles/home/Library/Application Support/$APP_FOLDER/bottle/drive_c/users"
profile_user() { GW2_ON_MAC_ROOT="$SANDBOX/profiles" g bottle-user; }
mkdir -p "$profiles/Default" "$profiles/Public"
check "Default and Public alone: use crossover" [ "$(profile_user)" = crossover ]
mkdir -p "$profiles/ALL Users" "$profiles/DeFaUlt User" "$profiles/puBLic" "$profiles/zed"
check "keep the old bottle's real user" [ "$(profile_user)" = zed ]
mkdir "$profiles/aaron" "$profiles/crossover"
check "prefer crossover over an earlier real user" [ "$(profile_user)" = crossover ]
mkdir -p "$STEAM/config" "$STEAM/logs" "$BOTTLE/drive_c/users/$BUSER/AppData/Roaming/Guild Wars 2"
printf '"users"\n{\n\t"76561198000000042"\n\t{\n\t\t"AccountName"\t\t"zz_acct_name"\n\t\t"PersonaName"\t\t"Zz Persona Q"\n\t}\n}\n' >"$STEAM/config/loginusers.vdf"
printf '[2026-11-04] AppID 1284210 update started : download 0/58900000000\nUser zz_acct_name (76561198000000042) [U:1:39734314] logged in, path %s\n' "$HOME/Library" >"$STEAM/logs/content_log.txt"
printf 'Crash\nName: ZZ-MACHINE\nIpAddr: 192.168.77.5\nLogin: zz.person@example.com\nException: c0000005\n' >"$BOTTLE/drive_c/users/$BUSER/AppData/Roaming/Guild Wars 2/ArenaNet.log"
printf 'started by %s from %s/Library, mail zz.person@example.com, token=abcDEF123secret\n' "$(id -un)" "$HOME" >>"$LOGS/wine.log"
echo "Session: privateSessionValue" >>"$LOGS/wine.log"
rm -f "$LOGS/Gw2-64_d3d11.log"
# (Blish HUD's folder in Documents, a link to the Mac's as Wine makes it: its settings with a GW2 API
# key, four logs, the newest with that key as it logs one, a character, an account and the user, next
# to them a link and one with a line break in its name, and two modules. blish_leak: what must never
# be in the zip)
GW2KEY=01234567-89AB-CDEF-0123-456789ABCDEF01234567-89AB-CDEF-0123-456789ABCDEF
BHU="$BOTTLE/drive_c/users/$BUSER" BHD="$H/Documents/Guild Wars 2/addons/blishhud"
mkdir -p "$BHD/logs" "$BHD/modules" && rm -rf "$BHU/Documents" && ln -s "$H/Documents" "$BHU/Documents"
printf '{"ApiKeyRepository":"%s","note":"zz-settings-json"}\n' "$GW2KEY" >"$BHD/settings.json"
cp "$BHD/settings.json" "$BHD/logs/settings.json"
for n in 1 2 3 4; do
  echo "blish log $n" >"$BHD/logs/blishhud.2026122$n-101010.log"
  touch -t "2026122${n}1010" "$BHD/logs/blishhud.2026122$n-101010.log"
done
{ echo "Blish HUD v1.3.2"
  echo "10:10 | DEBUG | ManagedConnection | BlishHUD/1.3.2 updated API token to $GW2KEY."
  echo "10:11 | INFO | Gw2WebApiService | Associated API key Zz Arc Acct.1234 with characters: Zz Hero One, Zz Hero Two"
  echo "10:12 | INFO | SomeModule | key=$GW2KEY for Zz Arc Acct.1234, from C:\\users\\$(id -un)\\x and $HOME/y"
} >"$BHD/logs/blishhud.20261224-101010.log"
ln -s ../settings.json "$BHD/logs/blishhud.20261225-101010.log"
cp "$BHD/settings.json" "$BHD/logs/blishhud.20261226"$'\n'"1 settings.log"
echo BHM >"$BHD/modules/bh.community.pathing_1.0.0.bhm"; echo BHM >"$BHD/modules/$(id -un).bhm"
echo "blish mullion" >"$LOGS/Blish HUD_d3d11.log"
blish_leak() { grep -rqiF -e "$GW2KEY" -e 456789ABCDEF -e zz-settings-json -e "Zz Hero" -e "Arc Acct.1234" "$1" || [ -n "$(find "$1" -name 'settings.json')" ]; }
collect
check "  Blish HUD never installed: nothing of its folder in Documents is taken" eval '[ ! -e "$Z/game-logs/blishhud" ] && ! blish_leak "$Z"'
mkdir -p "$BOTTLE/drive_c/Blish HUD" && echo "mine" >"$BOTTLE/drive_c/Blish HUD/Blish HUD.exe"
check "  before Mullion starts, the report names the logs folder and keeps Wine, FEX and the game's switches" \
  eval '[ "$(head -1 "$Z/session-report.txt")" = "Session folder: ~/Library/Logs/$APP_FOLDER" ] &&
    has "$Z/session-report.txt" "^ntdll.so that ran: " && has "$Z/session-report.txt" "^FEX that ran: .* $ENGINE_FEX$" &&
    has "$Z/session-report.txt" "^Its switches: FEX_HOSTFEATURES=disableavx$" &&
    has "$Z/session-report.txt" "^No current log of Mullion.s.$" && ! grep -q "^Its log: " "$Z/session-report.txt"'
check "  a session secret in wine.log is still redacted" grep -qxF "Session: REDACTED" "$Z/logs/wine.log"
"$APP/Contents/Resources/session-report.sh" >"$SANDBOX/without-log.txt"
: >"$LOGS/Gw2-64_d3d11.log"
check "  an empty log gives the same report" \
  diff "$SANDBOX/without-log.txt" <("$APP/Contents/Resources/session-report.sh")
# (lines as Mullion writes them, with the home folder in one; its lines end with CR LF)
printf 'info:  Found config file: %s/mullion.conf\r\ninfo:  Using feature level D3D_FEATURE_LEVEL_11_1\r\nwarn:  one\r\nerr:   first\r\nerr:   the last one, at %s/Library\r\n' "$AD" "$HOME" >"$LOGS/Gw2-64_d3d11.log"
touch -t 202501010000 "$LOGS/Gw2-64_d3d11.log"
check "  a log older than session.env supplies nothing" \
  diff "$SANDBOX/without-log.txt" <("$APP/Contents/Resources/session-report.sh")
touch "$LOGS/Gw2-64_d3d11.log"
echo "crash in $H/Library/x of $HOME/y" >"$LOGS/Gw2-64.exe.flight"
echo "in $H/Library/x" >"$LOGS/mullion-4242.diag"; echo old >"$LOGS/mullion-4141.diag"
touch -t 202501010000 "$LOGS/mullion-4141.diag"
# (arcdps's logs and the crash dumps as the game's crash of 2026-11-13 left them, shortened:
# arcdps's crash log with the game's assertion and a module in the bottle user's Temp folder, and
# arcdps.log with a GW2 account name; Steam's assert dump, one of the game folder and one of the
# game's AppData folder; an older dump, one too large, one with the bottle user's folder in
# UTF-16, one with a second Steam user's persona name outside ASCII in UTF-16 at an odd offset,
# one with the account name in capitals (ZZ_ACCT_NAME: found_name would take NAME out), one with a
# GW2 account name; and .dmp files outside the dump folders and outside the bottle)
ARC="$GD/addons/arcdps" GW2A="$BOTTLE/drive_c/users/$BUSER/AppData/Roaming/Guild Wars 2"
mkdir -p "$ARC" "$STEAM/dumps" "$H/Library/Logs/DiagnosticReports"
printf '%s\n' '2026-11-13 13:23:24.244: info: build 20261023.230314-613-x64' \
  '2026-11-13 13:23:24.536: info: detected wine 11.21' \
  '2026-11-13 13:42:39.573: error: intercepted gw2 assertion "frameId", file "D:\Perforce\Live\NAEU\v2\Code\Gw2\Engine\Frame\FrApi.cpp", line 2289' \
  '	---- client -------' '	build: 210361' '	map: The Silverwastes (1015)' \
  "	0x6FFFD6FB1000 0x6FFFD6FFF000 C:\\users\\$BUSER\\AppData\\Local\\Temp\\21363cb5\\steam_api64.dll" \
  '	0x0001409DBEBD: 0x0000FFFFFFFF :0+09DBEBD gw2-64' >"$ARC/arcdps_lastcrash.log"
{ cat "$ARC/arcdps_lastcrash.log"; echo '2026-11-13 13:42:40.000: info: self Zz Arc Acct.1234'; } >"$ARC/arcdps.log"
printf 'MDMP\0\0\0\0Assert( Couldn'"'"'t get string length ):C:\\buildworker\\steam_rel_client_win64\\build\\src\\vgui2\\vgui_surfacelib\\Win32Font.cpp:1129\0' \
  >"$STEAM/dumps/assert_steam.exe_20261113132231_1.dmp"
printf 'MDMP\0\0\0\0steam.exe\0' >"$STEAM/dumps/assert_gameoverlayui64.exe_20250101000000_1.dmp"
touch -t 202501010000 "$STEAM/dumps/assert_gameoverlayui64.exe_20250101000000_1.dmp"
dd if=/dev/zero of="$STEAM/dumps/assert_large.dmp" bs=1 count=0 seek=6000000 2>/dev/null
{ printf 'MDMP\0\0\0\0'; printf 'C:\\users\\%s\\AppData' "$(id -un)" | iconv -f ASCII -t UTF-16LE; } >"$STEAM/dumps/assert_userpath.dmp"
cp "$STEAM/config/loginusers.vdf" "$SANDBOX/loginusers.keep"
printf '\t"76561198000000043"\n\t{\n\t\t"AccountName"\t\t"zz_second"\n\t\t"PersonaName"\t\t"Zž Persona Ř"\n\t}\n' >>"$STEAM/config/loginusers.vdf"
{ printf 'MDMP\0\0\0'; printf 'Zž Persona Ř' | iconv -f UTF-8 -t UTF-16LE; } >"$STEAM/dumps/assert_persona.dmp"
printf 'MDMP\0\0\0\0ZZ_ACCT_NAME\0' >"$STEAM/dumps/assert_marker.dmp"
printf 'MDMP\0\0\0\0self Zz Arc Acct.1234\0' >"$STEAM/dumps/assert_account.dmp"
printf 'MDMP\0\0\0\0Gw2-64.exe\0' >"$GD/Crash.dmp"
printf 'MDMP\0\0\0\0Gw2-64.exe appdata\0' >"$GW2A/Crash.dmp"
for f in "$H/decoy.dmp" "$BOTTLE/drive_c/decoy.dmp" "$H/Library/Logs/DiagnosticReports/Gw2-64.exe.dmp"; do printf 'MDMP\0decoy\0' >"$f"; done
# (macOS's crash reports as .ips, a line of JSON and then the report's JSON. Of this app's
# processes, by their coalition, the app's bundle ID: the game's, with its path in the home folder
# as macOS writes it (/Users/USER/*/...) and the home folder in its images (\/) and in a Windows
# path (\\). By their path in the engine's folder, in another coalition: one with /, and 9 with \/,
# the oldest 2 days old, one more than the 10 Collect Logs takes. Not ours: another Wine's game and
# its wine with the same names and paths, and an unrelated app. Metal's shader compiler's, both
# working for a wine: one in this app's coalition, one in another's. And the newest, hang and
# resource reports in text: 3 of this app's coalition and one by its path in the engine's folder;
# not ours, another Wine's with this app's wine among the processes sampled below its header, and
# one of the whole Mac, which has no header of a process. Neither these nor Metal's take any of the 10.)
DR="$H/Library/Logs/DiagnosticReports"
jsonp() { printf '%s' "$1" | sed 's|/|\\/|g'; }
jsonw() { winf "$1" | sed 's/\\/\\\\/g'; }
ips() {  # <file> <process name> <process path, as in the report> <coalition>
  printf '{"app_name":"%s","timestamp":"2026-11-19 19:22:18.00 +0000","name":"%s","bug_type":"309"}\n{\n  "procName" : "%s",\n  "coalitionName" : "%s",\n  "responsibleProc" : "wine",\n  "procPath" : "%s",\n  "usedImages" : [{"path" : "%s"}, {"path" : "%s"}, {"name" : "wine"}],\n  "notes" : ["%s", "%s"]\n}\n' \
    "$2" "$2" "$2" "$4" "$3" "$(jsonp "$H/Library/x.dylib")" "$(jsonp "$HOME/Library/y.dylib")" \
    "Z:$(jsonw "$H")\\\\Library\\\\a" "Z:$(jsonw "$HOME")\\\\Library\\\\b" >"$DR/$1"
}
LOADER="wine.app/Contents/MacOS/wine"
ips Gw2-64.exe-2026-11-19-192219.ips Gw2-64.exe "\\/Users\\/USER\\/*\\/wine.app\\/Contents\\/MacOS\\/wine" cz.jandrly.gw2onmac
ips Mach9-2026-11-19-192219.ips Mach9 "$ENG/$LOADER" com.openssh.sshd.0
for n in 0 1 2 3 4 5 6 7 8; do ips "wine-2026-11-18-00000$n.ips" wine "$(jsonp "$ENG/$LOADER")" com.openssh.sshd.0; done
touch -t "$(date -v-2d +%Y%m%d%H%M)" "$DR/wine-2026-11-18-000000.ips"
ips Gw2-64.exe-2026-11-19-192217.ips Gw2-64.exe "\\/Users\\/USER\\/*\\/wine.app\\/Contents\\/MacOS\\/wine" com.example.otherwine
ips wine-2026-11-19-192217.ips wine "$(jsonp "/Applications/Other Wine.app/Contents/MacOS/wine")" com.example.otherwine
ips Safari-2026-11-19-192219.ips Safari "\\/Applications\\/Safari.app\\/Contents\\/MacOS\\/Safari" com.apple.Safari
MTLC="\\/System\\/Library\\/Frameworks\\/Metal.framework\\/Versions\\/A\\/XPCServices\\/MTLCompilerService.xpc\\/Contents\\/MacOS\\/MTLCompilerService"
ips MTLCompilerService-2026-11-19-192219.ips MTLCompilerService "$MTLC" cz.jandrly.gw2onmac
ips MTLCompilerService-2026-11-19-192217.ips MTLCompilerService "$MTLC" com.example.otherwine
spindump() {  # <file> <process path> <coalition>: the header, then the processes sampled
  printf 'OS Version:       macOS 27.0 (Build 26A1)\nReport Version:   72\n\nCommand:          wine\nPath:             %s\nResource Coalition: "%s"(629)\nPID:              42\n\nEvent:            hang\n\n' "$2" "$3" >"$DR/$1"
  sampled >>"$DR/$1"
}
sampled() { printf 'Process:          wine [43]\nPath:             %s\nResource Coalition: "cz.jandrly.gw2onmac"(630)\n\n' "$ENG/$LOADER"; }
for n in 1 2 3; do spindump "wine64-preloader_2026-11-19-19222$n.hang" "/Users/USER/*/wine" cz.jandrly.gw2onmac; done
spindump Mach9_2026-11-19-192224.diag "$ENG/$LOADER" com.openssh.sshd.0
spindump wine64-preloader_2026-11-19-192217.hang "/Users/USER/*/wine" com.example.otherwine
sampled >"$DR/wine_2026-11-19-192217.spin"
touch -t "$(date -v+1M +%Y%m%d%H%M)" "$DR"/MTLCompilerService-* "$DR"/*.hang "$DR"/*.diag "$DR"/*.spin
cp "$SANDBOX/pe/arcdps.dll" "$GD/d3d11.dll"
# (the heat counters of 4 games in the logs folder, whose name has spaces, each with its server
# requests, older than session.env so the session report leaves them alone, and a profile)
n=0
for pid in 9101 9202 9303 9404; do
  n=$((n + 1))
  echo "heat pid $pid" >"$LOGS/heat-$pid.log"; echo "requests pid $pid" >"$LOGS/heat-requests-$pid.log"
  touch -t "20250101000$n" "$LOGS/heat-$pid.log" "$LOGS/heat-requests-$pid.log"
done
echo "profile" >"$LOGS/heat-prof-9404.log"
mkdir -p "$ARC/logs" && : >"$ARC/logs/$(id -un)-boss.zevtc" && : >"$ARC/logs/$(id -un)_boss.zevtc"
# (arcdps.log also with the game folder as Wine writes it, and the user name)
printf '2026-11-13 13:42:41.000: info: loaded Z:%s\\d3d11.dll for %s\n' "$(winf "$GD")" "$(id -un)" >>"$ARC/arcdps.log"
# (synthetic tokens: in arcdps.log as programs write them, next to what must stay or was redacted
# before; and Taimi's folders. leak665 is in every one)
cat >>"$ARC/arcdps.log" <<'EOF'
#665 Authorization: Bearer leak665.aaa-1/x+y==
#665 Bearer leak665.1234x
#665 {"Authorization":"bearer leak665\/x+y==","url":"https:\/\/a.example\/v2?key=leak665\/x=="}
#665 token: Bearer Bearer leak665
#665 Bearer token: <leak665> Bearer password : (leak665)
#665 Bearer auth-token: leak665
#665 Bearer x= https://a.example/?access_token="leak665"
#665 {"token_type":"Bearer","access_token":"leak665"}
#665 git ghp_leak665 gho_leak665 ghu_leak665 ghs_leak665.1234x ghr_leak665 github_pat_leak665_x end
#665 GET https://a.example/v2?key=leak665&lang=en
#665 GET /v2?lang=en&key=REDleak665 Zz Arc.1234
#665 GET /v2?key=password=(leak665)
#665 GET /v2?key=&Access_Token=leak665&lang=en
#665 GET /v2?Access_Token=<leak665>
#665 the standard bearer, keyframe=7 monkey=8 highs
EOF
echo 'Authorization: Bearer leak665' >>"$LOGS/wine.log"
for f in "$GD/addons/Taimi" "$ARC/Taimi"; do
  mkdir -p "$f/anet/account" && echo '{"secret_id":"leak665"}' | tee "$f/boot.json" >"$f/anet/account/zz-taimi.json"
  echo leak665 >"$f/taimi.log"
done
rm -f "$SANDBOX/vmmap.args"
collect
check "collect-logs makes a zip" [ -f "$zip" ]
check "  no game running: no vmmap taken, and no vmmap file in the logs folder or the zip" \
  eval '[ ! -e "$SANDBOX/vmmap.args" ] && ! ls "$LOGS" "$Z/logs" | grep -q "^vmmap-"'
for f in logs/install.log logs/wine.log logs/Gw2-64_d3d11.log settings.conf compatdb.rules compatdb.local install-manifest.json session-report.txt system-info.txt gpu-errors.txt game-logs/ArenaNet.log game-logs/steam/content_log.txt; do
  check "  has $f" [ -f "$Z/$f" ]
done
check "  Blish HUD's newest 3 logs, no link, and its own Mullion log" \
  eval '[ "$(ls "$Z/game-logs/blishhud" | tr "\n" " ")" = "blishhud.20261222-101010.log blishhud.20261223-101010.log blishhud.20261224-101010.log modules.txt " ] && has "$Z/logs/Blish HUD_d3d11.log" "blish mullion"'
check "  no settings.json, no GW2 API key, no character or account of its logs anywhere in the zip" eval '! blish_leak "$Z" && ! grep -qi blish "$Z/left-out.txt" 2>/dev/null'
check "  its newest log otherwise whole, redacted" \
  eval '[ "$(cat "$Z/game-logs/blishhud/blishhud.20261224-101010.log")" = "$(printf "%s\n" "Blish HUD v1.3.2" "10:10 | DEBUG | ManagedConnection | BlishHUD/1.3.2 updated API REDACTED" "10:11 | INFO | Gw2WebApiService | Associated API REDACTED" "10:12 | INFO | SomeModule | key=ACCOUNT, from C:\\users\\USER\\x and ~/y")" ]'
check "  its modules by name, the user's name out of them; system-info.txt says which Blish HUD" \
  eval '[ "$(LC_ALL=C sort "$Z/game-logs/blishhud/modules.txt")" = "$(printf "USER.bhm\nbh.community.pathing_1.0.0.bhm")" ] && has "$Z/system-info.txt" "^Blish HUD: setting off, foreign (a Blish HUD $APP_NAME didn.t place, version unknown); Wine Mono none$"'
rm -rf "$BOTTLE/drive_c/Blish HUD" "$H/Documents" "$BHU/Documents" "$LOGS/Blish HUD_d3d11.log" && mkdir "$BHU/Documents"
for pid in 9202 9303 9404; do
  check "  has the heat log of game $pid and its server requests" sh -c "[ -f '$Z/logs/heat-$pid.log' ] && [ -f '$Z/logs/heat-requests-$pid.log' ]"
done
check "  but not the 4th newest game's, nor the profile" \
  sh -c "[ ! -e '$Z/logs/heat-9101.log' ] && [ ! -e '$Z/logs/heat-requests-9101.log' ] && [ ! -e '$Z/logs/heat-prof-9404.log' ]"
for pid in 9101 9202 9303 9404; do rm -f "$LOGS/heat-$pid.log" "$LOGS/heat-requests-$pid.log"; done
rm -f "$LOGS/heat-prof-9404.log"
check "  the session report names the log with ~ for home" \
  [ "$(head -1 "$Z/session-report.txt")" = "Log file: ~/Library/Logs/$APP_FOLDER/Gw2-64_d3d11.log" ]
check "  the session report says which Mullion ran, and that it measures no frame rate" \
  eval 'has "$Z/session-report.txt" "^Driver that ran: Mullion, $(sed -n 1p "$COMP/mullion/VERSION") (jdrly/mullion $(sed -n "s/^commit: //p" "$COMP/mullion/VERSION" | cut -c1-11))$" && has "$Z/session-report.txt" "^Frame rate, frame times, hitches and compile waits: not measured" && ! grep -q "^Frame rate: " "$Z/session-report.txt"'
SCV="$(sed -n 's/^commit: //p' "$COMP/gw2steamclient/VERSION")"
check "  how the game signed in and my gw2steamclient, in the report and in system-info.txt" \
  eval 'has "$Z/session-report.txt" "^Signed in with: steam, the overlay for buying gems off$" && has "$Z/session-report.txt" "^gw2steamclient in the engine: mine, jdrly/wine $SCV$" &&
    has "$Z/system-info.txt" "^  gw2steamclient: this app.s .*jdrly/wine ${SCV:0:12}, " && has "$Z/system-info.txt" "^Account mode: steam, Steam for Mac ok; the last session signed in with steam, Steam.s overlay for buying gems off$" && has "$Z/logs/session.env" "^BUY_GEMS=off$"'
check "  what its log says: the feature level, the warnings, the errors and the last one" \
  eval 'has "$Z/session-report.txt" "^Its log: Direct3D feature level 11.1, 1 warnings, 2 errors$" && has "$Z/session-report.txt" "^  the last error: the last one, at ~/Library$"'
check "  this session's flight dump and profile named, not an older profile" \
  eval 'has "$Z/session-report.txt" "^The GPU failed in this session, and Gw2-64.exe.flight " && has "$Z/session-report.txt" "^Its profile: mullion-4242.diag, " && ! grep -q mullion-4141 "$Z/session-report.txt"'
check "  mullion.conf, the flight dump and the profile in the zip, the home folder out of them; system-info names the driver's tree and commit" \
  eval 'same "$Z/mullion.conf" "$AD/mullion.conf" && has "$Z/logs/Gw2-64.exe.flight" "^crash in ~/Library/x of ~/y$" && has "$Z/logs/mullion-4242.diag" "^in ~/Library/x$" && has "$Z/system-info.txt" "^  Driver tree dxmt: Mullion $(sed -n 1p "$COMP/mullion/VERSION") $(sed -n "s/^commit: //p" "$COMP/mullion/VERSION"), "'
rm -f "$LOGS/Gw2-64.exe.flight" "$LOGS"/mullion-*.diag
check "  and which mouse the game had: GameController's (raw mouse-look on)" has "$Z/session-report.txt" "^Mouse the game had: the mouse's own counts from GameController"
if mine; then
  apflg_sw=""
  ! apflg || apflg_sw=" WINE_HEAT_APFLG=1"
  check "  and which ntdll.so ran, with its switches" \
    eval 'has "$Z/session-report.txt" "^ntdll.so that ran: my Wine build, jdrly/wine ${MYWINE_COMMIT:0:11} (sha256 " && has "$Z/session-report.txt" "^Its switches: WINE_HEAT_WAKE=one,skip WINE_HEAT_EVPOOL=1$apflg_sw$"'
  # (a heat log of the session: three threads, the game thread the one with the most releases)
  printf 'heat pid 4242 exe Gw2-64.exe mode count one skip seconds 10.0 threads 3\ntotal release 520000 wake_skipped 410000 wake_one 1 wake_none 3\nthread 0024 release 20000 wake_skipped 1000 wake_one 19000 wake_none 0 server_ms 0.5\nthread 00a4 release 490000 wake_skipped 410000 wake_one 80000 wake_none 3 server 70 server_ms 0.2\nthread 00b0 release 10000 wake_skipped 0 wake_one 1 wake_none 0 server_ms 0.1\n' >"$LOGS/heat-4242.log"
  touch -t 202601010000 "$LOGS/session.env"
  out=$("$APP/Contents/Resources/session-report.sh" 2>&1)
  check "  the session's heat log: the game thread's row, a second" \
    has <(echo "$out") "^Heat log heat-4242.log (10 s): the game thread, thread 00a4 (the most releases), a second: release 49000, wake_skipped 41000, wake_one 8000, wake_none 0, server 7$"
  check "  no requests file: no request table" eval '! echo "$out" | grep -q "^Server requests"'
  # (its requests file, in jdrly/wine#15's format: two blocks of the game thread inside the heat
  # log's 10 s, one of another thread, and one of the game thread after them, which don't count)
  cat >"$LOGS/heat-requests-4242.log" <<'EOF'
requests thread 00a4 from 0.0 to 5.0 time 1762912345
req set_cursor 1000 20.000
req get_message 200 0.400
req set_queue_mask 50 0.100
set_cursor handle 1000 repeat 990 count 0 pos 0 clip 0 noclip 0
get_message internal 100 other 100 none 0
message 0x80001ff1 100
message 0x8001 100
message unlisted 0
set_queue_mask poll 50 nopoll 0
requests thread 0024 from 0.0 to 5.0 time 1762912345
req set_cursor 7777 9.000
set_cursor handle 7777 repeat 7777 count 0 pos 0 clip 0 noclip 0
get_message internal 0 other 0 none 0
message unlisted 0
set_queue_mask poll 0 nopoll 0
requests thread 00a4 from 5.0 to 10.0 time 1762912350
req get_message 300 0.600
req set_cursor 10 0.200
req select 5 0.050
set_cursor handle 10 repeat 10 count 0 pos 0 clip 0 noclip 0
get_message internal 0 other 300 none 97
message 0x8001 200
message unlisted 3
set_queue_mask poll 0 nopoll 0
requests thread 00a4 from 10.0 to 15.0 time 1762912355
req set_cursor 5555 50.000
set_cursor handle 5555 repeat 0 count 0 pos 0 clip 0 noclip 0
get_message internal 0 other 0 none 0
message 0x8001 4444
message unlisted 0
set_queue_mask poll 0 nopoll 0
EOF
  table() { "$APP/Contents/Resources/session-report.sh" "$@" 2>&1 | awk '/^Server requests/ { p = 1; print; next } p && /^  / { print; next } { p = 0 }'; }
  cat >"$SANDBOX/requests.want" <<'EOF'
Server requests of thread 00a4, the game thread, in heat-requests-4242.log from 0.0 to 10.0 s: blocks wholly inside 2, covering 10.0 s; each count, then a second in brackets
  set_cursor 1010 (101.0), 20.200 ms (2.020)
  get_message 500 (50.0), 1.000 ms (0.100)
  set_queue_mask 50 (5.0), 0.100 ms (0.010)
  select 5 (0.5), 0.050 ms (0.005)
  set_cursor: handle 1010 (101.0), repeat 1000 (100.0), count 0 (0.0), pos 0 (0.0), clip 0 (0.0), noclip 0 (0.0)
  get_message: internal 100 (10.0), other 400 (40.0), none 97 (9.7)
  message: 0x8001 300 (30.0), 0x80001ff1 100 (10.0), unlisted 3 (0.3)
  set_queue_mask: poll 50 (5.0), nopoll 0 (0.0)
EOF
  check "  its requests file: the game thread's blocks in the heat log's run summed, a second too" diff "$SANDBOX/requests.want" <(table)
  check "  --from 2 --to 12: only the block wholly inside, and the 5 s it covers" \
    [ "$(table --from 2 --to 12 | head -2 | tr '\n' '|')" = "Server requests of thread 00a4, the game thread, in heat-requests-4242.log from 2.0 to 12.0 s: blocks wholly inside 1, covering 5.0 s; each count, then a second in brackets|  get_message 300 (60.0), 0.600 ms (0.120)|" ]
  check "  a log of this format: no game thread table, workers line or other thread's requests" \
    eval '[ "$("$APP/Contents/Resources/session-report.sh" 2>&1 | grep -cE "^(The game thread|The workers|Server requests)")" = 1 ]'
  check "  no fex lines in the blocks, no FEX_SILENTLOG=0 in the rule: no FEX counters or memory ordering line (FEX that ran, from the record, stays)" \
    eval '! "$APP/Contents/Resources/session-report.sh" 2>&1 | grep -qE "^(FEX.s counters|FEX didn.t say|Memory ordering)"'
  # (the same blocks with FEX's counters, in the line my ntdll.so writes per jdrly/gw2-on-mac#111;
  # no real session has them yet. The game thread compiles 2.5 s in its first block and little in
  # the next two, with #117's four counts in the second; the other thread got no slot)
  fexl() { printf 'fex jit_ms %s jit %s miss %s rlock_ms 1.000 wlock_ms 0.500 smc 0 sigbus 0 float 2 signal_ms 0.100 dcache_hit 0 dcache_miss 0 dcache_ms 0.000%s\n' "$@"; }
  awk -v a="$(fexl 2500.000 30000 9000 '')" -v b="$(fexl 20.000 100 500 ' tso_switches 4 native_exits 120 code_buffer_moves 1 l1_resizes 0')" \
      -v c="$(fexl 900.000 8000 2000 '')" '
    { print }
    /^requests thread 00a4 / { n++; print (n == 1 ? a : n == 2 ? b : c) }
    /^requests thread 0024 / { print "fex has no slot of 227" }' "$LOGS/heat-requests-4242.log" >"$SANDBOX/requests.fex"
  mv -f "$SANDBOX/requests.fex" "$LOGS/heat-requests-4242.log"
  cat >"$SANDBOX/fex.want" <<'EOF'
FEX's counters of thread 00a4, the game thread, in heat-requests-4242.log from 0.0 to 10.0 s: 2 blocks, covering 10.0 s
  In all: compiling 2520.000 ms, 30100 blocks; lookup cache misses 9500, its lock 2.000 ms read, 1.000 ms write; SMC 0; signals 0.200 ms
  A second, the median and the highest 5 s: compiling 252.000 and 500.000 ms, lookup cache misses 950 and 1800
  Compile bursts, compiling over 10% of the time: at 0.0 s for 5.0 s, 30000 blocks
  Also, in all: sigbus 0, float 4, dcache_hit 0, dcache_miss 0, dcache_ms 0.000, tso_switches 4, native_exits 120, code_buffer_moves 1, l1_resizes 0
FEX's counters of thread 0024, another thread: none, FEX had no slot for it (227 in use)
EOF
  fex() { "$APP/Contents/Resources/session-report.sh" "$@" 2>&1 | awk '/^FEX.s counters/ { p = 1; print; next } p && /^  / { print; next } { p = 0 }'; }
  check "  with fex lines: the request table as before" diff "$SANDBOX/requests.want" <(table)
  check "  FEX's counters of the game thread in the heat log's run, the names the report doesn't know as they are, and the thread without a slot" \
    diff "$SANDBOX/fex.want" <(fex)
  check "  --to 15: three blocks, and a second burst" \
    has <(fex --from 0 --to 15) "^  Compile bursts, compiling over 10% of the time: at 0.0 s for 5.0 s, 30000 blocks; at 10.0 s for 5.0 s, 8000 blocks$"
  # (the game thread's second block without counters, between its two bursts, and a header my
  # ntdll.so can't read for the other thread)
  sed -i '' -e 's/^fex jit_ms 20\.000 .*/fex stats version 3 slot 96/' -e 's/^fex has no slot of 227$/fex stats version 3 slot 96/' "$LOGS/heat-requests-4242.log"
  out=$(fex --from 0 --to 15)
  check "  a block without counters ends a burst, and its line stays in sight, whole" \
    eval 'has <(echo "$out") "^  Compile bursts, compiling over 10% of the time: at 0.0 s for 5.0 s, 30000 blocks; at 10.0 s for 5.0 s, 8000 blocks$" &&
      has <(echo "$out") "^  1 of its blocks had no counters, the last with: fex stats version 3 slot 96$"'
  check "  a thread with only such a line: printed whole" \
    has <(echo "$out") "^FEX's counters of thread 0024, another thread: my ntdll.so can't read them: fex stats version 3 slot 96$"
  # (FEX_SILENTLOG=0 in the rule: FEX's lines in wine.log, "<level> <thread id> <message>", the log's
  # last line a minute after Play)
  cp -p "$LOGS/session.env" "$SANDBOX/session.env.keep"; cp "$LOGS/wine.log" "$SANDBOX/wine.log.fex"
  sed -i '' 's/^\(RULE=exe=Gw2-64\.exe;.*\)$/\1;env=FEX_SILENTLOG=0/' "$LOGS/session.env"; touch -t 202601010000 "$LOGS/session.env"
  printf '0024:err:module:import_dll x\nI 01A4 FEX: Using hardware TSO\nE 01A4 FEX: a failure\nD 01B0 something\n' >"$LOGS/wine.log"
  touch -t 202601010001 "$LOGS/wine.log"
  check "  FEX said it uses hardware TSO: the line, and FEX's lines, a second over the session, and errors" \
    has <("$APP/Contents/Resources/session-report.sh" 2>&1) "^Memory ordering: hardware TSO (FEX said so); FEX wrote 3 lines to wine.log, 0.05 a second over the 1.0 min from Play to its last line, 1 of them errors$"
  printf '0024:err:module:import_dll x\n' >"$LOGS/wine.log"
  touch -t 202601010001 "$LOGS/wine.log"
  check "  FEX said nothing: it says so" \
    has <("$APP/Contents/Resources/session-report.sh" 2>&1) "^FEX didn't say it uses hardware TSO; FEX wrote 0 lines to wine.log, 0.00 a second over the 1.0 min from Play to its last line$"
  mv -f "$SANDBOX/session.env.keep" "$LOGS/session.env"; mv -f "$SANDBOX/wine.log.fex" "$LOGS/wine.log"
  rm -f "$LOGS/heat-4242.log" "$LOGS/heat-requests-4242.log" "$SANDBOX/requests.want" "$SANDBOX/fex.want"
  # (a heat log in jdrly/gw2-on-mac#99's format: timers, sleeps by length, rows that end in their
  # start address and name; the game thread lacks evpool_hit and spin_scoped. Three workers, a
  # thread with less than half their wakes, two more threads)
  cat >"$LOGS/heat-4343.log" <<'EOF'
heat pid 4343 exe Gw2-64.exe mode count seconds 10.0 threads 7
total release 500000
thread 00a4 release 490000 wake_skipped 0 wake_one 0 wake_none 3000 woken 100 spurious 0 server 700 lock_sleep 1000 lock_5us 400 lock_20us 300 lock_100us 200 lock_1ms 90 lock_long 10 wait_sleep 200 wait_5us 100 wait_20us 50 wait_100us 30 wait_1ms 15 wait_long 5 alert 50 alert_wake 20 event_set 600 event_wake 30 event_wake_none 570 wait 900 wait_timed 100 wait_poll 600 lspin_hit 0 lspin_miss 0 espin_hit 0 espin_miss 0 sspin_hit 0 sspin_miss 0 qpc 5000 yield 10 server_ms 7.000 lock_ms 252.000 wait_ms 60.000 wake_ms 3.000 alert_ms 0.600 start 0x140001000 name -
thread 00b0 release 3000 woken 1000 spurious 400 lock_sleep 2000 sspin_hit 10 sspin_miss 90 lock_ms 30.000 start 0x140002000 name Worker
thread 00b4 release 2000 woken 900 spurious 300 lock_sleep 1000 sspin_hit 20 sspin_miss 80 lock_ms 20.000 start 0x140002000 name Worker
thread 00b8 release 1000 woken 600 spurious 200 lock_sleep 1000 sspin_hit 30 sspin_miss 70 lock_ms 10.000 start 0x140002000 name Worker
thread 00c0 release 0 woken 400 spurious 0 lock_sleep 5 sspin_hit 0 sspin_miss 0 lock_ms 0.100 start 0x140003000 name Timer
thread 00c8 release 0 woken 10 spurious 0 lock_sleep 0 sspin_hit 0 sspin_miss 0 lock_ms 0.000 start 0x140004000 name AsyncIo
thread 00cc release 0 woken 5 spurious 0 lock_sleep 0 sspin_hit 0 sspin_miss 0 lock_ms 0.000 start 0x140005000 name Audio_Mixer
EOF
  # (its requests: the game thread's two blocks with their counters lines, AsyncIo in both,
  # Audio_Mixer in the first, and in the second a thread with the least server time, which the
  # heat log lacks. Audio_Mixer has the most server_ms, though its one req line has less time
  # than AsyncIo's: the dumper prints only the twelve busiest requests)
  blk() {
    printf 'requests thread %s from %s to %s time 1762912345\ncounters %s\n' "$1" "$2" "$3" "$4"; shift 4
    printf '%s\n' "$@" 'set_cursor handle 0 repeat 0 count 0 pos 0 clip 0 noclip 0' 'get_message internal 0 other 0 none 0' \
      'message unlisted 0' 'set_queue_mask poll 0 nopoll 0'
  }
  {
    blk 00a4 0.0 5.0 'release 290000 server 400 lock_sleep 600 lock_5us 240 lock_20us 180 lock_100us 120 lock_1ms 54 lock_long 6 lock_ms 162.000 wait_sleep 100 wait_ms 30.000 wake_ms 1.000 qpc 2500' \
      'req select 300 3.000' 'req create_event 100 1.000'
    blk 00c8 0.0 5.0 'server 400 server_ms 6.000' 'req remove_completion 400 8.000'
    blk 00cc 0.0 5.0 'server 400 server_ms 20.000' 'req ioctl 100 2.000'
    blk 00a4 5.0 10.0 'release 200000 server 300 lock_sleep 400 lock_5us 160 lock_20us 120 lock_100us 80 lock_1ms 36 lock_long 4 lock_ms 90.000 wait_sleep 100 wait_ms 30.000 wake_ms 2.000 qpc 2500' \
      'req select 250 2.500' 'req create_event 50 0.500'
    blk 00c8 5.0 10.0 'server 200 server_ms 3.000' 'req remove_completion 200 4.000'
    blk 0e0e 5.0 10.0 'server 50 server_ms 0.500' 'req send_socket 50 0.500'
  } >"$LOGS/heat-requests-4343.log"
  # (the frames are the game thread's select requests)
  out=$("$APP/Contents/Resources/session-report.sh" 2>&1)
  check "  a heat log of #99's format: the table from the totals, frames by the socket poll" \
    has <(echo "$out") "^The game thread, thread 00a4 (no name, start 0x140001000), from the heat log totals, which include loading: 10.0 s, 550 frames by the game's socket poll$"
  check "  the game thread's lock sleeps and lock_ms, a second and a frame: 252 ms in 550 frames" \
    has <(echo "$out") '^  lock_sleep, lock_ms  *100.0  *1.82  *0.458$'
  check "  a timer alone: wake_ms a frame" has <(echo "$out") '^  wake_ms  *0.005$'
  check "  the counters the row lacks are left out" eval '! echo "$out" | grep -qE "^  (evpool_hit|spin_scoped) "'
  check "  the lock sleeps by length, as shares of them" \
    has <(echo "$out") '^  lock sleeps by length: under 5 us 40.0%, 5 to 20 us 30.0%, 20 to 100 us 20.0%, 0.1 to 1 ms 9.0%, 1 ms or more 1.0%$'
  check "  the workers in one line: the three rows with at least half the most wakes" \
    has <(echo "$out") "^The workers, 3 threads whose woken is at least half the busiest other thread's, from the heat log totals, a second (a frame): lock_sleep 400 (7.27), lock_ms 6.0 (0.109), woken 250 (4.55), spurious 90 (1.64), sspin_hit 6 (0.11), sspin_miss 24 (0.44)$"
  check "  the requests of the game thread and of the two others with the most server time, by name" \
    [ "$(echo "$out" | grep '^Server requests' | sed 's/, covering .*//' | tr '\n' '|')" = "Server requests of thread 00a4, the game thread, in heat-requests-4343.log from 0.0 to 10.0 s: blocks wholly inside 2|Server requests of thread 00cc, named Audio_Mixer, start 0x140005000, in heat-requests-4343.log from 0.0 to 10.0 s: blocks wholly inside 1|Server requests of thread 00c8, named AsyncIo, start 0x140004000, in heat-requests-4343.log from 0.0 to 10.0 s: blocks wholly inside 2|" ]
  out=$("$APP/Contents/Resources/session-report.sh" --from 5 --to 10 2>&1)
  check "  --from 5 --to 10: the table from that block's counters line, the frames its select requests" \
    eval 'has <(echo "$out") "^The game thread, thread 00a4 (no name, start 0x140001000), from the counters lines of its blocks wholly inside 5.0 to 10.0 s: 5.0 s, 250 frames by the game.s socket poll$" && has <(echo "$out") "^  lock_sleep, lock_ms  *80.0  *1.60  *0.360$"'
  check "  and the two other threads of that interval" \
    [ "$(echo "$out" | grep '^Server requests of thread' | cut -d, -f1 | tr '\n' '|')" = "Server requests of thread 00a4|Server requests of thread 00c8|Server requests of thread 0e0e|" ]
  rm -f "$LOGS/heat-requests-4343.log"
  check "  --from 5 --to 10 without the requests log: no table, and it says why" \
    eval '[ "$("$APP/Contents/Resources/session-report.sh" --from 5 --to 10 2>&1 | grep -E "^(The game thread|  lock_sleep)")" = "The game thread, thread 00a4 (no name, start 0x140001000): no server requests log, so no table for --from and --to" ]'
  rm -f "$LOGS/heat-4343.log" "$LOGS/heat-requests-4343.log"
else
  check "  and which ntdll.so ran: the engine's own, no switches" \
    eval 'has "$Z/session-report.txt" "^ntdll.so that ran: the engine.s own, athei/wine $ENGINE_WINE$" && has "$Z/session-report.txt" "^Its switches: none$"'
fi
# (the line after which winemac.so ran is its switches: launcher frames alone, always on since #446)
if drv; then
  check "  and which winemac.so ran, with its switches: launcher frames" \
    eval '[ "$(grep -A1 "^winemac.so that ran: " "$Z/session-report.txt" | tr "\n" "|")" = "winemac.so that ran: my Mac driver, jdrly/wine ${MYDRV_COMMIT:0:11} (sha256 $(shasum -a 256 "$COMP/macdrv/winemac.so" | cut -c1-12))|Its switches: WINE_MACDRV_SURFACE=copy,skip|" ]'
  # (my Mac driver's lines in wine.log, as on 0.1.x: two windows of Gw2-64.exe, the launcher's the
  # one with the most flushes)
  cp "$LOGS/wine.log" "$SANDBOX/wine.log.keep"
  printf '0124:trace:macsurface:macdrv_surface_flush hwnd 0x10062 1152x1024: 600 flushes, 400 unchanged\n0130:trace:macsurface:macdrv_surface_flush hwnd 0x20044 2560x1440: 600 flushes, 0 unchanged\n0124:trace:macsurface:macdrv_surface_flush hwnd 0x10062 1152x1024: 1200 flushes, 810 unchanged\n' >>"$LOGS/wine.log"
  out=$("$APP/Contents/Resources/session-report.sh" 2>&1)
  check "  the launcher's last macsurface line, from wine.log" \
    has <(echo "$out") "^Its last macsurface line, the window with the most flushes (the launcher): hwnd 0x10062 1152x1024: 1200 flushes, 810 unchanged$"
  mv -f "$SANDBOX/wine.log.keep" "$LOGS/wine.log"
else
  check "  and which winemac.so ran: the engine's own, no switches" \
    eval '[ "$(grep -A1 "^winemac.so that ran: " "$Z/session-report.txt" | tr "\n" "|")" = "winemac.so that ran: the engine'"'"'s own, athei/wine $ENGINE_WINE|Its switches: none|" ]'
fi
# (Native fullscreen, docs/adr/0032: the setting from session.env, my Mac driver's NATIVEFS lines
# from wine.log, as jdrly/wine 31029e1's nativefs_log writes them, on a 14-inch MacBook with
# MonitorBelowHousing: the Space's content is 949 of the display's 982 points, and the game asks for
# the monitor below the camera housing, 66 pixels down)
cp -p "$LOGS/session.env" "$SANDBOX/session.env.nf" && cp "$LOGS/wine.log" "$SANDBOX/wine.log.nf"
nf_report() { "$APP/Contents/Resources/session-report.sh" 2>&1 | awk '/^Native fullscreen/ { p = 1; print; next } p && /^  / { print; next } { p = 0 }' | tr '\n' '|'; }
check "  Native fullscreen off and no NATIVEFS line: no Native fullscreen lines" eval '[ -z "$(nf_report)" ]'
sed -i '' '/^SETTING_nativefs=/d' "$LOGS/session.env" && echo SETTING_nativefs=on >>"$LOGS/session.env"
check "  on, and the driver wrote no NATIVEFS: on line: a warning" \
  eval '[ "$(nf_report)" = "Native fullscreen: on, not confirmed by the Mac driver (no NATIVEFS: on line)|  warning: the setting was on, the driver never said NATIVEFS: on (the engine'"'"'s own winemac.so ran, or mine without the option?)|" ]'
cat >>"$LOGS/wine.log" <<'NF'
warn:nativefs:macdrv_nativefs_start NATIVEFS: on (variant=A separateSpaces=1 screens=1)
warn:nativefs:reconcile NATIVEFS: enter screen=1 frame=1512x982pt scale=2 safeTop=32 request=(0,66)-(3024,1964)
warn:nativefs:windowDidEnterFullScreen NATIVEFS: entered content=1512x949pt (3024x1898px) in 812 ms
warn:nativefs:windowWillExitFullScreen NATIVEFS: exit reason=user
warn:nativefs:windowDidExitFullScreen NATIVEFS: exited frame=(0,66)-(3024,1964) in 640 ms
warn:nativefs:windowWillEnterFullScreen NATIVEFS: enter screen=1 frame=1512x982pt scale=2 safeTop=32 request=(0,66)-(3024,1964) (by hand)
warn:nativefs:windowDidFailToEnterFullScreen NATIVEFS: enter failed (try 1/3)
warn:nativefs:reconcile NATIVEFS: enter screen=1 frame=1512x982pt scale=2 safeTop=32 request=(0,66)-(3024,1964)
warn:nativefs:windowDidEnterFullScreen NATIVEFS: entered content=1512x949pt (3024x1898px) in 790 ms
warn:nativefs:reconcile NATIVEFS: fight
warn:nativefs:doOrderOut NATIVEFS: exit reason=hidden
warn:nativefs:reconcile NATIVEFS: enter screen=1 frame=1512x982pt scale=2 safeTop=32 request=(0,66)-(3024,1964)
NF
check "  with its lines: confirmed, entries, exits by reason, failures, the longest transition, and the open enter and the fight as warnings" \
  eval '[ "$(nf_report)" = "Native fullscreen: on, my Mac driver read it (NATIVEFS: on)|  entries: 2 entered, 4 started|  exits: 2 (user 1, hidden 1)|  failures: enter failed 1, fight 1|  longest transition: 812 ms (entering)|  warning: 1 enter without entered or enter failed; a fight over the window size|" ]'
mv -f "$SANDBOX/session.env.nf" "$LOGS/session.env" && mv -f "$SANDBOX/wine.log.nf" "$LOGS/wine.log"
# (compatdb.local's FEX_HOSTFEATURES is in the game's rule: a FEX switch the session ran)
check "  and which FEX ran: the engine's own, with compatdb.local's switch" \
  eval '[ "$(grep -A1 "^FEX that ran: " "$Z/session-report.txt" | tr "\n" "|")" = "FEX that ran: the engine'"'"'s own, athei/FEX $ENGINE_FEX|Its switches: FEX_HOSTFEATURES=disableavx|" ]'
check "  system-info names my KosmicKrisp in the app (or none) and the one in the engine" \
  eval 'has "$Z/system-info.txt" "^Versions: .* kosmickrisp $(kkb && echo "$MYKK_COMMIT" || echo none) " && has "$Z/system-info.txt" "^  KosmicKrisp libvulkan_kosmickrisp.dylib: [0-9a-f]\{12\}.* (the engine.s own [0-9a-f]\{12\}, this app.s " && grep -q "^kosmickrisp " "$Z/VERSIONS"'
check "  Collect Logs names my mmdevapi.dll in the app (or none), the one in the engine, and the one that ran in session.env" \
  eval 'has "$Z/system-info.txt" "^Versions: .* mmdevapi $(mmb && echo "$MYMM_COMMIT" || echo none) " && has "$Z/system-info.txt" "^  mmdevapi mmdevapi.dll: $(mmb && echo "mine ${MYMM_COMMIT:0:12}" || echo "engine $ENGINE_WINE"), [0-9a-f]\{12\}.* (the engine.s own [0-9a-f]\{12\}, this app.s " && grep -q "^mmdevapi " "$Z/VERSIONS" && has "$Z/logs/session.env" "^LIB_mmdevapi=mmdevapi.dll $(mmb && echo "mine $MYMM_COMMIT" || echo "engine $ENGINE_WINE") "'
check "  system-info names my FEX build in the app (or none) and FEX's files in the engine" \
  eval 'has "$Z/system-info.txt" "^Versions: .* fex $(fexb && echo "$MYFEX_COMMIT" || echo none) " && has "$Z/system-info.txt" "^  FEX xtajit64.dll: ${GW2_ON_MAC_ENGINE_FEX_DLL_SHA256:0:12} (the engine.s own " && [ -f "$Z/VERSIONS" ] && grep -q "^fex " "$Z/VERSIONS"'
cp "$LOGS/session.env" "$SANDBOX/session.env.keep"
sed -i '' -e 's/^RULE=exe=Gw2-64.exe;/&gcmouse=false;/' "$LOGS/session.env"
out=$("$APP/Contents/Resources/session-report.sh" 2>&1)
check "  a session with raw mouse-look off: the pointer's movement" has <(echo "$out") "^Mouse the game had: the pointer's movement, as Wine does it (gcmouse=false)$"
mv -f "$SANDBOX/session.env.keep" "$LOGS/session.env"
check "  the Steam account name is gone" sh -c "! grep -rq zz_acct_name '$Z'"
check "  the persona name is gone" sh -c "! grep -rqi 'Zz Persona Q' '$Z'"
check "  the Steam ID is gone" sh -c "! grep -rqE '7656119[0-9]{10}|U:1:39734314' '$Z'"
check "  the e-mail address is gone" sh -c "! grep -rq zz.person@example.com '$Z'"
check "  the crash log's machine and address are gone" sh -c "! grep -rqE 'ZZ-MACHINE|192\.168\.77\.5' '$Z'"
check "  the token value is gone" sh -c "! grep -rq abcDEF123secret '$Z'"
check "  the home folder is gone" sh -c "! grep -rqF '$HOME/' '$Z'"
check "  never Local.dat or Steam's config" sh -c "! find '$Z' -name Local.dat -o -name loginusers.vdf | grep -q ."
check "  the crash log kept its exception" has "$Z/game-logs/ArenaNet.log" "Exception: c0000005"
check "  arcdps.log in game-logs/arcdps, redacted: Z:~\\, no home folder or user name" \
  eval 'has "$Z/game-logs/arcdps/arcdps.log" "info: build" && grep -qF "Z:~\\Library\\" "$Z/game-logs/arcdps/arcdps.log" && no_home "$Z/game-logs/arcdps/arcdps.log"'
check "  addon-files.txt lists d3d11.dll and the files under addons/arcdps with sizes, redacted" \
  eval 'f="$Z/game-logs/addon-files.txt"; grep -qE "^[0-9-]+ [0-9:]+ $(wc -c <"$GD/d3d11.dll" | tr -d " ") d3d11.dll\$" "$f" && grep -qE " addons/arcdps/arcdps_lastcrash.log\$" "$f" && grep -qE " 0 addons/arcdps/logs/USER-boss.zevtc\$" "$f" && grep -qE " 0 addons/arcdps/logs/USER_boss.zevtc\$" "$f" && ! grep -qi "$(id -un)_boss" "$f" && ! grep -q " dxgi.dll\$" "$f" && no_home "$f"'
check "  system-info names the d3d11.dll addon: arcdps" has "$Z/system-info.txt" "d3d11.dll addon: arcdps"
check "  system-info: ReShade off, arcdps in as d3d11.dll" grep -qxF "ReShade: off; arcdps on as d3d11.dll" "$Z/system-info.txt"
check "  the session report: ReShade and arcdps off as the session started, no compiler" \
  eval 'grep -qxF "ReShade at the start: off; arcdps off" "$Z/session-report.txt" && grep -qxF "  d3dcompiler_47.dll next to Gw2-64.exe: none" "$Z/session-report.txt"'
check "  arcdps's crash log, with the game's assertion and the bottle user's folder as USER" \
  eval 'has "$Z/game-logs/arcdps/arcdps_lastcrash.log" "error: intercepted gw2 assertion \"frameId\"" && has "$Z/game-logs/arcdps/arcdps_lastcrash.log" "C:.users.USER.AppData.Local.Temp" && ! has "$Z/game-logs/arcdps/arcdps_lastcrash.log" "users.$BUSER.AppData"'
check "  arcdps.log, the GW2 account name gone" eval '[ -f "$Z/game-logs/arcdps/arcdps.log" ] && ! grep -rq "Arc Acct" "$Z"'
cat >"$SANDBOX/tokens.want" <<'EOF'
#665 Authorization: Bearer REDACTED
#665 Bearer REDACTED
#665 {"Authorization":"Bearer REDACTED","url":"https:\/\/a.example\/v2?key=REDACTED"}
#665 token: REDACTED REDACTED REDACTED
#665 Bearer REDACTED REDACTED Bearer REDACTED : REDACTED
#665 Bearer REDACTED REDACTED
#665 Bearer REDACTED REDACTED"REDACTED"
#665 {"token_type":"Bearer","access_token":"REDACTED"}
#665 git TOKEN TOKEN TOKEN TOKEN TOKEN TOKEN end
#665 GET https://a.example/v2?key=REDACTED&lang=en
#665 GET /v2?lang=en&key=REDACTED
#665 GET /v2?key=REDACTED
#665 GET /v2?key=&Access_Token=REDACTED&lang=en
#665 GET /v2?Access_Token=REDACTED
#665 the standard bearer, keyframe=7 monkey=8 highs
EOF
check "  arcdps.log: Bearer, GitHub and URL tokens redacted, the rest of their lines kept" \
  diff "$SANDBOX/tokens.want" <(grep '^#665' "$Z/game-logs/arcdps/arcdps.log")
check "  wine.log: a Bearer token redacted" grep -qxF "Authorization: Bearer REDACTED" "$Z/logs/wine.log"
check "  none of the tokens anywhere in the zip, and no text file left out for one" \
  eval '! grep -rqi leak665 "$Z" && ! grep "^  " "$Z/left-out.txt" | grep -qv "^  crash-dumps/"'
check "  nothing of addons/Taimi or addons/arcdps/Taimi, not even a name" \
  eval '[ -s "$Z/game-logs/addon-files.txt" ] && ! grep -rqi taimi "$Z" && [ -z "$(find "$Z" -iname "*taimi*" -o -name boot.json)" ]'
rm -f "$SANDBOX/tokens.want"
check "  the session report's crash line, from arcdps's crash log" \
  has "$Z/session-report.txt" '^The last session ended in a crash: arcdps intercepted gw2 assertion "frameId", file "D:.Perforce.Live.NAEU.v2.Code.Gw2.Engine.Frame.FrApi.cpp", line 2289 (arcdps_lastcrash.log, 2026-11-13 13:42:39.573)$'
check "  Steam's assert dump byte for byte, the game folder's and the game's AppData folder's" \
  eval 'same "$STEAM/dumps/assert_steam.exe_20261113132231_1.dmp" "$Z/crash-dumps/steam/assert_steam.exe_20261113132231_1.dmp" && same "$GD/Crash.dmp" "$Z/crash-dumps/game/Crash.dmp" && same "$GW2A/Crash.dmp" "$Z/crash-dumps/appdata/Crash.dmp"'
check "  not the older dump, nor a .dmp outside the dump folders or the bottle" \
  eval '[ -z "$(find "$Z" \( -name "assert_gameoverlayui64*" -o -name decoy.dmp -o -name Gw2-64.exe.dmp \))" ]'
check "  the dump over 5 MB left out, and system-info says so" \
  eval '[ ! -e "$Z/crash-dumps/steam/assert_large.dmp" ] && has "$Z/system-info.txt" "^  left out: assert_large.dmp (6000 KB, too large)$"'
for f in userpath persona marker account; do
  check "  the dump with $f left out by the leak check" \
    eval '[ ! -e "$Z/crash-dumps/steam/assert_$f.dmp" ] && has "$Z/left-out.txt" "crash-dumps/steam/assert_$f.dmp"'
done
check "  the game's crash report, by this app's coalition, the home folder ~ (as \\/ and as \\\\)" \
  eval 'f="$Z/crash-reports/Gw2-64.exe-2026-11-19-192219.ips"; grep -qF "\"path\" : \"~\\/Library\\/x.dylib\"" "$f" && grep -qF "\"path\" : \"~\\/Library\\/y.dylib\"" "$f" && grep -qF "\"Z:~\\\\Library\\\\a\", \"Z:~\\\\Library\\\\b\"" "$f" && ! grep -qiF -e "$(jsonp "$H")" -e "$(jsonp "$HOME")" -e "$(jsonw "$H")" -e "$(jsonw "$HOME")" -e "\\/Users\\/$(id -un)\\/" -e "\\\\Users\\\\$(id -un)\\\\" "$f" && no_home "$f"'
check "  by their path in the engine's folder, with / and with \\/: the newest 10 of ours, and system-info names the 11th" \
  eval '[ -f "$Z/crash-reports/Mach9-2026-11-19-192219.ips" ] && grep -qF "\"procPath\" : \"~/Library/Application Support/$APP_FOLDER/engine/" "$Z/crash-reports/Mach9-2026-11-19-192219.ips" && [ -f "$Z/crash-reports/wine-2026-11-18-000008.ips" ] && [ ! -e "$Z/crash-reports/wine-2026-11-18-000000.ips" ] && [ "$(ls "$Z/crash-reports" | grep -v "^MTLCompilerService" | grep -c "\.ips$")" = 10 ] && has "$Z/system-info.txt" "^  left out: wine-2026-11-18-000000.ips (more than 10 of the game, Steam and Wine)$"'
check "  not another Wine's game or wine with the same names, nor an unrelated app, and system-info doesn't name them" \
  eval '[ ! -e "$Z/crash-reports/Gw2-64.exe-2026-11-19-192217.ips" ] && [ ! -e "$Z/crash-reports/wine-2026-11-19-192217.ips" ] && [ ! -e "$Z/crash-reports/Safari-2026-11-19-192219.ips" ] && ! grep -qE "192217|Safari" "$Z/system-info.txt"'
check "  the hang reports of this app's wine by the coalition in their header, and a .diag by its path in the engine's folder" \
  eval '[ "$(ls "$Z/crash-reports" | grep -c "^wine64-preloader_.*-19222[123]\.hang$")" = 3 ] && [ -f "$Z/crash-reports/Mach9_2026-11-19-192224.diag" ]'
check "  not another Wine's hang report of the same name, nor one of the whole Mac, with this app's wine among the processes sampled" \
  eval '[ ! -e "$Z/crash-reports/wine64-preloader_2026-11-19-192217.hang" ] && [ ! -e "$Z/crash-reports/wine_2026-11-19-192217.spin" ]'
check "  the shader compiler's report when it worked for this app, not when it worked for another Wine" \
  eval '[ -f "$Z/crash-reports/MTLCompilerService-2026-11-19-192219.ips" ] && [ ! -e "$Z/crash-reports/MTLCompilerService-2026-11-19-192217.ips" ]'
# (the crash line from session-report.sh itself: a hardware exception with its code, a crash log
# without an intercepted line, and one from before the session)
SR="$APP/Contents/Resources/session-report.sh"
cp "$ARC/arcdps_lastcrash.log" "$SANDBOX/lastcrash.keep"
printf '2026-11-13 13:42:39.573: error: intercepted crash from hardware exception in "Gw2-64.exe"\r\n\t---- exception ----\r\n\tcode: 0x00000000C0000005\r\n' >"$ARC/arcdps_lastcrash.log"
"$SR" >"$SANDBOX/report.txt" 2>&1
check "the session report's crash line for an exception: arcdps's line and the exception's code" \
  has "$SANDBOX/report.txt" '^The last session ended in a crash: arcdps intercepted crash from hardware exception in "Gw2-64.exe", code 0x00000000C0000005 (arcdps_lastcrash.log, 2026-11-13 13:42:39.573)$'
echo "arcdps" >"$ARC/arcdps_lastcrash.log"
"$SR" >"$SANDBOX/report.txt" 2>&1
check "  a crash log without such a line: the crash, and that" \
  has "$SANDBOX/report.txt" '^The last session ended in a crash: arcdps wrote arcdps_lastcrash.log at .*, with no assertion or exception line$'
touch -t 202501010000 "$ARC/arcdps_lastcrash.log"
"$SR" >"$SANDBOX/report.txt" 2>&1
check "  a crash log from before the session: no crash line" eval '[ -s "$SANDBOX/report.txt" ] && ! has "$SANDBOX/report.txt" "^The last session ended in a crash"'
mv -f "$SANDBOX/lastcrash.keep" "$ARC/arcdps_lastcrash.log"; rm -f "$SANDBOX/report.txt"
# A release build's Collect Logs (its Resources with an app.properties without channel=dev) takes
# them too; arcdps.log from 2025 stays out
RELC="$SANDBOX/res-collect"
mkdir -p "$RELC" "$SANDBOX/zip-release"
for f in "$APP/Contents/Resources"/*; do ln -s "$f" "$RELC/${f##*/}"; done
rm -f "$RELC/app.properties" && grep -v '^channel=' "$APP/Contents/Resources/app.properties" >"$RELC/app.properties"
touch -t 202501010000 "$ARC/arcdps.log"
zip=$("$RELC/collect-logs.sh" "$SANDBOX/zip-release" 2>>"$SANDBOX/collect.err" | tail -1)
rm -rf "$SANDBOX/unzipped-release" && mkdir -p "$SANDBOX/unzipped-release" && (cd "$SANDBOX/unzipped-release" && unzip -q "$zip")
Z="$SANDBOX/unzipped-release/$(basename "$zip" .zip)"
check "a release build's Collect Logs: arcdps's crash log, the crash line and the dumps; not the older arcdps.log" \
  eval '[ -f "$Z/game-logs/arcdps/arcdps_lastcrash.log" ] && [ ! -e "$Z/game-logs/arcdps/arcdps.log" ] && has "$Z/session-report.txt" "^The last session ended in a crash: arcdps intercepted gw2 assertion" && [ -f "$Z/crash-dumps/steam/assert_steam.exe_20261113132231_1.dmp" ] && [ -f "$Z/crash-dumps/game/Crash.dmp" ]'
# A game folder whose path goes through a link out of the bottle (as a Steam library on another
# drive does): neither its dumps nor arcdps's logs are read, and the report has no crash line
cp "$AD/state" "$SANDBOX/state.keep"
mkdir -p "$SANDBOX/outside/Guild Wars 2/addons/arcdps" && ln -s "$SANDBOX/outside" "$BOTTLE/drive_c/library"
cp "$ARC/arcdps_lastcrash.log" "$SANDBOX/outside/Guild Wars 2/addons/arcdps/" && printf 'MDMP\0outside\0' >"$SANDBOX/outside/Guild Wars 2/Crash.dmp"
sed -i '' "s|^game_dir=.*|game_dir=$BOTTLE/drive_c/library/Guild Wars 2|" "$AD/state"
zip=$("$APP/Contents/Resources/collect-logs.sh" "$SANDBOX/zip-outside" 2>>"$SANDBOX/collect.err" | tail -1)
rm -rf "$SANDBOX/unzipped-outside" && mkdir -p "$SANDBOX/unzipped-outside" && (cd "$SANDBOX/unzipped-outside" && unzip -q "$zip")
Z="$SANDBOX/unzipped-outside/$(basename "$zip" .zip)"
check "a game folder through a link out of the bottle: none of its dumps or arcdps's logs, no crash line" \
  eval '[ ! -e "$Z/crash-dumps/game" ] && [ ! -e "$Z/game-logs/arcdps" ] && [ -f "$Z/session-report.txt" ] && ! has "$Z/session-report.txt" "ended in a crash"'
mv -f "$SANDBOX/state.keep" "$AD/state"
mv -f "$SANDBOX/loginusers.keep" "$STEAM/config/loginusers.vdf"
rm -rf "$GD/addons" "$GD/d3d11.dll" "$AD/compatdb.local" "$STEAM/dumps" "$GD/Crash.dmp" "$GW2A/Crash.dmp" "$RELC" \
  "$BOTTLE/drive_c/library" "$SANDBOX/outside" \
  "$H/decoy.dmp" "$BOTTLE/drive_c/decoy.dmp" "$H/Library/Logs/DiagnosticReports/Gw2-64.exe.dmp" \
  "$DR"/*.ips "$DR"/*.hang "$DR"/*.diag "$DR"/*.spin
# (a dump for each kind of token, two beginning like redact's marker, one in UTF-16, and one without)
mkdir -p "$STEAM/dumps"
for f in bearer:'Authorization: Bearer REDACTEDleak665' ghp:ghp_leak665 pat:github_pat_leak665 key:'/v2?key=REDACTEDleak665' access:'/v2?a=1&access_token=leak665'; do
  printf 'MDMP\0\0\0\0%s\0' "${f#*:}" >"$STEAM/dumps/token_${f%%:*}.dmp"
done
{ printf 'MDMP\0\0\0'; printf 'Bearer leak665' | iconv -f ASCII -t UTF-16LE; } >"$STEAM/dumps/token_utf16.dmp"
printf 'MDMP\0\0\0\0forbearer, keyframe=7 a?monkey=8\0' >"$STEAM/dumps/token_none.dmp"
collect
for f in bearer ghp pat key access utf16; do
  check "the dump with a token ($f) left out by the leak check" \
    eval '[ ! -e "$Z/crash-dumps/steam/token_$f.dmp" ] && has "$Z/left-out.txt" "crash-dumps/steam/token_$f.dmp"'
done
check "  not the dump without one, and no token in the zip" \
  eval 'same "$STEAM/dumps/token_none.dmp" "$Z/crash-dumps/steam/token_none.dmp" && ! grep -rqia leak665 "$Z"'
rm -rf "$STEAM/dumps"
check "no ReShade folder and nothing in the game folder: Collect Logs works and says ReShade is off" \
  eval '[ ! -e "$AD/ReShade" ] && [ -f "$Z/system-info.txt" ] && grep -qxF "ReShade: off; arcdps off" "$Z/system-info.txt" && grep -qxF "  ReShade folder: none" "$Z/system-info.txt" && [ ! -e "$Z/reshade" ] && [ ! -e "$Z/game-logs/addon-files.txt" ]'

