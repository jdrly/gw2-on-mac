#!/bin/bash
# Runs the local verification gates touched by the current branch (or an explicit scope), cleanly
# on Linux or macOS. scripts/classify-changes.py picks them, so narrow edits skip untouched sandbox and
# render gates. Day to day this is the only place the macOS gates run: Checks' macOS jobs start by hand,
# for a release (docs/adr/0060). Its packaging-checks job has no gate here, since those checks are steps
# of the workflow.
#
#   scripts/verify.sh [--scope auto|<area>...|full] [--base <ref>] [--dry-run]
#
# Areas: lint, compatdb, swift, renders, sandbox, sandbox:settings, sandbox:sessions,
#        sandbox:addons, sandbox:rest, sandbox:move, sandbox-slice:<area>, addon
#        (scripts/test-sandbox.sh --areas lists the slices' areas; core-smoke is one more)
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"

BASE="origin/arm64"
DRY_RUN=0
SCOPE_MODE=""
REQ_GATES=()
ALL_GATES=(lint compatdb swift renders sandbox:settings sandbox:sessions sandbox:addons sandbox:rest sandbox:move addon)

usage() {
  cat >&2 <<'EOF'
usage: scripts/verify.sh [--scope auto|<area>...|full] [--base <ref>] [--dry-run]

Areas: lint, compatdb, swift, renders, sandbox, sandbox:settings, sandbox:sessions,
       sandbox:addons, sandbox:rest, sandbox:move, sandbox-slice:<area>, addon
EOF
}

add_gate() {
  local g=$1 existing
  for existing in ${REQ_GATES[@]+"${REQ_GATES[@]}"}; do
    [ "$existing" != "$g" ] || return 0
  done
  REQ_GATES+=("$g")
}

parse_scope_token() {
  local tok=$1 part IFS_SAVED
  IFS_SAVED="$IFS"
  IFS=,
  for part in $tok; do
    IFS="$IFS_SAVED"
    case "$part" in
      auto)
        [ -z "$SCOPE_MODE" ] || [ "$SCOPE_MODE" = auto ] || { echo "verify: cannot mix --scope auto with explicit areas" >&2; exit 2; }
        SCOPE_MODE=auto ;;
      full)
        [ -z "$SCOPE_MODE" ] || [ "$SCOPE_MODE" = full ] || { echo "verify: cannot mix --scope full with auto/areas" >&2; exit 2; }
        SCOPE_MODE=full ;;
      lint|compatdb|swift|renders|addon|sandbox:settings|sandbox:sessions|sandbox:addons|sandbox:rest|sandbox:move|sandbox-slice:?*)
        [ "$SCOPE_MODE" != auto ] && [ "$SCOPE_MODE" != full ] || { echo "verify: cannot mix --scope $SCOPE_MODE with $part" >&2; exit 2; }
        SCOPE_MODE=explicit
        add_gate "$part" ;;
      sandbox)
        [ "$SCOPE_MODE" != auto ] && [ "$SCOPE_MODE" != full ] || { echo "verify: cannot mix --scope $SCOPE_MODE with sandbox" >&2; exit 2; }
        SCOPE_MODE=explicit
        add_gate sandbox:settings
        add_gate sandbox:sessions
        add_gate sandbox:addons
        add_gate sandbox:rest
        add_gate sandbox:move ;;
      "") ;;
      *) echo "verify: unknown scope area: $part" >&2; usage; exit 2 ;;
    esac
    IFS=,
  done
  IFS="$IFS_SAVED"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --scope)
      [ $# -ge 2 ] || { usage; exit 2; }
      shift
      parse_scope_token "$1"
      while [ $# -ge 2 ]; do
        case "$2" in
          -*) break ;;
          *) shift; parse_scope_token "$1" ;;
        esac
      done ;;
    --scope=*)
      parse_scope_token "${1#--scope=}" ;;
    --base)
      [ $# -ge 2 ] && [ -n "$2" ] || { usage; exit 2; }
      BASE="$2"
      shift ;;
    --base=*)
      BASE="${1#--base=}"
      [ -n "$BASE" ] || { usage; exit 2; } ;;
    --dry-run) DRY_RUN=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "verify: unknown option: $1" >&2; usage; exit 2 ;;
  esac
  shift
done

[ -n "$SCOPE_MODE" ] || SCOPE_MODE=auto

