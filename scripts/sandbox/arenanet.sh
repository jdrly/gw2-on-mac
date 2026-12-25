# shellcheck shell=bash disable=SC2034,SC2154
# ArenaNet's own download: check-setup's certificates, the installer over https, the game with -image
# (its passes, Pause, Resume, Repair) and a dropped installer (docs/adr/0056). Slice arenanet, group
# addons.

AN="$SANDBOX/arenanet"
mkdir -p "$AN/www"
FIX="$ROOT/scripts/sandbox/arenanet-fixture.py"
# an_cert <name> <organisation> [<issuer's name>]: $AN/<name>.pem and .key, self-signed without an issuer
an_cert() {
  printf '[req]\ndistinguished_name=d\nprompt=no\n[d]\nO=%s\nCN=%s\n[v]\nbasicConstraints=CA:%s\nsubjectAltName=DNS:localhost\n' \
    "$2" "$1" "$([ $# = 3 ] && echo FALSE || echo TRUE)" >"$AN/$1.cnf"
  /usr/bin/openssl req -new -newkey rsa:2048 -nodes -sha256 -config "$AN/$1.cnf" -keyout "$AN/$1.key" -out "$AN/$1.csr" 2>/dev/null || return 1
  if [ $# = 3 ]; then set -- "$1" -CA "$AN/$3.pem" -CAkey "$AN/$3.key"; else set -- "$1" -signkey "$AN/$1.key"; fi
  /usr/bin/openssl x509 -req -sha256 -days 30 -set_serial $((RANDOM + 1)) -in "$AN/$1.csr" -extfile "$AN/$1.cnf" -extensions v "${@:2}" -out "$AN/$1.pem" 2>/dev/null
}
an_sign() { local out=$1 by=$2; shift 2; /usr/bin/python3 -I "$FIX" sign "$AN/unsigned.exe" "$AN/$by.pem" "$AN/$by.key" "$out" "$@"; }

section "ArenaNet's installer: who signed it"
make_pe "$AN/unsigned.exe" main
an_cert ca "Sandbox Authority" && an_cert leaf "ArenaNet, LLc" ca && an_cert other "Someone Else" ca &&
  an_cert named "Not ArenaNet" ca && an_cert self "ArenaNet, LLc" && an_cert web "Sandbox Web"
GW2_ON_MAC_SIGNER_CAS="$(/usr/bin/openssl x509 -in "$AN/ca.pem" -outform DER | shasum -a 256 | cut -d' ' -f1)"
export GW2_ON_MAC_SIGNER_CAS
SETUP="$AN/www/Gw2Setup-64.exe"
an_sign "$SETUP" leaf "$AN/ca.pem"
an_sign "$AN/www/other.exe" other "$AN/ca.pem"
an_sign "$AN/named.exe" named "$AN/ca.pem"
# (its own certificate, with the real authority's next to it)
an_sign "$AN/www/self.exe" self "$AN/ca.pem"
cp "$AN/unsigned.exe" "$AN/www/unsigned.exe"
cp "$SETUP" "$AN/www/changed.exe" && printf X | dd of="$AN/www/changed.exe" bs=1 seek=520 conv=notrunc 2>/dev/null
cp "$SETUP" "$AN/longer.exe" && printf more >>"$AN/longer.exe"
ln -s "$SETUP" "$AN/link.exe"
echo "<html>Sign in</html>" >"$AN/www/page.html"
says() { has <(g check-setup "$1") "^@$2"; }
check "a file signed by ArenaNet: accepted" says "$SETUP" "done Gw2Setup-64.exe · signed by ArenaNet, LLc"
check "  its certificate from another authority: refused, with ArenaNet's authority next to it too" says "$AN/www/self.exe" "error The certificate that signed this file"
check "  another signer, and one with ArenaNet inside its name: refused" \
  eval 'says "$AN/www/other.exe" "error This file is signed by Someone Else" && says "$AN/named.exe" "error This file is signed by Not ArenaNet"'
check "  unsigned, changed, with something after its signature, no program: refused" \
  eval 'says "$AN/www/unsigned.exe" "error This program is not signed" && says "$AN/www/changed.exe" "error This file was changed" && says "$AN/longer.exe" "error This file was changed" && says "$AN/www/page.html" "error This is not a Windows program"'
# padded <hex> <answer>: what check-setup says with these bytes after the signature, in its table
padded() {
  /usr/bin/python3 -I "$FIX" pad "$1" "$AN/unsigned.exe" "$AN/leaf.pem" "$AN/leaf.key" "$AN/padded.exe" "$AN/ca.pem" &&
    says "$AN/padded.exe" "$2"
}
UNREAD="error The signature of this file can't be read"
check "  no zeros after its signature, or 7: accepted" \
  eval 'padded "" "done padded.exe" && padded 00000000000000 "done padded.exe"'
check "  something else there, inside the signature's own length: refused" padded 6d6f726520627974657320696e206974 "$UNREAD"
check "  one byte of the 7 that isn't zero, the first or the last: refused" \
  eval 'padded 01000000000000 "$UNREAD" && padded 00000000000010 "$UNREAD"'
check "  8 zeros, more than align it: refused" padded 0000000000000000 "$UNREAD"
check "  a link to it: refused" says "$AN/link.exe" "error That is a link"

# (ArenaNet's own signature, taken off its installer and put on another program)
make_pe "$AN/evil.exe" other
printf '[v]\n1.2.3.4=DER:%s\n' "$(/usr/bin/python3 -I "$FIX" digest "$AN/evil.exe")" >"$AN/carrier.cnf"
/usr/bin/openssl x509 -req -sha256 -days 30 -set_serial 7 -in "$AN/self.csr" -signkey "$AN/self.key" -extfile "$AN/carrier.cnf" -extensions v -out "$AN/carrier.pem" 2>/dev/null
graft() { /usr/bin/python3 -I "$FIX" graft "$1" "$AN/unsigned.exe" "$AN/leaf.pem" "$AN/leaf.key" "$AN/evil.exe" "$AN/$1.exe" "$AN/carrier.pem" "$AN/ca.pem"; }
graft content && graft attributes
check "  its signature on another program, the signed content hidden: refused" says "$AN/content.exe" "error The signature of this file can't be read"
check "  the same with the signed attributes hidden: refused" says "$AN/attributes.exe" "error The signature of this file can't be read"

section "ArenaNet's installer over https"
/usr/bin/python3 -I "$FIX" serve "$AN/www" "$AN/web.pem" "$AN/web.key" >/dev/null 2>"$AN/serve.err" & AN_SERVER=$!
wait_file "$AN/www/ports"; read -r TLS PLAIN <"$AN/www/ports"
export GW2_ON_MAC_ARENANET_CA="$AN/web.pem" GW2_ON_MAC_ARENANET_URL="https://localhost:$TLS/to/Gw2Setup-64.exe"
: >"$STANDIN_LOG"
# refused <what> <address> <error>: an install from there fails with that error, and nothing is made
refused() {
  local want=$3
  out=$(GW2_ON_MAC_ARENANET_URL="$2" "$G" install arenanet --download 2>&1) && rc=0 || rc=$?
  check "$1: refused, nothing left, nothing started" \
    eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error $want" && [ -z "$(ad_list)" ] && [ ! -s "$STANDIN_LOG" ] && [ -z "$(ls -A "$CACHE/downloads")" ]'
}
NET="The download from ArenaNet failed"
refused "an http address" "http://localhost:$PLAIN/Gw2Setup-64.exe" "$NET"
refused "a redirect to http" "https://localhost:$TLS/plain/Gw2Setup-64.exe" "$NET"
check "  and http was never asked" [ ! -e "$AN/www/http.log" ]
GW2_ON_MAC_ARENANET_CA="$AN/ca.pem" refused "a server with another certificate" "https://localhost:$TLS/Gw2Setup-64.exe" "$NET"
refused "more than an installer has" "https://localhost:$TLS/big" "$NET"
refused "no such file" "https://localhost:$TLS/gone.exe" "$NET"
refused "a web page" "https://localhost:$TLS/page.html" "This is not a Windows program"
refused "an unsigned program" "https://localhost:$TLS/unsigned.exe" "This program is not signed"
refused "a changed installer" "https://localhost:$TLS/changed.exe" "This file was changed"
refused "someone else's program" "https://localhost:$TLS/other.exe" "This file is signed by Someone Else"

section "The game with -image"
AG="$BOTTLE/drive_c/Program Files/Guild Wars 2"
# image <commands>: what the stand-in client does with -image ($gd: the game's folder, $d: the sandbox)
image() { printf 'gd="$WINEPREFIX/drive_c/Program Files/Guild Wars 2"; client="$(dirname "$0")/Gw2-64.exe"; cp "$d/sleeper" "$client"\n%s\n' "$1" >"$SANDBOX/image.sh"; }
images() { grep -c '^wine .*Gw2-64.exe -image$' "$STANDIN_LOG"; }
# (the first pass downloads and leaves the rest to its child, the second finds nothing more)
image '[ -e "$gd/Gw2.dat" ] || { mkfile -n 30g "$gd/Gw2.dat"
  ( "$client" 4; mkfile -n 50g "$gd/Gw2.dat"; echo "child done" >>"$STANDIN_LOG" ) </dev/null >/dev/null 2>&1 & }'
