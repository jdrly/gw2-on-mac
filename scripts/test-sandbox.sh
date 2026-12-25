#!/bin/bash
# End-to-end test of the backend (Resources/gw2om.sh of a built app) in a sandbox, without the real
# Wine and without touching anything outside the sandbox: GW2_ON_MAC_ROOT puts every path the app
# uses under $SANDBOX, and the engine is a stand-in archive whose bin/wine only pretends (it makes
# a bottle's files for wineboot, "installs" Steam for SteamSetup.exe /S and logs every start with
# its environment). Steam's and ArenaNet's downloads of the game are played by this script
# (Steam's appmanifest, the game folder). Processes for the busy checks are copies of /bin/sleep
# at the engine's paths. The ArenaNet installer is a clone of a file signed by ArenaNet (by
# default the game's own Gw2-64.exe from my development workspace's bottle, only read; without
# one, those checks are skipped).
#
#   scripts/test-sandbox.sh [--group <group> | --slice <area>[,<area>...]] [path/to/the app]
#   scripts/test-sandbox.sh --areas      the areas, each with its group
#
# The checks are in scripts/sandbox/: lib.sh has what every run needs, and each <area>.sh one area's
# checks (docs/adr/0047).
#   --group  all (the default), settings, sessions, addons, rest or move: that group's areas, one
#            after another in one sandbox, each going on from what the one before it left. The five
#            together are the whole suite. The Checks workflow runs them as five jobs. A check that
#            reads which switches a component names goes into settings or rest: a dev build on a
#            commit Checks has passed runs only those two (docs/adr/0022). GROUP=<group> in the
#            environment does the same.
#   --slice  one area alone, in a sandbox and on an install of its own (its fixture, below), for a
#            change that reaches only that area. Several run one after another, each as a run of its
#            own. core-smoke is one more: a dry run, an install through Steam and a Play. A slice is
#            never a pass of its group.
#
# Env: SANDBOX (default work/app-sandbox/test in this repository, or slice-<area> there for a slice;
#      removed first), KEEP=1 (leave it for a look), SIGNED_PE (an x86_64 PE signed by ArenaNet;
#      default the game's Gw2-64.exe in $GW2_ON_MAC_WORKSPACE/work/bottles, the workspace defaulting
#      to ../gw2-on-mac)
#      CALL_LIMIT (default 120: the seconds one gw2om.sh call may take before its check fails; the
#      slowest check of a passing run took about 40 s)
# Runs under macOS's /bin/bash 3.2.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

# The areas in the order a whole run has them. A group's areas keep this order too, since each goes
# on from the one before it
AREAS="limit install settings uiscale arcdps rules play logs steam watch stages repair loader reshade addons presets blishhud mullion uninstall arenanet import move dev-switches"
group_of() { # <area>
  case "$1" in
    install|settings|uiscale|arcdps|rules|play|logs|loader) echo settings ;;
    steam|watch|stages|repair) echo sessions ;;
    reshade|addons|presets|blishhud|mullion|uninstall|arenanet) echo addons ;;
    limit|import|dev-switches) echo rest ;;
    move) echo move ;;
    *) return 1 ;;
  esac
}
# fixture_of <area>: what it starts from in a slice (lib.sh's fixture_<name>)
fixture_of() {
  case "$1" in
    limit|install|arenanet|import|move|dev-switches) echo none ;;
    settings) echo steam ;;
    uiscale|arcdps) echo settings ;;
    play|logs|uninstall) echo "$1" ;;
    watch|stages|repair) echo sessions ;;
    *) echo install ;;
  esac
}
die() { echo "$*" >&2; exit 1; }

GROUP="${GROUP:-all}" SLICES="" APP_ARG=""
while [ $# -gt 0 ]; do
  case "$1" in
    --group) [ $# -ge 2 ] || die "--group needs a group"; GROUP=$2; shift 2 ;;
    --slice) [ $# -ge 2 ] && [ -n "$2" ] || die "--slice needs an area"; SLICES=$2; shift 2 ;;
    --areas) for a in $AREAS; do echo "$a $(group_of "$a")"; done; exit 0 ;;
    -*) die "Unknown option $1" ;;
    *) [ -z "$APP_ARG" ] || die "One app at a time"; APP_ARG=$1; shift ;;
  esac
done

if [ -n "$SLICES" ]; then
  for a in $(echo "$SLICES" | tr ',' ' '); do
    [ "$a" = core-smoke ] || group_of "$a" >/dev/null || die "No area $a (scripts/test-sandbox.sh --areas)"
  done
  case "$SLICES" in *,*)
    # Several: each a run of its own, so none starts from what another left
    rc=0
    for a in $(echo "$SLICES" | tr ',' ' '); do
      echo "=== Slice $a"
      SANDBOX="${SANDBOX:+$SANDBOX-$a}" /bin/bash scripts/test-sandbox.sh --slice "$a" ${APP_ARG:+"$APP_ARG"} || rc=1
    done
    exit $rc ;;
  esac
  RUN="slice $SLICES"
  SANDBOX="${SANDBOX:-$PWD/work/app-sandbox/slice-$SLICES}"
else
  case "$GROUP" in all|settings|sessions|addons|rest|move) ;; *) die "GROUP must be all, settings, sessions, addons, rest or move" ;; esac
  RUN="group $GROUP"
fi

# shellcheck source=scripts/sandbox/lib.sh
. scripts/sandbox/lib.sh

# start_from <fixture>: an install of its own for an area whose areas before it didn't run
start_from() {
  [ "$1" != none ] || return 0
  "fixture_$1" && return
  bad "the fixture's install (fixture_$1), which the rest of this run needs"
  finish
  exit 1
}
if [ "$SLICES" = core-smoke ]; then
  . scripts/sandbox/install.sh
  { left_settings && left_later && left_local; } || bad "the fixture's settings, which the Play below needs"
  . scripts/sandbox/play.sh
elif [ -n "$SLICES" ]; then
  start_from "$(fixture_of "$SLICES")"
  # shellcheck source=/dev/null
  . "scripts/sandbox/$SLICES.sh"
else
  for area in $AREAS; do
    [ "$GROUP" = all ] || [ "$GROUP" = "$(group_of "$area")" ] || continue
    # (alone, the groups sessions and addons start from an install of their own)
    case "$GROUP $area" in "sessions steam"|"addons reshade") start_from install ;; esac
    # shellcheck source=/dev/null
    . "scripts/sandbox/$area.sh"
  done
fi

# (a call after the last check that ran out of its limit)
[ ! -e "$CHECKS/timeout.new" ] || bad "after the last check"
finish
