#!/bin/bash
# The bundle version (CFBundleVersion, sparkle:version: what Sparkle compares) of a GW2 on Mac 0.1.x
# version (CFBundleShortVersionString, what players see). Sourced by build.sh, scripts/release.sh and
# scripts/test-sandbox.sh. Runs under macOS's /bin/bash 3.2.
#
# From 0.1.5 on, 0.1.Z has the bundle version 0.2.Z: above 0.2.4, the last 0.2.x, so Sparkle offers
# 0.1.x to a 0.2.4 on macOS 26, and below 0.3.0, so 0.3.0 is an update for every 0.1.x on macOS 27
# (docs/adr/0048).
BUNDLE_ABOVE=0.2.4
BUNDLE_BELOW=0.3.0

# bundle_version <version>: X.Y.Z[.W] is itself before 0.1.5, and 0.1.Z[.W] is 0.2.Z[.W] from there.
# A development build X.Y.Z-dev.N sorts above the release before X.Y.Z and below X.Y.Z itself:
# 0.1.5-dev.N -> 0.2.4.(1000+N), 0.2.0-dev.N -> 0.1.9999.(1000+N).
bundle_version() {
  local v=$1 core n="" x y z w
  core=${v%%-*}
  case "$v" in
    *-dev.*) n=${v##*-dev.}
      case "$n" in ''|*[!0-9]*) echo "Unsupported version $v" >&2; return 1 ;; esac ;;
    *-*) echo "Unsupported version $v (X.Y.Z or X.Y.Z-dev.N)" >&2; return 1 ;;
  esac
  IFS=. read -r x y z w <<<"$core"
  case "$core" in *[!0-9.]*|*..*|.*|*.|*.*.*.*.*) z="" ;; esac
  if [ -z "$z" ] || { [ -n "$n" ] && [ -n "$w" ]; }; then echo "Unsupported version $v" >&2; return 1; fi
  if [ "$x.$y" = 0.1 ] && [ "$z" -ge 5 ]; then y=2; fi
  if [ -z "$n" ]; then echo "$x.$y.$z${w:+.$w}"
  elif [ "$z" -gt 0 ]; then echo "$x.$y.$((z - 1)).$((1000 + n))"
  elif [ "$y" -gt 0 ]; then echo "$x.$((y - 1)).9999.$((1000 + n))"
  else echo "$((x - 1)).9999.9999.$((1000 + n))"; fi
}

# version_above <a> <b>: a sorts above b, part by part as numbers (a missing part is 0)
version_above() {
  local i a b
  IFS=. read -r -a a <<<"$1"
  IFS=. read -r -a b <<<"$2"
  for i in 0 1 2 3; do
    [ "${a[i]:-0}" -eq "${b[i]:-0}" ] || { [ "${a[i]:-0}" -gt "${b[i]:-0}" ]; return; }
  done
  return 1
}

# check_bundle_version <version> <bundle version>: whether an app with these two may go into the
# feed; says why not
check_bundle_version() {
  local want
  want=$(bundle_version "$1") || return 1
  if [ "$2" != "$want" ]; then
    echo "GW2 on Mac $1 needs CFBundleVersion $want, and the app has $2: build it again" >&2; return 1
  fi
  if [ "${1#0.1.}" = "$1" ] || ! version_above "$2" "$BUNDLE_ABOVE" || ! version_above "$BUNDLE_BELOW" "$2"; then
    echo "GW2 on Mac $1 (CFBundleVersion $2) can't go into this feed: it takes 0.1.5 and later 0.1.x, with a CFBundleVersion above $BUNDLE_ABOVE and below $BUNDLE_BELOW (docs/adr/0048)" >&2; return 1
  fi
}