out=$(g install arenanet --download 2>&1) && rc=0 || rc=$?
check "install arenanet --download: finished in one run, all five phases, no Steam" \
  eval '[ "$rc" = 0 ] && [ "$(echo "$out" | grep "^@phase" | tr -d "\n")" = "@phase 1@phase 2@phase 3@phase 4@phase 5" ] && [ "$(st route stage game steam)" = arenanet/finished/yes/no ]'
check "  the client that took the first one's place finished before its Wine ended, then a pass found nothing more" \
  eval '[ "$(images)" = 2 ] && [ "$(sed -n "/ -image\$/,\$p" "$STANDIN_LOG" | grep -m1 -e "^child done" -e "^wineserver -k")" = "child done" ]'
check "  the checked installer is the client, and how much is there was shown" \
  eval 'same "$SETUP" "$AG/Gw2-64.exe" && has <(echo "$out") "^@progress Guild Wars 2 3[0-9]* 0"'
: >"$STANDIN_LOG"; GW2_ON_MAC_WATCH_GRACE=0 g play >/dev/null 2>&1; started
check "  Play starts the game, without -image" eval 'has "$STANDIN_LOG" "Gw2-64.exe" && [ "$(images)" = 0 ]'
watch_done
g uninstall >/dev/null 2>&1

