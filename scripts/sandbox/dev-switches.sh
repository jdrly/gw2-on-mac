# shellcheck shell=bash disable=SC2034,SC2154
# A development build's switches. Slice dev-switches, group rest.

section "A development build's switches (dev-switches.conf)"
# Two copies of the app's Resources, each entry a link to the app's, but gw2om.sh (a copy: its
# folder is what it reads as the app's) and app.properties: DEVR's says channel=dev, a development
# build; RELR's has no channel line, a release. A root of their own: DROOT for a development
# build's fresh install, RROOT for a release's install, which the development build then updates.
res_copy() { # <dir> [<channel line>]
  local f
  mkdir -p "$1"
  for f in "$APP/Contents/Resources"/*; do ln -s "$f" "$1/${f##*/}"; done
  rm -f "$1/gw2om.sh" "$1/app.properties"
  cp "$APP/Contents/Resources/gw2om.sh" "$1/gw2om.sh"
  { grep -v '^channel=' "$APP/Contents/Resources/app.properties"; [ -z "${2:-}" ] || echo "$2"; } >"$1/app.properties"
}
DEVR="$SANDBOX/res-dev" RELR="$SANDBOX/res-release" DROOT="$SANDBOX/devroot" RROOT="$SANDBOX/relroot"
res_copy "$DEVR" channel=dev
res_copy "$RELR"
dg() { GW2OM="$DEVR/gw2om.sh" GW2_ON_MAC_ROOT="$DROOT" GW2_ON_MAC_DEV_SWITCHES='' "$G" "$@"; }
rg() { GW2OM="$RELR/gw2om.sh" GW2_ON_MAC_ROOT="$RROOT" GW2_ON_MAC_DEV_SWITCHES='' "$G" "$@"; }
dgr() { GW2OM="$DEVR/gw2om.sh" GW2_ON_MAC_ROOT="$RROOT" GW2_ON_MAC_DEV_SWITCHES='' "$G" "$@"; }
DAD="$DROOT/home/Library/Application Support/$APP_FOLDER" DLOGS="$DROOT/home/Library/Logs/$APP_FOLDER"
RAD="$RROOT/home/Library/Application Support/$APP_FOLDER"
DEVF="$DAD/dev-switches.conf" RDEVF="$RAD/dev-switches.conf"
# The table's rows, "<piece> <NAME=value>", and its version, read from gw2om.sh: the newest of its
# rows and of the rows taken out of it (DEV_GONE)
DEVTABLE=$(sed -n '/^DEV_SWITCHES="$/,/^"$/p' "$APP/Contents/Resources/gw2om.sh" | awk 'NF > 4 { print $2, $5 }')
DEVVER=$(sed -n -e '/^DEV_SWITCHES="$/,/^"$/p' -e '/^DEV_GONE="$/,/^"$/p' "$APP/Contents/Resources/gw2om.sh" | awk 'NF > 3 && $1 > v { v = $1 } END { print v + 0 }')
# Version 8's rows of DEV_GONE, as dev_update names them after "out of the list:"
GONE8="DXMT_PRESENT_QUEUE=pace DXMT_PSO_ARCHIVE=1 DXMT_PSO_GENERATIONS=1"
# Version 9's rows of DEV_GONE
GONE9="DXMT_MTL4_DEVICE_RESIDENCY=1 DXMT_MTL4_TIMESTAMP_REUSE=1 DXMT_MTL4_ALLOCATOR_POOL=1"
# Version 10's row of DEV_GONE
GONE10="DXMT_MTL4_SHOWN_WAIT=write"
# Version 11's rows of DEV_GONE
GONE11="FEX_DISPATCHERL1LOOKUP=1 FEX_ENTRYHEADERLOOKUP=1"
# Version 13's row of DEV_GONE: WINE_HEAT_SPIN's line before it took a new value (#368)
GONE13="WINE_HEAT_SPIN=lock=20:game,event=30:game,sem=5:game"
# Version 14's row of DEV_GONE: version 13's WINE_HEAT_SPIN line, whose spin the job workers stay out of (#370)
GONE14="WINE_HEAT_SPIN=lock=20:game+halfworkers,event=30:game"
# Version 16's rows of DEV_GONE: the two lines the game's rule has in every build now (#379)
GONE16="DXMT_MTL4_PRESENT_FENCES=1 FEX_INITIALCODEBUFFERMB=128"
# Version 15's rows of DEV_GONE: the topics my forks drop on 2026-11-27 (#373)
GONE15="WINE_MACDRV_VIEW=changes WINE_MACDRV_CLIP=changes WINE_MACDRV_CALL=quiet WINE_MACDRV_DRAIN=fionread WINE_WIN32U_SETCURSOR=shm WINE_WIN32U_PEEK_YIELD=off DXMT_PRESENTER_FREE=1 FEX_ENTRYCOMPILELOCK=1 FEX_LEA32BITADDS=1 FEX_SIGNEXTENDINGLOADS=1"
# Version 18's row of DEV_GONE: version 17's DXMT_PSO_TABLE, which my DXMT fork drops (jdrly/dxmt#370)
GONE18="DXMT_PSO_TABLE=1"
# Version 23's rows of DEV_GONE: the lines of versions 19 to 22, which the game's rule has in every
# build now (#415)
GONE23="FEX_GUESTADDRESSLITERALS=1 FEX_EXITFPCRCHECK=afp FEX_FOLDBRANCHPASTMARKERS=1 FEX_SKIPRETURNSITESUSPENDCHECK=1 FEX_ABIFLAGS=both GW2_UI_SCALE_IMPORTS=1 FEX_LOOKUPCACHEUNMARKFIRST=1 FEX_EXITDOORBELLFROMFRAME=1 FEX_INLINECALLS=256"
# Version 24's rows of DEV_GONE: the other twelve lines I played on 0.2.2-dev.8, which the game's
# rule has in every build now too (#418)
GONE24="FEX_HARDWARETSOSYSCALLS=keep FEX_DYNAMICL1CACHE=0 DXMT_WARM_JOBS=2 DXMT_SKIP_SAME_SRV=1 DXMT_COMPILE_DEMAND=1 FEX_HOSTFEATURES=disableavx DXMT_RENAME_TRIM=600 DXMT_PRESENT_SKIP_NIL=1 DXMT_DRAIN_SPLITS=1 DXMT_REFRESH_REQUERY=1 DXMT_STEADY_SLEEP=1 FEX_RETURNLOOKUPOUTOFLINE=1"
# Version 27's row of DEV_GONE: WINE_HEAT_GAME_PRIO=1 (#453), dropped in #473
GONE27="WINE_HEAT_GAME_PRIO=1"
# Version 29's rows of DEV_GONE: the eleven 0.2.3-dev.8 switches promoted into the game's rule in
# every build (#479, docs/adr/0039)
V25FEX="FEX_MEMCPYTAIL=1 FEX_BITTESTFOLD=1 FEX_COPYPROP=1 FEX_INLINERETELIDE=1 FEX_INDIRECTCALLCACHE=1 FEX_SUSPENDWITHOUTPOLL=1"
V25ADDON="GW2_UI_SCALE_BARGE_CS=1 GW2_UI_SCALE_FAST_QPC=1"
V25FEXN="$(printf '%s ' $V25FEX | sed 's/=[^ ]*//g')"
V26WINE="WINE_HEAT_APFLG=1"
V26FEX="FEX_HOSTFEATURES=enableapflg"
V28DXMT="DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1"
GONE29="$V25FEX $V25ADDON $V26WINE $V26FEX $V28DXMT"
# Version 33's row of DEV_GONE: the queue probe (#551), whose place the lock-free pool takes (#555)
GONE33="GW2_UI_SCALE_QUEUE_PROBE=1"
# Of versions 23's and 24's, my FEX's that the game's rule has right after FEX_INITIALCODEBUFFERMB=128
# in this order while my FEX's record names them (gw2om.sh's FEX_DEFAULTS), all but FEX_INLINECALLS,
# which needs the game build's call-site list. RULEFEXT has FEX_DYNAMICL1CACHE=0 in its place too:
# upstream's option, which my FEX's record doesn't name, in whenever my FEX is in place.
RULEFEX="FEX_HARDWARETSOSYSCALLS=keep FEX_HOSTFEATURES=disableavx FEX_RETURNLOOKUPOUTOFLINE=1 FEX_GUESTADDRESSLITERALS=1 FEX_EXITFPCRCHECK=afp FEX_FOLDBRANCHPASTMARKERS=1 FEX_SKIPRETURNSITESUSPENDCHECK=1 FEX_ABIFLAGS=both FEX_LOOKUPCACHEUNMARKFIRST=1 FEX_EXITDOORBELLFROMFRAME=1"
RULEFEXT=";env=FEX_INITIALCODEBUFFERMB=128$(printf ';env=%s' $RULEFEX | sed 's/;env=FEX_HOSTFEATURES=/;env=FEX_DYNAMICL1CACHE=0&/')"
# RULEFEXN: the variables of RULEFEX (keeping FEX_HOSTFEATURES=disableavx as real VERSION writes
# it), FEX_INLINECALLS and FEX_INLINECALLSITES, for a record that names them
RULEFEXN="$(printf '%s ' $RULEFEX | sed 's/=[^ ]*//g; s/FEX_HOSTFEATURES /FEX_HOSTFEATURES=disableavx /')FEX_INLINECALLS FEX_INLINECALLSITES"
# The rule's own DXMT entries of version 24 in their order (gw2om.sh's DXMT_DEFAULTS), and those the
# app's DXMT tree names (DXNAMES, below)
RULEDX="DXMT_WARM_JOBS=2 DXMT_SKIP_SAME_SRV=1 DXMT_COMPILE_DEMAND=1 DXMT_RENAME_TRIM=600 DXMT_PRESENT_SKIP_NIL=1 DXMT_DRAIN_SPLITS=1 DXMT_REFRESH_REQUERY=1 DXMT_STEADY_SLEEP=1"
# The call-site list for FEX_INLINECALLS the app ships for the game build of 2026-11-24 (#408): the
# repository's, one hex offset a line within that Gw2-64.exe's SizeOfImage (0x2c52000)
SHIPPED="$APP/Contents/Resources/callsites/67ebca2776db344d0ca3ea30f94f2c2f8ad3d202a9a52b1a24b56183bc12221e.txt"
# (a function, not an eval: bash 3.2 splits an escaped quote inside "$(...)" of an eval's string)
shipped_ok() {
  same "$SHIPPED" "$ROOT/src/callsites/${SHIPPED##*/}" && [ "$(grep -c . "$SHIPPED")" = 1232 ] && ! grep -qvE '^[0-9a-f]{1,7}$' "$SHIPPED" &&
    ! awk 'length($0) == 7 && $0 >= "2c52000" { f = 1 } END { exit !f }' "$SHIPPED"
}
check "the app carries the call-site list of the game build of 2026-11-24: 1,232 hex offsets, each inside the image, as in src/callsites" shipped_ok
# The call-site patterns made from that list (#416): 1,189 of its 1,232 sites, as in src/callsites.
# The other 43 are in functions the exe has several copies of, which no pattern tells apart.
PATTERNS="${SHIPPED%.txt}.patterns"
check "  and the patterns that find 1,189 of its sites in another game build, as in src/callsites" \
  eval 'same "$PATTERNS" "$ROOT/src/callsites/${PATTERNS##*/}" && [ "$(head -1 "$PATTERNS" | cut -d" " -f1-4)" = "# 1189 of 1232" ] && [ "$(grep -vc "^#" "$PATTERNS")" = 1189 ]'
CSH="$APP/Contents/Resources/helpers/callsites"
check "helpers/callsites is bundled and signed" eval '[ -x "$CSH" ] && codesign --verify "$CSH" 2>/dev/null'
dxmt_scan_matches() {
  local d=$1
  find "$d" -type f -name '*.dll' -exec cat {} + 2>/dev/null | LC_ALL=C tr -cs 'A-Z0-9_' '\n' |
    LC_ALL=C grep -x 'DXMT_[A-Z0-9_]*' | LC_ALL=C sort -u >"$SANDBOX/names.expected"
  "$CSH" dxmt-names "$d" | cmp - "$SANDBOX/names.expected"
}
check "DXMT names match the byte filter on the app's DLLs" dxmt_scan_matches "$COMP/dxmt/aarch64-windows"
mkdir -p "$SANDBOX/names/sub dir"
{ head -c 65534 /dev/zero; printf 'DXMT_B\0XDXMT_BAD\0DXMT_\377DXMT_A9_AxDXMT_B\0DXMT_END'; } >"$SANDBOX/names/a.dll"
printf '9\0DXMT_Z\0DXMT_B\0DXMT_' >"$SANDBOX/names/sub dir/b.dll"
printf 'DXMT_SKIP' >"$SANDBOX/names/c.DLL"
check "DXMT names across buffers and DLLs, with duplicates and embedded names" dxmt_scan_matches "$SANDBOX/names"
# Two builds of a stand-in game for the scan: an x86-64 PE with a .text of small functions and the
# .pdata that names the callers. Build a: callees F1 to F3, then callers C1 to C5. C1 to C4 each
# call one (the list's four sites); C5 is C4's copy but for its RIP-relative operand, so C4's site
# has no unique pattern. Build b: a function more before the callers moves them by 0x30, which
# changes each call's rel32 and each RIP-relative disp32, and C3 keeps its argument in rsi, not rbx,
# in the instruction before its call. Build c: build b with no .pdata entry for C1.
hx32() { printf '%02x%02x%02x%02x' $(($1 & 255)) $((($1 >> 8) & 255)) $((($1 >> 16) & 255)) $((($1 >> 24) & 255)); }
pad_to() { local h=$1; while [ ${#h} -lt $(($2 * 2)) ]; do h="${h}cc"; done; printf '%s' "$h"; }  # <hex> <bytes>: int3 up to there
hexbin() { printf "$(printf '%s' "$1" | sed 's/../\\x&/g')"; }
synth_game() { # <out> <shift> <C3's mov rbx, rcx or mov rsi, rcx> [nopdata1]
  local s=$2 t c1 c2 c3 c4 c5 pd="" b
  c1=$((64 + s)) c2=$((128 + s)) c3=$((192 + s)) c4=$((256 + s)) c5=$((320 + s))
  t=$(pad_to 8b4108c3 16)488d4110c3; t=$(pad_to "$t" 32)8b4118c3
  [ "$s" = 0 ] || t=$(pad_to "$t" 64)31c0c3
  t=$(pad_to "$t" $c1)4883ec28488b0d$(hx32 $((0x1234 + s)))e8$(hx32 $((0 - c1 - 16)))8905$(hx32 $((0x2345 + s)))4883c428c3
  t=$(pad_to "$t" $c2)4883ec38488d0d$(hx32 $((0x3456 + s)))e8$(hx32 $((16 - c2 - 16)))488905$(hx32 $((0x4567 + s)))4883c438c3
  t=$(pad_to "$t" $c3)534883ec20${3}e8$(hx32 $((0 - c3 - 13)))01d84883c4205bc3
  t=$(pad_to "$t" $c4)4883ec28488b0d$(hx32 $((0x5678 + s)))e8$(hx32 $((32 - c4 - 16)))4883c428c3
  t=$(pad_to "$t" $c5)4883ec28488b0d$(hx32 $((0x6789 + s)))e8$(hx32 $((32 - c5 - 16)))4883c428c3
  for b in "$c1 27" "$c2 28" "$c3 21" "$c4 21" "$c5 21"; do [ "${4:-}$b" != "nopdata1$c1 27" ] || continue; pd="$pd$(hx32 $((4096 + ${b% *})))$(hx32 $((4096 + ${b% *} + ${b#* })))00000000"; done
  {
    printf 'MZ'; head -c 58 /dev/zero; le32w 64
    printf 'PE\0\0'; le16w 34404; le16w 2; head -c 12 /dev/zero; le16w 240; le16w 34
    le16w 523; head -c 54 /dev/zero; le32w 12288; le32w 1024; head -c 44 /dev/zero; le32w 16
    head -c 24 /dev/zero; le32w 8192; le32w $((${#pd} / 2)); head -c 96 /dev/zero
    printf '.text\0\0\0'; le32w 512; le32w 4096; le32w 512; le32w 1024; head -c 12 /dev/zero; le32w 1610612768
    printf '.pdata\0\0'; le32w 512; le32w 8192; le32w 512; le32w 1536; head -c 12 /dev/zero; le32w 1073741888
    head -c 616 /dev/zero
    hexbin "$(pad_to "$t" 512)"; hexbin "$pd"; head -c $((512 - ${#pd} / 2)) /dev/zero
  } >"$1"
}
CS="$SANDBOX/callsites"
mkdir -p "$CS"
synth_game "$CS/a.exe" 0 4889cb; synth_game "$CS/b.exe" 48 4889ce; synth_game "$CS/c.exe" 48 4889ce nopdata1
# (the sites as the list names them: each call's return address; 1044 is no call's)
printf '%s\n' 1050 1090 10cd 1110 >"$CS/a.txt"
"$CSH" make "$CS/a.exe" "$CS/a.txt" >"$CS/a.patterns" 2>"$CS/make.err"; rc=$?
check "the scan's make: patterns for build a's sites, refusing C4's, whose function has a copy, and saying so" \
  eval '[ "$rc" = 0 ] && [ "$(head -1 "$CS/a.patterns" | cut -d" " -f1-4)" = "# 3 of 4" ] && [ "$(grep -vc "^#" "$CS/a.patterns")" = 3 ] && grep -qx "callsites: site 1110: no unique pattern within its function" "$CS/make.err"'
check "  and refusing an offset with no direct call before it" \
  eval 'printf "1044\n1050\n" >"$CS/n.txt" && "$CSH" make "$CS/a.exe" "$CS/n.txt" 2>&1 >/dev/null | grep -qx "callsites: site 1044: no direct call before it"'
check "  the patterns hold no unmasked rel32 or disp32: none of build a's operands" \
  eval '! grep -v "^#" "$CS/a.patterns" | grep -qE "$(hx32 $((0 - 64 - 16)))|$(hx32 0x1234)|$(hx32 0x2345)|$(hx32 0x3456)"'
check "  resolving in build a gives its list back without C4's site" \
  eval '[ "$("$CSH" resolve "$CS/a.exe" "$CS/a.patterns" "$CS/a.found")" = "3 4" ] && [ "$(cat "$CS/a.found")" = "$(printf "1050\n1090\n10cd")" ]'
check "  in build b: C1's and C2's sites where they moved to, 0x30 on, and not C3's, which changed" \
  eval '[ "$("$CSH" resolve "$CS/b.exe" "$CS/a.patterns" "$CS/b.found")" = "2 4" ] && [ "$(cat "$CS/b.found")" = "$(printf "1080\n10c0")" ]'
check "  in build c: not C1's, whose call no function of .pdata holds" \
  eval '[ "$("$CSH" resolve "$CS/c.exe" "$CS/a.patterns" "$CS/c.found")" = "1 4" ] && [ "$(cat "$CS/c.found")" = 10c0 ]'
check "  not a PE: exit 1" eval 'echo "stand-in game" >"$CS/x.exe" && { "$CSH" resolve "$CS/x.exe" "$CS/a.patterns" "$CS/x.found" >/dev/null 2>&1; [ $? = 1 ]; }'
# The components' records, narrowed: my ntdll.so names WINE_HEAT_SPIN, my winemac.so
# WINE_MACDRV_SURFACE alone, my FEX FEX_INITIALCODEBUFFERMB alone, which is the rule's own since
# version 16, so a FEX line of mine and the rule's other own FEX switches stay out but
# FEX_DYNAMICL1CACHE=0, which needs no name (the staged VERSIONs back at the end). My DXMT fork has no
# record: the names in its DLLs, read here with grep
DEVKEEP="$SANDBOX/dev-versions"
mkdir -p "$DEVKEEP"
dev_switches_line() { # <component> <names...>
  local k=$1
  shift
  [ -f "$COMP/$k/VERSION" ] || return 0
  [ -f "$DEVKEEP/$k" ] || cp "$COMP/$k/VERSION" "$DEVKEEP/$k"
  { grep -v '^switches:' "$DEVKEEP/$k"; echo "switches: $*"; } >"$COMP/$k/VERSION"
}
dev_switches_line ntdll WINE_HEAT_COUNT WINE_HEAT_EVPOOL WINE_HEAT_LOG WINE_HEAT_MSYNC_UNREG WINE_HEAT_SPIN WINE_HEAT_WAKE
dev_switches_line macdrv WINE_MACDRV_SURFACE
dev_switches_line fex FEX_INITIALCODEBUFFERMB
DXNAMES=$(find "$COMP/dxmt/aarch64-windows" -type f -name '*.dll' -exec grep -aoh 'DXMT_[A-Z0-9_]*' {} + 2>/dev/null | LC_ALL=C sort -u)
# dev_expect: the table's lines the game's rule should have with those records, in the table's order
dev_expect() {
  local piece e n nl=$'\n'
  printf '%s\n' "$DEVTABLE" | while read -r piece e; do
    n=${e%%=*}
    case "$piece" in
      # (my ntdll.so's narrowed record above names WINE_HEAT_SPIN, not version 26's WINE_HEAT_APFLG)
      wine) mine && [ "$n" = WINE_HEAT_SPIN ] || continue ;;
      fex) continue ;;
      dxmt) case "$nl$DXNAMES$nl" in *"$nl$n$nl"*) ;; *) continue ;; esac ;;
      # (the development build's bottle has no game, so no addon in a game folder)
      addon) continue ;;
    esac
    echo "$e"
  done
}
# game_tail, cef_tail: the end the game's rule and CefHost.exe's have for dev_expect's lines (before #442's bisect tail)
game_tail() { dev_expect | sed 's/^/;env=/' | tr -d '\n'; }
cef_tail() { dev_expect | sed 's/=.*/=/; s/^/;env=/' | tr -d '\n'; }
# OUTEX, OUTWHY: a line that stays out, and why: my FEX's narrowed record doesn't name it, or my FEX
# isn't in the engine. Since version 24 no row of the table is one, so the sandbox writes a file at
# version 0 with a FEX_HOSTFEATURES line of mine before the install, which counts as my FEX's
# (taken out again after the session report's checks)
OUTEX=FEX_HOSTFEATURES=enableafp
OUTCOMMENT="# my FEX (#118), unplayed: a line of mine the sandbox writes before the install"
if fexb; then OUTWHY="my FEX doesn't have it"; else OUTWHY="my FEX isn't in the engine"; fi
rows_on() { # <settings.conf>: the rows of a development build on, once (dev_version=2)
  local k
  for k in dev_version=2 debug=on jobwakes=on eventpool=on fastlocks=on warm=on metalfx=on rawmouse=on; do
    grep -qx "$k" "$1" || return 1
  done
}
ends_with() { case "$1" in *"$2") return 0 ;; esac; return 1; }
# no_bisect_tail: strip #442's optional trailing Metal 4 bisect entry (and Play mark) from a rule line
no_bisect_tail() { sed -E 's/;env=(DXMT_DEPENDENCY_COMPRESSION|DXMT_MTL4_SERIALIZE)=[^;]*(;env=DXMT_BISECT_PLAY=[0-9]*)?$//'; }
# comments_ok <file>: each switch line under a comment that names its piece and its issue and says
# played or unplayed
comments_ok() {
  awk '/^[A-Z]/ { n++; if (prev !~ /^# .* \(.*\), (played|unplayed): /) bad = 1 } { prev = $0 } END { exit bad || !n }' "$1"
}
# rule_dx <names>: the game's rule (dev-rules.txt) has the entries of RULEDX whose variable is among
# <names>, in that order right after each other, each unset for CefHost.exe, and none of the others;
# none is in status (dev-status.txt)
rule_dx() {
  local e want=""
  for e in $RULEDX; do
    case " $1 " in
      *" ${e%%=*} "*)
        want="$want;env=$e"
        sed -n 2p "$SANDBOX/dev-rules.txt" | grep -qE ";env=${e%%=*}=(;|\$)" || return 1 ;;
      *) ! grep -q "${e%%=*}" "$SANDBOX/dev-rules.txt" || return 1 ;;
    esac
    ! grep -q "^dev_switches=.*${e%%=*}" "$SANDBOX/dev-status.txt" || return 1
  done
  [ -z "$want" ] || sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qF "$want;" || sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qE "$want\$"
}

