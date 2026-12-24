#!/bin/bash
# Checks what scripts/release.sh --feed-pair and scripts/check-appcast.swift make of a feed with one
# item and with two (docs/adr/0052), and what they refuse. The files are small stand-ins signed with
# a key made here, and nothing reaches GitHub. Checks' packaging-checks job runs it.
#
#   scripts/test-appcast.sh
set -euo pipefail
cd "$(dirname "$0")/.."
d="$(mktemp -d)"
trap 'rm -rf "$d"' EXIT
mkdir "$d/files"
min="$(sed -n 's/^MACOS_MIN=//p' src/gw2om.sh)"
gh=https://github.com/jdrly/gw2-on-mac/releases/download

cat >"$d/sign.swift" <<'EOF'
import CryptoKit
import Foundation
// <file>...: a new key's public half, then each file's signature
let key = Curve25519.Signing.PrivateKey()
print(key.publicKey.rawRepresentation.base64EncodedString())
for file in CommandLine.arguments.dropFirst() {
    let data = try Data(contentsOf: URL(fileURLWithPath: file))
    print(try key.signature(for: data).base64EncodedString())
}
EOF
swiftc -o "$d/sign" "$d/sign.swift"
swiftc -o "$d/check" scripts/check-appcast.swift

names=(GW2-on-Mac-0.3.0.dmg GW2-on-Mac-0.3.0-from-0.2.4.delta GW2-on-Mac-0.1.5.dmg GW2-on-Mac-0.1.5-from-0.1.4.1.delta)
for n in "${names[@]}"; do printf 'stand-in %s\n' "$n" >"$d/files/$n"; done
sigs=()
while IFS= read -r l; do sigs+=("$l"); done < <(cd "$d/files" && "$d/sign" "${names[@]}")
[ "${#sigs[@]}" = 5 ]
pub="${sigs[0]}"

enclosure() { # <index in names> <version> [<deltaFrom>]
  printf '<enclosure url="%s/v%s/%s" %slength="%s" type="application/octet-stream" sparkle:edSignature="%s"/>\n' \
    "$gh" "$2" "${names[$1]}" "${3:+sparkle:deltaFrom=\"$3\" }" \
    "$(wc -c <"$d/files/${names[$1]}" | tr -d ' ')" "${sigs[$(($1 + 1))]}"
}
# A feed of one item as generate_appcast lays it out, with notes that quote its elements
feed() { # <version> <bundle version> <minimum> <maximum or ""> <index in names> <deltaFrom>
  cat <<EOF
<?xml version="1.0" standalone="yes"?>
<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
    <channel>
        <title>GW2 on Mac</title>
        <item>
            <title>$1</title>
            <sparkle:version>$2</sparkle:version>
            <sparkle:shortVersionString>$1</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>$3</sparkle:minimumSystemVersion>
${4:+            <sparkle:maximumSystemVersion>$4</sparkle:maximumSystemVersion>
}            <description sparkle:format="markdown"><![CDATA[## GW2 on Mac $1 – "notes" & more
        </item>
        <item>
<sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
]]></description>
            $(enclosure "$5" "$1")
            <sparkle:deltas>
                $(enclosure $(($5 + 1)) "$1" "$6")
            </sparkle:deltas>
        </item>
    </channel>
</rss>
EOF
}
check() { "$d/check" "$1" "$d/files" "$pub" "$gh/v0.3.0/"; }
takes() { # <what> <feed>
  check "$2" >"$d/out" 2>&1 || { cat "$d/out"; echo "test-appcast: refused $1" >&2; exit 1; }
  echo "ok    takes $1"
}
refuses() { # <what> <the reason it must give> <sed expression on the feed> [<feed>]
  local f="${4:-$d/two.xml}"
  sed "$3" "$f" >"$d/bad.xml"
  ! cmp -s "$f" "$d/bad.xml" || { echo "test-appcast: '$3' changes nothing" >&2; exit 1; }
  if check "$d/bad.xml" >"$d/out" 2>&1; then echo "test-appcast: took $1" >&2; exit 1; fi
  grep -qF "$2" "$d/out" || { cat "$d/out"; echo "test-appcast: refused $1 without saying \"$2\"" >&2; exit 1; }
  echo "ok    refuses $1"
}

feed 0.3.0 0.3.0 "$min" "" 0 0.2.4 >"$d/one.xml"
feed 0.1.5 0.2.5 26.0 26.99.99 2 0.1.4.1 >"$d/companion.xml"
takes "one item" "$d/one.xml"

cp "$d/one.xml" "$d/two.xml"
scripts/release.sh --feed-pair "$d/two.xml" "$d/companion.xml"
takes "two items" "$d/two.xml"
[ "$(grep -c '^ *<sparkle:minimumSystemVersion>27\.0\.0<' "$d/two.xml")" = 1 ]
[ "$(grep -c '^ *<sparkle:minimumSystemVersion>26\.0\.0<' "$d/two.xml")" = 1 ]
[ "$(grep -c '^<sparkle:minimumSystemVersion>26\.0<' "$d/two.xml")" = 2 ]
[ "$(xmllint --xpath 'string(/rss/channel/item[2]/description)' "$d/two.xml")" = "$(xmllint --xpath 'string(/rss/channel/item/description)' "$d/companion.xml")" ]
# Again on the finished feed: the companion is replaced, not added
cp "$d/two.xml" "$d/again.xml"
scripts/release.sh --feed-pair "$d/again.xml" "$d/companion.xml"
cmp "$d/two.xml" "$d/again.xml"
if scripts/release.sh --feed-pair "$d/again.xml" "$d/two.xml" >"$d/out" 2>&1; then echo "test-appcast: took a companion feed of two items" >&2; exit 1; fi
grep -F "doesn't have exactly one item" "$d/out"

