#!/bin/bash
# Runs imports-stress.exe (stress.c) in each of its modes under an engine's Wine. The addon job
# on Depot CI calls it (.depot/workflows/addon.yml), so a new mode is a line here and no change to a workflow,
# which would run every other job too.
#
#   run-stress.sh <wine> <imports-stress.exe> [full|smoke]
#
# full, the default, is what a change to the addon runs. smoke is for a pull request that only pins
# another FEX: the same modes, with a shorter probe and queue. The prefix and Wine's settings are the
# caller's. Each mode's output goes to <name>.txt in the current folder and to the job's summary.
set -euo pipefail

[ $# -ge 2 ] || { echo "usage: run-stress.sh <wine> <imports-stress.exe> [full|smoke]" >&2; exit 2; }
wine=$1 exe=$2
case "${3:-full}" in
  full) phases=5000 seconds=10 ;;
  smoke) phases=500 seconds=2 ;;
  *) echo "run-stress.sh: full or smoke, not $3" >&2; exit 2 ;;
esac
summary="${GITHUB_STEP_SUMMARY:-/dev/null}"
failed=""

# run <name> <title> <args...>: the mode has to exit 0 and print "<title> stress: passed"
run() {
  local name=$1 title=$2 rc=0
  shift 2
  "$wine" "$exe" "$@" >"$name.txt" 2>&1 || rc=$?
  { grep -v '^compatdb' "$name.txt" || true; } | tee -a "$summary"
  [ "$rc" != 0 ] || grep -q "^$title stress: passed" "$name.txt" || rc="no pass"
  [ "$rc" = 0 ] || failed="$failed $name ($rc)"
}

# (480: the seconds after which the program calls a thread that hasn't finished a hang)
run imports "imports" 10000000 480
run barge "barge cs" barge 540000 480
run qpc "fast qpc" qpc 1000000 480
run probe "queue probe" probe "$phases" 480
# the queue's lock-free pool (#555), each mode in its own process
for m in joined overflow late; do
  run "queue-$m" "queue $m" queue "$m" "$seconds"
done

[ -z "$failed" ] || { echo "run-stress.sh: failed:$failed"; exit 1; }
echo "run-stress.sh: every mode passed"