# (a FEX_HOSTFEATURES line of mine in the file before the install, see OUTEX)
mkdir -p "$DAD"
printf 'version=0\n\n%s\n%s\n' "$OUTCOMMENT" "$OUTEX" >"$DEVF"
: >"$STANDIN_LOG"
out=$(dg install steam 2>&1) && rc=0 || rc=$?
check "a development build's fresh install: dev-switches.conf, version= first, every switch of the table on, in its order, after my line" \
  eval '[ "$rc" = 0 ] && [ "$(head -1 "$DEVF")" = "version=$DEVVER" ] && [ "$(grep "^[A-Z]" "$DEVF" | grep -v "^version=")" = "$(printf "%s\n" "$OUTEX" "$DEVTABLE" | cut -d" " -f2)" ]'
check "  each under a comment that names its piece and its issue and says played or unplayed" comments_ok "$DEVF"
check "  the rows on, once: settings.conf at dev_version=2" rows_on "$DAD/settings.conf"
check "  and the install said both" eval 'grep -q "^Development build: the switch rows on, once: jobwakes=on " <<<"$out" && grep -q "^dev-switches.conf: version $DEVVER, switched on: " <<<"$out"'
# A release candidate, X.Y.Z-rc.N (docs/adr/0017), is a development build by another name.
# build.sh's bundle_version (read from build.sh) gives it a CFBundleVersion above every dev build
# of its version and below the release, a hotfix release X.Y.Z.W its own version, between X.Y.Z and
# the next version's dev builds, and refuses any other form. An app.properties with
# version=0.2.0-rc.1 and the dev channel, as build.sh writes it for one: status shows that version,
# and its switches are the development build's.
eval "$(sed -n '/^bundle_version() {/,/^}/p' "$ROOT/build.sh")"
rc_order() {
  [ "$(bundle_version 0.2.0-dev.23)" = 0.1.9999.1023 ] && [ "$(bundle_version 0.2.0-rc.1)" = 0.1.9999.2001 ] || return 1
  [ "$(printf '%s\n' 1.0.0 0.2.0 0.2.0-rc.1 1.0.0-rc.1 0.2.0-dev.999 0.1.9999 0.2.0-rc.999 0.1.9999-rc.1 0.2.0-dev.23 | while read -r v; do echo "$(bundle_version "$v") $v"; done |
    sort -t. -k1,1n -k2,2n -k3,3n -k4,4n | cut -d' ' -f2 | tr '\n' ' ')" = "0.1.9999-rc.1 0.1.9999 0.2.0-dev.23 0.2.0-dev.999 0.2.0-rc.1 0.2.0-rc.999 0.2.0 1.0.0-rc.1 1.0.0 " ] || return 1
  # (a hotfix: its own version, which Sparkle, comparing number by number, puts between)
  [ "$(for v in 0.2.3-dev.1 0.2.2.999 0.2.2.1 0.2.2; do bundle_version "$v"; done | sort -V | tr '\n' ' ')" = "0.2.2 0.2.2.1 0.2.2.999 0.2.2.1001 " ]
}
check "build.sh's versions: 0.2.0-rc.1 is 0.1.9999.2001, above every dev build of 0.2.0 and below 0.2.0, the hotfix 0.2.2.1 between 0.2.2 and 0.2.3's dev builds, and in order across the patch and major steps" rc_order
rc_refused() {
  local v
  for v in 0.2.0-rc 0.2.0-rc.01 0.2.0-rc.1000 0.2.0-beta.1 0.2.0-rc.1-dev.2 0.2.0-dev.rc.1 0.2-rc.1 0.1.08-rc.1 0.0.0-rc.1 0.10000.0-rc.1 0.2.10000-dev.1 10000.0.0-rc.1 \
    0.2.2.0 0.2.2.01 0.2.2.1000 0.2.2.1-rc.1 0.2.2.1-dev.1 0.2.2.1.1; do
    ! bundle_version "$v" >/dev/null 2>"$SANDBOX/bv.txt" && grep -qxF "Unsupported version $v (X.Y.Z, X.Y.Z-dev.N, X.Y.Z-rc.N or X.Y.Z.W, above 0.0.0, no leading zeros, X, Y and Z below 10000, N and W below 1000)" "$SANDBOX/bv.txt" || return 1
  done
}
check "  and refuses a malformed one (0.2.0-rc, rc.01, rc.1000, beta.1, rc.1-dev.2, dev.rc.1, 0.2-rc.1, 0.1.08-rc.1, 0.0.0-rc.1, 0.10000.0-rc.1, 0.2.10000-dev.1, 10000.0.0-rc.1, 0.2.2.0, 0.2.2.01, 0.2.2.1000, a hotfix's rc or dev build, 0.2.2.1.1), saying which forms it takes" rc_refused
RCR="$SANDBOX/res-rc"
res_copy "$RCR" channel=dev
sed -i '' 's/^version=.*/version=0.2.0-rc.1/' "$RCR/app.properties"
GW2OM="$RCR/gw2om.sh" GW2_ON_MAC_ROOT="$DROOT" GW2_ON_MAC_DEV_SWITCHES='' "$G" status >"$SANDBOX/rc-status.txt" 2>&1
check "  a release candidate's install (version=0.2.0-rc.1, channel=dev): status shows 0.2.0-rc.1, and the switches in the rule are a development build's" \
  eval 'grep -qx version=0.2.0-rc.1 "$SANDBOX/rc-status.txt" && [ "$(sed -n "s/^dev_switches=//p" "$SANDBOX/rc-status.txt")" = "$(dev_expect | tr "\n" " " | sed "s/ \$//")" ]'
if mine; then
  check "  Faster locks greyed while the file's WINE_HEAT_SPIN line sets it, set refused" \
    eval '[ "$(dg settings | sed -n "s/^fastlocks_state=//p")" = "off:Set in dev-switches.conf (WINE_HEAT_SPIN). Take its line out there to use this row." ] && ! dg set fastlocks off >/dev/null 2>&1'
  sed -i '' 's/^WINE_HEAT_SPIN=/#WINE_HEAT_SPIN=/' "$DEVF"
  check "  that line commented out: the row works again" eval '[ "$(dg settings | sed -n "s/^fastlocks_state=//p")" = ok ]'
  # (an off I set after the rows went on, in a file from before SETTINGS_RESETS' version 3: a
  # choice, so no reset to the new default)
  cp "$DAD/settings.conf" "$SANDBOX/dsettings.keep"
  sed -i '' -e 's/^settings_version=.*/settings_version=2/' -e 's/^fastlocks=.*/fastlocks=off/' "$DAD/settings.conf"
  check "  fastlocks=off at settings_version 2 with dev_version=2: stays off, the spin out of the rule" \
    eval 'grep -qx dev_version=2 "$DAD/settings.conf" && [ "$(dg settings | sed -n "s/^fastlocks=//p")" = off ] && ! dg rules | grep -q WINE_HEAT_SPIN'
  cp "$SANDBOX/dsettings.keep" "$DAD/settings.conf"
  sed -i '' 's/^#WINE_HEAT_SPIN=/WINE_HEAT_SPIN=/' "$DEVF"
fi
if fexb; then
  check "  my FEX in the engine (fex=mine)" eval '[ "$(dg status | sed -n "s/^fex_file=//p")" = mine ]'
  check "  the rule's own FEX_INITIALCODEBUFFERMB=128, before the file's lines, as in a release" \
    eval 'dg rules | head -1 | grep -q ";env=FEX_INITIALCODEBUFFERMB=128;" && [ -z "$(dg status | sed -n "/^dev_switches=.*FEX_INITIALCODEBUFFERMB/p")" ]'
fi
R=$(dg rules)
check "the game's rule: the lines whose file has the switch, after the rows' entries; unset for CefHost.exe" \
  eval 'ends_with "$(printf "%s\n" "$R" | sed -n 1p | no_bisect_tail)" "$(game_tail)" && ends_with "$(printf "%s\n" "$R" | sed -n 2p | no_bisect_tail)" "$(cef_tail)"'
if mine; then
  check "  the rows' WINE_HEAT_SPIN first, then the file's" eval 'printf "%s\n" "$R" | head -1 | grep -q ";env=WINE_HEAT_SPIN=lock=20:game,event=30:game;.*;env=WINE_HEAT_SPIN=lock=20:game,event=30:game"'
fi
out=$(GW2_ON_MAC_DRY_RUN=1 dg play 2>&1)
check "  a dry run of Play prints that rule, and each line it leaves out with why" \
  eval 'grep -qxF "[dry-run] rule $(printf "%s\n" "$R" | head -1)" <<<"$out" && grep -qxF "[dry-run] dev-switches.conf leaves out $OUTEX ($OUTWHY)" <<<"$out"'
check "  and doesn't write the file again" eval '! grep -q "dev-switches.conf: version" <<<"$out"'
check "status lists the lines in the rule, and those left out" \
  eval 'ST_OUT=$(dg status); [ "$(kv "$ST_OUT" dev_switches)" = "$(dev_expect | tr "\n" " " | sed "s/ \$//")" ] && kv "$ST_OUT" dev_switches_out | grep -qF "$OUTEX ($OUTWHY)"'
check "the install's start of Steam: session.env names the lines in the rule, install.log those left out" \
  eval '[ "$(sed -n "s/^DEV_SWITCHES=//p" "$DLOGS/session.env")" = "$(dev_expect | tr "\n" " " | sed "s/ \$//")" ] && grep -qF "dev-switches.conf: left out $OUTEX ($OUTWHY)" "$DLOGS/install.log"'
check "  and that no call-site list ran (CALLSITES=none, as status's callsites=): no game yet" grep -qx CALLSITES=none "$DLOGS/session.env"
printf 'info:  GW2 fork v0.80-441-ge02a4d6: DXMT_STATS=1 cpus=8 refresh=60\n' >"$DLOGS/Gw2-64_d3d11.log"
# (the report to a file first: a grep -q on its pipe would end it with a broken pipe, which
# pipefail counts as the check's failure)
GW2_ON_MAC_ROOT="$DROOT" "$APP/Contents/Resources/session-report.sh" >"$CHECKS/devreport.txt" 2>&1
check "  the session report's header prints them" \
  eval 'grep -qxF "Dev switches that were on (dev-switches.conf): $(dev_expect | tr "\n" " " | sed "s/ \$//")" "$CHECKS/devreport.txt"'
# line_has <file> <start> <text>: a line of the file that begins with <start> holds <text>, both
# taken as they are (awk reads the whole file: no early end of a pipe under pipefail)
line_has() { awk -v s="$2" -v t="$3" 'index($0, s) == 1 && index($0, t) { f = 1 } END { exit !f }' "$1" 2>/dev/null; }
check "  and those it left out, each with why: session.env's DEV_SWITCHES_OUT, and the report's header" \
  eval 'line_has "$DLOGS/session.env" "DEV_SWITCHES_OUT=" "$OUTEX ($OUTWHY)" && line_has "$CHECKS/devreport.txt" "Dev switches left out: " "$OUTEX ($OUTWHY)"'