max='<sparkle:maximumSystemVersion>26.99.99</sparkle:maximumSystemVersion>'
refuses "a companion without a maximum macOS" "needs sparkle:minimumSystemVersion 26.0.0 and sparkle:maximumSystemVersion 26.99.99" "s|$max||"
refuses "a companion whose maximum reaches macOS 27" "macOS ranges overlap" "s|$max|<sparkle:maximumSystemVersion>27.0.0</sparkle:maximumSystemVersion>|"
refuses "a primary for macOS 26.5" "macOS ranges overlap" "s|>27\.0\.0</sparkle:min|>26.5.0</sparkle:min|"
refuses "a primary with a maximum macOS" "item 1: has a sparkle:maximumSystemVersion" "s|\(<sparkle:version>0.3.0</sparkle:version>\)|\1$max|"
refuses "one item with a maximum macOS" "item 1: has a sparkle:maximumSystemVersion" "s|\(<sparkle:version>0.3.0</sparkle:version>\)|\1$max|" "$d/one.xml"
refuses "one item without a minimum macOS" "needs one sparkle:minimumSystemVersion" "s|^ *<sparkle:minimumSystemVersion>.*||" "$d/one.xml"
refuses "a companion that calls itself 0.1.5" "isn't above 0.2.4" "s|<sparkle:version>0.2.5<|<sparkle:version>0.1.5<|"
refuses "a companion no newer than 0.2.4" "isn't above 0.2.4" "s|<sparkle:version>0.2.5<|<sparkle:version>0.2.4<|"
refuses "a companion as new as the primary" "isn't below item 1's" "s|<sparkle:version>0.2.5<|<sparkle:version>0.3.0<|"
refuses "a companion with another 0.1.Z's version" "isn't a 0.1.Z with the sparkle:version 0.2.Z" "s|<sparkle:version>0.2.5<|<sparkle:version>0.2.6<|"
refuses "a primary below 0.3.0" "item 1: its sparkle:version is below 0.3.0" "s|<sparkle:version>0.3.0<|<sparkle:version>0.2.9<|"
refuses "a companion at the primary's tag" "item 2: $gh/v0.3.0/GW2-on-Mac-0.1.5.dmg should be" "s|v0.1.5/|v0.3.0/|"
refuses "a primary at the companion's tag" "item 1: $gh/v0.1.5/GW2-on-Mac-0.3.0.dmg should be" "s|v0.3.0/|v0.1.5/|"
refuses "one item at another tag" "item 1: $gh/v0.2.4/GW2-on-Mac-0.3.0.dmg should be" "s|v0.3.0/|v0.2.4/|" "$d/one.xml"
refuses "a primary without a signature" "item 1: enclosure without" "s| sparkle:edSignature=\"${sigs[1]}\"||"
refuses "a companion without a signature" "item 2: enclosure without" "s| sparkle:edSignature=\"${sigs[3]}\"||"
refuses "another file's signature" "GW2-on-Mac-0.1.5.dmg: sparkle:edSignature does not verify" "s|${sigs[3]}|${sigs[1]}|"
refuses "a wrong length" "bytes, the appcast says 1" "s|length=\"[0-9]*\"|length=\"1\"|" "$d/one.xml"
refuses "a primary's delta from 0.1.x" "item 1: has a delta from 0.2.5" 's|deltaFrom="0.2.4"|deltaFrom="0.2.5"|'
refuses "a companion's delta from 0.2.x" "item 2: has a delta from 0.2.4" 's|deltaFrom="0.1.4.1"|deltaFrom="0.2.4"|'
refuses "one item's delta from 0.1.x" "item 1: has a delta from 0.1.4.1" 's|deltaFrom="0.2.4"|deltaFrom="0.1.4.1"|' "$d/one.xml"
# The other release's files, which lie next to this one's when release.sh checks a feed
refuses "a primary that is the companion's DMG" "item 1: 0.1.5 has another sparkle:version" "s|>0.3.0</sparkle:shortV|>0.1.5</sparkle:shortV|
s|^.*/GW2-on-Mac-0.3.0.dmg.*|$(enclosure 2 0.3.0)|"
refuses "a primary with the companion's delta" "item 1: GW2-on-Mac-0.1.5-from-0.1.4.1.delta isn't a delta of 0.3.0" "s|^.*/GW2-on-Mac-0.3.0-from.*|$(enclosure 3 0.3.0 0.2.4)|"
refuses "a companion with the primary's delta" "item 2: GW2-on-Mac-0.3.0-from-0.2.4.delta isn't a delta of 0.1.5" "s|^.*/GW2-on-Mac-0.1.5-from.*|$(enclosure 1 0.1.5 0.1.4.1)|"
echo "test-appcast: all passed"