image 'mkfile -n 5g "$gd/Gw2.dat"; exec "$client" 100'
: >"$STANDIN_LOG"
"$GW2OM" install arenanet --download >"$AN/paused.txt" 2>&1 & ip=$!
i=0; until has "$AN/paused.txt" "^@progress Guild Wars 2 5" || [ $i -ge 600 ]; do sleep 0.1; i=$((i + 1)); done
kill -TERM "$ip"; wait "$ip"; rc=$?
check "Pause: the download so far, the engine and the bottle stay, the client and the lock go" \
  eval '[ "$rc" = 143 ] && [ "$(tail -1 "$AN/paused.txt")" = "@done The download is paused. Resume picks it up where it stopped." ] && [ "$(st installed stage game_bytes busy)" = "yes/image/5368709120/none" ] && [ ! -e "$AD/.lock" ] && ! pgrep -f "^$ENG/bin/Gw2-64.exe" >/dev/null'
check "  Play and finish refuse it" eval '! g play >/dev/null 2>&1 && ! g finish >/dev/null 2>&1 && [ "$(st stage)" = image ]'
out=$(g repair 2>&1) && rc=0 || rc=$?
check "  Repair keeps it" eval '[ "$rc" = 0 ] && [ "$(st stage game game_bytes)" = image/no/5368709120 ]'
image ':'
out=$(g install arenanet --download 2>&1) && rc=0 || rc=$?
check "a client closed with a part downloaded: not finished, all of it stays" \
  eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error The download stopped before the game was complete (5 GB so far)" && [ "$(st stage game_bytes)" = image/5368709120 ]'
image 'mkfile -n 50g "$gd/Gw2.dat"; exit 3'
out=$(g install arenanet --download 2>&1) && rc=0 || rc=$?
check "a client that fails with a whole archive's size: not finished" eval '[ "$rc" != 0 ] && [ "$(st stage)" = image ]'
# (an update cut short left a client no one signed, and ArenaNet can't be reached)
cp "$AN/unsigned.exe" "$AG/Gw2-64.exe"; image ':'; : >"$STANDIN_LOG"
out=$(GW2_ON_MAC_ARENANET_URL="https://localhost:$TLS/gone.exe" "$G" install arenanet --download 2>&1) && rc=0 || rc=$?
check "Resume: the installer checked before takes a broken client's place, and the game is finished" \
  eval '[ "$rc" = 0 ] && [ "$(images)" = 1 ] && same "$SETUP" "$AG/Gw2-64.exe" && [ "$(st stage game)" = finished/yes ]'
g uninstall >/dev/null 2>&1

section "ArenaNet's installer, dropped"
out=$(g install arenanet "$AN/www/changed.exe" 2>&1) && rc=0 || rc=$?
check "a changed one: refused, nothing created" eval '[ "$rc" != 0 ] && has <(echo "$out") "^@error This file was changed" && [ -z "$(ad_list)" ]'
: >"$STANDIN_LOG"
g install arenanet "$SETUP" >/dev/null 2>&1 && rc=0 || rc=$?
started
check "a good one starts as it is and the app waits for the game" \
  eval '[ "$rc" = 0 ] && has "$STANDIN_LOG" "^wine .*Gw2Setup-64.exe$" && [ "$(images)" = 0 ] && [ "$(st route stage steam)" = arenanet/waiting_game/no ]'
g uninstall >/dev/null 2>&1
kill "$AN_SERVER" 2>/dev/null
unset GW2_ON_MAC_SIGNER_CAS GW2_ON_MAC_ARENANET_CA GW2_ON_MAC_ARENANET_URL
rm -f "$SANDBOX/image.sh"
