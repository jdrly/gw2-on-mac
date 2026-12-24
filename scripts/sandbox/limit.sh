# shellcheck shell=bash disable=SC2034,SC2154
# A gw2om.sh call that never ends fails its check by name (CALL_LIMIT). Slice limit, group rest.

section "A gw2om.sh call that doesn't end fails its check by name (CALL_LIMIT)"
# (stand-ins for gw2om.sh, through the wrapper with a limit of 2 s, each in a checks folder of its
# own: one never ends; one waits for its child with a TERM trap, which bash runs only once the child
# has ended; one whose child ignores TERM and outlives it; one ends but leaves a detached process
# holding its stdout and stderr, so the tees wait; and one that never ends while every ps hangs)
cp "$SANDBOX/sleeper" "$SANDBOX/bin/holder"
printf '#!/bin/bash\nexec "%s" 600\n' "$SANDBOX/bin/holder" >"$SANDBOX/bin/hangs"
printf '#!/bin/bash\ntrap "exit 143" TERM\n"%s" 601\n' "$SANDBOX/bin/holder" >"$SANDBOX/bin/traps"
printf '#!/bin/bash\n( trap "" TERM; exec "%s" 603 ) &\nwait\n' "$SANDBOX/bin/holder" >"$SANDBOX/bin/resists"
printf '#!/bin/bash\necho game=yes\n"%s" 602 &\n' "$SANDBOX/bin/holder" >"$SANDBOX/bin/leaves"
printf '#!/bin/bash\nexec "%s" 604\n' "$SANDBOX/bin/holder" >"$SANDBOX/bin/stalls"
mkdir -p "$SANDBOX/stall-bin"
printf '#!/bin/bash\nexec "%s" 605\n' "$SANDBOX/bin/holder" >"$SANDBOX/stall-bin/ps"
chmod 755 "$SANDBOX/bin/hangs" "$SANDBOX/bin/traps" "$SANDBOX/bin/resists" "$SANDBOX/bin/leaves" "$SANDBOX/bin/stalls" "$SANDBOX/stall-bin/ps"
limited() { # <stand-in>: the output of a check that calls it twice (without bash's lines about the
  # processes the watchdog ended), and the seconds it took
  local t0=$SECONDS p=$PATH
  [ "$1" != stalls ] || p="$SANDBOX/stall-bin:$PATH"
  ( CHECKS="$SANDBOX/limit/$1" CHECK_OUT="$SANDBOX/limit/$1/0001.txt" GW2OM="$SANDBOX/bin/$1" CALL_LIMIT=2 pass=0 fail=0 PATH=$p
    mkdir -p "$CHECKS"; check "a check that calls $1" [ "$(st game)/$(st game)" = yes/yes ] ) 2>/dev/null
  echo "took $((SECONDS - t0))"
}
for stub in hangs:600 traps:601 resists:603 leaves:602 stalls:604; do
  out=$(limited "${stub%:*}")
  # (8 s: the limit, a second until the watchdog looks, the 2 s from TERM to KILL, and some to spare)
  check "  ${stub%:*}: the check fails within 8 s, naming the call and its file, and its second call doesn't run" \
    eval 'echo "$out" | grep -qx "  FAIL a check that calls ${stub%:*} (gw2om.sh status had not ended after 2 s: checks/0001.txt)" && [ "${out##*took }" -le 8 ] && has "$SANDBOX/limit/${stub%:*}/0001.txt" "gw2om.sh status (not run: a call before it"'
  check "  the stand-in and its holder are gone when the check ends" \
    eval '! pgrep -f "^$SANDBOX/bin/holder ${stub#*:}" >/dev/null && ! pgrep -f "^/bin/bash $SANDBOX/bin/${stub%:*} status" >/dev/null'
  # (the process list comes after the kill, in the background: a ps that hangs holds nothing up)
  if [ "${stub%:*}" != stalls ]; then
    i=0; while ! has "$SANDBOX/limit/${stub%:*}/0001.txt" "The open FIFOs" && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
    check "  the file has the processes after the kill" has "$SANDBOX/limit/${stub%:*}/0001.txt" "The processes after TERM and KILL to the group:"
  fi
  pkill -f "^$SANDBOX/bin/holder" 2>/dev/null || true
done
# (macOS sometimes refuses the wrapper's setpgid with EPERM, #547. A build of the wrapper whose first
# $REFUSE calls of it fail that way, each call a byte in $TRIES, and a stand-in for gw2om.sh that
# says whether it leads its own group)
cat >"$SANDBOX/limit/setpgid.h" <<'EOF'
#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <unistd.h>
static int refused_setpgid(pid_t pid, pid_t group)
{
    int fd = open(getenv("TRIES"), O_WRONLY | O_CREAT | O_APPEND, 0600);
    if (fd < 0 || write(fd, "x", 1) != 1) _exit(99);
    off_t calls = lseek(fd, 0, SEEK_END);
    close(fd);
    if (calls <= atoi(getenv("REFUSE"))) { errno = EPERM; return -1; }
    return setpgid(pid, group);
}
#define setpgid refused_setpgid
EOF
printf '#!/bin/bash\n[ "$(ps -o pgid= -p $$ | tr -d " ")" = $$ ] && echo leads\necho problem >&2\nexit "$2"\n' >"$SANDBOX/bin/leader"
chmod 755 "$SANDBOX/bin/leader"
check "the wrapper builds without warnings, with a setpgid that can fail" \
  clang -O2 -Wall -Wextra -Werror -include "$SANDBOX/limit/setpgid.h" -o "$SANDBOX/bin/refused" "$ROOT/scripts/pgrun.c"
refused() { # <name> <refusals> <stand-in> <its exit code>: exit code/setpgid calls/stdout/stderr
  local d="$SANDBOX/limit/$1" rc
  mkdir -p "$d"
  CHECK_OUT="$d/0001.txt" TRIES="$d/tries" REFUSE=$2 GW2OM="$SANDBOX/bin/$3" CALL_LIMIT=15 "$SANDBOX/bin/refused" status "$4" >"$d/out" 2>"$d/err"
  rc=$?
  echo "$rc/$(($(wc -c <"$d/tries")))/$(cat "$d/out")/$(cat "$d/err")"
}
check "  refused twice: the third try runs the call in its own group, with its output and exit code" \
  [ "$(refused twice 2 leader 7)" = 7/3/leads/problem ]
check "    its file has the call once and no refusal" \
  [ "$(LC_ALL=C sort "$SANDBOX/limit/twice/0001.txt")" = "$(printf '$ gw2om.sh status 7\nleads\nproblem')" ]
check "  gw2om.sh's own exit code 126 is no refusal: one try" [ "$(refused own 0 leader 126)" = 126/1/leads/problem ]
check "  a gw2om.sh that isn't there: one try, exit code 127" \
  [ "$(refused missing 0 no-such-file 0)" = "127/1//$SANDBOX/bin/no-such-file: No such file or directory" ]
check "  refused every time: exit code 126 after 5 tries, the call not run, and it says so" \
  [ "$(refused always 99 leader 0)" = "126/5//pgrun: setpgid: Operation not permitted (try 5, gw2om.sh not run)" ]
check "    in the check's file too" has "$SANDBOX/limit/always/0001.txt" "^pgrun: setpgid: Operation not permitted"