# scripts/classify-changes.py decides it (docs/adr/0047). When it can't, everything runs
classify_auto() {
  git rev-parse --verify "$BASE" >/dev/null 2>&1 ||
    { echo "verify: base ref '$BASE' not found (pass --base <ref>)" >&2; exit 1; }
  local gates g
  if ! gates="$(scripts/classify-changes.py --base "$BASE")"; then
    echo "verify: scripts/classify-changes.py couldn't read the change, so every gate runs" >&2
    REQ_GATES=("${ALL_GATES[@]}")
    return 0
  fi
  while IFS= read -r g; do
    [ -z "$g" ] || add_gate "$g"
  done <<<"$gates"
}

case "$SCOPE_MODE" in
  auto) classify_auto ;;
  full)
    REQ_GATES=("${ALL_GATES[@]}") ;;
  explicit) ;;
esac

if [ "${#REQ_GATES[@]}" -eq 0 ]; then
  echo "verify: gates: none"
  exit 0
fi

echo "verify: gates: ${REQ_GATES[*]}"
if [ "$DRY_RUN" = 1 ]; then
  exit 0
fi

OS="$(uname -s)"
APP_BUILT=0
PASSED=()
SKIPPED=()

ensure_app() {
  if [ "$APP_BUILT" = 0 ]; then
    "$ROOT/build.sh" --fast
    APP_BUILT=1
  fi
}

