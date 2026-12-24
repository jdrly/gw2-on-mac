#!/bin/bash
# Every recursive removal in gw2om.sh goes through its safe_rm, which leaves a folder with a game in
# it: a raw recursive rm anywhere else in the script fails. A text check, so Checks' lint job runs it
# on Linux and scripts/verify.sh --scope lint here. build.sh copies src/gw2om.sh into the app as it is.
#
#   scripts/check-safe-rm.sh [<script>]   default src/gw2om.sh
set -euo pipefail
cd "$(dirname "$0")/.."
file="${1:-src/gw2om.sh}"

# rm_outside: the recursive rm lines of stdin outside safe_rm's own body, and 1 if there is one
rm_outside() {
  awk '/^safe_rm\(\) \{/ { f = 1 } f && /^}/ { f = 0; next }
    !f && !/^[[:space:]]*#/ && /(^|[^[:alnum:]_-])rm([[:space:]]+-[[:alpha:]]+)*[[:space:]]+-[[:alpha:]]*[rR]/ { print FNR ": " $0; n++ } END { exit n > 0 }'
}

# (the check itself, with the awk of this machine: it finds each of rm -fr, rm -f -r, rm -R and a
# tab-separated one, and neither safe_rm's own nor a comment's)
found="$(printf 'safe_rm() {\n  rm -rf "$1"\n}\n# rm -rf x\n  rm -fr "$x"\n  rm -f -r "$x"\n  x && rm -R "$y"\n  rm\t-f\t-r "$x"\n' | rm_outside || true)"
[ "$(printf '%s\n' "$found" | cut -d: -f1 | tr '\n' ' ')" = "5 6 7 8 " ] ||
  { echo "check-safe-rm: the check doesn't find the recursive rm lines it is for (found: $found)" >&2; exit 1; }

grep -q '^safe_rm() {' "$file" || { echo "check-safe-rm: $file has no safe_rm() { line" >&2; exit 1; }
if ! rm_outside <"$file"; then
  echo "check-safe-rm: $file has a recursive rm outside safe_rm (above)" >&2
  exit 1
fi
