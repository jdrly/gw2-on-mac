#!/bin/bash
# Checks that build.sh and scripts/ remove a shared-cache lock once when TERM stops them, so a lock
# another build takes right after stays. It runs each script's own cleanup() and traps. (INT's trap
# calls the same cleanup(), and a job started in the background can't trap INT.)
# Checks' packaging-checks job runs it.
#
#   scripts/test-cache-lock.sh
set -euo pipefail
cd "$(dirname "$0")/.."
d="$(mktemp -d)"
trap 'rm -rf "$d"' EXIT

# hold_and_stop <script>: a subshell with the script's traps gets TERM while it holds the lock. The
# moment the lock is removed, a sibling takes it.
hold_and_stop() (
  # shellcheck disable=SC2034 # the scripts' cleanup() reads them (release.sh calls tmp dl_tmp)
  lock="$d/lock" tmp="$d/tmp" dl_tmp="$d/tmp" have_lock=1
  mkdir "$lock" "$tmp"
  rm() {
    command rm "$@"
    case " $* " in *" $lock "*) echo removed >>"$d/removed"; mkdir "$lock"; echo sibling >"$lock/pid" ;; esac
  }
  eval "$(sed -n '/^ *cleanup() {/,/^ *trap .* TERM$/p' "$1")"
  kill -TERM "$(exec sh -c 'echo $PPID')"
  exit 1
)

n=0
for f in build.sh scripts/*.sh; do
  grep -q '^ *cleanup() {.*"\$lock"' "$f" || continue
  n=$((n + 1))
  rm -rf "$d/lock" "$d/tmp" "$d/removed"
  rc=0
  hold_and_stop "$f" || rc=$?
  [ "$rc" = 143 ] || { echo "$f: TERM ended it with $rc, not 143" >&2; exit 1; }
  [ ! -e "$d/tmp" ] || { echo "$f: TERM left its temporary folder" >&2; exit 1; }
  [ "$(cat "$d/removed")" = removed ] && [ "$(cat "$d/lock/pid" 2>/dev/null)" = sibling ] ||
    { echo "$f: TERM removed the lock $(grep -c . "$d/removed") times, the sibling's too" >&2; exit 1; }
  echo "ok: $f"
done
[ "$n" = 5 ] || { echo "Found $n scripts with a cache lock's cleanup(), not 5" >&2; exit 1; }