# (my line out of the file again, with its comment)
grep -vxF -e "$OUTEX" -e "$OUTCOMMENT" "$DEVF" >"$DEVF.new" && mv "$DEVF.new" "$DEVF"
# The sampler and FEX_ENTRYHEADERLOOKUP (#162), which my FEX has on by default (#266): with it on,
# FEX stores no block header at a block's entry, which my ntdll.so's sampler reads. While the rule
# can start the sampler (WINE_HEAT_PROF=on or =1, or WINE_HEAT_CONTROL, from dev-switches.conf or
# compatdb.local) and my FEX, whose record names the switch, is in the engine, the game's rule ends
# with FEX_ENTRYHEADERLOOKUP=0, after the file's lines, and CefHost.exe has it unset. A line of mine
# that turns it on stays out then, saying why. Status and the rules go to files first, for the greps.
SAMPLERWHY="the sampler can run (WINE_HEAT_PROF or WINE_HEAT_CONTROL), so the game's rule has FEX_ENTRYHEADERLOOKUP=0 after it"
dev_files() { dg status >"$SANDBOX/dev-status.txt" 2>&1; dg rules >"$SANDBOX/dev-rules.txt" 2>&1; }
rule_has() { sed -n 1p "$SANDBOX/dev-rules.txt" | grep -E ";env=$1(;|\$)" >/dev/null; }
in_status() { line_has "$SANDBOX/dev-status.txt" "dev_switches=" "$1"; }
out_status() { line_has "$SANDBOX/dev-status.txt" "dev_switches_out=" "$1"; }
dev_active() {
  local e
  for e in "$@"; do
    rule_has "$e" && in_status "$e" && sed -n 2p "$SANDBOX/dev-rules.txt" | grep -qE ";env=${e%%=*}=(;|\$)" || return 1
  done
}
dev_skipped() {
  local why=$1 e
  shift
  for e in "$@"; do
    ! grep -qF ";env=${e%%=*}=" "$SANDBOX/dev-rules.txt" && out_status "$e ($why)" || return 1
  done
}
sampler_off() { sed -n 1p "$SANDBOX/dev-rules.txt" | grep -E ";env=FEX_ENTRYHEADERLOOKUP=0\$" >/dev/null && sed -n 2p "$SANDBOX/dev-rules.txt" | grep -E ";env=FEX_ENTRYHEADERLOOKUP=(;|\$)" >/dev/null; }
no_lookup() { ! grep -q FEX_ENTRYHEADERLOOKUP "$SANDBOX/dev-rules.txt"; }
if fexb; then
  echo WINE_HEAT_PROF=on >>"$DEVF"
  dev_files
  check "my FEX's record without FEX_ENTRYHEADERLOOKUP, with WINE_HEAT_PROF=on: no FEX_ENTRYHEADERLOOKUP in the rules" no_lookup
  sed -i '' '/^WINE_HEAT_PROF=/d' "$DEVF"
  dev_switches_line fex FEX_INITIALCODEBUFFERMB FEX_ENTRYHEADERLOOKUP
  dev_files
  check "  one that names it, and no line that starts the sampler: none either" no_lookup
  for prof in WINE_HEAT_PROF=on WINE_HEAT_PROF=1 WINE_HEAT_CONTROL=/tmp/gw2-heat-control; do
    echo "$prof" >>"$DEVF"
    dev_files
    check "  with $prof in dev-switches.conf: FEX_ENTRYHEADERLOOKUP=0 last in the game's rule, unset for CefHost.exe" sampler_off
    sed -i '' "/^${prof%%=*}=/d" "$DEVF"
  done
  echo WINE_HEAT_PROF=off >>"$DEVF"
  dev_files
  check "  with WINE_HEAT_PROF=off: none" no_lookup
  sed -i '' '/^WINE_HEAT_PROF=/d' "$DEVF"
  printf 'exe=*;env=WINE_HEAT_PROF=on\n' >"$DAD/compatdb.local"
  dev_files
  check "  with WINE_HEAT_PROF=on in a compatdb.local rule for exe=*, which reaches the game too: FEX_ENTRYHEADERLOOKUP=0 last in the game's rule" sampler_off
  echo FEX_ENTRYHEADERLOOKUP=1 >>"$DEVF"
  dev_files
  check "  and a FEX_ENTRYHEADERLOOKUP=1 line of mine: out of the rule and status, saying why, and FEX_ENTRYHEADERLOOKUP=0 still last" \
    eval 'sampler_off && ! rule_has FEX_ENTRYHEADERLOOKUP=1 && ! in_status FEX_ENTRYHEADERLOOKUP && out_status "FEX_ENTRYHEADERLOOKUP=1 ($SAMPLERWHY)"'
  sed -i '' '/^FEX_ENTRYHEADERLOOKUP=1$/d' "$DEVF"
  dg set fex engine >/dev/null 2>&1
  dev_files
  check "  the engine's own FEX, the sampler's line still there: none (that FEX doesn't have the switch)" no_lookup
  dg set fex mine >/dev/null 2>&1
  rm -f "$DAD/compatdb.local"
  dev_files
  check "  without the sampler's line: none again" no_lookup
  dev_switches_line fex FEX_INITIALCODEBUFFERMB
  # FEX_HOSTFEATURES (#118), the rule's own since version 24: disableavx while my FEX is in place and
  # its record names it (with its value, as jdrly/FEX#12's VERSION writes it), none with the
  # engine's own FEX. A FEX_HOSTFEATURES line of mine still counts as my FEX's: the file's lines join
  # after the rule's disableavx into one entry, which comes later and replaces the rule's, the later
  # of enableavx and disableavx kept. They stay out while a compatdb.local rule for the game sets it,
  # saying what to write there, but not for another program's rule. Without such a line, a dry run
  # of Play says what compatdb.local's rule replaces. (Status and the rules to files, read with awk:
  # no grep -q on a pipe under pipefail)
  # in_word <NAME=value>: one of status's dev_switches= words is exactly it; hf_count: the
  # FEX_HOSTFEATURES entries of the game's rule
  in_word() { awk -v w="$1" 'index($0, "dev_switches=") == 1 { n = split(substr($0, 14), a, " "); for (i = 1; i <= n; i++) if (a[i] == w) f = 1 } END { exit !f }' "$SANDBOX/dev-status.txt"; }
  hf_count() { awk -F';' 'NR == 1 { for (i = 1; i <= NF; i++) if (index($i, "env=FEX_HOSTFEATURES=") == 1) n++ } END { print n + 0 }' "$SANDBOX/dev-rules.txt"; }
  dev_files
  check "my FEX's record without FEX_HOSTFEATURES: none in the rule" eval '[ "$(hf_count)" = 0 ]'
  echo FEX_HOSTFEATURES=enableafp >>"$DEVF"
  dev_files
  check "  and a FEX_HOSTFEATURES=enableafp line of mine: out, saying so" \
    eval '[ "$(hf_count)" = 0 ] && ! in_status FEX_HOSTFEATURES && out_status "FEX_HOSTFEATURES=enableafp (my FEX doesn'"'"'t have it)"'
  sed -i '' '/^FEX_HOSTFEATURES=enableafp$/d' "$DEVF"
  dev_switches_line fex FEX_INITIALCODEBUFFERMB FEX_HOSTFEATURES=disableavx
  dev_files
  check "  one that names it as FEX_HOSTFEATURES=disableavx: the rule's own FEX_HOSTFEATURES=disableavx, once, unset for CefHost.exe, not in status" \
    eval '[ "$(hf_count)" = 1 ] && rule_has FEX_HOSTFEATURES=disableavx && ! in_status FEX_HOSTFEATURES && sed -n 2p "$SANDBOX/dev-rules.txt" | grep -qE ";env=FEX_HOSTFEATURES=(;|\$)"'
  echo FEX_HOSTFEATURES=enableafp >>"$DEVF"
  dev_files
  check "  and a FEX_HOSTFEATURES=enableafp line of mine: disableavx,enableafp after the rule's own, in the rule and status" \
    eval '[ "$(hf_count)" = 2 ] && sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qE ";env=FEX_HOSTFEATURES=disableavx;(.*;)?env=FEX_HOSTFEATURES=disableavx,enableafp(;|\$)" && in_word FEX_HOSTFEATURES=disableavx,enableafp'
  sed -i '' 's/^FEX_HOSTFEATURES=enableafp$/FEX_HOSTFEATURES=enableavx,enableafp/' "$DEVF"
  dev_files
  check "  FEX_HOSTFEATURES=enableavx,enableafp instead: enableavx,enableafp after the rule's own, no disableavx in it (FEX refuses a value with both)" \
    eval '[ "$(hf_count)" = 2 ] && rule_has FEX_HOSTFEATURES=enableavx,enableafp && in_word FEX_HOSTFEATURES=enableavx,enableafp'
  sed -i '' 's/^FEX_HOSTFEATURES=enableavx,enableafp$/FEX_HOSTFEATURES=enableafp/' "$DEVF"
  HFWHY="compatdb.local's rule for Gw2-64.exe sets FEX_HOSTFEATURES=enableafp, which comes later and replaces it. For both, write FEX_HOSTFEATURES=disableavx,enableafp there"
  printf 'exe=Gw2-64.exe;env=FEX_HOSTFEATURES=enableafp\n' >"$DAD/compatdb.local"
  dev_files
  GW2_ON_MAC_DRY_RUN=1 dg play >"$SANDBOX/hfplay.txt" 2>&1
  check "  with exe=Gw2-64.exe;env=FEX_HOSTFEATURES=enableafp in compatdb.local: my line out of the game's rule, status and a dry run of Play saying why and what to write there, and said once" \
    eval '[ "$(hf_count)" = 1 ] && ! in_status FEX_HOSTFEATURES && out_status "FEX_HOSTFEATURES=enableafp ($HFWHY)" && grep -qxF "[dry-run] dev-switches.conf leaves out FEX_HOSTFEATURES=enableafp ($HFWHY)" "$SANDBOX/hfplay.txt" && ! grep -q "which replaces the rule" "$SANDBOX/hfplay.txt"'
  sed -i '' '/^FEX_HOSTFEATURES=enableafp$/d' "$DEVF"
  GW2_ON_MAC_DRY_RUN=1 dg play >"$SANDBOX/hfplay.txt" 2>&1
  HFOWN="compatdb.local's rule for Gw2-64.exe sets FEX_HOSTFEATURES=enableafp, which replaces the rule's FEX_HOSTFEATURES=disableavx. For both, write FEX_HOSTFEATURES=disableavx,enableafp there"
  check "  without my line: a dry run of Play says what compatdb.local's rule replaces and what to write there" \
    eval 'grep -qxF "[dry-run] $HFOWN" "$SANDBOX/hfplay.txt"'
  printf 'exe=CefHost.exe;env=FEX_HOSTFEATURES=enableafp\n' >"$DAD/compatdb.local"
  echo FEX_HOSTFEATURES=enableafp >>"$DEVF"
  dev_files
  GW2_ON_MAC_DRY_RUN=1 dg play >"$SANDBOX/hfplay.txt" 2>&1
  check "  a compatdb.local rule for CefHost.exe instead: my line in, nothing said of what compatdb.local replaces" \
    eval '[ "$(hf_count)" = 2 ] && in_word FEX_HOSTFEATURES=disableavx,enableafp && ! grep -q "which replaces the rule" "$SANDBOX/hfplay.txt"'
  rm -f "$DAD/compatdb.local"
  dg set fex engine >/dev/null 2>&1
  dev_files
  check "  the engine's own FEX: no FEX_HOSTFEATURES in the rule, my line out, saying so" \
    eval '[ "$(hf_count)" = 0 ] && ! in_status FEX_HOSTFEATURES && out_status "FEX_HOSTFEATURES=enableafp (my FEX isn'"'"'t in the engine)"'
  dg set fex mine >/dev/null 2>&1
  sed -i '' '/^FEX_HOSTFEATURES=enableafp$/d' "$DEVF"
  dev_switches_line fex FEX_INITIALCODEBUFFERMB
  # The switches of my FEX the game's rule has in every build since #415 and #418 (FEX_DEFAULTS,
  # docs/adr/0030, docs/adr/0031), right after FEX_INITIALCODEBUFFERMB=128: none while my FEX's
  # record doesn't name them, each once it does, unset for CefHost.exe and not among status's
  # dev_switches, none with the engine's own FEX though the record names them, FEX_DYNAMICL1CACHE=0
  # neither. FEX_INLINECALLS goes in only with the app's
  # call-site list for the game build, and FEX_INLINECALLSITES naming it right after: neither without
  # a game or for a build without a list, both for one with a list (the stand-in game's, given the
  # shipped list for a while)
  own_fex() { # in|out: RULEFEX in the game's rule in order after FEX_INITIALCODEBUFFERMB=128, each unset for CefHost.exe and not in status; or none of them
    local e
    if [ "$1" = out ]; then ! grep -qE "$(printf '%s|' $RULEFEX | sed 's/=[^|]*//g; s/|$//')" "$SANDBOX/dev-rules.txt"; return; fi
    sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qF "$RULEFEXT;" || sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qE "$RULEFEXT\$" || return 1
    for e in $RULEFEX; do
      sed -n 2p "$SANDBOX/dev-rules.txt" | grep -qE ";env=${e%%=*}=(;|\$)" && ! in_status "${e%%=*}" || return 1
    done
  }
  # no_sites: no FEX_INLINECALLS or FEX_INLINECALLSITES in the rules or status; sites_in:
  # FEX_INLINECALLS=256 right after the other ten in the game's rule, FEX_INLINECALLSITES right
  # after it naming <list> as Wine sees it through Z:, and the file that path names is there and
  # holds <what>; both unset for CefHost.exe and neither in status. (grep -F for the path: in_status
  # hands it to awk -v, which reads \r in it as a carriage return.) cs_status: status's callsites=
  # (#416)
  no_sites() { ! grep -qE 'FEX_INLINECALLS(ITES)?=' "$SANDBOX/dev-rules.txt" "$SANDBOX/dev-status.txt"; }
  sites_in() { # <list> <what>
    local w f
    w="Z:$(printf '%s' "$1" | tr '/' '\\')"
    f=$(sed -n 1p "$SANDBOX/dev-rules.txt" | tr ';' '\n' | sed -n 's/^env=FEX_INLINECALLSITES=Z://p' | tr '\\' '/')
    sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qF "$RULEFEXT;env=FEX_INLINECALLS=256;env=FEX_INLINECALLSITES=$w" &&
      [ -f "$f" ] && same "$f" "$2" && ! grep -qE 'FEX_INLINECALLS(ITES)?=' "$SANDBOX/dev-status.txt" &&
      sed -n 2p "$SANDBOX/dev-rules.txt" | grep -qE ";env=FEX_INLINECALLS=;env=FEX_INLINECALLSITES=(;|\$)"
  }
  cs_status() { [ "$(sed -n 's/^callsites=//p' "$SANDBOX/dev-status.txt")" = "$1" ]; }
  dev_files
  check "my FEX's record naming none of the rule's own switches of #415 and #418: none in the rules but FEX_DYNAMICL1CACHE=0, callsites=none" \
    eval 'own_fex out && no_sites && rule_has FEX_DYNAMICL1CACHE=0 && cs_status none'
  # shellcheck disable=SC2086
  dev_switches_line fex FEX_INITIALCODEBUFFERMB $RULEFEXN
  dev_files
  check "  one that names them: ten in the game's rule right after FEX_INITIALCODEBUFFERMB=128, FEX_DYNAMICL1CACHE=0 among them, unset for CefHost.exe, not in status" own_fex in
  check "  FEX_INLINECALLS without a game: neither it nor FEX_INLINECALLSITES, callsites=none" eval 'no_sites && cs_status none'
  DSTEAM="$DAD/bottle/drive_c/Program Files (x86)/Steam"
  DGD="$DSTEAM/steamapps/common/Guild Wars 2"
  mkdir -p "$DGD"
  printf '"AppState"\n{\n\t"appid"\t\t"1284210"\n\t"installdir"\t\t"Guild Wars 2"\n\t"StateFlags"\t\t"4"\n}\n' >"$DSTEAM/steamapps/appmanifest_1284210.acf"
  echo "stand-in game" >"$DGD/Gw2-64.exe"
  dev_files
  check "  a game build without a list, which isn't a PE the patterns can scan: the same" eval 'own_fex in && no_sites && cs_status none'
  SITES="$APP/Contents/Resources/callsites/$(shasum -a 256 "$DGD/Gw2-64.exe" | cut -d' ' -f1).txt"
  cp "$SHIPPED" "$SITES"
  dev_files
  check "  one with a list: FEX_INLINECALLS=256 after the ten, FEX_INLINECALLSITES right after it naming the list as Z:\\..., which is there; both unset for CefHost.exe; callsites=shipped" \
    eval 'sites_in "$DEVR/callsites/${SITES##*/}" "$SHIPPED" && cs_status shipped'
  dg set fex engine >/dev/null 2>&1
  dev_files
  check "  the engine's own FEX: none of them, no FEX_DYNAMICL1CACHE, though the game build has a list; callsites=none" eval 'own_fex out && no_sites && ! grep -q FEX_DYNAMICL1CACHE "$SANDBOX/dev-rules.txt" && cs_status none'
  dg set fex mine >/dev/null 2>&1
  rm -f "$SITES"
  # A game build without a list, in which the app's patterns find sites (#416): stand-in build b,
  # with the patterns of build a's list (the scan's checks above) as the app's, the last by name.
  # Half its sites found: their list goes into the app's folder, made once a build. Fewer than half:
  # no list, and no FEX_INLINECALLS
  cp "$CS/b.exe" "$DGD/Gw2-64.exe"
  CSP="$APP/Contents/Resources/callsites/stand-in.patterns" BSHA=$(shasum -a 256 "$CS/b.exe" | cut -d' ' -f1)
  cp "$CS/a.patterns" "$CSP"
  rm -rf "$DAD/callsites"
  check "  a dry run's status: no scan, nothing written, callsites=none" \
    eval '[ "$(GW2_ON_MAC_DRY_RUN=1 dg status | sed -n "s/^callsites=//p")" = none ] && [ ! -e "$DAD/callsites" ]'
  dev_files
  check "  one the patterns find 2 of 4 sites in, half: their list in the app's folder, which FEX_INLINECALLSITES names; callsites=resolved, 2 of 4 sites found" \
    eval 'sites_in "$DAD/callsites/$BSHA.txt" "$CS/b.found" && cs_status "resolved, 2 of 4 sites found"'
  mv "$CSH" "$SANDBOX/callsites.aside"
  dev_files
  check "  status and rules again: the same, from that list, with no scan (the helper taken away)" \
    eval 'sites_in "$DAD/callsites/$BSHA.txt" "$CS/b.found" && cs_status "resolved, 2 of 4 sites found"'
  mv "$SANDBOX/callsites.aside" "$CSH"
  sed -i '' '1s/ of 4 / of 1001 /' "$CSP"
  dev_files
  check "  other patterns, from a list of 1,001 sites, 2 of them found: no FEX_INLINECALLS, no list, callsites says so" \
    eval 'own_fex in && no_sites && cs_status "none, only 2 of 1,001 sites found" && [ ! -f "$DAD/callsites/$BSHA.txt" ]'
  rm -f "$CSP"
  rm -rf "$DGD" "$DSTEAM/steamapps/appmanifest_1284210.acf"
  dev_switches_line fex FEX_INITIALCODEBUFFERMB
  # The six FEX switches promoted in 0.2.3 (#393, #454, #455, #456, #394, #410; #479, docs/adr/0039):
  # the rule's own in FEX_DEFAULTS (not in status's dev_switches), out while my FEX's record doesn't
  # name them, in once it does (unset for CefHost.exe), and out with the engine's own FEX
  fex_own_lines() { # <entries> in|out
    local e
    for e in $1; do
      if [ "$2" = in ]; then rule_has "$e" && ! in_status "${e%%=*}" && ! out_status "${e%%=*}" && sed -n 2p "$SANDBOX/dev-rules.txt" | grep -qE ";env=${e%%=*}=(;|\$)" || return 1
      else ! grep -q "env=${e%%=*}=" "$SANDBOX/dev-rules.txt" && ! in_status "${e%%=*}" && ! out_status "${e%%=*}" || return 1; fi
    done
  }
  dev_files
  check "0.2.3's six FEX switches in FEX_DEFAULTS, record without them: none in the rule or status" fex_own_lines "$V25FEX" out
  # shellcheck disable=SC2086
  dev_switches_line fex FEX_INITIALCODEBUFFERMB $V25FEXN
  dev_files
  check "  record naming them: all six in the game's rule, unset for CefHost.exe, not in status" fex_own_lines "$V25FEX" in
  dg set fex engine >/dev/null 2>&1
  dev_files
  check "  the engine's own FEX: none of them in the rule" fex_own_lines "$V25FEX" out
  dg set fex mine >/dev/null 2>&1
  dev_switches_line fex FEX_INITIALCODEBUFFERMB
  # Apple hardware PF/AF pair (WINE_HEAT_APFLG=1 + FEX_HOSTFEATURES=enableapflg, #463, #397, #479,
  # docs/adr/0039): enableapflg joins onto the rule's own FEX_HOSTFEATURES=disableavx ->
  # FEX_HOSTFEATURES=disableavx,enableapflg ONLY when fex=mine, my FEX's record names
  # FEX_HOSTFEATURES=enableapflg, AND WINE_HEAT_APFLG=1 is active in the rule (wine=mine and my
  # ntdll.so's switches: line names WINE_HEAT_APFLG). An older FEX naming only disableavx leaves
  # enableapflg (and user-added enableapflg/disableapflg) out while still letting disableavx and
  # enableavx through.
  cp "$DEVF" "$SANDBOX/devf.v29fex"
  dev_switches_line fex FEX_INITIALCODEBUFFERMB FEX_HOSTFEATURES=disableavx
  if mine; then dev_switches_line ntdll WINE_HEAT_APFLG WINE_HEAT_COUNT WINE_HEAT_EVPOOL WINE_HEAT_LOG WINE_HEAT_MSYNC_UNREG WINE_HEAT_SPIN WINE_HEAT_WAKE; fi
  dev_files
  check "FEX_HOSTFEATURES=enableapflg, older FEX record naming only disableavx: rule keeps disableavx alone" \
    eval '[ "$(hf_count)" = 1 ] && rule_has FEX_HOSTFEATURES=disableavx && ! grep -q enableapflg "$SANDBOX/dev-rules.txt" && ! in_status FEX_HOSTFEATURES'
  printf 'FEX_HOSTFEATURES=enableapflg\nFEX_HOSTFEATURES=disableapflg\n' >>"$DEVF"
  dev_files
  check "  and user-added enableapflg/disableapflg on that older FEX: both out, rule keeps disableavx alone" \
    eval '[ "$(hf_count)" = 1 ] && ! grep -q apflg "$SANDBOX/dev-rules.txt" && ! in_status FEX_HOSTFEATURES && out_status "FEX_HOSTFEATURES=enableapflg (my FEX doesn'"'"'t have it)" && out_status "FEX_HOSTFEATURES=disableapflg (my FEX doesn'"'"'t have it)"'
  cp "$SANDBOX/devf.v29fex" "$DEVF"
  printf 'FEX_HOSTFEATURES=enableapflg\nFEX_HOSTFEATURES=enableavx\n' >>"$DEVF"
  dev_files
  check "  with FEX_HOSTFEATURES=enableavx alongside enableapflg on that older FEX: enableavx goes in, enableapflg stays out and does not leak into the join" \
    eval '[ "$(hf_count)" = 2 ] && rule_has FEX_HOSTFEATURES=enableavx && ! grep -q enableapflg "$SANDBOX/dev-rules.txt" && in_word FEX_HOSTFEATURES=enableavx && out_status "FEX_HOSTFEATURES=enableapflg (my FEX doesn'"'"'t have it)"'
  cp "$SANDBOX/devf.v29fex" "$DEVF"
  echo FEX_HOSTFEATURES=enableavx,enableapflg >>"$DEVF"
  dev_files
  check "  with multi-item FEX_HOSTFEATURES=enableavx,enableapflg on that older FEX: stays out, rule keeps disableavx alone" \
    eval '[ "$(hf_count)" = 1 ] && ! grep -q enableapflg "$SANDBOX/dev-rules.txt" && ! in_status FEX_HOSTFEATURES && out_status "FEX_HOSTFEATURES=enableavx,enableapflg (my FEX doesn'"'"'t have it)"'
  cp "$SANDBOX/devf.v29fex" "$DEVF"
  dev_switches_line fex FEX_INITIALCODEBUFFERMB FEX_HOSTFEATURES=disableavx FEX_HOSTFEATURES=enableapflg
  if mine; then
    dev_switches_line ntdll WINE_HEAT_COUNT WINE_HEAT_EVPOOL WINE_HEAT_LOG WINE_HEAT_MSYNC_UNREG WINE_HEAT_SPIN WINE_HEAT_WAKE
    dev_files
    check "  new FEX record naming both, older ntdll.so without WINE_HEAT_APFLG: rule keeps disableavx alone (no enableapflg without Wine preserving AF)" \
      eval '[ "$(hf_count)" = 1 ] && rule_has FEX_HOSTFEATURES=disableavx && ! grep -q -e enableapflg -e WINE_HEAT_APFLG "$SANDBOX/dev-rules.txt"'
    grep -v '^switches:' "$DEVKEEP/ntdll" >"$COMP/ntdll/VERSION"
    dev_files
    check "  ntdll.so VERSION without switches: line: rule keeps disableavx alone (no WINE_HEAT_APFLG or enableapflg)" \
      eval '[ "$(hf_count)" = 1 ] && rule_has FEX_HOSTFEATURES=disableavx && ! grep -q -e enableapflg -e WINE_HEAT_APFLG "$SANDBOX/dev-rules.txt"'
    avx_env_is() {
      local e
      e=$(dg env) && [ "$(echo "$e" | sed -n '/^WINE_HEAT_NO_AVX=/p')" = "$1" ]
    }
    check "  ntdll.so without switches leaves WINE_HEAT_NO_AVX unset" avx_env_is ""
    dev_switches_line ntdll WINE_HEAT_APFLG WINE_HEAT_COUNT WINE_HEAT_EVPOOL WINE_HEAT_LOG WINE_HEAT_MSYNC_UNREG WINE_HEAT_NO_AVX WINE_HEAT_SPIN WINE_HEAT_WAKE
    dg set wine engine >/dev/null 2>&1
    dev_files
    check "  wine=engine even while bundled ntdll.so names WINE_HEAT_APFLG: rule keeps disableavx alone (no WINE_HEAT_APFLG or enableapflg)" \
      eval '[ "$(hf_count)" = 1 ] && rule_has FEX_HOSTFEATURES=disableavx && ! grep -q -e enableapflg -e WINE_HEAT_APFLG "$SANDBOX/dev-rules.txt"'
    check "  wine=engine leaves WINE_HEAT_NO_AVX unset" avx_env_is ""
    dg set wine mine >/dev/null 2>&1
    dev_files
    check "  new FEX naming both + wine=mine naming WINE_HEAT_APFLG: rule emits WINE_HEAT_APFLG=1 and FEX_HOSTFEATURES=disableavx,enableapflg (once, unset for CefHost.exe, not in status)" \
      eval '[ "$(hf_count)" = 1 ] && rule_has WINE_HEAT_APFLG=1 && rule_has FEX_HOSTFEATURES=disableavx,enableapflg && sed -n 2p "$SANDBOX/dev-rules.txt" | grep -qE ";env=FEX_HOSTFEATURES=(;|\$)" && ! in_status FEX_HOSTFEATURES && ! out_status FEX_HOSTFEATURES'
    check "  disableavx alongside enableapflg sets WINE_HEAT_NO_AVX" avx_env_is WINE_HEAT_NO_AVX=1
    for clear in FEX_HOSTFEATURES= FEX_HOSTFEATURES; do
      echo "exe=Gw2-64.exe;env=$clear" >"$DAD/compatdb.local"
      check "  env=$clear in compatdb.local leaves WINE_HEAT_NO_AVX unset" avx_env_is ""
    done
    rm "$DAD/compatdb.local"
    echo FEX_HOSTFEATURES=enableavx >>"$DEVF"
    dev_files
    check "  enableavx in dev-switches.conf leaves WINE_HEAT_NO_AVX unset" avx_env_is ""
    check "  with user-added FEX_HOSTFEATURES=enableavx over rule's disableavx,enableapflg: joins into enableapflg,enableavx without disableavx" \
      eval '[ "$(hf_count)" = 2 ] && rule_has FEX_HOSTFEATURES=enableapflg,enableavx && in_word FEX_HOSTFEATURES=enableapflg,enableavx'
    cp "$SANDBOX/devf.v29fex" "$DEVF"
    echo FEX_HOSTFEATURES=disableapflg >>"$DEVF"
    dev_files
    check "  with user-added FEX_HOSTFEATURES=disableapflg over rule's disableavx,enableapflg: joins into disableavx,disableapflg" \
      eval '[ "$(hf_count)" = 2 ] && rule_has FEX_HOSTFEATURES=disableavx,disableapflg && in_word FEX_HOSTFEATURES=disableavx,disableapflg'
    cp "$SANDBOX/devf.v29fex" "$DEVF"
    printf 'exe=Gw2-64.exe;env=FEX_HOSTFEATURES=enableafp\n' >"$DAD/compatdb.local"
    GW2_ON_MAC_DRY_RUN=1 dg play >"$SANDBOX/hf29play.txt" 2>&1
    HF29OWN="compatdb.local's rule for Gw2-64.exe sets FEX_HOSTFEATURES=enableafp, which replaces the rule's FEX_HOSTFEATURES=disableavx,enableapflg. For both, write FEX_HOSTFEATURES=disableavx,enableapflg,enableafp there"
    check "  with compatdb.local setting FEX_HOSTFEATURES=enableafp (no dev-switches line): dry run of Play names disableavx,enableapflg,enableafp" \
      eval 'grep -qxF "[dry-run] $HF29OWN" "$SANDBOX/hf29play.txt"'
    echo FEX_HOSTFEATURES=enableavx >>"$DEVF"
    dev_files
    GW2_ON_MAC_DRY_RUN=1 dg play >"$SANDBOX/hf29play.txt" 2>&1
    HF29WHY="compatdb.local's rule for Gw2-64.exe sets FEX_HOSTFEATURES=enableafp, which comes later and replaces it. For both, write FEX_HOSTFEATURES=enableapflg,enableavx,enableafp there"
    check "  with compatdb.local + dev-switches FEX_HOSTFEATURES=enableavx: line out saying to write enableapflg,enableavx,enableafp, said once" \
      eval '[ "$(hf_count)" = 1 ] && ! in_status FEX_HOSTFEATURES && out_status "FEX_HOSTFEATURES=enableavx ($HF29WHY)" && grep -qxF "[dry-run] dev-switches.conf leaves out FEX_HOSTFEATURES=enableavx ($HF29WHY)" "$SANDBOX/hf29play.txt" && ! grep -q "which replaces the rule" "$SANDBOX/hf29play.txt"'
    rm -f "$DAD/compatdb.local"
    cp "$SANDBOX/devf.v29fex" "$DEVF"
    dev_switches_line ntdll WINE_HEAT_COUNT WINE_HEAT_EVPOOL WINE_HEAT_LOG WINE_HEAT_MSYNC_UNREG WINE_HEAT_SPIN WINE_HEAT_WAKE
  fi
  dg set fex engine >/dev/null 2>&1
  dev_files
  check "  the engine's own FEX: no FEX_HOSTFEATURES in the rule" \
    eval '[ "$(hf_count)" = 0 ] && ! in_status FEX_HOSTFEATURES'
  dg set fex mine >/dev/null 2>&1
  dev_switches_line fex FEX_INITIALCODEBUFFERMB
