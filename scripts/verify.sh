#!/bin/bash
# Runs the local verification gates touched by the current branch (or an explicit scope), cleanly
# on Linux or macOS. Mirrors .github/workflows/checks.yml's diff classification so narrow edits
# skip untouched sandbox and render gates. Its packaging-checks job has no gate here: those checks are
# steps of the workflow, and a changed build.sh, release.sh, stage-components.sh or workflow runs it.
#
#   scripts/verify.sh [--scope auto|<area>...|full] [--base <ref>] [--dry-run]
#
# Areas: lint, compatdb, swift, renders, sandbox, sandbox:settings, sandbox:sessions,
#        sandbox:addons, sandbox:rest, sandbox:move, addon
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"

BASE="origin/arm64"
DRY_RUN=0
SCOPE_MODE=""
REQ_GATES=()

usage() {
  cat >&2 <<'EOF'
usage: scripts/verify.sh [--scope auto|<area>...|full] [--base <ref>] [--dry-run]

Areas: lint, compatdb, swift, renders, sandbox, sandbox:settings, sandbox:sessions,
       sandbox:addons, sandbox:rest, sandbox:move, addon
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
      lint|compatdb|swift|renders|addon|sandbox:settings|sandbox:sessions|sandbox:addons|sandbox:rest|sandbox:move)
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

classify_auto() {
  git rev-parse --verify "$BASE" >/dev/null 2>&1 ||
    { echo "verify: base ref '$BASE' not found (pass --base <ref>)" >&2; exit 1; }
  local files f backend app=0 renders=0 addon=0 compatdb=0 need_all_sb=0 need_report_sb=0 need_settings_sb=0
  local lock=0 more_than_lock=0 pins
  files="$({
    # (a rename counts with both names)
    git diff --no-renames --name-only "$BASE"...HEAD
    git diff --no-renames --name-only HEAD
    git ls-files --others --exclude-standard
  } | awk 'NF' | LC_ALL=C sort -u)"
  if [ -z "$files" ]; then
    echo "verify: no changed files relative to $BASE"
    return 0
  fi
  add_gate lint
  while IFS= read -r f; do
    case "$f" in
      scripts/compatdb-check/*|src/gw2om.sh|.github/workflows/checks.yml) compatdb=1 ;;
    esac
    case "$f" in
      addon/*|scripts/build-addon.sh|.github/workflows/checks.yml) addon=1 ;;
    esac
    case "$f" in
      prebuilt.lock) lock=1 ;;
      THIRD_PARTY_NOTICES.md) more_than_lock=1 ;;
      docs/*|release-notes/*|*.md) ;;
      *) more_than_lock=1 ;;
    esac
    case "$f" in
      THIRD_PARTY_NOTICES.md|addon/ui-scale/gw2-ui-scale.ini) app=1 ;;
      docs/*|release-notes/*|*.md|addon/*|scripts/build-addon.sh) ;;
      *) app=1 ;;
    esac
    case "$f" in
      src/gw2om.sh|src/collect-logs.sh|src/helpers/*|prebuilt.lock) ;;
      scripts/test-sandbox.sh|scripts/pgrun.c|scripts/session-report.sh|scripts/verify.sh|scripts/check-safe-rm.sh) ;;
      scripts/release.sh|scripts/restage-mac.sh|scripts/stage-components.sh|scripts/app-files.sh|scripts/check-appcast.swift) ;;
      .github/workflows/*|.github/actionlint.yaml) ;;
      scripts/compatdb-check/*|docs/*|release-notes/*|*.md|addon/*|scripts/build-addon.sh) ;;
      *) renders=1 ;;
    esac
    case "$f" in
      THIRD_PARTY_NOTICES.md|addon/ui-scale/gw2-ui-scale.ini) need_all_sb=1 ;;
      docs/*|release-notes/*|*.md|addon/*|scripts/build-addon.sh|prebuilt.lock) ;;
      src/native/Updates.swift|src/Info.plist) need_settings_sb=1 ;;
      src/native/*|scripts/ui-render.*|src/art/*|src/Art/*|src/fonts/*|src/Fonts/*) ;;
      scripts/session-report.sh|src/collect-logs.sh) need_report_sb=1 ;;
      *) need_all_sb=1 ;;
    esac
  done <<<"$files"

  # The pins alone, or with docs: the build checks them, and the addon job my FEX. With any other
  # file, everything they reach
  if [ "$lock$more_than_lock" = 11 ]; then
    need_all_sb=1 addon=1
  elif [ "$lock" = 1 ]; then
    pins="$(git diff "$BASE"...HEAD -- prebuilt.lock; git diff HEAD -- prebuilt.lock)"
    if grep -qE '^[-+]fex_' <<<"$pins"; then addon=1; fi
  fi

  backend="$(git diff "$BASE"...HEAD -- src/gw2om.sh; git diff HEAD -- src/gw2om.sh)"
  if grep -qE '^[-+]ENGINE_(URL|SHA256)=' <<<"$backend"; then addon=1; fi
  if grep -qE '^[-+](APP_NAME|ENGINE_NAME|LAST_01|MACOS_FALLBACKS)=' <<<"$backend"; then renders=1; fi

  [ "$compatdb" = 0 ] || add_gate compatdb
  if [ "$app" = 1 ]; then
    add_gate swift
    [ "$renders" = 0 ] || add_gate renders
    if [ "$need_all_sb" = 1 ]; then
      add_gate sandbox:settings
      add_gate sandbox:sessions
      add_gate sandbox:addons
      add_gate sandbox:rest
      add_gate sandbox:move
    elif [ "$need_report_sb" = 1 ]; then
      add_gate sandbox:settings
      add_gate sandbox:sessions
      add_gate sandbox:addons
      add_gate sandbox:rest
    elif [ "$need_settings_sb" = 1 ]; then
      add_gate sandbox:settings
    fi
  fi
  [ "$addon" = 0 ] || add_gate addon
}

case "$SCOPE_MODE" in
  auto) classify_auto ;;
  full)
    REQ_GATES=(lint compatdb swift renders sandbox:settings sandbox:sessions sandbox:addons sandbox:rest sandbox:move addon) ;;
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

run_lint() {
  local bash_scripts=() zsh_scripts=() f line
  scripts/check-safe-rm.sh
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    IFS= read -r line <"$f" || true
    case "$line" in
      '#!/bin/bash'*) bash_scripts+=("$f") ;;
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
    actionlint -color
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
      if [ "$OS" != Darwin ]; then
        echo "verify: skip swift (requires macOS)"
        SKIPPED+=("$gate")
        return 0
      fi
      echo "verify: ==> swift"
      "$ROOT/build.sh" --fast
      APP_BUILT=1
      PASSED+=("$gate") ;;
    renders)
      if [ "$OS" != Darwin ]; then
        echo "verify: skip renders (requires macOS)"
        SKIPPED+=("$gate")
        return 0
      fi
      echo "verify: ==> renders"
      "$ROOT/scripts/ui-render.sh"
      PASSED+=("$gate") ;;
    sandbox:*)
      group="${gate#sandbox:}"
      if [ "$OS" != Darwin ]; then
        echo "verify: skip $gate (requires macOS)"
        SKIPPED+=("$gate")
        return 0
      fi
      echo "verify: ==> $gate"
      ensure_app
      GROUP="$group" "$ROOT/scripts/test-sandbox.sh"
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
