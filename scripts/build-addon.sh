#!/bin/zsh
# Builds the interface-scale addon from addon/ui-scale with Homebrew mingw-w64
# (brew install mingw-w64) into work/ui-scale/build, with the same flags as the development
# workspace's build, and runs the addon's native test (addon/ui-scale/test/test.c). Installs
# nothing. scripts/stage-components.sh stages the workspace's build of the same sources.
#
#   scripts/build-addon.sh    version.dll          the addon (a version.dll proxy)
#                             gw2-ui-scale.ini     its settings, as shipped
#                             ui-scale-probe.exe   reads GW2's interface scale state while the
#                                                  game runs (read-only; a development tool)
#                             imports-stress.exe   the stress test of imports.S's bodies
#                                                  (addon/ui-scale/test/stress.c), for Wine:
#                                                  Checks' addon job runs it on the arm64 engine
#
# Env: OUT (default work/ui-scale/build), GW2_EXE (the game's Gw2-64.exe, only read: the test
#      also checks the cinema detour's patterns against its code; without it that part is skipped)
emulate -L zsh
setopt err_exit pipe_fail no_unset

ROOT="${0:A:h:h}"
SRC="$ROOT/addon/ui-scale"
OUT="${OUT:-$ROOT/work/ui-scale/build}"
CACHE="${GW2_ON_MAC_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/gw2-on-mac}"
CC=x86_64-w64-mingw32-gcc
die() { print -r -- "build-addon: $*" >&2; exit 1 }
whence -p $CC >/dev/null || die "$CC not found (brew install mingw-w64)"
CC_WRAP=()
if whence -p ccache >/dev/null; then
  export CCACHE_DIR="$CACHE/ccache"
  export CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-10G}"
  export CCACHE_BASEDIR="$ROOT"
  export CCACHE_NOHASHDIR=true
  mkdir -p "$CCACHE_DIR"
  CC_WRAP=(ccache)
fi
mkdir -p "$OUT"
OBJ="$OUT/obj"
trap 'rm -rf "$OBJ"' EXIT
rm -rf "$OBJ" "$OUT/ui-scale-probe.exe" "$OUT/version.dll" "$OUT/imports-stress.exe"
mkdir -p "$OBJ"

"${CC_WRAP[@]}" $CC -O2 -Wall -Wextra -c -o "$OBJ/probe.o" "$SRC/probe.c"
$CC -O2 -Wall -Wextra -static -o "$OUT/ui-scale-probe.exe" "$OBJ/probe.o"
"${CC_WRAP[@]}" $CC -O2 -Wall -Wextra -c -o "$OBJ/proxy.o" "$SRC/proxy.c"
"${CC_WRAP[@]}" $CC -O2 -Wall -Wextra -c -o "$OBJ/ui_scale.o" "$SRC/ui_scale.c"
"${CC_WRAP[@]}" $CC -O2 -Wall -Wextra -c -o "$OBJ/imports.o" "$SRC/imports.S"
$CC -O2 -Wall -Wextra -shared -static-libgcc -o "$OUT/version.dll" \
  "$OBJ/proxy.o" "$OBJ/ui_scale.o" "$OBJ/imports.o" "$SRC/version.def"
"${CC_WRAP[@]}" $CC -O2 -Wall -Wextra -Wno-unused-function -c -o "$OBJ/stress.o" "$SRC/test/stress.c"
$CC -O2 -Wall -Wextra -Wno-unused-function -static -o "$OUT/imports-stress.exe" "$OBJ/stress.o" "$OBJ/imports.o"
x86_64-w64-mingw32-strip "$OUT/version.dll"
grep -aq 'gw2-on-mac ui-scale' "$OUT/version.dll" || die "$OUT/version.dll has no addon marker"
# the checks and writes against a fake FontContext, natively
"${CC_WRAP[@]}" cc -O1 -Wall -Wno-unused-function -I "$SRC/test/win" -c -o "$OBJ/test.o" "$SRC/test/test.c"
cc -O1 -Wall -Wno-unused-function -o "$OUT/test" "$OBJ/test.o" -lm
GW2_EXE="${GW2_EXE:-}" "$OUT/test" >"$OUT/test.log" || { cat "$OUT/test.log"; die "addon test failed" }
print -r -- "addon test: $(tail -1 "$OUT/test.log")"
cp "$SRC/gw2-ui-scale.ini" "$OUT/"
print -r -- "built $OUT/version.dll, $OUT/ui-scale-probe.exe and $OUT/imports-stress.exe"