else
  skipfex "FEX_ENTRYHEADERLOOKUP=0 in the rule while the sampler can run"
  skipfex "the rule's own FEX_HOSTFEATURES in and out of the rule, with my own lines and compatdb.local"
  skipfex "the rule's own FEX switches of #415 and #418 in and out of the rule, FEX_INLINECALLS with a game build's call-site list"
  skipfex "0.2.3's six FEX switches in and out of the rule"
  skipfex "0.2.3's FEX_HOSTFEATURES=enableapflg coupling in and out of the rule"
fi
if mine; then
  # WINE_HEAT_APFLG=1 (#463, promoted in #479, docs/adr/0039): the rule's own in HEAT_SWITCHES (not
  # in status's dev_switches), out while my ntdll.so's record doesn't name it or has no switches:
  # line, in once it does (unset for CefHost.exe), and out with the engine's own ntdll.so.
  # WINE_HEAT_GAME_PRIO (#453) left the table at version 27 (#473), so it stays out even when my
  # ntdll.so's record names it.
  wine_own() { # <entry> in|out
    local e=$1
    if [ "$2" = in ]; then rule_has "$e" && ! in_status "${e%%=*}" && ! out_status "${e%%=*}" && sed -n 2p "$SANDBOX/dev-rules.txt" | grep -qE ";env=${e%%=*}=(;|\$)"
    else ! grep -q "env=${e%%=*}=" "$SANDBOX/dev-rules.txt" && ! in_status "${e%%=*}" && ! out_status "${e%%=*}"; fi
  }
  dev_files
  check "WINE_HEAT_APFLG in HEAT_SWITCHES, record without it: out of rule and status" wine_own "$V26WINE" out
  dev_switches_line ntdll WINE_HEAT_APFLG WINE_HEAT_COUNT WINE_HEAT_EVPOOL WINE_HEAT_GAME_PRIO WINE_HEAT_LOG WINE_HEAT_MSYNC_UNREG WINE_HEAT_SPIN WINE_HEAT_WAKE
  dev_files
  check "  record naming it (and WINE_HEAT_GAME_PRIO): WINE_HEAT_APFLG=1 in the game's rule (not status), unset for CefHost.exe; no WINE_HEAT_GAME_PRIO" \
    eval 'wine_own "$V26WINE" in && ! grep -q WINE_HEAT_GAME_PRIO "$DEVF" "$SANDBOX/dev-rules.txt" "$SANDBOX/dev-status.txt"'
  dg set wine engine >/dev/null 2>&1
  dev_files
  check "  the engine's own ntdll.so: WINE_HEAT_APFLG out" wine_own "$V26WINE" out
  dg set wine mine >/dev/null 2>&1
  dev_switches_line ntdll WINE_HEAT_COUNT WINE_HEAT_EVPOOL WINE_HEAT_LOG WINE_HEAT_MSYNC_UNREG WINE_HEAT_SPIN WINE_HEAT_WAKE
else
  skip "WINE_HEAT_APFLG in HEAT_SWITCHES in and out of the rule"
fi
# GW2_UI_SCALE_IMPORTS=1 (#404, docs/adr/0030), GW2_UI_SCALE_BARGE_CS=1 (#451) and
# GW2_UI_SCALE_FAST_QPC=1 (#452; both promoted in #479, docs/adr/0039), which the interface addon
# reads in the game's process, and which the game's rule has in every build (addon_imports): none
# without a game, each in once the game folder's version.dll is the addon and names it, unset for
# CefHost.exe and not in status, none with a foreign version.dll, with an addon that doesn't name
# them, with imports off or with the addon gone. For that, a game in the development build's bottle,
# taken away after.
addon_own() { # <entries> in|out
  local e
  for e in $1; do
    if [ "$2" = in ]; then rule_has "$e" && ! in_status "${e%%=*}" && ! out_status "${e%%=*}" && sed -n 2p "$SANDBOX/dev-rules.txt" | grep -qE ";env=${e%%=*}=(;|\$)" || return 1
    else ! grep -q "env=${e%%=*}=" "$SANDBOX/dev-rules.txt" && ! in_status "${e%%=*}" && ! out_status "${e%%=*}" || return 1; fi
  done
}
ADDONALL="GW2_UI_SCALE_IMPORTS=1 $V25ADDON"
dev_files
check "addon switches (IMPORTS, BARGE_CS, FAST_QPC) without a game: none in rule or status" addon_own "$ADDONALL" out
DSTEAM="$DAD/bottle/drive_c/Program Files (x86)/Steam"
DGD="$DSTEAM/steamapps/common/Guild Wars 2"
mkdir -p "$DGD"
printf '"AppState"\n{\n\t"appid"\t\t"1284210"\n\t"installdir"\t\t"Guild Wars 2"\n\t"StateFlags"\t\t"4"\n}\n' >"$DSTEAM/steamapps/appmanifest_1284210.acf"
echo "stand-in game" >"$DGD/Gw2-64.exe"
# (uiscale off, imports on: the default since 0.2.2, where sync_uiscale installs version.dll at
# enabled=0. Stage the real bundled DLL UIREAL, which carries imports-only, launcher-size, barge_cs
# and fast_qpc from components-2026-12-14, and restore the sandbox's pre-#404 stand-in right after)
cp "$COMP/ui-scale/version.dll" "$SANDBOX/dev-ui-dll.keep"
cp "$UIREAL" "$COMP/ui-scale/version.dll"
dg set imports on >/dev/null 2>&1
dev_files
check "  uiscale off with bundled real addon installed via sync_uiscale: version=n,b, IMPORTS, BARGE_CS and FAST_QPC in rule (not status), unset for CefHost.exe" \
  eval '[ -f "$DGD/version.dll" ] && sed -n 1p "$SANDBOX/dev-rules.txt" | grep -q ";dll_overrides=version=n,b" && addon_own "$ADDONALL" in'
cp "$SANDBOX/dev-ui-dll.keep" "$COMP/ui-scale/version.dll"
printf 'x\0gw2-on-mac ui-scale\0GW2_UI_SCALE_IMPORTS\0GW2_UI_SCALE_BARGE_CS\0' >"$DGD/version.dll"
dev_files
check "  an addon naming only IMPORTS and BARGE_CS: those two in, FAST_QPC out" \
  eval 'addon_own "GW2_UI_SCALE_IMPORTS=1 GW2_UI_SCALE_BARGE_CS=1" in && addon_own GW2_UI_SCALE_FAST_QPC=1 out'
printf 'x\0other addon\0GW2_UI_SCALE_IMPORTS\0GW2_UI_SCALE_BARGE_CS\0GW2_UI_SCALE_FAST_QPC\0' >"$DGD/version.dll"
dev_files
check "  a foreign version.dll: none of the three addon switches in the rule" addon_own "$ADDONALL" out
rm -f "$DGD/version.dll"
dg set uiscale on >/dev/null 2>&1
printf 'x\0gw2-on-mac ui-scale\0GW2_UI_SCALE_IMPORTS\0GW2_UI_SCALE_BARGE_CS\0GW2_UI_SCALE_FAST_QPC\0' >"$DGD/version.dll"
dev_files
check "  uiscale on, the game's addon names all three: IMPORTS, BARGE_CS and FAST_QPC in, unset for CefHost.exe" addon_own "$ADDONALL" in
printf 'x\0gw2-on-mac ui-scale\0GW2_UI_SCALE_IMPORTS\0GW2_UI_SCALE_BARGE_CS\0GW2_UI_SCALE_FAST_QPC\0GW2_UI_SCALE_QUEUE_PROBE\0' >"$DGD/version.dll"
dev_files
check "  an addon from before the lock-free pool (#555): GW2_UI_SCALE_QUEUE_LOCKFREE stays out of the rules and status says why" \
  dev_skipped "the interface addon doesn't have it" GW2_UI_SCALE_QUEUE_LOCKFREE=1
printf 'x\0gw2-on-mac ui-scale\0GW2_UI_SCALE_IMPORTS\0GW2_UI_SCALE_BARGE_CS\0GW2_UI_SCALE_FAST_QPC\0GW2_UI_SCALE_QUEUE_PROBE\0GW2_UI_SCALE_QUEUE_LOCKFREE\0' >"$DGD/version.dll"
dev_files
check "  an addon that names it: GW2_UI_SCALE_QUEUE_LOCKFREE=1 in the game and status, unset for CefHost.exe, and no GW2_UI_SCALE_QUEUE_PROBE" \
  eval 'dev_active GW2_UI_SCALE_QUEUE_LOCKFREE=1 && ! grep -q GW2_UI_SCALE_QUEUE_PROBE "$SANDBOX/dev-rules.txt"'
printf 'x\0gw2-on-mac ui-scale\0GW2_UI_SCALE_IMPORTS\0' >"$DGD/version.dll"
dev_files
check "  an addon from before #451 and #452: IMPORTS in, BARGE_CS and FAST_QPC out" \
  eval 'addon_own GW2_UI_SCALE_IMPORTS=1 in && addon_own "$V25ADDON" out'
printf 'x\0gw2-on-mac ui-scale\0' >"$DGD/version.dll"
dev_files
check "  an addon from before #404: none" addon_own "$ADDONALL" out
dg set imports off >/dev/null 2>&1
printf 'x\0gw2-on-mac ui-scale\0GW2_UI_SCALE_IMPORTS\0GW2_UI_SCALE_BARGE_CS\0GW2_UI_SCALE_FAST_QPC\0' >"$DGD/version.dll"
dev_files
check "  imports off (even with uiscale on and all three named): none of the three" addon_own "$ADDONALL" out
dg set uiscale off >/dev/null 2>&1
dev_files
check "  the larger interface and imports both off, which takes the addon out: none" addon_own "$ADDONALL" out
dg set imports on >/dev/null 2>&1
rm -rf "$DGD" "$DSTEAM/steamapps/appmanifest_1284210.acf"
rm -f "$DLOGS"/gw2-ui-scale-*.log
echo "#MY_OFF_SWITCH=1" >>"$DEVF"
echo "MY_OWN_SWITCH=1" >>"$DEVF"
dev_files
check "a line commented out is gone from the rule and status; a line I added is in, after the others" \
  eval '! grep -q MY_OFF_SWITCH "$SANDBOX/dev-rules.txt" && ! grep -q "^dev_switches=.*MY_OFF_SWITCH" "$SANDBOX/dev-status.txt" && ends_with "$(sed -n 1p "$SANDBOX/dev-rules.txt" | no_bisect_tail)" "$(game_tail);env=MY_OWN_SWITCH=1" && ends_with "$(sed -n 2p "$SANDBOX/dev-rules.txt" | no_bisect_tail)" "$(cef_tail);env=MY_OWN_SWITCH=" && grep -qE "^dev_switches=(.* )?MY_OWN_SWITCH=1\$" "$SANDBOX/dev-status.txt"'
# My DXMT fork's switches the game's rule has in every build since version 24 (DXMT_DEFAULTS, #418,
# docs/adr/0031), each while my fork's tree in the engine names it, as the table's DXMT lines did.
# That tree is what's read, not this app's build: it can be an earlier build while Steam runs with
# it. The app's tree names those of DXNAMES (none in Checks' stand-in), the engine's own DXMT gets
# none, and then the tree's DLLs give way to ones that name none, one, four and all eight (the tree
# back after). They are no lines of the file, so status lists none of them.
DTREE="$DAD/engine/lib/wine/dxgi/dxmt/aarch64-windows"
DXAPP=$(for e in $RULEDX; do if printf '%s\n' "$DXNAMES" | grep -qx "${e%%=*}"; then printf '%s ' "${e%%=*}"; fi; done)
dev_files
check "the rule's own DXMT entries of version 24 with the app's tree: those it names (${DXAPP:-none}), in their order, unset for CefHost.exe, not in status" rule_dx "$DXAPP"
dg set dxmt engine >/dev/null
dev_files
check "  the engine's own DXMT: none of them, and no DXMT_MTL4_RENDER_FENCE_ALL_STAGES" \
  eval 'rule_dx "" && ! grep -q DXMT_MTL4_RENDER_FENCE_ALL_STAGES "$SANDBOX/dev-rules.txt" && ! in_status DXMT_MTL4_RENDER_FENCE_ALL_STAGES && ! out_status DXMT_MTL4_RENDER_FENCE_ALL_STAGES'
dg set dxmt fork >/dev/null
rm -rf "$SANDBOX/dtree.keep" && cp -Rp "$DTREE" "$SANDBOX/dtree.keep"
for f in "$DTREE"/*.dll; do echo "an earlier build" >"$f"; done
dev_files
GW2_ON_MAC_DRY_RUN=1 dg play >"$SANDBOX/swplay.txt" 2>&1
check "an earlier build of my DXMT fork in the engine, which names none: none of them, and no DXMT_MTL4_PRESENT_FENCES (the rule's own since version 16), in the rule, status or a dry run of Play" \
  eval 'rule_dx "" && ! grep -qE "DXMT_MTL4_PRESENT_FENCES|$(printf "%s|" $RULEDX | sed "s/=[^|]*//g; s/|\$//")" "$SANDBOX/swplay.txt"'
printf 'x\0DXMT_WARM_JOBS\0' >"$DTREE/d3d11.dll"
dev_files
check "  one that names DXMT_WARM_JOBS: DXMT_WARM_JOBS=2 alone" rule_dx DXMT_WARM_JOBS
printf 'x\0DXMT_PSO_TABLE\0' >"$DTREE/d3d11.dll"
dev_files
check "  one that has DXMT_PSO_TABLE, which left the table at version 18: no line for it in the install's file, the rule or status" \
  eval '! grep -q DXMT_PSO_TABLE "$DEVF" "$SANDBOX/dev-rules.txt" "$SANDBOX/dev-status.txt"'
printf 'x\0DXMT_PRESENT_SKIP_NIL\0DXMT_DRAIN_SPLITS\0DXMT_REFRESH_REQUERY\0DXMT_STEADY_SLEEP\0DXMT_MTL4_SHOWN_WAIT\0' >"$DTREE/d3d11.dll"
dev_files
GW2_ON_MAC_DRY_RUN=1 dg play >"$SANDBOX/swplay.txt" 2>&1
check "  one that names jdrly/dxmt#324's, #316's and #314's four: those four, in a dry run of Play's rule too, and no DXMT_MTL4_SHOWN_WAIT, which left the table" \
  eval 'rule_dx "DXMT_PRESENT_SKIP_NIL DXMT_DRAIN_SPLITS DXMT_REFRESH_REQUERY DXMT_STEADY_SLEEP" && line_has "$SANDBOX/swplay.txt" "[dry-run] rule " ";env=DXMT_PRESENT_SKIP_NIL=1;env=DXMT_DRAIN_SPLITS=1;env=DXMT_REFRESH_REQUERY=1;env=DXMT_STEADY_SLEEP=1" && ! grep -q DXMT_MTL4_SHOWN_WAIT "$SANDBOX/dev-rules.txt" "$SANDBOX/dev-status.txt" "$SANDBOX/swplay.txt"'
check "  and the rule's own DXMT_MTL4_PRESENT=mtl3 out at Metal 4, the default, status saying so" \
  eval 'grep -qx metal=4 "$SANDBOX/dev-status.txt" && grep -qxF "metal_present_out=DXMT_MTL4_PRESENT=mtl3 (my DXMT fork doesn'"'"'t have it)" "$SANDBOX/dev-status.txt"'
printf 'x\0DXMT_WARM_JOBS\0DXMT_SKIP_SAME_SRV\0DXMT_COMPILE_DEMAND\0DXMT_RENAME_TRIM\0DXMT_PRESENT_SKIP_NIL\0DXMT_DRAIN_SPLITS\0DXMT_REFRESH_REQUERY\0DXMT_STEADY_SLEEP\0' >"$DTREE/d3d11.dll"
dev_files
check "  one that names all eight: the eight in their order" rule_dx "$(printf '%s ' $RULEDX | sed 's/=[^ ]*//g')"
# (a line of mine with a value I changed: after the rule's entry, so it wins)
echo DXMT_RENAME_TRIM=300 >>"$DEVF"
dev_files
check "  a DXMT_RENAME_TRIM=300 line of mine: in the rule after the rule's own DXMT_RENAME_TRIM=600, and in status" \
  eval 'sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qE ";env=DXMT_RENAME_TRIM=600;(.*;)?env=DXMT_RENAME_TRIM=300(;|\$)" && in_status DXMT_RENAME_TRIM=300'
sed -i '' '/^DXMT_RENAME_TRIM=300$/d' "$DEVF"
# (jdrly/dxmt#316's drain: the rule's own whatever the Metal row says, though it acts only on Metal
# 3. jdrly/dxmt#227's present and jdrly/dxmt#358's present fences: the rule's own at Metal 4, before
# the drain. Status and the rules to files, for grep)
dtree_names() { printf 'x\0DXMT_MTL4_PRESENT\0DXMT_DRAIN_SPLITS\0DXMT_MTL4_PRESENT_FENCES\0' >"$DTREE/d3d11.dll"; }
dtree_names
dev_files
check "  one that names those three, at Metal 4: DXMT_MTL4_PRESENT=mtl3 right after DXMT_METAL4=1, DXMT_MTL4_PRESENT_FENCES=1 and DXMT_DRAIN_SPLITS=1 after it, none a line of the file; each unset for CefHost.exe" \
  eval 'sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qE ";env=DXMT_METAL4=1;env=DXMT_MTL4_PRESENT=mtl3;env=DXMT_MTL4_PRESENT_FENCES=1;env=DXMT_DRAIN_SPLITS=1(;|\$)" && grep -qx "metal_present=DXMT_MTL4_PRESENT=mtl3" "$SANDBOX/dev-status.txt" && rule_dx DXMT_DRAIN_SPLITS && [ "$(grep -o "env=DXMT_MTL4_PRESENT_FENCES=1" "$SANDBOX/dev-rules.txt" | wc -l | tr -d " ")" = 1 ] && ! grep -q "^dev_switches=.*DXMT_MTL4_PRESENT" "$SANDBOX/dev-status.txt" && sed -n 2p "$SANDBOX/dev-rules.txt" | grep -q ";env=DXMT_METAL4=;env=DXMT_MTL4_PRESENT=;env=DXMT_MTL4_PRESENT_FENCES=;env=DXMT_DRAIN_SPLITS="'
