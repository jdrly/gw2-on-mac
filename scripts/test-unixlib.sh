#!/bin/bash
# Loads my gw2steamclient.dll in a real Wine, from where gw2om.sh puts it. Its DllMain fails when Wine
# doesn't find gw2steamclient.so, so the load says whether the app put both where Wine looks (#681).
# It talks to no Steam. The addon job on Depot CI runs it (.depot/workflows/addon.yml).
# scripts/sandbox/ checks the places of every such pair, without a Wine.
#
#   test-unixlib.sh <folder>    with Mach9's engine in <folder>/engine and a prefix in <folder>/prefix
#
# It fetches the gw2steamclient that prebuilt.lock pins and needs mingw-w64.
set -euo pipefail

[ $# = 1 ] && [ -x "$1/engine/bin/wine" ] && [ -d "$1/prefix/drive_c/windows/system32" ] ||
  { echo "usage: test-unixlib.sh <folder with engine/ and prefix/>" >&2; exit 2; }
W="$(cd "$1" && pwd)"
cd "$(dirname "$0")/.."

url="$(sed -n 's/^gw2steamclient_url=//p' prebuilt.lock)" sum="$(sed -n 's/^gw2steamclient_sha256=//p' prebuilt.lock)"
[ -n "$url" ] && [ -n "$sum" ] || { echo "test-unixlib.sh: prebuilt.lock has no gw2steamclient_url= and gw2steamclient_sha256=" >&2; exit 1; }
mkdir -p "$W/components/gw2steamclient"
curl -fsSL --retry 3 -o "$W/gw2steamclient.tar.xz" "$url"
echo "$sum  $W/gw2steamclient.tar.xz" | shasum -a 256 -c -
tar -xJf "$W/gw2steamclient.tar.xz" -C "$W/components/gw2steamclient"

# gw2om.sh's own paths and copies, with what they take from the rest of it
code="$(awk '/^STEAMCLIENT_COMP=/ { on = 1 } /^steamclient_in\(\)/ { found = on; exit } on { print } END { exit !found }' src/gw2om.sh)" ||
  { echo "test-unixlib.sh: src/gw2om.sh has no STEAMCLIENT_COMP= line with steamclient_in() after it any more. Read the paths and copies from where they are now." >&2; exit 1; }
# shellcheck disable=SC2034
COMP="$W/components" ENG="$W/engine" BOTTLE="$W/prefix" APPDIR="$W" DRY=""
run() { "$@"; }
say() { echo "$*"; }
eval "$code"
[ "$(type -t steamclient_engine)" = function ] && [ "$(type -t steamclient_dll)" = function ] ||
  { echo "test-unixlib.sh: src/gw2om.sh has no steamclient_engine and steamclient_dll between STEAMCLIENT_COMP= and steamclient_in() any more. Call the new ones here." >&2; exit 1; }
steamclient_engine
steamclient_dll

cat >"$W/load.c" <<'EOF'
#include <windows.h>
#include <stdio.h>
int main(int argc, char **argv)
{
  if (argc != 2) return 2;
  if (!LoadLibraryA(argv[1])) { printf("load: error %lu\n", GetLastError()); return 1; }
  puts("load: passed");
  return 0;
}
EOF
x86_64-w64-mingw32-gcc -O2 -Wall -Wextra -static -o "$W/load.exe" "$W/load.c"
rc=0
# (the path the registry gives the game)
(cd "$W" && WINEPREFIX="$W/prefix" WINEDEBUG=-all "$W/engine/bin/wine" load.exe 'C:\windows\system32\gw2steamclient.dll') >"$W/load.txt" 2>&1 || rc=$?
WINEPREFIX="$W/prefix" "$W/engine/bin/wineserver" -k || true
cat "$W/load.txt"
if [ "$rc" != 0 ] || ! grep -q '^load: passed' "$W/load.txt"; then
  echo "test-unixlib.sh: Wine didn't load gw2steamclient.dll (exit $rc). Error 1114 means that it didn't find or couldn't load gw2steamclient.so: steamclient_engine (src/gw2om.sh) has to put gw2steamclient.dll into the engine's lib/wine/aarch64-windows and gw2steamclient.so into lib/wine/aarch64-unix. If both are there, look at the build of jdrly/wine that prebuilt.lock pins." >&2
  exit 1
fi
echo "test-unixlib.sh: gw2steamclient.dll and gw2steamclient.so loaded"
