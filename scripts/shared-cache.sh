# shellcheck shell=bash
# The shared host cache's lock and verified downloads, for build.sh, scripts/onmac-kit.sh,
# scripts/stage-components.sh and scripts/release.sh. The script that sources this sets ROOT (this
# checkout) and CACHE (the shared cache).

# acquire_lock <lockdir>: atomic mkdir lock with serialized stale-owner reclaim
acquire_lock() {
  local lock=$1 waited=0 pid dead_pid="" dead_seen=0 empty_seen=0 cur_pid
  mkdir -p "$(dirname "$lock")" || return 1
  while ! mkdir "$lock" 2>/dev/null; do
    pid="$(cat "$lock/pid" 2>/dev/null || true)"
    case "$pid" in ''|*[!0-9]*) pid="" ;; esac
    if [ -n "$pid" ]; then
      empty_seen=0
      if ! kill -0 "$pid" 2>/dev/null; then
        if [ "$pid" = "$dead_pid" ]; then dead_seen=$((dead_seen + 1)); else dead_pid="$pid" dead_seen=1; fi
        if [ "$dead_seen" -ge 4 ] && mkdir "$lock.reclaim" 2>/dev/null; then
          cur_pid="$(cat "$lock/pid" 2>/dev/null || true)"
          case "$cur_pid" in ''|*[!0-9]*) cur_pid="" ;; esac
          if [ "$cur_pid" = "$dead_pid" ] && ! kill -0 "$cur_pid" 2>/dev/null; then
            if rm -rf "$lock" && mkdir "$lock" && printf '%s\n' "$$" >"$lock/pid"; then
              rm -rf "$lock.reclaim"
              return 0
            fi
            rm -rf "$lock.reclaim"
            return 1
          fi
          rm -rf "$lock.reclaim"
          dead_pid="" dead_seen=0
          continue
        fi
      else
        dead_pid="" dead_seen=0
      fi
    else
      dead_pid="" dead_seen=0
      empty_seen=$((empty_seen + 1))
      if [ "$empty_seen" -ge 10 ] && mkdir "$lock.reclaim" 2>/dev/null; then
        cur_pid="$(cat "$lock/pid" 2>/dev/null || true)"
        case "$cur_pid" in ''|*[!0-9]*) cur_pid="" ;; esac
        if [ -z "$cur_pid" ]; then
          if rm -rf "$lock" && mkdir "$lock" && printf '%s\n' "$$" >"$lock/pid"; then
            rm -rf "$lock.reclaim"
            return 0
          fi
          rm -rf "$lock.reclaim"
          return 1
        fi
        rm -rf "$lock.reclaim"
        empty_seen=0
        continue
      fi
    fi
    waited=$((waited + 1))
    if [ "$waited" -ge 600 ]; then
      echo "Timed out waiting for cache lock $lock" >&2
      return 1
    fi
    sleep 0.5
  done
  printf '%s\n' "$$" >"$lock/pid"
}

fetch() { # url sha256 -> prints path of the verified download (from the cache of a SWTOR on Mac
  # checkout next to this one, ../swtor-on-mac, if it has it)
  local url=$1 sha=$2 name dir file sibling
  name="$(basename "$url")"
  dir="$CACHE/downloads/$sha"
  file="$dir/$name"
  sibling="$ROOT/../swtor-on-mac/.cache/$sha/$name"
  if [ ! -f "$file" ]; then
    (
      set -e
      lock="$file.lock"
      tmp=""
      have_lock=""
      cleanup() { [ -z "$tmp" ] || rm -rf "$tmp"; tmp=""; [ -z "$have_lock" ] || { have_lock=""; rm -rf "$lock"; }; }
      trap cleanup EXIT
      trap 'cleanup; exit 130' INT
      trap 'cleanup; exit 143' TERM
      acquire_lock "$lock" || exit 1
      have_lock=1
      if [ ! -f "$file" ]; then
        tmp="$(mktemp -d "$dir/.tmp.XXXXXX")" || exit 1
        if [ -f "$sibling" ] && echo "$sha  $sibling" | shasum -a 256 -c --quiet >/dev/null 2>&1; then
          cp "$sibling" "$tmp/$name" || exit 1
        else
          echo "Downloading $url" >&2
          curl -fL --retry 3 --progress-bar -o "$tmp/$name" "$url" || exit 1
        fi
        echo "$sha  $tmp/$name" | shasum -a 256 -c --quiet >&2 || exit 1
        mv -f "$tmp/$name" "$file" || exit 1
      fi
    ) || return 1
  fi
  echo "$sha  $file" | shasum -a 256 -c --quiet >&2 || return 1
  echo "$file"
}