# (a line of mine with the same variable: after the rule's entry, so it wins)
echo DXMT_MTL4_PRESENT=done >>"$DEVF"
dg status >"$SANDBOX/dev-status.txt" 2>&1; dg rules >"$SANDBOX/dev-rules.txt" 2>&1
check "  a DXMT_MTL4_PRESENT=done line of mine: in the rule after the rule's own entry, and in status" \
  eval 'sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qE ";env=DXMT_METAL4=1;env=DXMT_MTL4_PRESENT=mtl3;(.*;)?env=DXMT_MTL4_PRESENT=done(;|\$)" && grep -q "^dev_switches=.*DXMT_MTL4_PRESENT=done" "$SANDBOX/dev-status.txt"'
sed -i '' '/^DXMT_MTL4_PRESENT=done$/d' "$DEVF"
printf 'DXMT_MTL4_RENDER_FENCE_ALL_STAGES\0DXMT_ELIDE_UNUSED_DS\0DXMT_MTL4_BLIT_RESIDENT_SKIP\0DXMT_ELIDE_UNUSED_STENCIL\0' >>"$DTREE/d3d11.dll"
dev_files
check "  at Metal 4 I get all three DXMT switches in the game and status, unset for CefHost.exe" \
  dev_active DXMT_ELIDE_UNUSED_DS=1 DXMT_MTL4_BLIT_RESIDENT_SKIP=1 DXMT_ELIDE_UNUSED_STENCIL=1
if mine; then
  check "  when my ntdll.so names WINE_HEAT_SPIN alone, I skip WINE_HEAT_SPIN_ISB" \
    dev_skipped "my ntdll.so doesn't have it" WINE_HEAT_SPIN_ISB=1
  dev_switches_line ntdll WINE_HEAT_ALERT_PARK WINE_HEAT_SEM_ONE_SPIN WINE_HEAT_SPIN WINE_HEAT_SPIN_ISB
fi
if fexb; then
  check "  when my FEX names none of the three switches, they stay out of the rules and status lists them as skipped" \
    dev_skipped "my FEX doesn't have it" FEX_INLINECALLS_FALLTHROUGH=1 FEX_TIGHT_CAS=1 FEX_INLINECALLS_SMALL=16
  dev_switches_line fex FEX_INITIALCODEBUFFERMB FEX_INLINECALLS_FALLTHROUGH FEX_INLINECALLS_SMALL FEX_TIGHT_CAS
fi
check "  one that also names DXMT_MTL4_RENDER_FENCE_ALL_STAGES, at Metal 4: DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 right after DXMT_MTL4_PRESENT_FENCES=1, before DXMT_DRAIN_SPLITS=1, unset for CefHost.exe, not in status" \
  eval 'sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qE ";env=DXMT_METAL4=1;env=DXMT_MTL4_PRESENT=mtl3;env=DXMT_MTL4_PRESENT_FENCES=1;env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1;env=DXMT_DRAIN_SPLITS=1(;|\$)" && sed -n 2p "$SANDBOX/dev-rules.txt" | grep -q ";env=DXMT_METAL4=;env=DXMT_MTL4_PRESENT=;env=DXMT_MTL4_PRESENT_FENCES=;env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=;env=DXMT_DRAIN_SPLITS=" && ! in_status DXMT_MTL4_RENDER_FENCE_ALL_STAGES && ! out_status DXMT_MTL4_RENDER_FENCE_ALL_STAGES'
dg set metal 3 >/dev/null
dg status >"$SANDBOX/dev-status.txt" 2>&1; dg rules >"$SANDBOX/dev-rules.txt" 2>&1
check "  at Metal 3: no DXMT_MTL4_PRESENT, no DXMT_MTL4_PRESENT_FENCES and no DXMT_MTL4_RENDER_FENCE_ALL_STAGES; DXMT_DRAIN_SPLITS=1 still in, right after DXMT_METAL4=0" \
  eval 'sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qE ";env=DXMT_METAL4=0;env=DXMT_DRAIN_SPLITS=1(;|\$)" && ! grep -q -e DXMT_MTL4_PRESENT= -e DXMT_MTL4_PRESENT_FENCES -e DXMT_MTL4_RENDER_FENCE_ALL_STAGES "$SANDBOX/dev-rules.txt" && grep -qxF "metal_present_out=DXMT_MTL4_PRESENT=mtl3 (the Metal row is at Metal 3)" "$SANDBOX/dev-status.txt" && ! in_status DXMT_MTL4_RENDER_FENCE_ALL_STAGES && ! out_status DXMT_MTL4_RENDER_FENCE_ALL_STAGES'
check "  at Metal 3 all three DXMT switches stay out of the rules and status says why" \
  dev_skipped "the Metal row is at Metal 3" DXMT_ELIDE_UNUSED_DS=1 DXMT_MTL4_BLIT_RESIDENT_SKIP=1 DXMT_ELIDE_UNUSED_STENCIL=1
if mine; then
  check "  I still get all three Wine switches in the game and status, unset for CefHost.exe" \
    dev_active WINE_HEAT_ALERT_PARK=1 WINE_HEAT_SEM_ONE_SPIN=20 WINE_HEAT_SPIN_ISB=1
fi
if fexb; then
  check "  when my FEX names all three switches, I get them in the game and status, unset for CefHost.exe" \
    dev_active FEX_INLINECALLS_FALLTHROUGH=1 FEX_TIGHT_CAS=1 FEX_INLINECALLS_SMALL=16
  dev_switches_line fex FEX_INITIALCODEBUFFERMB
fi
dg set metal 4 >/dev/null
# (with a DXMT DLL naming #442's Metal 4 bisect switches, bisect entries follow dev_entries on both
# lines; the dev-switches tail checks still hold at step 1 alone and at step 2 with a Play mark)
printf 'x\0DXMT_DEPENDENCY_COMPRESSION\0DXMT_MTL4_SERIALIZE\0' >"$DTREE/d3d11.dll"
rm -f "$DAD/bisect.conf"
dev_files
check "  with a DXMT DLL naming the Metal 4 bisect switches: MY_OWN_SWITCH=1 stays last before the bisect tail on both lines, and last in status" \
  eval 'sed -n 1p "$SANDBOX/dev-rules.txt" | grep -q ";env=MY_OWN_SWITCH=1;env=DXMT_DEPENDENCY_COMPRESSION=0\$" && sed -n 2p "$SANDBOX/dev-rules.txt" | grep -q ";env=MY_OWN_SWITCH=;env=DXMT_DEPENDENCY_COMPRESSION=\$" && ends_with "$(sed -n 1p "$SANDBOX/dev-rules.txt" | no_bisect_tail)" ";env=MY_OWN_SWITCH=1" && ends_with "$(sed -n 2p "$SANDBOX/dev-rules.txt" | no_bisect_tail)" ";env=MY_OWN_SWITCH=" && grep -qE "^dev_switches=(.* )?MY_OWN_SWITCH=1\$" "$SANDBOX/dev-status.txt"'
printf 'step=2\nsince=1700000001\n' >"$DAD/bisect.conf"
dev_files
check "  and at bisect step 2 with a Play mark (DXMT_MTL4_SERIALIZE=barriers, DXMT_BISECT_PLAY): the same" \
  eval 'sed -n 1p "$SANDBOX/dev-rules.txt" | grep -q ";env=MY_OWN_SWITCH=1;env=DXMT_MTL4_SERIALIZE=barriers;env=DXMT_BISECT_PLAY=1700000001\$" && sed -n 2p "$SANDBOX/dev-rules.txt" | grep -q ";env=MY_OWN_SWITCH=;env=DXMT_MTL4_SERIALIZE=;env=DXMT_BISECT_PLAY=\$" && ends_with "$(sed -n 1p "$SANDBOX/dev-rules.txt" | no_bisect_tail)" ";env=MY_OWN_SWITCH=1" && ends_with "$(sed -n 2p "$SANDBOX/dev-rules.txt" | no_bisect_tail)" ";env=MY_OWN_SWITCH=" && grep -qE "^dev_switches=(.* )?MY_OWN_SWITCH=1\$" "$SANDBOX/dev-status.txt"'
check "  and without DXMT_MTL4_RENDER_FENCE_ALL_STAGES in that DLL: no DXMT_MTL4_RENDER_FENCE_ALL_STAGES in rule or status" \
  eval '! grep -q DXMT_MTL4_RENDER_FENCE_ALL_STAGES "$SANDBOX/dev-rules.txt" && ! in_status DXMT_MTL4_RENDER_FENCE_ALL_STAGES && ! out_status DXMT_MTL4_RENDER_FENCE_ALL_STAGES'
# Promoted DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 (jdrly/dxmt#384, #479, docs/adr/0039): in at Metal 4
# when my DXMT fork names it, not in dev-switches.conf, and stands aside the Metal 4 bisect both at
# step 1 and at stop.
printf 'x\0DXMT_DEPENDENCY_COMPRESSION\0DXMT_MTL4_SERIALIZE\0DXMT_MTL4_RENDER_FENCE_ALL_STAGES\0' >"$DTREE/d3d11.dll"
rm -f "$DAD/bisect.conf"
dev_files
check "DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 promoted to the Metal 4 rule: in the rule (not status), unset for CefHost.exe, and Metal 4 bisect stands aside at step 1" \
  eval 'rule_has DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 && sed -n 2p "$SANDBOX/dev-rules.txt" | grep -qE ";env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=(;|\$)" && ! in_status DXMT_MTL4_RENDER_FENCE_ALL_STAGES && ! out_status DXMT_MTL4_RENDER_FENCE_ALL_STAGES && ! grep -qE "DXMT_DEPENDENCY_COMPRESSION|DXMT_MTL4_SERIALIZE" "$SANDBOX/dev-rules.txt" && sed -n 1p "$SANDBOX/dev-rules.txt" | grep -q ";env=MY_OWN_SWITCH=1\$"'
printf 'step=stop\nsince=\n5 clean 2026-12-06 00:00:00\n' >"$DAD/bisect.conf"
dev_files
check "  and at bisect stop: DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 stays in and DXMT_MTL4_SERIALIZE=1 stays out" \
  eval 'rule_has DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 && ! grep -q DXMT_MTL4_SERIALIZE "$SANDBOX/dev-rules.txt"'
rm -f "$DAD/bisect.conf"
rm -rf "$DTREE" && cp -Rp "$SANDBOX/dtree.keep" "$DTREE"
if mine; then
  # (a VERSION without a switches: line names nothing for a development build's lines)
  grep -v '^switches:' "$DEVKEEP/ntdll" >"$COMP/ntdll/VERSION"
  check "my ntdll.so's VERSION without a switches: line: WINE_HEAT_SPIN's line out, saying so" \
    eval 'dg status | sed -n "s/^dev_switches_out=//p" | grep -q "WINE_HEAT_SPIN=lock=20:game,event=30:game (my ntdll.so doesn'"'"'t have it)"'
  dev_switches_line ntdll WINE_HEAT_COUNT WINE_HEAT_EVPOOL WINE_HEAT_LOG WINE_HEAT_MSYNC_UNREG WINE_HEAT_SPIN WINE_HEAT_WAKE
fi
cp "$DEVF" "$SANDBOX/devf.keep"
cp "$DAD/settings.conf" "$SANDBOX/devsettings.keep"
out=$(dg repair 2>&1)
check "a second start (Repair) changes neither file and adds nothing" \
  eval 'same "$DEVF" "$SANDBOX/devf.keep" && same "$DAD/settings.conf" "$SANDBOX/devsettings.keep" && ! grep -q -e "switched on" -e "rows on" <<<"$out"'
# An update: the file one version older (version=0 stands for it), with the commented-out line, my
# own line, and WINE_HEAT_SPIN's line and its comment deleted (a switch newer than the file)
sed -i '' -e 's/^version=.*/version=0/' -e '/^WINE_HEAT_SPIN=/d' -e "/the Faster locks row's two spins/d" "$DEVF"
out=$(GW2_ON_MAC_DRY_RUN=1 dg play 2>&1)
check "Play with the file older than the table: it would write the file (dry run)" \
  eval 'grep -qxF "[dry-run] write $DEVF" <<<"$out" && grep -qxF "dev-switches.conf: version $DEVVER, switched on: WINE_HEAT_SPIN=lock=20:game,event=30:game; out of the list: DXMT_MTL4_PRESENT=mtl3 $GONE8 $GONE9 $GONE10 $GONE11 $GONE13 $GONE14 $GONE15 $GONE16 $GONE18 $GONE23 $GONE24 $GONE27 $GONE29 $GONE33" <<<"$out"'
dg repair >/dev/null 2>&1
check "  updated: the newer switch at the end, on, under its comment; the commented-out line and mine kept" \
  eval '[ "$(head -1 "$DEVF")" = "version=$DEVVER" ] && [ "$(tail -1 "$DEVF")" = WINE_HEAT_SPIN=lock=20:game,event=30:game ] && tail -2 "$DEVF" | head -1 | grep -q "^# my ntdll.so " && grep -qx "#MY_OFF_SWITCH=1" "$DEVF" && grep -qx MY_OWN_SWITCH=1 "$DEVF"'
dg set metalfx off >/dev/null
dg repair >/dev/null 2>&1
check "a row I turn off stays off through the next update" eval 'grep -qx metalfx=off "$DAD/settings.conf" && grep -qx dev_version=2 "$DAD/settings.conf"'
# (a file a development build before row 2 wrote, with Debug logging off: row 2 turns it on once,
# the rows of 1 stay as they are; Debug logging off afterwards stays off)
sed -i '' -e 's/^dev_version=.*/dev_version=1/' -e 's/^debug=.*/debug=off/' "$DAD/settings.conf"
out=$(dg repair 2>&1)
check "a file at dev_version=1 with Debug logging off: row 2 turns it on once, metalfx stays off" \
  eval 'grep -qx debug=on "$DAD/settings.conf" && grep -qx metalfx=off "$DAD/settings.conf" && grep -qx dev_version=2 "$DAD/settings.conf" && grep -qx "Development build: the switch rows on, once: debug=on" <<<"$out"'