# The launcher compiled for the Mac on Linux, down to optimized SIL, with build.sh's flags: the app as
# it ships and the one with its own checks. Every error of types, actors and ownership shows up in it,
# and some only after -typecheck has passed. It needs a macOS SDK and a Swift toolchain, which my
# server has in these places.
SWIFT_TOOLCHAIN="${GW2_ON_MAC_SWIFT_TOOLCHAIN:-$HOME/.cache/gw2-on-mac/swift-toolchain}"
SWIFT_SDK="${GW2_ON_MAC_MACOS_SDK:-$HOME/.cache/macos-sdk-26.1/unpack/MacOSX26.1.sdk}"
run_swift_sil() {
  local CACHE="${GW2_ON_MAC_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/gw2-on-mac}" min mac part logs release tests rc=0
  # shellcheck source=scripts/shared-cache.sh
  . scripts/shared-cache.sh
  # shellcheck source=scripts/onmac-kit.sh
  . scripts/onmac-kit.sh
  onmac_kit_prepare
  sparkle_prepare
  min="$(sed -n '/<key>LSMinimumSystemVersion</{n;s/.*<string>\(.*\)<.*/\1/p;}' src/Info.plist)"
  # The toolchain's resources without its Linux modules. The Mac's are interfaces in the SDK, which
  # the compiler builds into modules/ the first time (some minutes).
  mac="$CACHE/swift-macos"
  mkdir -p "$mac/modules" "$mac/resources"
  for part in apinotes clang host shims; do ln -sfn "$(readlink -f "$SWIFT_TOOLCHAIN/lib/swift/$part")" "$mac/resources/$part"; done
  sil() {
    "$SWIFT_TOOLCHAIN/bin/swiftc" "${LAUNCHER_SWIFT_FLAGS[@]}" -emit-sil -o /dev/null -target "arm64-apple-macos$min" \
      -sdk "$SWIFT_SDK" -resource-dir "$mac/resources" -I "$mac/resources/shims" -module-cache-path "$mac/modules" \
      -F "$SPARKLE" "${ONMAC_KIT_SOURCES[@]}" src/native/launcher/*.swift "$@"
  }
  logs="$(mktemp -d)"
  sil >"$logs/release" 2>&1 & release=$!
  sil -D GW2_MODEL_TESTS src/native/tests/*.swift >"$logs/tests" 2>&1 & tests=$!
  wait "$release" && echo "ok the launcher as SIL for macOS $min, as it ships" || rc=1
  wait "$tests" && echo "ok the launcher as SIL for macOS $min, with GW2_MODEL_TESTS" || rc=1
  cat "$logs/release" "$logs/tests" >&2
  rm -rf "$logs"
  return "$rc"
}

run_lint() {
  local bash_scripts=() zsh_scripts=() f line
  scripts/check-safe-rm.sh
  scripts/check-launcher.py
  scripts/classify-changes.py --self-test
  scripts/pin-bleed-report.py --self-test
  make -C src/helpers/test -j4 test
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    IFS= read -r line <"$f" || true
    case "$line" in
      '#!/bin/bash'*|'# shellcheck shell=bash'*) bash_scripts+=("$f") ;;
      '#!/bin/zsh'*) zsh_scripts+=("$f") ;;
    esac
  done < <(git ls-files -co --exclude-standard '*.sh' | LC_ALL=C sort -u)

  if [ "${#bash_scripts[@]}" -gt 0 ]; then
    for f in "${bash_scripts[@]}"; do
      /bin/bash -n "$f"
    done
    if shellcheck --version >/dev/null 2>&1; then
      shellcheck -S warning "${bash_scripts[@]}"
    else
      echo "verify: [lint] note: shellcheck not runnable; skipped shellcheck" >&2
    fi
  fi
  if [ "${#zsh_scripts[@]}" -gt 0 ]; then
    if zsh --version >/dev/null 2>&1; then
      for f in "${zsh_scripts[@]}"; do
        zsh -n "$f"
      done
    else
      echo "verify: [lint] note: zsh not runnable; skipped zsh -n" >&2
    fi
  fi
  if actionlint -version >/dev/null 2>&1; then
    actionlint -color .github/workflows/*.yml .depot/workflows/*.yml
  else
    echo "verify: [lint] note: actionlint not runnable; skipped actionlint" >&2
  fi
}

run_gate() {
  local gate=$1 group
  case "$gate" in
    lint)
      echo "verify: ==> lint"
      run_lint
      PASSED+=("$gate") ;;
    compatdb)
      if ! cargo --version >/dev/null 2>&1; then
        echo "verify: skip compatdb (cargo not installed)"
        SKIPPED+=("$gate")
        return 0
      fi
      echo "verify: ==> compatdb"
      cargo run --locked --manifest-path scripts/compatdb-check/Cargo.toml -- scripts/compatdb-check/rules/*.rules
      PASSED+=("$gate") ;;
    swift)
      if [ "$OS" != Darwin ] && { [ ! -x "$SWIFT_TOOLCHAIN/bin/swiftc" ] || [ ! -d "$SWIFT_SDK" ]; }; then
        echo "verify: skip swift (requires macOS, or a macOS SDK and a Swift toolchain for it)"
        SKIPPED+=("$gate")
        return 0
      fi
      echo "verify: ==> swift"
      if [ "$OS" = Darwin ]; then
        "$ROOT/build.sh" --test-model
        APP_BUILT=1
        PASSED+=("$gate")
      else
        run_swift_sil
        PASSED+=("$gate (compiled; ./build.sh --test-model runs its checks on a Mac)")
      fi ;;
    renders)
      if [ "$OS" != Darwin ]; then
        echo "verify: skip renders (requires macOS)"
        SKIPPED+=("$gate")
        return 0
      fi
      echo "verify: ==> renders"
      "$ROOT/scripts/ui-render.sh"
      PASSED+=("$gate") ;;
    sandbox:*|sandbox-slice:*)
      group="${gate#*:}"
      if [ "$OS" != Darwin ]; then
        echo "verify: skip $gate (requires macOS)"
        SKIPPED+=("$gate")
        return 0
      fi
      echo "verify: ==> $gate"
      ensure_app
      case "$gate" in
        sandbox:*) "$ROOT/scripts/test-sandbox.sh" --group "$group" ;;
        *) "$ROOT/scripts/test-sandbox.sh" --slice "$group" ;;
      esac
      PASSED+=("$gate") ;;
    addon)
      if ! x86_64-w64-mingw32-gcc --version >/dev/null 2>&1 || ! zsh --version >/dev/null 2>&1; then
        echo "verify: skip addon (requires x86_64-w64-mingw32-gcc and zsh)"
        SKIPPED+=("$gate")
        return 0
      fi
      echo "verify: ==> addon"
      "$ROOT/scripts/build-addon.sh"
      PASSED+=("$gate") ;;
  esac
}

for g in "${REQ_GATES[@]}"; do
  run_gate "$g"
done

echo "verify: passed (${#PASSED[@]}): ${PASSED[*]:-none}"
if [ "${#SKIPPED[@]}" -gt 0 ]; then
  echo "verify: skipped (${#SKIPPED[@]}): ${SKIPPED[*]}"
fi