dg set debug off >/dev/null
dg repair >/dev/null 2>&1
check "  Debug logging off afterwards stays off" eval 'grep -qx debug=off "$DAD/settings.conf" && grep -qx dev_version=2 "$DAD/settings.conf"'
dg set debug on >/dev/null
# drop_rows: the file without those variables' lines, their comments and the empty line above
# each, as an older build wrote them
drop_rows() { # <file> <NAME...>
  local f=$1
  shift
  awk -v names="$*" '
    BEGIN { n = split(names, a, " "); for (i = 1; i <= n; i++) want[a[i]] = 1 }
    { l[NR] = $0 }
    END {
      for (i = 1; i <= NR; i++) {
        k = l[i]; sub(/=.*/, "", k)
        if (l[i] ~ /^[A-Z]/ && (k in want)) {
          d[i] = 1
          if (i > 1 && index(l[i - 1], "# ") == 1) { d[i - 1] = 1; if (i > 2 && l[i - 2] == "") d[i - 2] = 1 }
        }
      }
      for (i = 1; i <= NR; i++) if (!d[i]) print l[i]
    }' "$f"
}
# added_ok <file> <label|ref|entry>...: per row, an empty line, "# <label> (<ref>), unplayed: …"
# and <entry>, nothing more
cp "$DEVF" "$SANDBOX/devf.full"
added_ok() {
  local f=$1 i=0 r label ref entry
  shift
  [ "$(wc -l <"$f" | tr -d ' ')" = $(($# * 3)) ] || return 1
  for r in "$@"; do
    label=${r%%|*} r=${r#*|}
    ref=${r%%|*} entry=${r#*|}
    [ -z "$(sed -n "$((i + 1))p" "$f")" ] || return 1
    case "$(sed -n "$((i + 2))p" "$f")" in "# $label ($ref), unplayed: "*) ;; *) return 1 ;; esac
    [ "$(sed -n "$((i + 3))p" "$f")" = "$entry" ] || return 1
    i=$((i + 3))
  done
}
# A file at version 12 or 13, which has WINE_HEAT_SPIN's line as that build wrote it, under its
# comment (here at the end, #368, #370): as written, the line and its comment go and version 14's
# value comes at the end under its own comment. Version 12's line goes from a file at version 12
# though version 13's line is the newer row of DEV_GONE. A value I changed stays, one I commented out
# stays as it is, and one I deleted stays deleted: no line comes for any of them, nor with a line of
# mine beside the old one (those edge cases run on version 12; version 13 checks its own line).
spin_old() { # <line>: the file as the build of version $old would have it, <line> last under its comment
  { cat "$SANDBOX/devf.spinrest"; echo; echo "$oldcomment"; echo "$1"; } >"$DEVF"
}
for old in 12 13; do
  if [ "$old" = 12 ]; then
    oldline=$GONE13 oldgone="$GONE13 $GONE14 $GONE15 $GONE16 $GONE18 $GONE23 $GONE24 $GONE27 $GONE29 $GONE33"
    oldcomment="# my ntdll.so (#14,#45), unplayed: the Faster locks row's two spins, and the job workers spin 5 µs on their semaphore before they sleep. While this line is here, its value replaces the row's."
  else
    oldline=$GONE14 oldgone="$GONE14 $GONE15 $GONE16 $GONE18 $GONE23 $GONE24 $GONE27 $GONE29 $GONE33"
    oldcomment="# my ntdll.so (#14,#45,#368), unplayed: the Faster locks row's two spins, and every other job worker spins before a lock sleep too, so one session compares the two halves: each thread's row in the heat log says spin 1 or spin 0. Needs my ntdll.so from jdrly/wine#59 on: an older one doesn't know the scope and leaves the lock spin off. While this line is here, its value replaces the row's."
  fi
  drop_rows "$SANDBOX/devf.full" WINE_HEAT_SPIN | sed "s/^version=.*/version=$old/" >"$SANDBOX/devf.spinrest"
  spin_old "$oldline"
  GW2_ON_MAC_DRY_RUN=1 dg play >"$SANDBOX/spinplay.txt" 2>&1
  check "a file at version $old with WINE_HEAT_SPIN's line as it wrote it: Play would switch the new value on and say the old ones left the list (dry run)" \
    eval 'grep -qxF "dev-switches.conf: version $DEVVER, switched on: WINE_HEAT_SPIN=lock=20:game,event=30:game; out of the list: $oldgone" "$SANDBOX/spinplay.txt"'
  dg repair >/dev/null 2>&1
  n=$(wc -l <"$DEVF" | tr -d ' ')
  awk -v n="$n" 'NR > 1 && NR <= n - 3' "$DEVF" >"$SANDBOX/devf.spinnew"
  sed 1d "$SANDBOX/devf.spinrest" >"$SANDBOX/devf.spinkeep"
  tail -3 "$DEVF" >"$SANDBOX/devf.added"
  check "  updated: the old line, its comment and the empty line above them gone, the new one at the end under its comment, the rest as it was" \
    eval '[ "$(head -1 "$DEVF")" = "version=$DEVVER" ] && same "$SANDBOX/devf.spinkeep" "$SANDBOX/devf.spinnew" && added_ok "$SANDBOX/devf.added" "my ntdll.so|#14,#45,#370|WINE_HEAT_SPIN=lock=20:game,event=30:game"'
  [ "$old" = 12 ] || continue
  for hand in WINE_HEAT_SPIN=lock=50:game "#$oldline" "no line"; do
    if [ "$hand" = "no line" ]; then cp "$SANDBOX/devf.spinrest" "$DEVF"; else spin_old "$hand"; fi
    sed 1d "$DEVF" >"$SANDBOX/devf.spinhand"
    GW2_ON_MAC_DRY_RUN=1 dg play >"$SANDBOX/spinplay.txt" 2>&1
    dg repair >/dev/null 2>&1
    check "  a version-$old file with $hand: nothing switched on, the file as it was but its version" \
      eval 'grep -qxF "dev-switches.conf: version $DEVVER, switched on: nothing; out of the list: $oldgone" "$SANDBOX/spinplay.txt" && [ "$(head -1 "$DEVF")" = "version=$DEVVER" ] && [ "$(sed 1d "$DEVF")" = "$(cat "$SANDBOX/devf.spinhand")" ]'
  done
  spin_old "$oldline
WINE_HEAT_SPIN=lock=50:game"
  GW2_ON_MAC_DRY_RUN=1 dg play >"$SANDBOX/spinplay.txt" 2>&1
  dg repair >/dev/null 2>&1
  check "  a version-$old file with the old line and a WINE_HEAT_SPIN=lock=50:game of mine after it: nothing switched on, the old line and its comment gone, mine kept last" \
    eval 'grep -qxF "dev-switches.conf: version $DEVVER, switched on: nothing; out of the list: $oldgone" "$SANDBOX/spinplay.txt" && [ "$(head -1 "$DEVF")" = "version=$DEVVER" ] && [ "$(sed 1d "$DEVF")" = "$(sed 1d "$SANDBOX/devf.spinrest"; echo WINE_HEAT_SPIN=lock=50:game)" ]'
done
cp "$SANDBOX/devf.full" "$DEVF"
# The table (version 4 took DXMT_MTL4_PRESENT=mtl3 out) over the file of a build at version 3, which has DXMT_MTL4_PRESENT=mtl3
# under the comment that build wrote (here at the end): as written, the line and its comment go; a
# value I changed stays; commented out, it becomes DXMT_MTL4_PRESENT=mtl4. Nothing else changes.
cp "$DEVF" "$SANDBOX/devf.now"
v3_present() { # <line>: the file as a version-3 build would have it, <line> last under its comment
  { echo version=3; sed 1d "$SANDBOX/devf.now"; echo
    echo "# my DXMT fork (jdrly/dxmt#227), unplayed: only with the Metal row at Metal 4, nothing on Metal 3: each frame is presented the Metal 3 way, through a Metal 3 command buffer, and everything else stays on Metal 4"
    echo "$1"; } >"$DEVF"
}
v3_present DXMT_MTL4_PRESENT=mtl3
out=$(GW2_ON_MAC_DRY_RUN=1 dg play 2>&1)
check "a file at version 3 with DXMT_MTL4_PRESENT=mtl3: Play would switch nothing on and say it left the list (dry run)" \
  eval 'grep -qxF "dev-switches.conf: version $DEVVER, switched on: nothing; out of the list: DXMT_MTL4_PRESENT=mtl3 $GONE8 $GONE9 $GONE10 $GONE11 $GONE13 $GONE14 $GONE15 $GONE16 $GONE18 $GONE23 $GONE24 $GONE27 $GONE29 $GONE33" <<<"$out"'
dg repair >/dev/null 2>&1
check "  updated: the line, its comment and the empty line above them gone, the table's version, the rest as it was" same "$DEVF" "$SANDBOX/devf.now"
v3_present DXMT_MTL4_PRESENT=done
sed 1d "$DEVF" >"$SANDBOX/devf.v3"
dg repair >/dev/null 2>&1
dtree_names
dg rules >"$SANDBOX/dev-rules.txt" 2>&1
check "  a DXMT_MTL4_PRESENT=done line (a value I changed): kept with its comment, and in the rule after the rule's own entry, so it wins" \
  eval '[ "$(head -1 "$DEVF")" = "version=$DEVVER" ] && [ "$(sed 1d "$DEVF")" = "$(cat "$SANDBOX/devf.v3")" ] && sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qE ";env=DXMT_METAL4=1;env=DXMT_MTL4_PRESENT=mtl3;(.*;)?env=DXMT_MTL4_PRESENT=done(;|\$)"'
rm -rf "$DTREE" && cp -Rp "$SANDBOX/dtree.keep" "$DTREE"
v3_present '#DXMT_MTL4_PRESENT=mtl3'
n=$(wc -l <"$DEVF" | tr -d ' ')
awk -v n="$n" 'NR > 1 && NR < n' "$DEVF" >"$SANDBOX/devf.v3"
dg repair >/dev/null 2>&1
n=$(wc -l <"$DEVF" | tr -d ' ')
awk -v n="$n" 'NR > 1 && NR < n - 1' "$DEVF" >"$SANDBOX/devf.v4"
dtree_names
dg rules >"$SANDBOX/dev-rules.txt" 2>&1
check "  commented out (to play Metal 4's own present): DXMT_MTL4_PRESENT=mtl4 in its place under a comment saying why, the rest as it was, and in the rule after the rule's own entry" \
  eval '[ "$(head -1 "$DEVF")" = "version=$DEVVER" ] && same "$SANDBOX/devf.v3" "$SANDBOX/devf.v4" && [ "$(tail -1 "$DEVF")" = DXMT_MTL4_PRESENT=mtl4 ] && tail -2 "$DEVF" | head -1 | grep -q "^# Commented out before version 4\. DXMT_MTL4_PRESENT=mtl3 is on without this line now, so this keeps it off\." && sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qE ";env=DXMT_METAL4=1;env=DXMT_MTL4_PRESENT=mtl3;(.*;)?env=DXMT_MTL4_PRESENT=mtl4(;|\$)"'
rm -rf "$DTREE" && cp -Rp "$SANDBOX/dtree.keep" "$DTREE"
# The table (version 15 took the ten lines of the topics my forks drop out, #373) over the file of a
# build at version 14, which has them under the comments that build wrote: as written, each line and
# its comment go; a value I changed stays; commented out, a line stays as it is, since its switch
# leaves my fork; one I deleted stays deleted. (A real version-14 file has them among the others;
# dev_gone reads line by line, so here they are at the end)
cp "$DEVF" "$SANDBOX/devf.now15"
v14_gone() { # <the WINE_MACDRV_CALL line> <the DXMT_PRESENTER_FREE line> <the FEX_LEA32BITADDS line, or nothing>
  { echo version=14; sed 1d "$SANDBOX/devf.now15"; echo
    echo "# my winemac.so (#62), unplayed: a window's view frame goes to the main thread only when it changed"
    echo "WINE_MACDRV_VIEW=changes"; echo
    echo "# my winemac.so (#62), unplayed: ClipCursor doesn't call the main thread for the rectangle it applied last"
    echo "WINE_MACDRV_CLIP=changes"; echo
    echo "# my winemac.so (#62), unplayed: after a call to the main thread, the event pipe holds a byte only if an event waits"
    echo "$1"; echo
    echo "# my winemac.so (#62), unplayed: ProcessEvents asks the event pipe for its byte count instead of polling it"
    echo "WINE_MACDRV_DRAIN=fionread"; echo
    echo "# my win32u.so (#61), unplayed: SetCursor answers a repeated cursor from shared memory"
    echo "WINE_WIN32U_SETCURSOR=shm"; echo
    echo "# my win32u.so (#61), unplayed: an empty PeekMessage doesn't yield"
    echo "WINE_WIN32U_PEEK_YIELD=off"; echo
    echo "# my DXMT fork (jdrly/dxmt#185), unplayed: a swap chain's presenter is freed with its last reference"
    echo "$2"
    if [ -n "$3" ]; then echo
      echo "# my FEX (#164), unplayed: lea with a 32-bit destination computes its address with 32-bit adds, one instruction instead of two"
      echo "$3"
    fi
    echo
    echo "# my FEX (#164), unplayed: movsx and movsxd from memory load and sign-extend in one instruction when the load needs no TSO emulation, which hardware TSO turns off"
    echo "FEX_SIGNEXTENDINGLOADS=1"; echo
    echo "# my FEX (#165), unplayed: threads that miss on the same entry at once compile it once, and FEX's pool allocators read the CPU's counter for their clock instead of QueryPerformanceCounter"
    echo "FEX_ENTRYCOMPILELOCK=1"; } >"$DEVF"
}
v14_gone WINE_MACDRV_CALL=quiet DXMT_PRESENTER_FREE=1 FEX_LEA32BITADDS=1
out=$(GW2_ON_MAC_DRY_RUN=1 dg play 2>&1)
check "a file at version 14 with the ten lines my forks drop: Play would switch nothing on and say they left the list (dry run)" \
  eval 'grep -qxF "dev-switches.conf: version $DEVVER, switched on: nothing; out of the list: $GONE15 $GONE16 $GONE18 $GONE23 $GONE24 $GONE27 $GONE29 $GONE33" <<<"$out"'
dg repair >/dev/null 2>&1
check "  updated: the ten lines, their comments and the empty lines above them gone, the table's version, the rest as it was" same "$DEVF" "$SANDBOX/devf.now15"
v14_gone WINE_MACDRV_CALL=loud '#DXMT_PRESENTER_FREE=1' ''
dg repair >/dev/null 2>&1
check "  a WINE_MACDRV_CALL=loud line (a value I changed), #DXMT_PRESENTER_FREE=1 (commented out) and no FEX_LEA32BITADDS line (deleted): the first two kept with their comments, the other seven gone, nothing added" \
  eval '[ "$(head -1 "$DEVF")" = "version=$DEVVER" ] && grep -qx WINE_MACDRV_CALL=loud "$DEVF" && grep -qx "#DXMT_PRESENTER_FREE=1" "$DEVF" && ! grep -q -e "^WINE_MACDRV_VIEW=" -e "^WINE_MACDRV_CLIP=" -e "^WINE_MACDRV_DRAIN=" -e "^WINE_WIN32U_" -e "^DXMT_PRESENTER_FREE=" -e "^FEX_ENTRYCOMPILELOCK=" -e "^FEX_LEA32BITADDS=" -e "^FEX_SIGNEXTENDINGLOADS=" -e "Commented out before version 15" "$DEVF" && [ "$(grep -c "^[A-Z#]" "$DEVF")" = "$(($(grep -c "^[A-Z#]" "$SANDBOX/devf.now15") + 4))" ]'
cp "$SANDBOX/devf.now15" "$DEVF"
# The table (version 23 took out the nine lines of versions 19 to 22: the game's rule has them in
# every build, #415, docs/adr/0030) over the file of a build at version 22, which has them at the
# end under the comments that build wrote (their text shortened: dev_gone goes by the piece and
# the issue). As written, each line and its comment go. A value I changed stays and goes into the
# rule as it is, after the rule's own entry, so it wins. Commented out, a line becomes FEX's
# default or GW2_UI_SCALE_IMPORTS=0 under a comment saying why. Deleted, nothing comes. (My FEX's
# record names FEX_ABIFLAGS for the order of the rule's two, and is narrowed again after)
cp "$DEVF" "$SANDBOX/devf.now23"
V22ROWS="my FEX|#391|FEX_GUESTADDRESSLITERALS=1
my FEX|#392|FEX_EXITFPCRCHECK=afp
my FEX|#395|FEX_FOLDBRANCHPASTMARKERS=1
my FEX|#389|FEX_SKIPRETURNSITESUSPENDCHECK=1
my FEX|#390|FEX_ABIFLAGS=both
the interface addon|#404|GW2_UI_SCALE_IMPORTS=1
my FEX|#406|FEX_LOOKUPCACHEUNMARKFIRST=1
my FEX|#407|FEX_EXITDOORBELLFROMFRAME=1
my FEX|#408|FEX_INLINECALLS=256"
v22_file() { # <version> <rows, "label|ref|line" a line>: devf.now23 at <version>, then each row as a version-22 build wrote it
  local label ref l
  { echo "version=$1"; sed 1d "$SANDBOX/devf.now23"
    printf '%s\n' "$2" | while IFS='|' read -r label ref l; do
      [ -n "$l" ] || continue
      echo; echo "# $label ($ref), unplayed: what the build of version 22 said"; echo "$l"
    done; }
}
v22_file 22 "$V22ROWS" >"$DEVF"
out=$(GW2_ON_MAC_DRY_RUN=1 dg play 2>&1)
check "a file at version 22 with the nine lines the rule has now: Play would switch nothing on and say they left the list (dry run)" \
  eval 'grep -qxF "dev-switches.conf: version $DEVVER, switched on: nothing; out of the list: $GONE23 $GONE24 $GONE27 $GONE29 $GONE33" <<<"$out"'
dg repair >/dev/null 2>&1
check "  updated: the nine lines, their comments and the empty lines above them gone, the table's version, the rest as it was" same "$DEVF" "$SANDBOX/devf.now23"
v22_file 22 "" >"$DEVF"
dg repair >/dev/null 2>&1
check "  a version-22 file without them (deleted): the table's version, nothing added" same "$DEVF" "$SANDBOX/devf.now23"
if fexb; then dev_switches_line fex FEX_INITIALCODEBUFFERMB FEX_ABIFLAGS; fi
V22HAND=$(printf '%s\n' "$V22ROWS" | sed -e 's/|FEX_ABIFLAGS=both$/|FEX_ABIFLAGS=ret/' -e 's/|GW2_UI_SCALE_IMPORTS=1$/|GW2_UI_SCALE_IMPORTS=count/' -e 's/|FEX_INLINECALLS=256$/|FEX_INLINECALLS=64/')
v22_file 22 "$V22HAND" >"$DEVF"
v22_file "$DEVVER" "$(printf '%s\n' "$V22HAND" | grep -e '=ret$' -e '=count$' -e '=64$')" >"$SANDBOX/devf.v22hand"
dg repair >/dev/null 2>&1
dev_files
check "  FEX_ABIFLAGS=ret, GW2_UI_SCALE_IMPORTS=count and FEX_INLINECALLS=64 (values I changed): kept with their comments, the other six gone, each in the rule as it is, FEX_ABIFLAGS=ret after the rule's own" \
  eval 'same "$DEVF" "$SANDBOX/devf.v22hand" && rule_has FEX_ABIFLAGS=ret && rule_has GW2_UI_SCALE_IMPORTS=count && rule_has FEX_INLINECALLS=64 && { ! fexb || sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qE ";env=FEX_ABIFLAGS=both;(.*;)?env=FEX_ABIFLAGS=ret(;|\$)"; }'
v22_file 22 "$(printf '%s\n' "$V22ROWS" | sed -E 's/[|](FEX_EXITFPCRCHECK|FEX_ABIFLAGS|FEX_GUESTADDRESSLITERALS|GW2_UI_SCALE_IMPORTS)=/|#\1=/')" >"$DEVF"
dg repair >/dev/null 2>&1
dev_files
# off23 <NAME=off> <the row's line>: the file has NAME=off right under the comment dev_gone writes
off23() { awk -v l="$1" -v c="# Commented out before version 23. $2 is on without this line now, so this keeps it off." '$0 == l && index(p, c) == 1 { f = 1 } { p = $0 } END { exit !f }' "$DEVF"; }
check "  commented out: FEX_EXITFPCRCHECK=always, FEX_ABIFLAGS=off, FEX_GUESTADDRESSLITERALS=0 and GW2_UI_SCALE_IMPORTS=0 in their places, each under a comment saying why, and in the rule; the other five gone" \
  eval '[ "$(head -1 "$DEVF")" = "version=$DEVVER" ] && off23 FEX_EXITFPCRCHECK=always FEX_EXITFPCRCHECK=afp && off23 FEX_ABIFLAGS=off FEX_ABIFLAGS=both && off23 FEX_GUESTADDRESSLITERALS=0 FEX_GUESTADDRESSLITERALS=1 && off23 GW2_UI_SCALE_IMPORTS=0 GW2_UI_SCALE_IMPORTS=1 && ! grep -qE "^#(FEX_EXITFPCRCHECK|FEX_ABIFLAGS|FEX_GUESTADDRESSLITERALS|GW2_UI_SCALE_IMPORTS)=|^(FEX_FOLDBRANCHPASTMARKERS|FEX_SKIPRETURNSITESUSPENDCHECK|FEX_LOOKUPCACHEUNMARKFIRST|FEX_EXITDOORBELLFROMFRAME|FEX_INLINECALLS)=" "$DEVF" && rule_has FEX_ABIFLAGS=off && rule_has GW2_UI_SCALE_IMPORTS=0'
if fexb; then dev_switches_line fex FEX_INITIALCODEBUFFERMB; fi
cp "$SANDBOX/devf.now23" "$DEVF"
# The table (version 24 took out the other twelve lines I played on 0.2.2-dev.8: the game's rule has
# them in every build too, #418, docs/adr/0031) over the file of a build at version 23, which has
# them at the end under the comments that build wrote (their text shortened). As written, each line
# and its comment go. A value I changed stays and goes into the rule after the rule's own entry, so
# it wins. Commented out, a line becomes FEX's or my fork's default under a comment saying why.
# Deleted, nothing comes. (A tree that names the eight DXMT switches, and my FEX's record naming
# FEX_HOSTFEATURES, for the rule's own entries; both back after)
cp "$DEVF" "$SANDBOX/devf.now24"
V23ROWS="my FEX|#113|FEX_HARDWARETSOSYSCALLS=keep
FEX's own option|#47|FEX_DYNAMICL1CACHE=0
my DXMT fork|jdrly/dxmt#159|DXMT_WARM_JOBS=2
my DXMT fork|jdrly/dxmt#147|DXMT_SKIP_SAME_SRV=1
my DXMT fork|jdrly/dxmt#73|DXMT_COMPILE_DEMAND=1
my FEX|#118|FEX_HOSTFEATURES=disableavx
my DXMT fork|jdrly/dxmt#265|DXMT_RENAME_TRIM=600
my DXMT fork|jdrly/dxmt#324|DXMT_PRESENT_SKIP_NIL=1
my DXMT fork|jdrly/dxmt#316|DXMT_DRAIN_SPLITS=1
my DXMT fork|jdrly/dxmt#314|DXMT_REFRESH_REQUERY=1
my DXMT fork|jdrly/dxmt#314|DXMT_STEADY_SLEEP=1
my FEX|#343|FEX_RETURNLOOKUPOUTOFLINE=1"
v23_file() { # <version> <rows, "label|ref|line" a line>: devf.now24 at <version>, then each row as a version-23 build wrote it
  local label ref l
  { echo "version=$1"; sed 1d "$SANDBOX/devf.now24"
    printf '%s\n' "$2" | while IFS='|' read -r label ref l; do
      [ -n "$l" ] || continue
      echo; echo "# $label ($ref), unplayed: what the build of version 23 said"; echo "$l"
    done; }
}
v23_file 23 "$V23ROWS" >"$DEVF"
out=$(GW2_ON_MAC_DRY_RUN=1 dg play 2>&1)
check "a file at version 23 with the twelve lines the rule has now: Play would switch nothing on and say they left the list (dry run)" \
  eval 'grep -qxF "dev-switches.conf: version $DEVVER, switched on: nothing; out of the list: $GONE24 $GONE27 $GONE29 $GONE33" <<<"$out"'
dg repair >/dev/null 2>&1
check "  updated: the twelve lines, their comments and the empty lines above them gone, the table's version, the rest as it was" same "$DEVF" "$SANDBOX/devf.now24"
v23_file 23 "" >"$DEVF"
dg repair >/dev/null 2>&1
check "  a version-23 file without them (deleted): the table's version, nothing added" same "$DEVF" "$SANDBOX/devf.now24"
# (dtree_all after each Repair, which puts the app's tree back)
dtree_all() { printf 'x\0DXMT_WARM_JOBS\0DXMT_SKIP_SAME_SRV\0DXMT_COMPILE_DEMAND\0DXMT_RENAME_TRIM\0DXMT_PRESENT_SKIP_NIL\0DXMT_DRAIN_SPLITS\0DXMT_REFRESH_REQUERY\0DXMT_STEADY_SLEEP\0' >"$DTREE/d3d11.dll"; }
if fexb; then dev_switches_line fex FEX_INITIALCODEBUFFERMB FEX_HOSTFEATURES=disableavx; fi
V23HAND=$(printf '%s\n' "$V23ROWS" | sed -e 's/|DXMT_RENAME_TRIM=600$/|DXMT_RENAME_TRIM=300/' -e 's/|DXMT_WARM_JOBS=2$/|DXMT_WARM_JOBS=3/' -e 's/|FEX_HOSTFEATURES=disableavx$/|FEX_HOSTFEATURES=disableavx,enableafp/')
v23_file 23 "$V23HAND" >"$DEVF"
v23_file "$DEVVER" "$(printf '%s\n' "$V23HAND" | grep -e '=300$' -e '=3$' -e '=disableavx,enableafp$')" >"$SANDBOX/devf.v23hand"
dg repair >/dev/null 2>&1
dtree_all
dev_files
check "  DXMT_WARM_JOBS=3, FEX_HOSTFEATURES=disableavx,enableafp and DXMT_RENAME_TRIM=300 (values I changed): kept with their comments, the other nine gone, each in the rule after the rule's own entry" \
  eval 'same "$DEVF" "$SANDBOX/devf.v23hand" && sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qE ";env=DXMT_WARM_JOBS=2;(.*;)?env=DXMT_WARM_JOBS=3(;|\$)" && sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qE ";env=DXMT_RENAME_TRIM=600;(.*;)?env=DXMT_RENAME_TRIM=300(;|\$)" && { ! fexb || sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qE ";env=FEX_HOSTFEATURES=disableavx;(.*;)?env=FEX_HOSTFEATURES=disableavx,enableafp(;|\$)"; }'
v23_file 23 "$(printf '%s\n' "$V23ROWS" | sed -E 's/[|](FEX_HARDWARETSOSYSCALLS|FEX_DYNAMICL1CACHE|DXMT_WARM_JOBS|FEX_HOSTFEATURES|DXMT_SKIP_SAME_SRV)=/|#\1=/')" >"$DEVF"
dg repair >/dev/null 2>&1
dtree_all
dev_files
# off24 <NAME=off> <the row's line>: the file has NAME=off right under the comment dev_gone writes
off24() { awk -v l="$1" -v c="# Commented out before version 24. $2 is on without this line now, so this keeps it off." '$0 == l && index(p, c) == 1 { f = 1 } { p = $0 } END { exit !f }' "$DEVF"; }
check "  commented out: FEX_HARDWARETSOSYSCALLS=switch, FEX_DYNAMICL1CACHE=1, DXMT_WARM_JOBS=1, FEX_HOSTFEATURES=enableavx and DXMT_SKIP_SAME_SRV=0 in their places, each under a comment saying why, and in the rule; the other seven gone" \
  eval '[ "$(head -1 "$DEVF")" = "version=$DEVVER" ] && off24 FEX_HARDWARETSOSYSCALLS=switch FEX_HARDWARETSOSYSCALLS=keep && off24 FEX_DYNAMICL1CACHE=1 FEX_DYNAMICL1CACHE=0 && off24 DXMT_WARM_JOBS=1 DXMT_WARM_JOBS=2 && off24 FEX_HOSTFEATURES=enableavx FEX_HOSTFEATURES=disableavx && off24 DXMT_SKIP_SAME_SRV=0 DXMT_SKIP_SAME_SRV=1 && ! grep -qE "^#(FEX_HARDWARETSOSYSCALLS|FEX_DYNAMICL1CACHE|DXMT_WARM_JOBS|FEX_HOSTFEATURES|DXMT_SKIP_SAME_SRV)=|^(DXMT_COMPILE_DEMAND|DXMT_RENAME_TRIM|DXMT_PRESENT_SKIP_NIL|DXMT_DRAIN_SPLITS|DXMT_REFRESH_REQUERY|DXMT_STEADY_SLEEP|FEX_RETURNLOOKUPOUTOFLINE)=" "$DEVF" && rule_has FEX_HARDWARETSOSYSCALLS=switch && rule_has FEX_DYNAMICL1CACHE=1 && rule_has DXMT_WARM_JOBS=1 && rule_has DXMT_SKIP_SAME_SRV=0 && { ! fexb || rule_has FEX_HOSTFEATURES=enableavx; }'
# (ADR 0031 regressions: #FEX_HOSTFEATURES=disableavx next to active FEX_HOSTFEATURES=enableafp stays
# commented out so disableavx stays on through the join, and a commented comma list
# #FEX_HOSTFEATURES=disableavx,enableafp stays untouched without losing its other items)
{ echo version=23; sed 1d "$SANDBOX/devf.now24"
  echo; echo "FEX_HOSTFEATURES=enableafp"; echo "#FEX_HOSTFEATURES=disableavx"; } >"$DEVF"
dg repair >/dev/null 2>&1
dev_files
check "  v23 with active FEX_HOSTFEATURES=enableafp and #FEX_HOSTFEATURES=disableavx: comment kept (ADR 0031, no enableavx)" \
  eval '[ "$(head -1 "$DEVF")" = "version=$DEVVER" ] && grep -qx FEX_HOSTFEATURES=enableafp "$DEVF" && grep -qx "#FEX_HOSTFEATURES=disableavx" "$DEVF" && ! grep -qx FEX_HOSTFEATURES=enableavx "$DEVF" && { ! fexb || rule_has FEX_HOSTFEATURES=disableavx,enableafp; }'
{ echo version=23; sed 1d "$SANDBOX/devf.now24"
  echo; echo "#FEX_HOSTFEATURES=disableavx,enableafp"; } >"$DEVF"
dg repair >/dev/null 2>&1
check "  v23 with commented comma list #FEX_HOSTFEATURES=disableavx,enableafp: kept intact (no items lost)" \
  eval '[ "$(head -1 "$DEVF")" = "version=$DEVVER" ] && grep -qx "#FEX_HOSTFEATURES=disableavx,enableafp" "$DEVF" && ! grep -qx FEX_HOSTFEATURES=enableavx "$DEVF"'
if fexb; then dev_switches_line fex FEX_INITIALCODEBUFFERMB; fi
rm -rf "$DTREE" && cp -Rp "$SANDBOX/dtree.keep" "$DTREE"
cp "$SANDBOX/devf.now24" "$DEVF"
# A file at version 26 (with WINE_HEAT_GAME_PRIO=1 from version 25, #473): as written, the line,
# its comment and the empty line above it go; a value I changed stays; commented out, it stays
# commented out (off value is -); deleted, nothing comes.
cp "$DEVF" "$SANDBOX/devf.now27"
v26_prio() { # <line, or nothing>: devf.now27 at version 26, with WINE_HEAT_GAME_PRIO last under its comment
  { echo version=26; sed 1d "$SANDBOX/devf.now27"
    if [ -n "$1" ]; then
      echo
      echo "# my ntdll.so (#453), unplayed: what the build of version 25 said"
      echo "$1"
    fi; } >"$DEVF"
}
v26_prio WINE_HEAT_GAME_PRIO=1
out=$(GW2_ON_MAC_DRY_RUN=1 dg play 2>&1)
check "a file at version 26 with WINE_HEAT_GAME_PRIO=1: Play would switch nothing on and say it left the list (dry run)" \
  eval 'grep -qxF "dev-switches.conf: version $DEVVER, switched on: nothing; out of the list: $GONE27 $GONE29 $GONE33" <<<"$out"'
dg repair >/dev/null 2>&1
check "  updated: WINE_HEAT_GAME_PRIO=1, its comment and the empty line above it gone, version $DEVVER, the rest as it was" \
  same "$DEVF" "$SANDBOX/devf.now27"
v26_prio WINE_HEAT_GAME_PRIO=0
sed 1d "$DEVF" >"$SANDBOX/devf.v26hand"
dg repair >/dev/null 2>&1
check "  WINE_HEAT_GAME_PRIO=0 (a value I changed): kept with its comment, nothing added" \
  eval '[ "$(head -1 "$DEVF")" = "version=$DEVVER" ] && [ "$(sed 1d "$DEVF")" = "$(cat "$SANDBOX/devf.v26hand")" ]'
v26_prio '#WINE_HEAT_GAME_PRIO=1'
sed 1d "$DEVF" >"$SANDBOX/devf.v26off"
dg repair >/dev/null 2>&1
check "  #WINE_HEAT_GAME_PRIO=1 (commented out): kept as it is (no rewrite, off value is -), nothing added" \
  eval '[ "$(head -1 "$DEVF")" = "version=$DEVVER" ] && [ "$(sed 1d "$DEVF")" = "$(cat "$SANDBOX/devf.v26off")" ] && ! grep -q "Commented out before version 27" "$DEVF"'
v26_prio ""
dg repair >/dev/null 2>&1
check "  without WINE_HEAT_GAME_PRIO (deleted): version $DEVVER, nothing added" \
  same "$DEVF" "$SANDBOX/devf.now27"
cp "$SANDBOX/devf.now27" "$DEVF"
# The table (version 29 took out the eleven 0.2.3-dev.8 switches promoted into the game's rule in
# every build, #479, docs/adr/0039) over a file at version 28, which has them at the end under the
# comments that build wrote. As written, each line and its comment go. A value I changed stays and
# wins over the rule's entry. Commented out, a line becomes its off value (disableapflg for
# FEX_HOSTFEATURES=enableapflg, 0 for the other ten) under a comment saying why (and
# DXMT_MTL4_RENDER_FENCE_ALL_STAGES=0 re-arms the Metal 4 bisect). Deleted, nothing comes.
cp "$DEVF" "$SANDBOX/devf.now29"
V28ROWS="my FEX|#393|FEX_MEMCPYTAIL=1
my FEX|#454|FEX_BITTESTFOLD=1
my FEX|#455|FEX_COPYPROP=1
my FEX|#456|FEX_INLINERETELIDE=1
my FEX|#394|FEX_INDIRECTCALLCACHE=1
my FEX|#410|FEX_SUSPENDWITHOUTPOLL=1
the interface addon|#451|GW2_UI_SCALE_BARGE_CS=1
the interface addon|#452|GW2_UI_SCALE_FAST_QPC=1
my ntdll.so|#463|WINE_HEAT_APFLG=1
my FEX|#397|FEX_HOSTFEATURES=enableapflg
my DXMT fork|jdrly/dxmt#384|DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1"
v28_file() { # <version> <rows, "label|ref|line" a line>: devf.now29 at <version>, then each row as a version-28 build wrote it
  local label ref l
  { echo "version=$1"; sed 1d "$SANDBOX/devf.now29"
    printf '%s\n' "$2" | while IFS='|' read -r label ref l; do
      [ -n "$l" ] || continue
      echo; echo "# $label ($ref), unplayed: what the build of version 28 said"; echo "$l"
    done; }
}
v28_file 28 "$V28ROWS" >"$DEVF"
out=$(GW2_ON_MAC_DRY_RUN=1 dg play 2>&1)
check "a file at version 28 with the eleven lines the rule has now: Play would switch nothing on and say they left the list (dry run)" \
  eval 'grep -qxF "dev-switches.conf: version $DEVVER, switched on: nothing; out of the list: $GONE29 $GONE33" <<<"$out"'
dg repair >/dev/null 2>&1
check "  updated: the eleven lines, their comments and the empty lines above them gone, version $DEVVER, the rest as it was" same "$DEVF" "$SANDBOX/devf.now29"
v28_file 28 "" >"$DEVF"
dg repair >/dev/null 2>&1
check "  a version-28 file without them (deleted): version $DEVVER, nothing added" same "$DEVF" "$SANDBOX/devf.now29"
if fexb; then dev_switches_line fex FEX_INITIALCODEBUFFERMB FEX_MEMCPYTAIL FEX_HOSTFEATURES=disableavx FEX_HOSTFEATURES=enableapflg; fi
if mine; then dev_switches_line ntdll WINE_HEAT_APFLG WINE_HEAT_COUNT WINE_HEAT_EVPOOL WINE_HEAT_LOG WINE_HEAT_MSYNC_UNREG WINE_HEAT_SPIN WINE_HEAT_WAKE; fi
V28HAND=$(printf '%s\n' "$V28ROWS" | sed -e 's/|FEX_MEMCPYTAIL=1$/|FEX_MEMCPYTAIL=2/' -e 's/|GW2_UI_SCALE_BARGE_CS=1$/|GW2_UI_SCALE_BARGE_CS=0/' -e 's/|FEX_HOSTFEATURES=enableapflg$/|FEX_HOSTFEATURES=enableapflg,enableafp/' -e 's/|DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1$/|DXMT_MTL4_RENDER_FENCE_ALL_STAGES=0/')
v28_file 28 "$V28HAND" >"$DEVF"
v28_file "$DEVVER" "$(printf '%s\n' "$V28HAND" | grep -e '=2$' -e 'BARGE_CS=0$' -e '=enableapflg,enableafp$' -e 'RENDER_FENCE_ALL_STAGES=0$')" >"$SANDBOX/devf.v28hand"
dg repair >/dev/null 2>&1
printf 'x\0DXMT_MTL4_RENDER_FENCE_ALL_STAGES\0DXMT_DEPENDENCY_COMPRESSION\0DXMT_MTL4_SERIALIZE\0' >"$DTREE/d3d11.dll"
dev_files
check "  edited lines (FEX_MEMCPYTAIL=2, GW2_UI_SCALE_BARGE_CS=0, FEX_HOSTFEATURES=enableapflg,enableafp, DXMT_MTL4_RENDER_FENCE_ALL_STAGES=0): kept with their comments, the other seven gone, each in the rule after the rule's own entry" \
  eval 'same "$DEVF" "$SANDBOX/devf.v28hand" && rule_has GW2_UI_SCALE_BARGE_CS=0 && sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qE ";env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1;(.*;)?env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=0(;|\$)" && { ! fexb || { sed -n 1p "$SANDBOX/dev-rules.txt" | grep -qE ";env=FEX_MEMCPYTAIL=1;(.*;)?env=FEX_MEMCPYTAIL=2(;|\$)" && rule_has FEX_HOSTFEATURES=disableavx,enableapflg,enableafp; }; }'
v28_file 28 "$(printf '%s\n' "$V28ROWS" | sed -E 's/[|](FEX_MEMCPYTAIL|GW2_UI_SCALE_BARGE_CS|WINE_HEAT_APFLG|FEX_HOSTFEATURES|DXMT_MTL4_RENDER_FENCE_ALL_STAGES)=/|#\1=/')" >"$DEVF"
dg repair >/dev/null 2>&1
for f in "$DTREE"/*.dll; do echo "an earlier build" >"$f"; done
printf 'x\0DXMT_MTL4_RENDER_FENCE_ALL_STAGES\0DXMT_DEPENDENCY_COMPRESSION\0DXMT_MTL4_SERIALIZE\0' >"$DTREE/d3d11.dll"
rm -f "$DAD/bisect.conf"
dev_files
# off29 <NAME=off> <the row's line>: the file has NAME=off right under the comment dev_gone writes
off29() { awk -v l="$1" -v c="# Commented out before version 29. $2 is on without this line now, so this keeps it off." '$0 == l && index(p, c) == 1 { f = 1 } { p = $0 } END { exit !f }' "$DEVF"; }
check "  commented out: FEX_MEMCPYTAIL=0, GW2_UI_SCALE_BARGE_CS=0, WINE_HEAT_APFLG=0, FEX_HOSTFEATURES=disableapflg and DXMT_MTL4_RENDER_FENCE_ALL_STAGES=0 in their places under comments, other six gone, off-values in the rule and bisect re-armed" \
  eval '[ "$(head -1 "$DEVF")" = "version=$DEVVER" ] && off29 FEX_MEMCPYTAIL=0 FEX_MEMCPYTAIL=1 && off29 GW2_UI_SCALE_BARGE_CS=0 GW2_UI_SCALE_BARGE_CS=1 && off29 WINE_HEAT_APFLG=0 WINE_HEAT_APFLG=1 && off29 FEX_HOSTFEATURES=disableapflg FEX_HOSTFEATURES=enableapflg && off29 DXMT_MTL4_RENDER_FENCE_ALL_STAGES=0 DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 && ! grep -qE "^#(FEX_MEMCPYTAIL|GW2_UI_SCALE_BARGE_CS|WINE_HEAT_APFLG|FEX_HOSTFEATURES|DXMT_MTL4_RENDER_FENCE_ALL_STAGES)=|^(FEX_BITTESTFOLD|FEX_COPYPROP|FEX_INLINERETELIDE|FEX_INDIRECTCALLCACHE|FEX_SUSPENDWITHOUTPOLL|GW2_UI_SCALE_FAST_QPC)=" "$DEVF" && rule_has FEX_MEMCPYTAIL=0 && rule_has GW2_UI_SCALE_BARGE_CS=0 && rule_has WINE_HEAT_APFLG=0 && rule_has DXMT_MTL4_RENDER_FENCE_ALL_STAGES=0 && rule_has DXMT_DEPENDENCY_COMPRESSION=0 && { ! fexb || rule_has FEX_HOSTFEATURES=disableavx,disableapflg; }'
if fexb; then dev_switches_line fex FEX_INITIALCODEBUFFERMB; fi
if mine; then dev_switches_line ntdll WINE_HEAT_COUNT WINE_HEAT_EVPOOL WINE_HEAT_LOG WINE_HEAT_MSYNC_UNREG WINE_HEAT_SPIN WINE_HEAT_WAKE; fi
rm -rf "$DTREE" && cp -Rp "$SANDBOX/dtree.keep" "$DTREE"
cp "$SANDBOX/devf.now29" "$DEVF"

drop_rows "$DEVF" WINE_HEAT_ALERT_PARK WINE_HEAT_SEM_ONE_SPIN DXMT_ELIDE_UNUSED_DS DXMT_MTL4_BLIT_RESIDENT_SKIP FEX_INLINECALLS_FALLTHROUGH FEX_TIGHT_CAS | sed '1s/.*/version=29/' >"$SANDBOX/devf.v29"
cp "$SANDBOX/devf.v29" "$DEVF"
dg repair >/dev/null 2>&1
tail -18 "$DEVF" >"$SANDBOX/devf.added"
check "  upgrading version 29 adds the six unplayed switches at the end" \
  eval '[ "$(head -1 "$DEVF")" = "version=$DEVVER" ] && added_ok "$SANDBOX/devf.added" "my ntdll.so|#517|WINE_HEAT_ALERT_PARK=1" "my ntdll.so|#519|WINE_HEAT_SEM_ONE_SPIN=20" "my DXMT fork|jdrly/dxmt#412|DXMT_ELIDE_UNUSED_DS=1" "my DXMT fork|jdrly/dxmt#377|DXMT_MTL4_BLIT_RESIDENT_SKIP=1" "my FEX|#518|FEX_INLINECALLS_FALLTHROUGH=1" "my FEX|#522|FEX_TIGHT_CAS=1"'

drop_rows "$DEVF" DXMT_ELIDE_UNUSED_STENCIL WINE_HEAT_SPIN_ISB FEX_INLINECALLS_SMALL | sed '1s/.*/version=30/' >"$SANDBOX/devf.v30"
cp "$SANDBOX/devf.v30" "$DEVF"
dg repair >/dev/null 2>&1
tail -9 "$DEVF" >"$SANDBOX/devf.added"
check "  upgrading version 30 adds the three unplayed switches at the end" \
  eval '[ "$(head -1 "$DEVF")" = "version=$DEVVER" ] && added_ok "$SANDBOX/devf.added" "my DXMT fork|jdrly/dxmt#414|DXMT_ELIDE_UNUSED_STENCIL=1" "my ntdll.so|#527|WINE_HEAT_SPIN_ISB=1" "my FEX|#528|FEX_INLINECALLS_SMALL=16"'

# (version 32's file: the probe's line under the comment that build wrote, at the end; and the same
# file with that line commented out, with one I changed, and with one I add after the update)
cp "$DEVF" "$SANDBOX/devf.now33"
v32_file() { # <the probe's line>
  { echo version=32; drop_rows "$SANDBOX/devf.now33" GW2_UI_SCALE_QUEUE_LOCKFREE | sed 1d; echo
    echo "# the interface addon (#551), unplayed: what the build of version 32 said"; echo "$1"; } >"$DEVF"
}
v32_file GW2_UI_SCALE_QUEUE_PROBE=1
out=$(GW2_ON_MAC_DRY_RUN=1 dg play 2>&1)
check "  upgrading version 32: Play would switch the lock-free pool on and say the probe left the list (dry run)" \
  eval '[ "$DEVVER" = 33 ] && grep -qxF "dev-switches.conf: version $DEVVER, switched on: GW2_UI_SCALE_QUEUE_LOCKFREE=1; out of the list: $GONE33" <<<"$out"'
dg repair >/dev/null 2>&1
tail -3 "$DEVF" >"$SANDBOX/devf.added"
check "  updated: the probe's line and comment gone, the pool's at the end, the rest as it was" \
  eval '[ "$(head -1 "$DEVF")" = "version=$DEVVER" ] && ! grep -q -e QUEUE_PROBE -e "(#551)" "$DEVF" && added_ok "$SANDBOX/devf.added" "the interface addon|#555|GW2_UI_SCALE_QUEUE_LOCKFREE=1" && [ "$(LC_ALL=C sort "$DEVF")" = "$(LC_ALL=C sort "$SANDBOX/devf.now33")" ]'
for hand in "#GW2_UI_SCALE_QUEUE_PROBE=1" GW2_UI_SCALE_QUEUE_PROBE=0; do
  v32_file "$hand"
  dg repair >/dev/null 2>&1
  check "  a version-32 file with $hand: kept, with the pool's line after it" \
    eval 'grep -qxF "$hand" "$DEVF" && [ "$(tail -1 "$DEVF")" = GW2_UI_SCALE_QUEUE_LOCKFREE=1 ]'
done
cp "$SANDBOX/devf.now33" "$DEVF"
echo GW2_UI_SCALE_QUEUE_PROBE=1 >>"$DEVF"
dg repair >/dev/null 2>&1
dev_files
check "  the probe's line added by hand at version 33: kept, and in the rule" \
  eval '[ "$(tail -1 "$DEVF")" = GW2_UI_SCALE_QUEUE_PROBE=1 ] && rule_has GW2_UI_SCALE_QUEUE_PROBE=1'
cp "$SANDBOX/devf.now33" "$DEVF"

# A release: no file, its defaults; a file there anyway changes nothing
out=$(rg install steam 2>&1) && rc=0 || rc=$?
check "a release's install: no dev-switches.conf, the rows at their defaults (fex mine), no dev_version" \
  eval '[ "$rc" = 0 ] && [ ! -e "$RDEVF" ] && grep -qx fastlocks=on "$RAD/settings.conf" && ! grep -q "^launcherframes=" "$RAD/settings.conf" && grep -qx fex=mine "$RAD/settings.conf" && ! grep -q "^dev_version=" "$RAD/settings.conf"'
check "  Native fullscreen off: nativefs=off, NativeFullscreen=n for Gw2-64.exe, MonitorBelowHousing=n" \
  eval 'grep -qx nativefs=off "$RAD/settings.conf" && BOTTLE="$RAD/bottle" nfreg n'
# (from 0.2.2 on a release starts on my FEX when it carries it, and keeps the engine's own once I
# set it: docs/adr/0025)
if fexb; then
  check "  my FEX in the engine after a release's install, the engine's own next to each file" \
    eval 'grep -q "^FEX: my FEX (jdrly/FEX ${MYFEX_COMMIT:0:11}) is in the engine" <<<"$out" && [ "$(kv "$(rg status)" fex_file)" = mine ] && FW="$RAD/engine/lib/wine" fex_is mine'
  # An update from 0.2.1: its settings.conf says fex=engine at settings_version 2, as 0.2.1 wrote
  # every file, with the engine's own FEX in place
  rg set fex engine >/dev/null
  sed -i '' 's/^settings_version=.*/settings_version=2/' "$RAD/settings.conf"
  check "an update from 0.2.1 (settings_version=2, fex=engine, the engine's own FEX): fex reads mine, waiting for the switch" \
    eval 'grep -qx fex=engine "$RAD/settings.conf" && [ "$(kv "$(rg settings)" fex)" = mine ] && [ "$(kv "$(rg status)" fex_file)/$(kv "$(rg status)" fex_ready)" = engine/switch ]'
  out=$(rg repair 2>&1) && rc=0 || rc=$?
  check "  the next Repair puts my FEX in and writes fex=mine at settings_version 4" \
    eval '[ "$rc" = 0 ] && [ "$(kv "$(rg status)" fex_file)" = mine ] && grep -qx fex=mine "$RAD/settings.conf" && grep -qx settings_version=4 "$RAD/settings.conf" && grep -q "^FEX: my FEX (jdrly/FEX ${MYFEX_COMMIT:0:11}) is in the engine" <<<"$out"'
  rg set fex engine >/dev/null
  out=$(rg repair 2>&1) && rc=0 || rc=$?
  check "a saved fex=engine stays through Repair: the engine's own FEX, fex=engine at settings_version 4" \
    eval '[ "$rc" = 0 ] && [ "$(kv "$(rg status)" fex_file)" = engine ] && [ "$(kv "$(rg settings)" fex)" = engine ] && grep -qx fex=engine "$RAD/settings.conf" && grep -qx settings_version=4 "$RAD/settings.conf"'
  rg set fex mine >/dev/null
fi
# (Metal 4's present in a release too: the release's tree given a DLL that names it, and back)
RTREE="$RAD/engine/lib/wine/dxgi/dxmt/aarch64-windows"
rm -rf "$SANDBOX/rtree.keep" && cp -Rp "$RTREE" "$SANDBOX/rtree.keep"
printf 'x\0DXMT_MTL4_PRESENT\0' >"$RTREE/d3d11.dll"
rg rules >"$SANDBOX/rel-rules.txt" 2>&1
check "  at Metal 4, its default, with a fork that names DXMT_MTL4_PRESENT: DXMT_MTL4_PRESENT=mtl3 right after DXMT_METAL4=1, unset for CefHost.exe" \
  eval 'grep -qx metal=4 "$RAD/settings.conf" && sed -n 1p "$SANDBOX/rel-rules.txt" | grep -qE ";env=DXMT_METAL4=1;env=DXMT_MTL4_PRESENT=mtl3(;|\$)" && sed -n 2p "$SANDBOX/rel-rules.txt" | grep -qE ";env=DXMT_METAL4=;env=DXMT_MTL4_PRESENT=(;|\$)"'
rm -rf "$RTREE" && cp -Rp "$SANDBOX/rtree.keep" "$RTREE"
rules_before=$(rg rules)
cp "$DEVF" "$RDEVF"
check "  dev-switches.conf there by hand: the rules, status and a dry run of Play don't read it" \
  eval '[ "$(rg rules)" = "$rules_before" ] && [ -z "$(rg status | sed -n "s/^dev_switches=//p")" ] && ! GW2_ON_MAC_DRY_RUN=1 rg play 2>&1 | grep -q -e MY_OWN_SWITCH -e "dev-switches.conf"'
rm -f "$RDEVF"
# (a release's rule with a tree that names DXMT_MTL4_PRESENT_FENCES,
# DXMT_MTL4_RENDER_FENCE_ALL_STAGES and the eight DXMT switches of #418, my ntdll.so naming
# WINE_HEAT_APFLG, my FEX naming all 0.2.2 and 0.2.3 switches including
# FEX_HOSTFEATURES=enableapflg, a game build with a call-site list and an addon naming all three
# import switches, and no dev-switches.conf: all promoted 0.2.2 and 0.2.3 entries go in (docs/adr/0028,
# docs/adr/0030, docs/adr/0031, docs/adr/0039); the same rule with the file there by hand; with
# wine=engine both WINE_HEAT_APFLG and enableapflg stay out; at Metal 3 no fences or render-fence;
# with the engine's own FEX none of the FEX entries; then all back. The FEX setting first: setting
# it puts the engine's files in place, the DXMT tree too)
# shellcheck disable=SC2086
if fexb; then rg set fex mine >/dev/null 2>&1; dev_switches_line fex FEX_INITIALCODEBUFFERMB $RULEFEXN $V25FEXN FEX_INLINECALLS_FALLTHROUGH FEX_INLINECALLS_SMALL FEX_TIGHT_CAS FEX_HOSTFEATURES=enableapflg; fi
if mine; then dev_switches_line ntdll WINE_HEAT_ALERT_PARK WINE_HEAT_APFLG WINE_HEAT_COUNT WINE_HEAT_EVPOOL WINE_HEAT_GAME_PRIO WINE_HEAT_LOG WINE_HEAT_MSYNC_UNREG WINE_HEAT_SEM_ONE_SPIN WINE_HEAT_SPIN WINE_HEAT_SPIN_ISB WINE_HEAT_WAKE; fi
RSTEAM="$RAD/bottle/drive_c/Program Files (x86)/Steam"
RGD="$RSTEAM/steamapps/common/Guild Wars 2"
mkdir -p "$RGD"
printf '"AppState"\n{\n\t"appid"\t\t"1284210"\n\t"installdir"\t\t"Guild Wars 2"\n\t"StateFlags"\t\t"4"\n}\n' >"$RSTEAM/steamapps/appmanifest_1284210.acf"
echo "the release's stand-in game" >"$RGD/Gw2-64.exe"
printf 'x\0gw2-on-mac ui-scale\0GW2_UI_SCALE_IMPORTS\0GW2_UI_SCALE_BARGE_CS\0GW2_UI_SCALE_FAST_QPC\0GW2_UI_SCALE_QUEUE_PROBE\0GW2_UI_SCALE_QUEUE_LOCKFREE\0' >"$RGD/version.dll"
RSITES="$APP/Contents/Resources/callsites/$(shasum -a 256 "$RGD/Gw2-64.exe" | cut -d' ' -f1).txt"
cp "$SHIPPED" "$RSITES"
printf 'x\0DXMT_MTL4_PRESENT\0DXMT_MTL4_PRESENT_FENCES\0DXMT_MTL4_RENDER_FENCE_ALL_STAGES\0DXMT_WARM_JOBS\0DXMT_SKIP_SAME_SRV\0DXMT_COMPILE_DEMAND\0DXMT_RENAME_TRIM\0DXMT_PRESENT_SKIP_NIL\0DXMT_DRAIN_SPLITS\0DXMT_REFRESH_REQUERY\0DXMT_STEADY_SLEEP\0DXMT_ELIDE_UNUSED_DS\0DXMT_MTL4_BLIT_RESIDENT_SKIP\0DXMT_ELIDE_UNUSED_STENCIL\0' >"$RTREE/d3d11.dll"
rg rules >"$SANDBOX/rel-rules.txt" 2>&1
rg status >"$SANDBOX/rel-status.txt" 2>&1
# (rule_dx reads dev-rules.txt and dev-status.txt: the release's there for it)
cp "$SANDBOX/rel-rules.txt" "$SANDBOX/dev-rules.txt"; cp "$SANDBOX/rel-status.txt" "$SANDBOX/dev-status.txt"
# rel_fex: the rule's own FEX switches of 0.2.2 and 0.2.3 (with enableapflg joined onto
# FEX_HOSTFEATURES whenever my ntdll.so names WINE_HEAT_APFLG), the inline pair naming the list as
# Z:\..., and the six of #479 right after it, each unset for CefHost.exe
rel_fex() {
  local e fext=$RULEFEXT
  ! mine || fext=$(printf '%s' "$fext" | sed 's/FEX_HOSTFEATURES=disableavx/FEX_HOSTFEATURES=disableavx,enableapflg/')
  sed -n 1p "$SANDBOX/rel-rules.txt" | grep -qF "$fext;env=FEX_INLINECALLS=256;env=FEX_INLINECALLSITES=Z:$(printf '%s' "$RELR/callsites/${RSITES##*/}" | tr '/' '\\')$(printf ';env=%s' $V25FEX)" || return 1
  for e in FEX_INITIALCODEBUFFERMB FEX_DYNAMICL1CACHE $RULEFEX FEX_INLINECALLS FEX_INLINECALLSITES $V25FEX; do
    sed -n 2p "$SANDBOX/rel-rules.txt" | grep -qE ";env=${e%%=*}=(;|\$)" || return 1
  done
}
rel_addon() {
  local e
  for e in $ADDONALL; do
    sed -n 1p "$SANDBOX/rel-rules.txt" | grep -qE ";env=$e(;|\$)" && sed -n 2p "$SANDBOX/rel-rules.txt" | grep -qE ";env=${e%%=*}=(;|\$)" || return 1
  done
}
check "  with a tree naming all Metal 4 and DXMT switches, my ntdll.so, my FEX, a call-site list and the 0.2.3 addon, and no dev-switches.conf: all promoted 0.2.2 and 0.2.3 entries in the release rule (including RENDER_FENCE_ALL_STAGES, WINE_HEAT_APFLG, disableavx,enableapflg, the six FEX switches, BARGE_CS and FAST_QPC), each unset for CefHost.exe, and no WINE_HEAT_GAME_PRIO" \
  eval 'sed -n 1p "$SANDBOX/rel-rules.txt" | grep -qE ";env=DXMT_MTL4_PRESENT=mtl3;env=DXMT_MTL4_PRESENT_FENCES=1;env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1$(printf ";env=%s" $RULEDX)(;|\$)" && sed -n 2p "$SANDBOX/rel-rules.txt" | grep -qE ";env=DXMT_MTL4_PRESENT=;env=DXMT_MTL4_PRESENT_FENCES=;env=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=(;|\$)" && rule_dx "$(printf "%s " $RULEDX | sed "s/=[^ ]*//g")" && { ! mine || { sed -n 1p "$SANDBOX/rel-rules.txt" | grep -qE ";env=WINE_HEAT_APFLG=1(;|\$)" && sed -n 2p "$SANDBOX/rel-rules.txt" | grep -qE ";env=WINE_HEAT_APFLG=(;|\$)"; }; } && { ! fexb || { grep -qx fex_file=mine "$SANDBOX/rel-status.txt" && rel_fex && grep -qx callsites=shipped "$SANDBOX/rel-status.txt"; }; } && rel_addon && ! grep -q WINE_HEAT_GAME_PRIO "$SANDBOX/rel-rules.txt"'
# (prebuilt.lock's pinned FEX, ntdll.so and real DXMT, when they are what the app carries: each
# names every promoted switch of 0.2.2 and 0.2.3)
PINNED=$(sed -n 's|^fex_url=.*/fex-arm64-\([0-9a-f]\{40\}\)\.tar\.xz$|\1|p' "$ROOT/prebuilt.lock")
if fexb && [ "$MYFEX_COMMIT" = "$PINNED" ]; then
  pin_names() {
    local e
    for e in FEX_INITIALCODEBUFFERMB $RULEFEX FEX_INLINECALLS FEX_INLINECALLSITES $V25FEX; do
      grep '^switches:' "$DEVKEEP/fex" | tr ' ' '\n' | sed 's/=.*//' | grep -qx "${e%%=*}" || return 1
    done
    grep '^switches:' "$DEVKEEP/fex" | tr ' ' '\n' | grep -qx "FEX_HOSTFEATURES=disableavx" &&
      grep '^switches:' "$DEVKEEP/fex" | tr ' ' '\n' | grep -qx "FEX_HOSTFEATURES=enableapflg"
  }
  check "  my FEX of prebuilt.lock's pin (${PINNED:0:11}) names every 0.2.2 and 0.2.3 FEX switch including disableavx and enableapflg on its switches: line" pin_names
fi
if mine; then
  check "  my ntdll.so of prebuilt.lock's pin (${MYWINE_COMMIT:0:11}) names WINE_HEAT_APFLG on its switches: line" \
    eval 'grep "^switches:" "$DEVKEEP/ntdll" | tr " " "\n" | grep -qx WINE_HEAT_APFLG'
fi
if ! grep -q '^stand-in' "$COMP/dxmt/VERSION" 2>/dev/null; then
  check "  my real DXMT fork in this build names DXMT_MTL4_PRESENT, DXMT_MTL4_PRESENT_FENCES, DXMT_MTL4_RENDER_FENCE_ALL_STAGES and all eight DXMT_DEFAULTS" \
    eval 'for e in DXMT_MTL4_PRESENT DXMT_MTL4_PRESENT_FENCES DXMT_MTL4_RENDER_FENCE_ALL_STAGES $RULEDX; do printf "%s\n" "$DXNAMES" | grep -qx "${e%%=*}" || exit 1; done'
fi
cp "$DEVF" "$RDEVF"
check "  a release omits the switches of versions 30 to 33 even when my files name them" \
  eval '! grep -E "WINE_HEAT_ALERT_PARK|WINE_HEAT_SEM_ONE_SPIN|WINE_HEAT_SPIN_ISB|DXMT_ELIDE_UNUSED_DS|DXMT_ELIDE_UNUSED_STENCIL|DXMT_MTL4_BLIT_RESIDENT_SKIP|FEX_INLINECALLS_FALLTHROUGH|FEX_TIGHT_CAS|FEX_INLINECALLS_SMALL|GW2_UI_SCALE_QUEUE_PROBE|GW2_UI_SCALE_QUEUE_LOCKFREE" "$SANDBOX/rel-rules.txt"'
check "  the same rule with the file there by hand" eval '[ "$(rg rules 2>&1)" = "$(cat "$SANDBOX/rel-rules.txt")" ]'
if fexb; then
  printf 'exe=Gw2-64.exe;env=FEX_HOSTFEATURES=enableafp\n' >"$RAD/compatdb.local"
  GW2_ON_MAC_DRY_RUN=1 rg play >"$SANDBOX/relhf.txt" 2>&1
  if mine; then RELHFOWN=$HF29OWN; else RELHFOWN=$HFOWN; fi
  check "  a compatdb.local rule for the game that sets FEX_HOSTFEATURES: a dry run of Play says what it replaces and what to write there" \
    eval 'grep -qxF "[dry-run] $RELHFOWN" "$SANDBOX/relhf.txt"'
  rm -f "$RAD/compatdb.local"
  if mine; then
    rg set wine engine >/dev/null 2>&1
    rg rules >"$SANDBOX/rel-nowine.txt" 2>&1
    check "  in a release with wine=engine: WINE_HEAT_APFLG stays out and FEX_HOSTFEATURES drops enableapflg back to disableavx" \
      eval '! grep -q -e WINE_HEAT_APFLG -e enableapflg "$SANDBOX/rel-nowine.txt" && sed -n 1p "$SANDBOX/rel-nowine.txt" | grep -qE ";env=FEX_HOSTFEATURES=disableavx(;|\$)"'
    rg set wine mine >/dev/null 2>&1
  fi
fi
rg set metal 3 >/dev/null
rg rules >"$SANDBOX/rel-rules.txt" 2>&1
check "  at Metal 3: no DXMT_MTL4_PRESENT, no DXMT_MTL4_PRESENT_FENCES and no DXMT_MTL4_RENDER_FENCE_ALL_STAGES" \
  eval '! grep -q -e DXMT_MTL4_PRESENT -e DXMT_MTL4_RENDER_FENCE_ALL_STAGES "$SANDBOX/rel-rules.txt"'
rg set metal 4 >/dev/null
rm -f "$RDEVF"
rm -rf "$RTREE" && cp -Rp "$SANDBOX/rtree.keep" "$RTREE"
if fexb; then
  rg set fex engine >/dev/null 2>&1
  rg rules >"$SANDBOX/rel-rules.txt" 2>&1
  rel_nofex() { ! grep -qE "FEX_INITIALCODEBUFFERMB|FEX_DYNAMICL1CACHE|$(printf '%s|' $RULEFEX $V25FEX | sed 's/=[^|]*//g')FEX_INLINECALLS" "$SANDBOX/rel-rules.txt"; }
  check "  the engine's own FEX: none of the 0.2.2 or 0.2.3 FEX switches, though the game build has a list" rel_nofex
  dev_switches_line fex FEX_INITIALCODEBUFFERMB
fi
if mine; then dev_switches_line ntdll WINE_HEAT_COUNT WINE_HEAT_EVPOOL WINE_HEAT_LOG WINE_HEAT_MSYNC_UNREG WINE_HEAT_SPIN WINE_HEAT_WAKE; fi
rm -f "$RSITES"
rm -rf "$RGD" "$RSTEAM/steamapps/appmanifest_1284210.acf"
# (the sampler in a release too: my FEX chosen, its record naming FEX_ENTRYHEADERLOOKUP, and
# WINE_HEAT_PROF=on in compatdb.local; then all back)
if fexb; then
  rg set fex mine >/dev/null 2>&1
  dev_switches_line fex FEX_INITIALCODEBUFFERMB FEX_ENTRYHEADERLOOKUP
  printf 'exe=Gw2-64.exe;env=WINE_HEAT_PROF=on\n' >"$RAD/compatdb.local"
  rg rules >"$SANDBOX/rel-rules.txt" 2>&1
  check "  with my FEX and WINE_HEAT_PROF=on in compatdb.local: FEX_ENTRYHEADERLOOKUP=0 in the game's rule, as in a development build" \
    eval 'sed -n 1p "$SANDBOX/rel-rules.txt" | grep -qE ";env=FEX_ENTRYHEADERLOOKUP=0\$"'
  rm -f "$RAD/compatdb.local"
  dev_switches_line fex FEX_INITIALCODEBUFFERMB
  rg set fex engine >/dev/null 2>&1
fi
# The release's install, rows off and no file, updated by a development build
rg set rawmouse off >/dev/null
out=$(dgr repair 2>&1)
check "a development build over it: the rows on once (raw mouse-look too), the file written" \
  eval 'rows_on "$RAD/settings.conf" && [ "$(head -1 "$RDEVF")" = "version=$DEVVER" ] && grep -q "^Development build: the switch rows on, once: " <<<"$out"'
cp "$RDEVF" "$SANDBOX/rdevf.keep"
cp "$RAD/settings.conf" "$SANDBOX/rsettings.keep"
out=$(dgr repair 2>&1)
check "  a second start changes nothing" eval 'same "$RDEVF" "$SANDBOX/rdevf.keep" && same "$RAD/settings.conf" "$SANDBOX/rsettings.keep" && ! grep -q -e "switched on" -e "rows on" <<<"$out"'
dgr set rawmouse off >/dev/null
dgr repair >/dev/null 2>&1
check "  raw mouse-look off afterwards stays off" eval 'grep -qx rawmouse=off "$RAD/settings.conf"'
# (and the engine's own FEX chosen there: fex is no row, so the release keeps it)
if fexb; then dgr set fex engine >/dev/null; RFEX=engine; else RFEX=mine; fi
# A release build over it (a development build and the release share the folders, ADR 0018): the
# rows read as their defaults while the dev_version= line is there, and its next write drops the
# line and writes those defaults (fastlocks=off in the file, as I may have set it there: on, the
# release's default)
rsett() { kv "$(rg settings)" "$@"; }
sed -i '' 's/^fastlocks=.*/fastlocks=off/' "$RAD/settings.conf"
check "a release build over it reads the rows at their defaults (fast locks on, raw mouse-look on, Debug logging off) and fex as set there, $RFEX" \
  eval 'grep -qx dev_version=2 "$RAD/settings.conf" && grep -qx fastlocks=off "$RAD/settings.conf" && [ "$(rsett fex fastlocks rawmouse debug)" = $RFEX/on/on/off ] && grep -qx dev_version=2 "$RAD/settings.conf"'
rg set quitsteam off >/dev/null
check "  its next write: no dev_version line, the rows at their defaults, my change in" \
  eval '! grep -q "^dev_version=" "$RAD/settings.conf" && grep -qx fex=$RFEX "$RAD/settings.conf" && grep -qx fastlocks=on "$RAD/settings.conf" && grep -qx rawmouse=on "$RAD/settings.conf" && grep -qx debug=off "$RAD/settings.conf" && grep -qx quitsteam=off "$RAD/settings.conf"'
dgr repair >/dev/null 2>&1
check "  a development build after it turns the rows on again" rows_on "$RAD/settings.conf"
mkdir -p "$SANDBOX/relzip"
zip=$(GW2_ON_MAC_ROOT="$RROOT" "$RELR/collect-logs.sh" "$SANDBOX/relzip" 2>/dev/null | tail -1)
unzip -l "$zip" >"$SANDBOX/relzip.txt" 2>&1
check "a release's Collect Logs leaves out the dev-switches.conf a development build left" \
  eval '[ -f "$RDEVF" ] && [ -f "$zip" ] && grep -q settings.conf "$SANDBOX/relzip.txt" && ! grep -q dev-switches.conf "$SANDBOX/relzip.txt"'
for k in ntdll macdrv fex; do [ ! -f "$DEVKEEP/$k" ] || cp "$DEVKEEP/$k" "$COMP/$k/VERSION"; done
rm -rf "$DROOT" "$RROOT" "$DEVR" "$RELR"
