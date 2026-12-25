#!/bin/bash
# GW2 on Mac: the install, status, play and settings logic behind the app's window. Unlike SWTOR
# on Mac it changes no existing install: it creates its own Wine engine and bottle, puts GW2 on
# Mac's graphics (DXMT) and Wine pieces into them, and installs the game through Steam or
# ArenaNet's own installer.
#
#   gw2om.sh status            KEY=VALUE lines describing this Mac (what the window shows)
#   gw2om.sh install steam     phases 1-4: engine, bottle, Steam from Valve, then Steam starts
#                              with Guild Wars 2's install page; the window follows the download
#                              (status: stage=waiting_game) and runs finish once it is complete
#   gw2om.sh install arenanet <Gw2Setup-64.exe>
#                              the same with ArenaNet's installer (checked first, check-setup)
#   gw2om.sh install import <game folder> [--no-settings]
#                              uses game files the Mac already has (another Wine app's Guild Wars
#                              2): engine, bottle (and Steam, if the folder is Steam's), then the
#                              folder cloned into the bottle (same disk) or copied, the game's
#                              settings with it, and the finishing touches; the source is only read
#   gw2om.sh install move-back GW2 on Mac 0.2's install (its own folder, GW2 on Mac arm64) into this
#                              app: engine, a new bottle or the one 0.1.x left at its move to 0.2,
#                              copies of the settings, addons and presets, then its Steam or game
#                              folder renamed over on the same disk (never copied), and once that
#                              is done 0.2's engine, bottle and caches removed (docs/adr/0049);
#                              status: move_back=yes, or blocked with move_back_why
#   gw2om.sh recover           a move back that a killed run left (move-undo) undone, or its
#                              cleanup finished; status runs it by itself
#   gw2om.sh scan              the Guild Wars 2 installs of other Wine apps on this Mac (CrossOver,
#                              Whisky, app wrappers, Heroic, GameHub, ~/.wine), one "game" line each
#   gw2om.sh check-game DIR    is DIR (or a game folder in it) a Guild Wars 2 install: its "game"
#                              line, or "@error <why>"
#   gw2om.sh finish            phase 5 once the game is there: the shader cache's folder, the
#                              interface addon (if on), the registry settings, the manifest
#   gw2om.sh stop-waiting      the window stops following the game's download (the engine and
#                              the bottle stay; Install picks up from there)
#   gw2om.sh repair            engine, graphics, Wine pieces, bottle settings and Game Mode again;
#                              keeps the game and the settings
#   gw2om.sh uninstall         removes everything this app created: the bottle (with the game in
#                              it), the engine, Game Mode, the settings, its caches (DXMT's in
#                              them); logs stay
#   gw2om.sh play              starts the game (Steam: steam.exe -applaunch 1284210, -silent once
#                              Steam remembers a login; ArenaNet: Gw2-64.exe) with the settings as
#                              its environment, and the session's watcher (watch-session)
#   gw2om.sh watch-session     follows the session Play started (the file `session`): waits for
#                              Gw2-64.exe, starts Blish HUD if it is on, waits for the game's exit,
#                              ends Blish HUD, and quits the Steam that Play started
#                              in the background (Quit Steam when the game quits); play starts it
#                              detached, one per session
#   gw2om.sh session-status [--since EPOCH]
#                              KEY=VALUE lines: how far the game's start is (stage, detail,
#                              progress, elapsed, steam, game, closing, limiter_hint...), from
#                              the session's processes, Steam's logs (their state lines only),
#                              DXMT's log and the watcher's session file; the window polls it
#   gw2om.sh show-steam        brings Steam's window up (steam.exe steam://open/main in the bottle)
#   gw2om.sh settings          KEY=VALUE lines: the settings (Settings window) and their state
#   gw2om.sh set K V           change one setting (see setting_valid)
#   gw2om.sh set arcdps on|off arcdps into the game folder (downloaded from deltaconnected.com,
#                              checked against its published md5) or out of it (only arcdps; its
#                              addons/arcdps settings stay), while no session runs; status and
#                              settings print arcdps, arcdps_state (on|off|foreign|nogame),
#                              arcdps_dll. With ReShade in, ReShade loads arcdps from
#                              addons/arcdps/chain/d3d11.dll (ADDONS_LAYOUT)
#   gw2om.sh set reshade on|off
#                              ReShade 6.8.0 into the game folder as d3d11.dll (from reshade.me's
#                              installer, pinned by sha256), with Microsoft's d3dcompiler_47.dll
#                              (the game's bin64/cef copy, else mozilla/fxc2's) and a ReShade.ini
#                              that points ReShade at the ReShade folder in the app's folder
#                              (its ini, presets, shaders, textures, screenshots; the standard
#                              effects while Shaders has no ReShade.fxh, SweetFX at the first On),
#                              or out of it (only what the app placed; the ReShade folder
#                              stays), while no session runs;
#                              remembered as reshade= in the settings, so Play, Install and Repair
#                              put missing files back; status and settings print reshade,
#                              reshade_state (on|off|foreign|blocked|nogame), reshade_version,
#                              reshade_dll, reshade_blocker, reshade_folder, addons_layout
#                              (together|exclusive, ADDONS_LAYOUT). ReShade's menu opens
#                              in the game with Home (fn + Left Arrow on a MacBook).
#   gw2om.sh set blishhud on|off
#                              Blish HUD 1.3.2 into C:\Blish HUD of the bottle (from GitHub, pinned
#                              by sha256; never the game folder) with Wine Mono 10.4.1 (from
#                              winehq.org, pinned) if the bottle has no Mono, or out of it (only what
#                              the app placed; its settings and modules in Documents stay), while no
#                              session runs. On turns Native fullscreen off, and holds it off. The
#                              session's watcher starts Blish HUD with the game and ends it after the
#                              game; status and settings print blishhud, blishhud_state
#                              (on|off|foreign|nogame), blishhud_version; settings prints
#                              nativefs_state (ok, or off:<reason> while Blish HUD is on)
#   gw2om.sh reshade import <path>...
#                              presets (.ini with a Techniques line), zips and folders into the
#                              ReShade folder, whether ReShade is on or off and while the game runs
#                              (never into the game folder): presets into Presets (one of the same
#                              name stays unless it came from a source of the same name), the
#                              contents of Shaders and Textures folders at any depth and loose .fx,
#                              .fxh and images into Shaders/<name> and Textures/<name>; nothing
#                              else. "@preset <name>" for each preset that came in, and a report
#                              as @done: what went where, the effects the presets use that aren't
#                              in Shaders, those that read the depth buffer
#   gw2om.sh reshade use <preset>
#                              that preset in Presets as ReShade's current one (PresetPath in the
#                              ReShade folder's ReShade.ini, nothing else of it), while no session
#                              runs
#   gw2om.sh check-setup FILE  is FILE ArenaNet's Gw2Setup-64.exe: a PE x86_64 executable with a
#                              valid Authenticode signature by ArenaNet, its certificate from an
#                              authority ArenaNet uses ("@done <what>")
#   gw2om.sh reset-shaders     deletes DXMT's caches (shaders, pipelines, recipes) in the app's
#                              own cache folder; never DXMT's in the per-user cache folder
#   gw2om.sh reinstall-engine  unpacks the engine again and puts GW2 on Mac's pieces back
#   gw2om.sh end-leftovers     ends leftover Wine processes of the engine (no session running)
#   gw2om.sh fetch-engine      downloads and verifies the engine into the cache
#   gw2om.sh env               the game's environment as play would set it (for Terminal)
#
# Environment:
#   GW2_ON_MAC_ROOT=/abs/dir   sandbox for tests: the app's files, logs, caches and the per-user
#                              temp folder all live under it ($ROOT/home/Library/..., $ROOT/usertmp/)
#   GW2_ON_MAC_DRY_RUN=1       print what would change and change nothing (no downloads, no Wine,
#                              no log file)
#   In a sandbox only, for scripts/test-sandbox.sh's stand-ins (never the real Wine there):
#   GW2_ON_MAC_ENGINE_URL, GW2_ON_MAC_ENGINE_SHA256, GW2_ON_MAC_ENGINE_SIZE   another engine
#                              archive (a stand-in whose bin/wine only pretends)
#   GW2_ON_MAC_ENGINE_CHECKS=0 don't check the unpacked engine's files against the real engine's
#   GW2_ON_MAC_WINEMAC_PE64_STOCK, GW2_ON_MAC_WINEMAC_PE32_STOCK   the sha256 of a stand-in
#                              engine's own winemac.drv (x86_64, i386)
#   GW2_ON_MAC_MMDEVAPI_PE64_STOCK, GW2_ON_MAC_MMDEVAPI_PE32_STOCK   the same for its mmdevapi.dll
#   GW2_ON_MAC_STEAMSETUP_URL  another SteamSetup.exe
#   GW2_ON_MAC_SIGNER          the signer check-setup accepts (default ArenaNet)
#   GW2_ON_MAC_SIGNER_CAS      the authorities it accepts (default SIGNER_CAS)
#   GW2_ON_MAC_ARCDPS_URL      another place for arcdps's d3d11.dll and d3d11.dll.md5sum (a
#                              fixture: file://...)
#   GW2_ON_MAC_RESHADE_URL, GW2_ON_MAC_RESHADE_SIZE, GW2_ON_MAC_RESHADE_SHA256,
#   GW2_ON_MAC_RESHADE_DLL_SHA256   another ReShade installer, and its ReShade64.dll's sha256
#   GW2_ON_MAC_COMPILER_URL, GW2_ON_MAC_COMPILER_SIZE, GW2_ON_MAC_COMPILER_SHA256   another
#                              d3dcompiler_47.dll to download
#   GW2_ON_MAC_RESHADE_SHADERS_URL, GW2_ON_MAC_SWEETFX_URL   other effect pack zips
#   GW2_ON_MAC_PACK_LIMIT, GW2_ON_MAC_PACK_MAX_FILES   the most bytes one effect pack (or one
#                              zip, folder or preset of reshade import) may unpack to, and the
#                              most files it may have
#   GW2_ON_MAC_BLISHHUD_URL, GW2_ON_MAC_BLISHHUD_SIZE, GW2_ON_MAC_BLISHHUD_SHA256   another Blish
#                              HUD zip
#   GW2_ON_MAC_MONO_URL, GW2_ON_MAC_MONO_SIZE, GW2_ON_MAC_MONO_SHA256   another Wine Mono installer
#   GW2_ON_MAC_ADDONS_LAYOUT   exclusive: arcdps and ReShade refuse each other (ADDONS_LAYOUT)
#   GW2_ON_MAC_OLD_COMPONENTS  a file of "<path in the engine> <sha256>" lines: stand-ins for an
#                              earlier version's engine pieces (graphics_state update)
#   GW2_ON_MAC_TEST_PAUSE, GW2_ON_MAC_TEST_PAUSE_AT   wait at a point while that file is there
#                              (test_pause: play-classified, update-<n>, locked, lock-owner-read,
#                              lock-stale-checked, arcdps-moved, back-snapshot, back-journal,
#                              back-bottle, back-cloned, back-renamed, back-touched, back-committed,
#                              back-retired, back-undo)
#   GW2_ON_MAC_BACK_FAIL=<step> install move-back fails at that step (the names above without back-)
#   GW2_ON_MAC_ROSETTA=yes|no  whether Rosetta is there
#   GW2_ON_MAC_UPDATE_FAIL_AFTER, GW2_ON_MAC_UPDATE_KILL_AFTER   an update fails (or is killed)
#                              after <n> of its files
#   GW2_ON_MAC_UPDATE_KILL_IN_BACKUP   an update is killed halfway through backing up its <n>th file
#   GW2_ON_MAC_LOCK_WAIT       how long a contender waits for the install lock's claim (5 s)
#   GW2_ON_MAC_ALLOW_WINE=1    let the real engine's Wine run in a sandbox (never in the tests)
#   GW2_ON_MAC_IMPORT_COPY=1   install import copies even on the same disk (the other-disk path), and
#                              install move-back refuses as from another disk
#   GW2_ON_MAC_FREE_KB=<n>     the free space the app's disk reports (KB)
#   GW2_ON_MAC_MACOS=<version> the macOS version status sees
#   GW2_ON_MAC_WATCH_TIMEOUT, GW2_ON_MAC_WATCH_GRACE, GW2_ON_MAC_WATCH_QUITWAIT,
#   GW2_ON_MAC_WATCH_POLL      watch-session's times in seconds (900, 30, 20, 2)
#
# Lines for the app start with "@": "@phase <n>" (the timeline: install 1 engine, 2 bottle,
# 3 Steam or ArenaNet's installer, 4 the game's download, 5 finishing touches; install import
# 1 engine, 2 bottle, then Steam's route 3 Steam, 4 the files, 5 finishing touches, or ArenaNet's
# 3 the files, 4 finishing touches; uninstall 1 stop, 2 bottle, 3 the rest), "@step <text>", "@progress <label> <bytes> <total>", "@warn <text>",
# "@notice <text>", "@error <text>", "@done <text>", "@preset <name>" (reshade import). Everything
# else is plain log text.
# Runs under macOS's /bin/bash 3.2.
set -euo pipefail
RES="$(cd "$(dirname "$0")" && pwd)"
COMP="$RES/components"
VERSION="$(sed -n 's/^version=//p' "$RES/app.properties" 2>/dev/null || true)"
VERSION="${VERSION:-dev}"
CHANNEL="$(sed -n 's/^channel=//p' "$RES/app.properties" 2>/dev/null || true)"
CHANNEL="${CHANNEL:-release}"
DXMT_VERSION="$(cat "$COMP/dxmt/VERSION" 2>/dev/null || echo unknown)"

# --- The engine: athei's build of CodeWeavers' CrossOver 26.3 (Wine 11.0, x86_64 WoW64), the
# engine of SWTOR on Mac and SWGL on Mac, downloaded at install time (never bundled). athei's
# release of it is gone, so I host the same file, byte for byte, in jdrly/wine-engine, next to
# the Wine source it was built from. Bump name, URL, size and sha256 together.
ENGINE_NAME=cx-26.3.0-8
ENGINE_TITLE="CrossOver 26.3 · Wine 11"
ENGINE_URL=https://github.com/jdrly/wine-engine/releases/download/cx-26.3.0-8/wine-cx-26.3.0-8-macos-x86_64.tar.xz
# the same file through GitHub's API (the release asset's id): the download's second way
ENGINE_API_URL=https://api.github.com/repos/jdrly/wine-engine/releases/assets/734819803
ENGINE_SIZE=234978748
ENGINE_SHA256=1976c3310a1f8be2f8e9a46fcb524f77b4316df3d281d94af2c8542bef60456d
# The engine's own files that GW2 on Mac replaces (kept next to them as <file>.stock) and its
# loader, checked after unpacking: the bundled builds are made for exactly these
ENGINE_LOADER_SHA256=2100dea802b2c560ba5d719c20ba1fcc1c8a09daf66580a4da6dd48e552d5a05
ENGINE_NTDLL_SHA256=f1ca0f092c9435299bb06f2e6e9c92b52b4b0ab5016a42c1a4ce01ccc18c9f4a
ENGINE_WINEMAC_SHA256=e0ed7ac7405c21ae5644370aec778ff333c8ef6c27e45e6dd739ee83ad422001
ENGINE_WINEMAC_PE64_SHA256=eff4337246760e5752fe4bd19d729c860e8be0763f73f8787bb6543fcee9b43d
ENGINE_WINEMAC_PE32_SHA256=2de18f69739238fa5c6e1c4e9def2c153a7d96dd8502019d39778dc47a103054
ENGINE_MMDEVAPI_PE64_SHA256=23c031fc5fafb5c20c26f42a52e5f89e02cd12e873415939b680cd251ac8473b
ENGINE_MMDEVAPI_PE32_SHA256=d1f5fcc9a8f0bcb3e2d6979aeb8eab95ba57e60ed128852e39d43e7a1a0360be
ENGINE_WIN32U_SHA256=3f58b3fdd196fc6e04211a5009fe3ab078b435e2915641d237c084f737e09837
ENGINE_WINESERVER_SHA256=c65ca777e46e2f05dedf838743aeba6bd6b7f7e7cc650f6f979fa87be1f7003e
# Valve's Steam installer, from Valve's CDN (Valve updates it in place: not pinned, its sha256
# goes to the log)
STEAM_SETUP_URL=https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe
GW2_APPID=1284210
# The authorities that issued ArenaNet's signing certificates, by their own certificate's sha256:
# "thawte SHA256 Code Signing CA" (the installer's) and "DigiCert Trusted G4 Code Signing RSA4096
# SHA384 2021 CA1" (the game's since 2024).
SIGNER_CAS="c4d18e0a58e4effd17ed77c840b613ef15f551076ea92c2b77f6609a6c2557c7 46011ede1c147eb2bc731a539b7c047b7ee93e48b9d3c3ba710ce132bbdfac6b"
# Guild Wars 2 needs about 75 GB (the window warns below that)
DISK_NEEDED=75000000000
FETCH_TRIES=3
FETCH_SECOND_TRIES=2
# watch-session: how long Guild Wars 2 may take to appear (Steam updating itself and signing in);
# the grace after it quits (its patcher or a restart starts it again) and after Steam vanishes
# before the game (Steam restarting itself after an update); how long Steam gets to quit after
# -shutdown before wineserver -k; how often it looks
WATCH_TIMEOUT=900 WATCH_GRACE=30 WATCH_QUITWAIT=20 WATCH_POLL=2

# 0.1.x is for macOS 26. From NEXT_MACOS on, status names NEXT_VERSION as next_version and the window
# sends the player there. Nothing is refused: 0.3.0's Rollback leads to 0.1.x on macOS 27 too
# (docs/adr/0048).
NEXT_MACOS=27
NEXT_VERSION=0.3.0

# --- Paths
ROOT="${GW2_ON_MAC_ROOT:-}"
DRY="${GW2_ON_MAC_DRY_RUN:-}"
if [ -n "$ROOT" ]; then
  case "$ROOT" in /*) ;; *) echo "@error GW2_ON_MAC_ROOT must be an absolute path"; exit 2 ;; esac
  if [ -d "$ROOT" ]; then ROOT="$(cd "$ROOT" && pwd -P)"; fi
  H="$ROOT/home"
  USER_TMP="$ROOT/usertmp/"
  ENGINE_URL="${GW2_ON_MAC_ENGINE_URL:-$ENGINE_URL}"
  [ -z "${GW2_ON_MAC_ENGINE_URL:-}" ] || ENGINE_API_URL=""
  ENGINE_SHA256="${GW2_ON_MAC_ENGINE_SHA256:-$ENGINE_SHA256}"
  ENGINE_SIZE="${GW2_ON_MAC_ENGINE_SIZE:-$ENGINE_SIZE}"
  ENGINE_CHECKS="${GW2_ON_MAC_ENGINE_CHECKS:-1}"
  # (a stand-in engine's own winemac.drv and mmdevapi.dll, which an earlier version left in place:
  # graphics_state)
  ENGINE_WINEMAC_PE64_SHA256="${GW2_ON_MAC_WINEMAC_PE64_STOCK:-$ENGINE_WINEMAC_PE64_SHA256}"
  ENGINE_WINEMAC_PE32_SHA256="${GW2_ON_MAC_WINEMAC_PE32_STOCK:-$ENGINE_WINEMAC_PE32_SHA256}"
  ENGINE_MMDEVAPI_PE64_SHA256="${GW2_ON_MAC_MMDEVAPI_PE64_STOCK:-$ENGINE_MMDEVAPI_PE64_SHA256}"
  ENGINE_MMDEVAPI_PE32_SHA256="${GW2_ON_MAC_MMDEVAPI_PE32_STOCK:-$ENGINE_MMDEVAPI_PE32_SHA256}"
  STEAM_SETUP_URL="${GW2_ON_MAC_STEAMSETUP_URL:-$STEAM_SETUP_URL}"
  SIGNER="${GW2_ON_MAC_SIGNER:-ArenaNet}"
  SIGNER_CAS="${GW2_ON_MAC_SIGNER_CAS:-$SIGNER_CAS}"
  SYS_APPS="$ROOT/Applications"
  IMPORT_COPY="${GW2_ON_MAC_IMPORT_COPY:-}"
  FREE_KB="${GW2_ON_MAC_FREE_KB:-}"
  MACOS="${GW2_ON_MAC_MACOS:-}"
  ROSETTA="${GW2_ON_MAC_ROSETTA:-}"
  WATCH_TIMEOUT="${GW2_ON_MAC_WATCH_TIMEOUT:-$WATCH_TIMEOUT}" WATCH_GRACE="${GW2_ON_MAC_WATCH_GRACE:-$WATCH_GRACE}"
  WATCH_QUITWAIT="${GW2_ON_MAC_WATCH_QUITWAIT:-$WATCH_QUITWAIT}" WATCH_POLL="${GW2_ON_MAC_WATCH_POLL:-$WATCH_POLL}"
else
  H="$HOME"
  USER_TMP="$(getconf DARWIN_USER_TEMP_DIR)"
  ENGINE_CHECKS=1
  SIGNER=ArenaNet
  SYS_APPS=/Applications
  IMPORT_COPY="" FREE_KB="" MACOS="" ROSETTA=""
fi
APPDIR="$H/Library/Application Support/GW2 on Mac"
LOGS="$H/Library/Logs/GW2 on Mac"
CACHE="$H/Library/Caches/GW2 on Mac"
ENG="$APPDIR/engine"                  # the unpacked engine with GW2 on Mac's pieces
BOTTLE="$APPDIR/bottle"               # the game's Wine prefix (Steam and the game live in it)
GAMEMODE_APP="$APPDIR/gamemode/GW2.app"
SETTINGS="$APPDIR/settings.conf"
STATE="$APPDIR/state"                 # route, stage (none|waiting_game|finished), game_dir,
                                      # origin (download|import)
MANIFEST="$APPDIR/install-manifest.json"
DXMT_CONF="$APPDIR/dxmt.conf"
# The last Play's session (watch-session keeps it; key=value lines, SESSION_KEYS), the requests to
# its watcher, and the lock that keeps one watcher per session (a file the watcher holds a flock on)
SESSION="$APPDIR/session"
WATCH_LOCK="$APPDIR/.session.lock"
SESSION_REQ="$APPDIR/session.req"
# DXMT's caches, in the app's own cache folder (DXMT_CACHE_DIR=$CACHE, jdrly/dxmt #134) instead of
# the per-user one ($(getconf DARWIN_USER_CACHE_DIR)dxmt/, which another DXMT setup of the game on
# this Mac may use and this app never touches): per process <exe>/ (the game's Gw2-64.exe/:
# shaders, pipeline archives, recorded pipelines)
DXMT_CACHE_ROOT="$CACHE/dxmt"
DXMT_CACHE="$DXMT_CACHE_ROOT/Gw2-64.exe"
STEAM_DIR="$BOTTLE/drive_c/Program Files (x86)/Steam"
STEAM_EXE='C:\Program Files (x86)\Steam\steam.exe'
# GW2 on Mac 0.2's install, which install move-back takes over (docs/adr/0049), in 0.2's own folders.
# Its bottle and engine are Mach9's arm64 Wine: nothing here ever starts Wine in that bottle or
# copies its registry, system files, drives, engine or caches. MOVE_UNDO is the move under way, written
# before its first change and gone once it is done or undone; MOVE_SNAP what it needs to undo it.
# BACK_RECORD: the finished move (its commit), and whether 0.2's leftovers are still to go. BACK_KEPT:
# this app's own settings, ReShade folder and profile from before the move.
ARM_LABEL="GW2 on Mac 0.2"
ARM_APPDIR="$H/Library/Application Support/GW2 on Mac arm64"
ARM_LOGS="$H/Library/Logs/GW2 on Mac arm64"
ARM_CACHE="$H/Library/Caches/GW2 on Mac arm64"
ARM_BOTTLE="$ARM_APPDIR/bottle"
ARM_STEAM="$ARM_BOTTLE/drive_c/Program Files (x86)/Steam"
MOVE_UNDO="$APPDIR/move-undo"
MOVE_SNAP="$APPDIR/move-undo.saved"
BACK_RECORD="$APPDIR/moved-from-0.2"
BACK_KEPT="$APPDIR/before-move-back"
# What uninstall removes in APPDIR (the folder itself goes too once empty)
APP_FILES="engine bottle gamemode settings.conf state install-manifest.json dxmt.conf engine.new bottle.new session session.req .session.lock reshade-compiler moved-from-0.2 before-move-back move-undo.saved"
LOGFILE=/dev/null

# --- Output and logging
log() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >>"$LOGFILE"; }
say() { echo "$*"; log "$*"; }
step() { echo "@step $*"; log "== $*"; }
phase() { echo "@phase $1"; }
warn() { echo "@warn $*"; log "WARNING: $*"; }
die() { echo "@error $*"; log "ERROR: $*"; exit 1; }
open_log() { if [ -z "$DRY" ]; then mkdir -p "$LOGS"; LOGFILE="$LOGS/install.log"; fi; }

# run <command...>: a change to the system (only printed in a dry run)
run() {
  if [ -n "$DRY" ]; then
    printf '[dry-run]'; printf ' %q' "$@"; printf '\n'
  else
    { printf '+'; printf ' %q' "$@"; printf '\n'; } >>"$LOGFILE"
    "$@"
  fi
}

# put <file> <mode>: writes stdin to <file> atomically
put() {
  if [ -n "$DRY" ]; then
    cat >/dev/null
    echo "[dry-run] write $1"
    return
  fi
  log "+ write $1"
  cat >"$1.new.$$"
  chmod "$2" "$1.new.$$"
  mv -f "$1.new.$$" "$1"
}

sha256() { shasum -a 256 "$1" | cut -d' ' -f1; }
json_get() { plutil -extract "$2" raw -o - "$1" 2>/dev/null || true; }   # <file> <keypath>
mb() { echo $((($1 + 524288) / 1048576)); }
thousands() { echo "$1" | sed -e :a -e 's/^\([0-9]\{1,\}\)\([0-9]\{3\}\)/\1,\2/;ta'; }   # 234978748 -> 234,978,748
in_list() { local w; for w in $2; do [ "$w" = "$1" ] && return 0; done; return 1; }
rosetta_ok() { if [ -n "$ROSETTA" ]; then [ "$ROSETTA" = yes ]; else /usr/bin/arch -x86_64 /usr/bin/true 2>/dev/null; fi; }
macos_version() { echo "${MACOS:-$(sw_vers -productVersion 2>/dev/null || echo unknown)}"; }
# next_macos: this Mac's macOS is one that NEXT_VERSION is for
next_macos() { local v; v=$(macos_version); [ "${v%%.*}" -ge "$NEXT_MACOS" ] 2>/dev/null; }
# free_kb: free space (KB) on the volume the app's folder is (or will be) on
free_kb() {
  local d="$APPDIR"
  if [ -n "$FREE_KB" ]; then echo "$FREE_KB"; return; fi
  while [ ! -d "$d" ] && [ "$d" != / ]; do d=$(dirname "$d"); done
  { df -k "$d" 2>/dev/null || true; } | awk 'NR == 2 { print $4 }'
}

# state <key>: a value of the state file; set_state <key> <value>
state() { sed -n "s/^$1=//p" "$STATE" 2>/dev/null | tail -1; }
set_state() {
  local k
  { for k in route stage game_dir game_exe origin; do
      if [ "$k" = "$1" ]; then echo "$k=$2"; else echo "$k=$(state "$k")"; fi
    done; } | put "$STATE" 644
}

# --- Processes
#
# Programs are told by their real executable (helpers/procpaths): Wine 11 rewrites argv[0], so ps
# shows C:\...\name.exe for its processes, while their executable is the engine's loader, a
# winetemp link to it or the Game Mode bundle's copy. Only this engine's processes count (another
# Wine, another sandbox's test or my own setup never stop this one).
winetemp_tag() {
  local l="$ENG/lib/wine/x86_64-unix/wine"
  if [ -f "$l" ]; then echo "/winetemp-$(stat -f '%i-%z' "$l")-"; fi
}
# proc_list arm: GW2 on Mac 0.2's processes instead: every executable in its folder (its engine's loader,
# which also runs the game and Steam, and its wineserver).
proc_list() {
  local helper="$RES/helpers/procpaths" e="$ENG/" g="$GAMEMODE_APP/" s="$ENG/bin/wineserver" t
  t=$(winetemp_tag)
  if [ "${1:-}" = arm ]; then e="$ARM_APPDIR/" g="$ARM_APPDIR/" s="$ARM_APPDIR/engine/bin/wineserver" t=""; fi
  { if [ -x "$helper" ]; then "$helper" 2>/dev/null | sed 's/^/P /'; fi
    ps -axww -o pid=,comm= 2>/dev/null | sed 's/^ */C /'; } |
  awk -v e="$e" -v g="$g" -v s="$s" -v t="$t" '
    $1 == "P" { x = $0; sub(/^P [0-9]+ /, "", x); real[$2] = x; next }
    { pid = $2; prog = $0; sub(/^C [0-9]+ /, "", prog)
      exe = (pid in real) ? real[pid] : prog
      sub(/\/lib\/wine\/\.\.\/\.\.\/bin\//, "/bin/", exe)
      ours = index(exe, e) == 1 || index(exe, g) == 1 || (t != "" && index(exe, t))
      if (!ours) next
      p = tolower(prog) }
    exe == s || exe ~ /\/bin\/wineserver(\.stock)?$/ { print "session", pid, prog; next }
    p ~ /[\/\\]gw2-64\.exe$/ || exe ~ /\/Gw2-64\.exe$/ { print "game", pid, prog; next }
    p ~ /[\/\\]blish hud\.exe$/ { print "blishhud", pid, prog; next }
    p ~ /[\/\\]gw2setup-64\.exe$/ { print "installer", pid, prog; next }
    p ~ /[\/\\](steam|steamwebhelper|steamservice|steamerrorreporter)\.exe$/ { print "steam", pid, prog; next }
    { print "engine", pid, prog }' || true
}
# busy_of <proc_list output>: game, steam, installer, blishhud, session (only the bottle's Wine), leftovers
# (engine processes without a wineserver), none
busy_of() {
  local k
  for k in game steam installer blishhud session; do
    if printf '%s\n' "$1" | grep -q "^$k "; then echo "$k"; return; fi
  done
  if printf '%s\n' "$1" | grep -q '^engine '; then echo leftovers; else echo none; fi
}
proc_names() {
  local l=$1; shift
  printf '%s\n' "$l" | awk -v k=" $* " 'index(k, " " $1 " ") { $1 = ""; $2 = ""; sub(/^ +/, ""); n = split($0, p, /[\/\\]/); print p[n] }' |
    sort -u | tr '\n' ',' | sed 's/,$//; s/,/, /g'
}
busy_message() {
  case "$1" in
    game) echo "Guild Wars 2 is running. Quit it first." ;;
    steam) echo "Steam is running in the game's bottle. Quit Steam first (Steam > Exit)." ;;
    installer) echo "ArenaNet's installer is running. Let it finish or quit it first." ;;
    blishhud) echo "Blish HUD is running in the game's bottle. Quit it first (the menu of its icon)." ;;
    session) echo "The game's Wine is still running ($(proc_names "$2" session engine)). It ends by itself a few seconds after Steam and the game have quit; try again then." ;;
  esac
}
session_running() { case "$(busy_of "$(proc_list)")" in game|steam|installer|blishhud|session) return 0 ;; esac; return 1; }

# Ends leftover processes of the engine: only when no wineserver of it runs, so they can't belong
# to a session
end_leftovers() {
  local l pids names
  l=$(proc_list)
  [ "$(busy_of "$l")" = leftovers ] || return 0
  pids=$(printf '%s\n' "$l" | awk '$1 == "engine" { print $2 }' | tr '\n' ' ')
  names=$(proc_names "$l" engine)
  if [ -n "$DRY" ]; then echo "[dry-run] end leftover Wine processes: $names (${pids% })"; return 0; fi
  # shellcheck disable=SC2086
  kill -9 $pids 2>/dev/null || true
  say "Ended leftover Wine processes (no Wine session was running): $names (pids ${pids% })"
}

check_not_running() {
  local l b
  end_leftovers
  l=$(proc_list)
  b=$(busy_of "$l")
  case "$b" in game|steam|installer|blishhud|session) die "$(busy_message "$b" "$l")" ;; esac
}

# --- Downloads

is_xz() { [ "$(head -c 6 "$1" 2>/dev/null | od -An -tx1 | tr -d ' \n')" = fd377a585a00 ]; }

# fetch_source <url> <tries> [<header>]: attempts at <url> into $f.part (fetch's locals f, sha,
# size, label, dir); sets OUT: ok, empty, page, notfile, stopped, wrong (as SWTOR on Mac's)
fetch_source() {
  local url=$1 tries=$2 hdr=${3:-} try pid http info="$dir/.curl-info" h=()
  [ -z "$hdr" ] || h=(-H "$hdr")
  CURL_RC=0 GOT=0 START="" ACTUAL=""
  for try in $(seq 1 "$tries"); do
    if [ -f "$f.part" ]; then
      GOT=$(stat -f %z "$f.part")
      if [ "$GOT" -gt "$size" ] || ! is_xz "$f.part"; then
        log "attempt $try: the partial download ($GOT bytes) is not the start of the file; starting over"
        rm -f "$f.part"
      elif [ "$GOT" -eq "$size" ]; then
        break
      else
        log "attempt $try: resuming at $GOT of $size bytes"
      fi
    fi
    CURL_RC=0
    curl -fsSL --connect-timeout 20 --speed-limit 10240 --speed-time 60 -C - ${h[@]+"${h[@]}"} \
      -w '%{http_code}' -o "$f.part" "$url" >"$info" 2>>"$LOGFILE" &
    pid=$!
    FETCH_PID=$pid
    while kill -0 "$pid" 2>/dev/null; do
      echo "@progress $label $(stat -f %z "$f.part" 2>/dev/null || echo 0) $size"
      sleep 1
    done
    wait "$pid" || CURL_RC=$?
    FETCH_PID=
    GOT=$(stat -f %z "$f.part" 2>/dev/null || echo 0)
    http=$(cat "$info" 2>/dev/null || true)
    log "attempt $try: curl status $CURL_RC, HTTP ${http:-none}, $GOT of $size bytes"
    case "$CURL_RC" in
      23) rm -f "$f.part" "$info"; die "Not enough free disk space for the $label download ($(mb "$size") MB). Free some space and try again." ;;
      33) log "attempt $try: the server can't resume; starting over"; rm -f "$f.part"; GOT=0; continue ;;
    esac
    if [ ! -s "$f.part" ]; then
      case "$http" in 4??) break ;; esac
    else
      [ "$GOT" -lt "$size" ] && is_xz "$f.part" || break
    fi
    [ "$try" -eq "$tries" ] || sleep 2
  done
  rm -f "$info"
  if [ ! -s "$f.part" ]; then
    rm -f "$f.part"; OUT=empty
  elif ! is_xz "$f.part"; then
    START=$(head -c 200 "$f.part" | LC_ALL=C tr -c '[:print:]' ' ' | tr -s ' ')
    log "not the file: $GOT bytes starting with: $START"
    rm -f "$f.part"
    case "$START" in *[Hh][Tt][Mm][Ll]*|*'<?xml'*) OUT=page ;; *) OUT=notfile ;; esac
  elif [ "$GOT" -lt "$size" ]; then
    OUT=stopped
  else
    ACTUAL=$(sha256 "$f.part")
    if [ "$GOT" -eq "$size" ] && [ "$ACTUAL" = "$sha" ]; then
      OUT=ok
    else
      log "not the expected file: $GOT bytes (expected $size), sha256 $ACTUAL (expected $sha)"
      rm -f "$f.part"; OUT=wrong
    fi
  fi
}

# fetch <url> <sha256> <size> <label> [<second url>]: the verified download in $CACHE/downloads
# (FETCHED), resumed and retried; a second address of the same file if the first fails
fetch() {
  local url=$1 sha=$2 size=$3 label=$4 second=${5:-} dir="$CACHE/downloads" f manual have=""
  f="$dir/$(basename "$url")"
  FETCHED=$f
  [ ! -f "$f" ] || have=$(sha256 "$f")
  if [ "$have" = "$sha" ]; then
    say "$label: using the verified download in the cache"
    return
  fi
  if [ -n "$DRY" ]; then
    echo "[dry-run] download $url ($size bytes, sha256 $sha) to $f"
    return
  fi
  mkdir -p "$dir"
  # A file that isn't the one expected, often one the player put here by hand: moved aside under
  # .wrong (replacing an earlier one) instead of deleted, and named in the window
  if [ -n "$have" ]; then
    log "$f in the cache is not the expected file ($(stat -f %z "$f") bytes, sha256 $have); moved to $f.wrong"
    warn "$(basename "$f") in $dir is not the $label. It has $(thousands "$(stat -f %z "$f")") bytes and a sha256 starting ${have:0:12}, the $label has $(thousands "$size") bytes and a sha256 starting ${sha:0:12}. GW2 on Mac renamed your file to $(basename "$f").wrong and downloads the $label itself."
    mv -f "$f" "$f.wrong"
  fi
  say "Downloading $label from $url"
  fetch_source "$url" "$FETCH_TRIES"
  if [ "$OUT" != ok ] && [ -n "$second" ]; then
    say "The download from $url did not bring the file ($OUT); trying GitHub's other address for it, $second"
    fetch_source "$second" "$FETCH_SECOND_TRIES" "Accept: application/octet-stream"
  fi
  echo "@progress $label $GOT $size"
  manual="Or download $url in your browser, put the file into $dir and click Install again. It must be that exact file: $(thousands "$size") bytes, with the sha256 $sha."
  case "$OUT" in
    ok) mv -f "$f.part" "$f"; log "verified $f (sha256 $sha)"; return ;;
    empty) die "The download of the $label failed (curl status $CURL_RC). Check your internet connection and try again. $manual" ;;
    page) die "The download of the $label brought a web page instead of the file. A captive portal (hotel or public Wi-Fi), a proxy, a VPN or a content filter is in the way: log in to the network or turn it off, then try again. $manual" ;;
    notfile) die "The download of the $label brought something else than the file ($(mb "$GOT") MB, not an archive). A proxy, VPN or content filter may be in the way. Try again. $manual" ;;
    stopped) die "The download of the $label stopped at $(mb "$GOT") of $(mb "$size") MB (curl status $CURL_RC). Check your internet connection and click Install again: it continues where it stopped. $manual" ;;
    wrong) die "The download of the $label is not the expected file: got $(mb "$GOT") MB of $(mb "$size") MB, sha256 ${ACTUAL:0:12}… (expected ${sha:0:12}…). Something on the way changes it (a proxy, VPN, antivirus or content filter). $manual" ;;
  esac
}

# download <url> <file> <label> [<most bytes>]: a file with progress, unpinned (SteamSetup.exe) or
# checked by the caller
download() {
  local url=$1 out=$2 label=$3 max=${4:-} total pid rc=0
  if [ -n "$DRY" ]; then echo "[dry-run] download $url to $out"; return; fi
  mkdir -p "$(dirname "$out")"
  # (its size for the progress, if the server says; unknown is fine)
  total=$( { curl -fsIL --connect-timeout 20 "$url" 2>/dev/null || true; } | tr -d '\r' | awk 'tolower($1) == "content-length:" { n = $2 } END { print n + 0 }')
  rm -f "$out.part"
  curl -fsSL --connect-timeout 20 --retry 2 ${max:+--max-filesize "$max"} -o "$out.part" "$url" 2>>"$LOGFILE" &
  pid=$!
  FETCH_PID=$pid
  while kill -0 "$pid" 2>/dev/null; do
    echo "@progress $label $(stat -f %z "$out.part" 2>/dev/null || echo 0) $total"
    sleep 1
  done
  wait "$pid" || rc=$?
  FETCH_PID=
  # (63: larger than the most it may be)
  [ "$rc" != 63 ] || { rm -f "$out.part"; die "The download of $label is not the file GW2 on Mac expects: it is larger than that file. Something on the way changes it (a proxy, VPN, antivirus or content filter). Try again."; }
  [ "$rc" -eq 0 ] && [ -s "$out.part" ] || { rm -f "$out.part"; die "The download of $label from $url failed (curl status $rc). Check your internet connection and try again."; }
  echo "@progress $label $(stat -f %z "$out.part") $(stat -f %z "$out.part")"
  mv -f "$out.part" "$out"
  log "downloaded $url: $(stat -f %z "$out") bytes, sha256 $(sha256 "$out")"
}

# --- Wine

# The real engine's Wine never runs in a sandbox (a stand-in engine's does, for the tests)
wine_allowed() {
  [ -z "$ROOT" ] || [ "$ENGINE_CHECKS" = 0 ] || [ "${GW2_ON_MAC_ALLOW_WINE:-}" = 1 ] ||
    die "Refusing to run the real Wine engine in a sandbox (GW2_ON_MAC_ROOT): use a stand-in engine or GW2_ON_MAC_DRY_RUN=1."
}

# Every process of the bottle gets DXMT for Direct3D 11 (the engine's compatdb picks the tree),
# Steam's windows and the game launcher's CefHost.exe included. The engine's own rules turn Wine Mono
# off for every program (mscoree=); Blish HUD.exe, a .NET program, gets it back
COMPATDB='v=5
name=gw2-on-mac;exe=*;dxgi=dxmt
name=gw2-launcher;exe=CefHost.exe;dxgi=dxmt
name=blish-hud;exe=Blish HUD.exe;dxgi=dxmt;dll_overrides=mscoree=b'

# wine_do <args...>: Wine in the bottle for the install's own steps (output to the log)
wine_do() {
  if [ -n "$DRY" ]; then echo "[dry-run] wine $*"; return; fi
  wine_allowed
  log "+ wine $*"
  env -u WINELOADER -u WINESERVER -u WINEDLLPATH -u DYLD_FALLBACK_LIBRARY_PATH \
    WINEPREFIX="$BOTTLE" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d" \
    WINE_COMPATDB="$COMPATDB" WINEMSYNC=1 ROSETTA_X87_PATH="" \
    "$ENG/bin/wine" "$@" </dev/null >>"$LOGFILE" 2>&1 7>&- 8>&-   # (no session's lock for Wine to keep)
}

# End the bottle's Wine session and make sure nothing of it stays running
stop_wine() {
  [ -n "$DRY" ] && { echo "[dry-run] wineserver -k"; return; }
  [ -x "$ENG/bin/wineserver" ] || return 0
  WINEPREFIX="$BOTTLE" "$ENG/bin/wineserver" -k >>"$LOGFILE" 2>&1 || true
  WINEPREFIX="$BOTTLE" "$ENG/bin/wineserver" -w >>"$LOGFILE" 2>&1 || true
  local left
  for _ in 1 2 3 4 5; do
    left=$(proc_list | awk '$1 != "" { print $2 }')
    [ -z "$left" ] && return 0
    sleep 1
  done
  warn "Ending leftover Wine processes: $(echo "$left" | tr '\n' ' ')"
  echo "$left" | xargs kill -9 2>/dev/null || true
}

# wait_wine: the session's processes have ended (wineserver -w)
wait_wine() {
  [ -n "$DRY" ] && { echo "[dry-run] wineserver -w"; return; }
  WINEPREFIX="$BOTTLE" "$ENG/bin/wineserver" -w >>"$LOGFILE" 2>&1 || true
}

# set_reg <key> <name> <value> / del_reg <key> <name>: a REG_SZ value in HKCU, written straight
# into the bottle's user.reg (Wine reads it when its wineserver starts: only while no session
# runs). <key> as in user.reg's section headers, with doubled backslashes.
set_reg() {
  local reg="$BOTTLE/user.reg"
  if [ -n "$DRY" ]; then echo "[dry-run] $2=$3 under $1 in $reg"; return; fi
  [ -f "$reg" ] || die "The game's bottle is incomplete ($reg is missing). Click Repair."
  log "+ $2=$3 under $1 in $reg"
  K="[$1]" N="\"$2\"=" V="$3" T="$(date +%s)" awk '
    BEGIN { k = ENVIRON["K"]; n = ENVIRON["N"]; line = n "\"" ENVIRON["V"] "\"" }
    index($0, "[") == 1 {
      if (pending) { print line; pending = 0 }
      insec = (substr($0, 1, length(k)) == k && substr($0, length(k) + 1, 1) == " ")
      if (insec) { found = 1; pending = 1 }
      print; next
    }
    insec && index($0, n) == 1 { next }
    pending && index($0, "#time=") == 1 { print; next }
    pending { print line; pending = 0 }
    { print }
    END {
      if (pending) print line
      if (!found) { print ""; print k " " ENVIRON["T"]; print line }
    }' "$reg" >"$reg.new.$$"
  mv -f "$reg.new.$$" "$reg"
}
del_reg() {
  local reg="$BOTTLE/user.reg"
  if [ -n "$DRY" ]; then echo "[dry-run] delete $2 under $1 in $reg"; return; fi
  [ -f "$reg" ] || return 0
  log "+ delete $2 under $1 in $reg"
  K="[$1]" N="\"$2\"=" awk '
    BEGIN { k = ENVIRON["K"]; n = ENVIRON["N"] }
    index($0, "[") == 1 { insec = (substr($0, 1, length(k)) == k && substr($0, length(k) + 1, 1) == " ") }
    insec && index($0, n) == 1 { next }
    { print }' "$reg" >"$reg.new.$$"
  mv -f "$reg.new.$$" "$reg"
}
# get_reg <key> <name>: its value, if set
get_reg() {
  K="[$1]" N="\"$2\"=\"" awk '
    BEGIN { k = ENVIRON["K"]; n = ENVIRON["N"] }
    index($0, "[") == 1 { insec = (substr($0, 1, length(k)) == k && substr($0, length(k) + 1, 1) == " ") }
    insec && index($0, n) == 1 { v = substr($0, length(n) + 1); sub(/"$/, "", v); print v }' "$BOTTLE/user.reg" 2>/dev/null || true
}
REG_MAC='Software\\Wine\\Mac Driver'
REG_GW2_DLLS='Software\\Wine\\AppDefaults\\Gw2-64.exe\\DllOverrides'
REG_RUNDLL_DLLS='Software\\Wine\\AppDefaults\\rundll32.exe\\DllOverrides'
# the Mac driver's options for Gw2-64.exe only (the game and its launcher; Steam's processes keep
# Wine's behaviour)
REG_GW2_MAC='Software\\Wine\\AppDefaults\\Gw2-64.exe\\Mac Driver'
REG_BLISH_MAC='Software\\Wine\\AppDefaults\\Blish HUD.exe\\Mac Driver'

# registry_lock: the session's lock (WATCH_LOCK, see watch-session) on fd 8, without waiting. A
# Play takes it before it starts Wine and its watcher holds it for the whole session, so while the
# registry writes hold it no session can start (that Play waits for it, see join_session); fails
# if a Play or a session holds it, or without the lock's helper (a Play then starts the game
# unlocked, so the writes wait for it to be back). registry_unlock releases it (and so does the
# process's exit).
registry_lock() {
  [ -z "$DRY" ] || return 0
  # (a Play that holds the session's lock already, on fd 9: SESSION_LOCKED)
  [ -z "${SESSION_LOCKED:-}" ] || return 0
  [ -x "$LOCKER" ] || { warn "GW2 on Mac's session helper is missing ($LOCKER): registry settings wait for it. Reinstall GW2 on Mac."; return 1; }
  [ ! -d "$WATCH_LOCK" ] || rm -rf "$WATCH_LOCK"
  exec 8>>"$WATCH_LOCK"
  "$LOCKER" take 8 2>/dev/null && return 0
  exec 8>&-
  return 1
}
registry_unlock() { [ -z "$DRY" ] && [ -z "${SESSION_LOCKED:-}" ] || return 0; exec 8>&-; }

# The bottle's registry settings from settings.conf (Retina mode; for Gw2-64.exe only, the
# d3d11/dxgi addon order, the addon's version.dll override, raw mouse-look and its speed, native
# fullscreen; the d3d11/dxgi order for rundll32.exe while an addon is in the game folder): only
# while no session runs or starts (Wine reads user.reg when its wineserver starts and writes it
# back), else at the next game start that finds none (play). apply_registry nativefs: that
# setting's NativeFullscreen only, under the same conditions (set nativefs: nothing else changes)
apply_registry() {
  [ -f "$BOTTLE/user.reg" ] || [ -n "$DRY" ] || return 0
  if ! registry_lock; then
    log "registry settings wait for the next start without a running session (its lock is held, or its helper missing)"
    return 0
  fi
  if session_running; then
    registry_unlock
    log "registry settings wait for the next start without a running session"
    return 0
  fi
  set_reg "$REG_GW2_MAC" NativeFullscreen "$([ "$(setting nativefs)" = on ] && echo y || echo n)"
  if [ "${1:-}" = nativefs ]; then registry_unlock; return 0; fi
  set_reg "$REG_MAC" RetinaMode "$([ "$(setting retina)" = on ] && echo y || echo n)"
  # Addons that install as d3d11.dll (or dxgi.dll) next to Gw2-64.exe, like arcdps and Nexus,
  # load first, then load the system32 d3d11.dll: Wine's built-in, which the compatdb points at
  # GW2 on Mac's DXMT. Without a native-first order Wine skips them. With no such file the game
  # gets the built-in as before. Gw2-64.exe only: Steam and the launcher keep the default order.
  set_reg "$REG_GW2_DLLS" d3d11 native,builtin
  set_reg "$REG_GW2_DLLS" dxgi native,builtin
  set_reg "$REG_GW2_MAC" RawMouseWhenCursorHidden "$([ "$(setting rawmouse)" = on ] && echo y || echo n)"
  set_reg "$REG_GW2_MAC" RawMouseGameControllerScale "$(setting mousespeed)"
  # (Blish HUD's overlay stays above the game's window, which is the active one: docs/adr/0053)
  set_reg "$REG_BLISH_MAC" WindowsFloatWhenInactive all
  if [ "$(setting uiscale)" = on ] && [ "$(uiscale_state)" = on ]; then
    set_reg "$REG_GW2_DLLS" version native,builtin
  else
    del_reg "$REG_GW2_DLLS" version
  fi
  # ReShade (the app's or another) loads d3dcompiler_47.dll by name: Microsoft's next to Gw2-64.exe
  # first, since Wine's own can't compile ReShade's effects
  reshade_state
  case "$RSH" in
    on|foreign) set_reg "$REG_GW2_DLLS" d3dcompiler_47 native,builtin ;;
    *) del_reg "$REG_GW2_DLLS" d3dcompiler_47 ;;
  esac
  # arcdps does part of its work in rundll32 with its own DLL: its crash window
  # (c_exceptionerrormsg, #155) and very likely its update (c_closeandupdate). For a DLL at an
  # explicit path Wine's default order asks the file's version block, arcdps's names no company,
  # and rundll32 loads Wine's own d3d11 in place of the file, without that entry point. So while
  # an addon's d3d11.dll or dxgi.dll is in (arcdps, also as ARC_CHAIN, a ReShade, Nexus...),
  # rundll32 gets the game's native-first order too (#209)
  arcdps_state
  case "$ARC $RSH" in
    on\ *|foreign\ *|*\ on|*\ foreign)
      set_reg "$REG_RUNDLL_DLLS" d3d11 native,builtin
      set_reg "$REG_RUNDLL_DLLS" dxgi native,builtin ;;
    *)
      del_reg "$REG_RUNDLL_DLLS" d3d11
      del_reg "$REG_RUNDLL_DLLS" dxgi ;;
  esac
  registry_unlock
}

# --- Settings
#
# The defaults are the mix I play with in my development workspace. Some are newer than
# the rest; Settings turns each off:
#   warm=on          DXMT_WARM=all: pipelines built ahead by recent use (jdrly/dxmt #128)
#   fastlocks=on     HEAT_SPIN=lock=20:game,event=30:game: short spins before sleeps (round 7)
#   rawmouse=on      raw mouse-look, as SWTOR on Mac's default (mousespeed=1: as fast as the
#                    macOS pointer). The bundled Mac driver also carries SWTOR on Mac's game keys
#                    by keyboard position (PhysicalKeyboard), which stays inert: no setting
#                    writes it
#   nativefs=off     "Native fullscreen (own Space)" (SWTOR on Mac's): NativeFullscreen=y for
#                    Gw2-64.exe, so the Mac driver moves the game's borderless window that covers a
#                    screen into a fullscreen Space of its own; with it on, the driver's nativefs
#                    debug channel for its NATIVEFS lines in wine.log (game_env). Off while
#                    blishhud is on (nativefs_state)
#   blishhud=off     whether the watcher starts Blish HUD with the game (docs/adr/0053);
#                    set_blishhud writes it
# coolworkers=off: HEAT_QOS=1=utility:<n> puts the first n job workers on the cooler cores. It
# saves power, and moving all of them costs frames in busy places, so it is off since 0.1.5
# (docs/adr/0014)
# (and, with no setting of their own, DXMT_DEPENDENCY_COMPRESSION=1, the checkpoint chain, #133,
# and round 7's HEAT_LAZYCLOCK, HEAT_MSYNC_UNREG and HEAT_MSYNC_PORTFIX: see game_env)
SETTING_KEYS="retina fpscap metalfx hud warm coolworkers fastlocks ncpu uiscale uiscale_size uiscale_sans uiscale_cinema gamemode launchopts rawmouse mousespeed updates debug steambg quitsteam reshade nativefs blishhud"
FPS_CAPS="off 30 40 60 120"
# Mouse-look speed (mousespeed): RawMouseGameControllerScale, a factor on the macOS pointer's
# speed (SWTOR on Mac's MOUSE_SPEEDS)
MOUSE_SPEEDS="0.5 0.75 1 1.25 1.5 1.75 2 2.5 3"
# CPUs the game sees (ncpu): 2 up to this Mac's logical CPUs, or all
CPU_MAX="$(sysctl -n hw.logicalcpu 2>/dev/null || echo 8)"
UI_SCALES="1.5 1.75 1.8 2.0"
setting_default() {
  case "$1" in
    retina|warm|fastlocks|uiscale_sans|uiscale_cinema|gamemode|rawmouse|updates|steambg|quitsteam) echo on ;;
    metalfx|hud|uiscale|reshade|coolworkers|nativefs|blishhud) echo off ;;
    mousespeed) echo 1 ;;
    debug) if [ "$CHANNEL" = dev ]; then echo on; else echo off; fi ;;
    fpscap) echo off ;;
    ncpu) echo 8 ;;
    uiscale_size) echo 1.75 ;;
    launchopts) echo "" ;;
  esac
}
setting_valid() { # <key> <value>
  case "$1" in
    retina|metalfx|hud|warm|fastlocks|uiscale|uiscale_sans|uiscale_cinema|gamemode|rawmouse|updates|debug|steambg|quitsteam|reshade|nativefs|blishhud)
      [ "$2" = on ] || [ "$2" = off ] ;;
    mousespeed) in_list "$2" "$MOUSE_SPEEDS" ;;
    fpscap) in_list "$2" "$FPS_CAPS" ;;
    ncpu) [ "$2" = all ] || { case "$2" in ''|*[!0-9]*) false ;; *) [ "$2" -ge 2 ] && [ "$2" -le "$CPU_MAX" ] ;; esac; } ;;
    uiscale_size) in_list "$2" "$UI_SCALES" ;;
    coolworkers) [ "$2" = off ] || { case "$2" in ''|*[!0-9]*) false ;; *) [ "$2" -ge 1 ] && [ "$2" -le 15 ] ;; esac; } ;;
    # Gw2-64.exe's arguments: words of letters, digits and -_.:=,/+ only (nothing a shell or Wine
    # would take for something else)
    launchopts) case "$2" in *[!A-Za-z0-9\ _.:=,/+-]*) false ;; *) [ ${#2} -le 200 ] ;; esac ;;
    *) false ;;
  esac
}
setting() { # <key>: its value, or the default
  local v
  if [ -f "$SETTINGS" ] && grep -q "^$1=" "$SETTINGS"; then
    v=$(sed -n "s/^$1=//p" "$SETTINGS" | tail -1)
    if setting_valid "$1" "$v" && ! old_default "$1" "$v"; then echo "$v"; return; fi
  fi
  setting_default "$1"
}
# old_default <key> <value>: the value is a default of 0.1.4 and earlier that install and repair
# wrote into settings.conf, and the player never picked it. coolworkers was 3 until 0.1.5, and
# Settings' changes are in install.log (cmd_set), so a 3 without its line there becomes off at the
# next write (docs/adr/0014)
old_default() {
  [ "$1" = coolworkers ] && [ "$2" = 3 ] && ! grep -qs '^[0-9-]\{10\} [0-9:]\{8\} ---- set coolworkers=3$' "$LOGS/install.log"
}
write_settings() { # [<key> <value>]: settings.conf with every key, one of them changed
  local k v
  for k in $SETTING_KEYS; do
    v=$(setting "$k")
    if [ "$k" = "${1:-}" ]; then v=$2; fi
    echo "$k=$v"
  done | {
    echo "# GW2 on Mac settings (change them in the app: GW2 on Mac > Settings…)"
    cat
  } | put "$SETTINGS" 644
}

# dxmt.conf: DXMT's options for the game (DXMT_CONFIG_FILE)
write_dxmt_conf() {
  local cap
  cap=$(setting fpscap)
  {
    echo "# DXMT options for Guild Wars 2, written by GW2 on Mac from its settings (DXMT_CONFIG_FILE)."
    if [ "$cap" != off ]; then
      echo "# Frame cap: Metal-paced, a divisor of the display's refresh (use it with the game's vsync)"
      echo "d3d11.preferredMaxFrameRate = $cap"
    fi
  } | put "$DXMT_CONF" 644
}

# The game's environment at its start (play), from settings.conf; also what `env` prints
game_env() {
  local n qos wd
  E=(
    "WINEPREFIX=$BOTTLE"
    "WINEDEBUG=-all"
    "WINEDLLOVERRIDES=winemenubuilder.exe=d"
    "WINEMSYNC=1"
    "WINE_COMPATDB=$COMPATDB"
    # the engine's compatdb turns on x87sidecar for every process: GW2 is x86_64 with hardly any
    # x87 code, so it's off (as scripts/common.zsh)
    "ROSETTA_X87_PATH="
    # the heat ntdll.so (components/heat) applies these to Gw2-64.exe only
    "WINE_HEAT_EVPOOL=1"
    "WINE_HEAT_WAKE=one,skip"
    # round 7, in the mix: msync waits read the clock only for a relative timeout; msync's
    # contention bailout unregisters; the shm reply port's receive right is released
    "WINE_HEAT_LAZYCLOCK=1"
    "WINE_HEAT_MSYNC_UNREG=1"
    "WINE_HEAT_MSYNC_PORTFIX=1"
    "DXMT_CONFIG_FILE=$DXMT_CONF"
    "DXMT_LOG_PATH=$LOGS"
    # the caches under the app's own cache folder: $CACHE/dxmt/<exe>/ (jdrly/dxmt #134)
    "DXMT_CACHE_DIR=$CACHE"
    # the checkpoint-chain fence compression on Metal 4 (jdrly/dxmt #133; in the mix)
    "DXMT_DEPENDENCY_COMPRESSION=1"
  )
  n=$(setting ncpu)
  [ "$n" = all ] || E+=("WINENCPU=$n")
  # the Metal HUD on the game only: the heat ntdll.so sets MTL_HUD_ENABLED=1 in Gw2-64.exe at its
  # start (Metal reads it at a process's first device); in Steam's environment every process
  # Steam starts would show it (jdrly/dxmt #138)
  [ "$(setting hud)" = on ] && E+=("WINE_HEAT_METAL_HUD=1")
  [ "$(setting warm)" = on ] && E+=("DXMT_WARM=all")
  [ "$(setting metalfx)" = on ] && E+=("DXMT_SUBSAMPLE_METALFX=1")
  qos=$(setting coolworkers)
  [ "$qos" = off ] || E+=("WINE_HEAT_QOS=1=utility:$qos")
  [ "$(setting fastlocks)" = on ] && E+=("WINE_HEAT_SPIN=lock=20:game,event=30:game")
  if [ "$(setting debug)" = on ]; then
    E+=("WINE_HEAT_COUNT=1" "WINE_HEAT_LOG=$LOGS" "DXMT_LOG_LEVEL=debug" "WINEDEBUG=err+all,fixme-all")
  fi
  # Native fullscreen: the Mac driver's nativefs channel on top of the session's WINEDEBUG (-all,
  # or Debug Logging's), for its NATIVEFS lines in wine.log. Only Gw2-64.exe has NativeFullscreen
  # on, and the driver writes them only there.
  if [ "$(setting nativefs)" = on ]; then
    wd=-all
    [ "$(setting debug)" != on ] || wd=err+all,fixme-all
    E+=("WINEDEBUG=$wd,warn+nativefs")
  fi
  return 0
}

# --- Engine

# install_file <src> <dst> <mode> [<stock sha256>]: puts <src> in the engine's place, keeping the
# engine's own as <dst>.stock (checked against the known build when given)
install_file() {
  local src=$1 dst=$2 mode=$3 want=${4:-}
  if [ -n "$DRY" ]; then echo "[dry-run] engine's ${dst#"$ENG/"}: $(basename "$src") from the app"; return; fi
  if [ ! -f "$dst.stock" ] && [ -f "$dst" ] && ! cmp -s "$src" "$dst"; then
    if [ -n "$want" ] && [ "$ENGINE_CHECKS" = 1 ] && [ "$(sha256 "$dst")" != "$want" ]; then
      die "The engine's ${dst#"$ENG/"} is not the expected build. Click Repair (or reinstall the engine in Settings › Troubleshooting)."
    fi
    run cp -p "$dst" "$dst.stock"
  fi
  run rm -f "$dst"
  run install -m "$mode" "$src" "$dst"
}

# GW2 on Mac's pieces in the engine: DXMT as the dxmt DXGI tree (the PE DLLs and winemetal.so of
# one build always together); the heat ntdll.so (the msync fix, the heat probes) and wineserver
# (msync unregister fix); Wine's Mac driver, winemac.so and its PE sides (the launcher fix, game
# keys by keyboard position, inert, and raw mouse-look; the PE sides start raw mouse-look's input thread
# and go with this winemac.so only) and win32u.so (its drawing at -O2); mmdevapi.dll (the session
# notifications Blish HUD needs), when the app bundles it (components-2026-11-30 doesn't)
install_components() {
  local u="$ENG/lib/wine/x86_64-unix" t="$ENG/lib/wine/dxgi/dxmt" f a
  say "Installing DXMT $DXMT_VERSION as the game's Direct3D 11 (the engine's dxmt tree)"
  if [ -z "$DRY" ]; then
    [ -d "$t" ] || die "The engine has no dxmt tree ($t). Reinstall the engine (Settings › Troubleshooting)."
    for a in x86_64-windows i386-windows x86_64-unix; do
      run mkdir -p "$t/$a"
      for f in "$COMP/dxmt/$a"/*; do
        [ -f "$f" ] || continue
        run rm -f "$t/$a/$(basename "$f")"
        run install -m 644 "$f" "$t/$a/$(basename "$f")"
      done
    done
    run chmod 755 "$t/x86_64-unix/winemetal.so"
    run cp "$COMP/dxmt/VERSION" "$COMP/dxmt/LICENSE" "$COMP/dxmt/COPYING.LIB" "$t/"
  else
    echo "[dry-run] DXMT files into $t"
  fi
  say "Installing the tuned Wine pieces: ntdll.so and wineserver (heat), the Mac driver (the launcher fix, raw mouse-look) and win32u.so"
  install_file "$COMP/heat/ntdll.so" "$u/ntdll.so" 755 "$ENGINE_NTDLL_SHA256"
  install_file "$COMP/heat/wineserver" "$ENG/bin/wineserver" 755 "$ENGINE_WINESERVER_SHA256"
  install_file "$COMP/winemac/x86_64-windows/winemac.drv" "$ENG/lib/wine/x86_64-windows/winemac.drv" 644 "$ENGINE_WINEMAC_PE64_SHA256"
  install_file "$COMP/winemac/i386-windows/winemac.drv" "$ENG/lib/wine/i386-windows/winemac.drv" 644 "$ENGINE_WINEMAC_PE32_SHA256"
  install_file "$COMP/winemac/winemac.so" "$u/winemac.so" 755 "$ENGINE_WINEMAC_SHA256"
  install_file "$COMP/winemac/win32u.so" "$u/win32u.so" 755 "$ENGINE_WIN32U_SHA256"
  if [ -d "$COMP/mmdevapi" ]; then
    install_file "$COMP/mmdevapi/x86_64-windows/mmdevapi.dll" "$ENG/lib/wine/x86_64-windows/mmdevapi.dll" 644 "$ENGINE_MMDEVAPI_PE64_SHA256"
    install_file "$COMP/mmdevapi/i386-windows/mmdevapi.dll" "$ENG/lib/wine/i386-windows/mmdevapi.dll" 644 "$ENGINE_MMDEVAPI_PE32_SHA256"
    log "engine components: mmdevapi $(sha256 "$COMP/mmdevapi/x86_64-windows/mmdevapi.dll"), $(sha256 "$COMP/mmdevapi/i386-windows/mmdevapi.dll")"
  fi
  record_components
  [ -n "$DRY" ] || rm -rf "$UPD"
  log "engine components: dxmt $DXMT_VERSION, ntdll $(sha256 "$COMP/heat/ntdll.so"), wineserver $(sha256 "$COMP/heat/wineserver"), winemac $(sha256 "$COMP/winemac/winemac.so") (PE $(sha256 "$COMP/winemac/x86_64-windows/winemac.drv"), $(sha256 "$COMP/winemac/i386-windows/winemac.drv")), win32u $(sha256 "$COMP/winemac/win32u.so")"
}

engine_ok() { [ -x "$ENG/bin/wine" ] && [ "$(cat "$ENG/.gw2om-source" 2>/dev/null || true)" = "$ENGINE_SHA256" ]; }

# --- GW2 on Mac's pieces in the engine, and an update of the app
#
# component_list: every file install_components puts into the engine, one
# "<path in components/>\t<path in the engine>\t<mode>" a line (an update's whole inventory)
component_list() {
  local a f m
  for a in x86_64-windows i386-windows x86_64-unix; do
    m=644; [ "$a" != x86_64-unix ] || m=755
    for f in "$COMP/dxmt/$a"/*; do
      [ -f "$f" ] || continue
      printf 'dxmt/%s/%s\tlib/wine/dxgi/dxmt/%s/%s\t%s\n' "$a" "${f##*/}" "$a" "${f##*/}" "$m"
    done
  done
  for f in VERSION LICENSE COPYING.LIB; do printf 'dxmt/%s\tlib/wine/dxgi/dxmt/%s\t644\n' "$f" "$f"; done
  printf '%s\t%s\t%s\n' heat/ntdll.so lib/wine/x86_64-unix/ntdll.so 755 heat/wineserver bin/wineserver 755 \
    winemac/x86_64-windows/winemac.drv lib/wine/x86_64-windows/winemac.drv 644 \
    winemac/i386-windows/winemac.drv lib/wine/i386-windows/winemac.drv 644 \
    winemac/winemac.so lib/wine/x86_64-unix/winemac.so 755 winemac/win32u.so lib/wine/x86_64-unix/win32u.so 755
  # (last: update_components numbers its backups by this order, and an interrupted update of an app
  # without mmdevapi/ may be finished by one with it)
  [ ! -d "$COMP/mmdevapi" ] || printf '%s\t%s\t%s\n' \
    mmdevapi/x86_64-windows/mmdevapi.dll lib/wine/x86_64-windows/mmdevapi.dll 644 \
    mmdevapi/i386-windows/mmdevapi.dll lib/wine/i386-windows/mmdevapi.dll 644
}

# What 0.1.0 put into the engine: "<path in the engine> <sha256>" for each file it installed, its
# Mach-O files twice (as staged, unsigned, and as the notarized DMG has them, signed). The Mac
# driver's PE sides were the engine's own then (stock_sha256). From 0.1.1 on the engine records
# what install_components put in (COMP_RECORD), so a later update needs no table of its own.
OLD_COMPONENTS='lib/wine/dxgi/dxmt/i386-windows/d3d10core.dll dc9bcf8d749e94e1936ad3ff7480f8d56fa5600010abe1e4c238069751664a13
lib/wine/dxgi/dxmt/i386-windows/d3d11.dll abec265a1422bf8941f8df223d152f475c68ab2f1745ea0d38a119cb10d2201f
lib/wine/dxgi/dxmt/i386-windows/dxgi.dll 278bfe4828c7e5de091302bfa3f2959513af01b9c02fca63be569c8a8a5bd3c9
lib/wine/dxgi/dxmt/i386-windows/winemetal.dll 5ffc2d419bdaff9bf2a8e6e448830404623349c42fb79ced4d658c24ef85909c
lib/wine/dxgi/dxmt/x86_64-windows/d3d10core.dll f72e41075eb692269cf26a9e86aea382725b25029ffa7313e72e309fec3cfcc5
lib/wine/dxgi/dxmt/x86_64-windows/d3d11.dll 45ec7333e54614137e30d499afc6f1af4f6dfec387405145edc5375bc75390b7
lib/wine/dxgi/dxmt/x86_64-windows/dxgi.dll 4459675cd67c06e42fe16c00c399ec4e00e325d60fdbb811503d1c4f8bc810c2
lib/wine/dxgi/dxmt/x86_64-windows/winemetal.dll bf93b2166c775bf8b8f38dfa322a57ade240f56e8cfb09d6c0f430a6cb96e3e8
lib/wine/dxgi/dxmt/x86_64-unix/winemetal.so 88ae565d38da0053ba611f8b905f90213723e891a5ba1b31b382ab2c6bad539b
lib/wine/dxgi/dxmt/x86_64-unix/winemetal.so 447c72cee0cc15ee76360a7e985e4ee613c1649f6e5355f1f6bc7781f8033ca5
lib/wine/dxgi/dxmt/VERSION 6fb25be51cd23bd25cf68fed39a5e1ac4487ccaf4bad91facb3c4627ceb84b38
lib/wine/dxgi/dxmt/LICENSE b87c35aef7b2cf14de854118ca55ce5c4b284c85b5f002421fb8d46d868c2d17
lib/wine/dxgi/dxmt/COPYING.LIB e237fa56668030e928551ddd60f05df5fe957f75eab874bbd017e085ed722e7c
lib/wine/x86_64-unix/ntdll.so 4ab02782a803e303a3abe03ef295eaec7c1479f84d1a5a33a2faffb82c2dcbbf
lib/wine/x86_64-unix/ntdll.so a37ad28b49bca84a40dcc3eb0a43d183bcb167f359b545227a9f0606e70d465c
bin/wineserver 5eb11f77bfcbdfa19b32e843fef5a18d015ce298c6bb91fb01036a47f48c2d78
bin/wineserver e48ff5e1630d1208e3ed097e138cc1193f1c9ab5bd99d6dfb94c6cad3b0c88c7
lib/wine/x86_64-unix/winemac.so 2647959551bb467d69c048ab0f606a69289b304146d596d27db267bbd1c66d9b
lib/wine/x86_64-unix/winemac.so f7ddd72443775b2d9192b1babae850ddc7c11dd306d645fb4ead414708cdb1da
lib/wine/x86_64-unix/win32u.so b607c7602f6de0f4a6784d765ed4451dbc42cef7072648ebfd73fcf9606fd13c
lib/wine/x86_64-unix/win32u.so 8aed31c9fe9c343af99330d419e81f61fd9340d30b2d7021fb7ad305cd9524d9'
# (a sandbox: the tests' stand-ins for earlier versions' files, the same format)
[ -z "$ROOT" ] || [ -z "${GW2_ON_MAC_OLD_COMPONENTS:-}" ] || OLD_COMPONENTS="$OLD_COMPONENTS
$(cat "$GW2_ON_MAC_OLD_COMPONENTS")"
# stock_sha256 <path in the engine>: the engine's own file there, for the paths GW2 on Mac replaces
stock_sha256() {
  case "$1" in
    lib/wine/x86_64-unix/ntdll.so) echo "$ENGINE_NTDLL_SHA256" ;;
    bin/wineserver) echo "$ENGINE_WINESERVER_SHA256" ;;
    lib/wine/x86_64-unix/winemac.so) echo "$ENGINE_WINEMAC_SHA256" ;;
    lib/wine/x86_64-unix/win32u.so) echo "$ENGINE_WIN32U_SHA256" ;;
    lib/wine/x86_64-windows/winemac.drv) echo "$ENGINE_WINEMAC_PE64_SHA256" ;;
    lib/wine/i386-windows/winemac.drv) echo "$ENGINE_WINEMAC_PE32_SHA256" ;;
    lib/wine/x86_64-windows/mmdevapi.dll) echo "$ENGINE_MMDEVAPI_PE64_SHA256" ;;
    lib/wine/i386-windows/mmdevapi.dll) echo "$ENGINE_MMDEVAPI_PE32_SHA256" ;;
  esac
}
COMP_RECORD="$ENG/.gw2om-components"   # "<sha256> <path in the engine>" of what install_components put in
UPD="$ENG/.gw2om-update"               # an update under way (update_components): its journal

# comp_state <path in components/> <path in the engine>: same (this version's: the app's file, or
# its build as staged, unsigned: components/INVENTORY, as a notarized app's are signed), old (what
# an earlier version put there: OLD_COMPONENTS, the engine's record, or for the Mac driver's PE
# sides and mmdevapi.dll the engine's own), other (missing, or anything else: never overwritten without Repair)
comp_state() {
  local h
  [ -f "$ENG/$2" ] || { echo other; return; }
  if cmp -s "$COMP/$1" "$ENG/$2"; then echo same; return; fi
  h=$(sha256 "$ENG/$2")
  if grep -qx "$h  $1" "$COMP/INVENTORY" 2>/dev/null; then echo same; return; fi
  if printf '%s\n' "$OLD_COMPONENTS" | grep -qx "$2 $h" || grep -qx "$h $2" "$COMP_RECORD" 2>/dev/null; then echo old; return; fi
  case "$2" in *winemac.drv|*mmdevapi.dll) [ "$h" != "$(stock_sha256 "$2")" ] || { echo old; return; } ;; esac
  echo other
}

# Graphics in the engine: yes (this version's DXMT and Wine pieces: every file of component_list),
# update (each one this version's or an earlier GW2 on Mac's, at least one earlier: Play puts this
# version's in, update_components; or an update was interrupted, which Play finishes), other
# (something else: Repair), no (no engine). components_missing: the files of the list that aren't
# there at all (Play doesn't start the game then).
graphics_state() {
  local r=yes src dst mode
  [ -x "$ENG/bin/wine" ] || { echo no; return; }
  [ ! -d "$UPD" ] || { echo update; return; }
  while IFS='	' read -r src dst mode; do
    case "$(comp_state "$src" "$dst")" in other) echo other; return ;; old) r=update ;; esac
  done <<LIST
$(component_list)
LIST
  echo "$r"
}
components_missing() {
  local src dst mode
  while IFS='	' read -r src dst mode; do [ -f "$ENG/$dst" ] || echo "$dst"; done <<LIST
$(component_list)
LIST
}
# record_components: COMP_RECORD of what is now in the engine (this version's files)
record_components() {
  local src dst mode
  [ -z "$DRY" ] || return 0
  while IFS='	' read -r src dst mode; do echo "$(sha256 "$COMP/$src") $dst"; done >"$COMP_RECORD.new" <<LIST
$(component_list)
LIST
  mv -f "$COMP_RECORD.new" "$COMP_RECORD"
}

# test_pause <point>: the tests' interleavings (a sandbox only): waits at <point> while the file
# GW2_ON_MAC_TEST_PAUSE is there, if GW2_ON_MAC_TEST_PAUSE_AT names that point (<file>.at says it
# got there)
test_pause() {
  [ -n "$ROOT" ] && [ -n "${GW2_ON_MAC_TEST_PAUSE:-}" ] && [ "${GW2_ON_MAC_TEST_PAUSE_AT:-}" = "$1" ] || return 0
  local i=0
  touch "$GW2_ON_MAC_TEST_PAUSE.at"
  while [ -e "$GW2_ON_MAC_TEST_PAUSE" ] && [ $i -lt 600 ]; do sleep 0.1; i=$((i + 1)); done
}

# update_components: after an update of the app (graphics_state update), from Play while it holds
# the session's lock (no session can start or run) and the install lock (no install, repair or
# uninstall): this version's pieces into the engine without Repair, as one transaction in UPD:
#   1. every file of component_list staged in new/ and compared with the app's
#   2. the live files backed up in old/ (an interrupted earlier run's backups stay: the originals);
#      .stock kept for an engine's own file, as install_file does
#   3. "committing", then each staged file renamed into place (one rename each, the same disk)
#   4. every file compared again; the record, the manifest; the journal removed
# A failure rolls back from old/ (update_exit). An interruption (power, a kill) leaves the
# journal: graphics_state says update, and the next Play runs it again to the end.
update_components() {
  local src dst mode i h moved=0
  lock
  trap update_exit EXIT
  say "GW2 on Mac $VERSION has new pieces for the engine; putting them in"
  if [ -f "$UPD/committing" ]; then log "update: finishing an interrupted update"; fi
  mkdir -p "$UPD/new" "$UPD/old"
  component_list >"$UPD/list"
  i=0
  while IFS='	' read -r src dst mode; do
    i=$((i + 1))
    { cp "$COMP/$src" "$UPD/new/$i" && chmod "$mode" "$UPD/new/$i" && cmp -s "$COMP/$src" "$UPD/new/$i"; } ||
      die "Could not prepare GW2 on Mac's new pieces for the engine ($dst). Free some disk space and try again, or click Repair."
  done <"$UPD/list"
  i=0
  while IFS='	' read -r src dst mode; do
    i=$((i + 1))
    rm -f "$UPD/old/$i.part"
    # (a backup slot is complete once renamed into place; before any commit the live file is
    # untouched, so a backup that isn't the same as it is made again)
    if [ -e "$UPD/old/$i.none" ] || { [ -f "$UPD/old/$i" ] && { [ -f "$UPD/committing" ] || cmp -s "$UPD/old/$i" "$ENG/$dst"; }; }; then continue; fi
    if [ -f "$ENG/$dst" ]; then
      if [ -n "$ROOT" ] && [ "${GW2_ON_MAC_UPDATE_KILL_IN_BACKUP:-}" = "$i" ]; then
        head -c 5 "$ENG/$dst" >"$UPD/old/$i.part"; kill -9 $$
      fi
      { cp -p "$ENG/$dst" "$UPD/old/$i.part" && cmp -s "$ENG/$dst" "$UPD/old/$i.part" && mv -f "$UPD/old/$i.part" "$UPD/old/$i"; } ||
        die "Could not back up the engine's $dst. Free some disk space and try again."
      h=$(stock_sha256 "$dst")
      if [ -n "$h" ] && [ ! -f "$ENG/$dst.stock" ] && [ "$(sha256 "$ENG/$dst")" = "$h" ]; then cp -p "$ENG/$dst" "$ENG/$dst.stock"; fi
    else
      : >"$UPD/old/$i.none"
    fi
  done <"$UPD/list"
  date +%s >"$UPD/committing"
  i=0
  while IFS='	' read -r src dst mode; do
    i=$((i + 1))
    mkdir -p "$(dirname "$ENG/$dst")"
    mv -f "$UPD/new/$i" "$ENG/$dst" || die "Could not put GW2 on Mac's $dst into the engine."
    moved=$((moved + 1))
    if [ -n "$ROOT" ]; then
      [ "${GW2_ON_MAC_UPDATE_FAIL_AFTER:-}" != "$moved" ] || die "test: the update fails after $moved files"
      [ "${GW2_ON_MAC_UPDATE_KILL_AFTER:-}" != "$moved" ] || kill -9 $$
      test_pause "update-$moved"
    fi
  done <"$UPD/list"
  while IFS='	' read -r src dst mode; do
    cmp -s "$COMP/$src" "$ENG/$dst" || die "GW2 on Mac's $dst did not arrive in the engine as it should."
  done <"$UPD/list"
  record_components
  write_manifest
  rm -rf "$UPD"
  log "update: done, the engine has $VERSION's pieces"
  trap - EXIT
  unlock
}
# update_exit: a failed update puts the live files back from old/ (if any had moved) and drops the
# journal; if that fails too, the journal stays and the next Play finishes the update
update_exit() {
  local st=$? src dst mode i=0 ok=1
  if [ $st -ne 0 ] && [ -d "$UPD" ]; then
    if [ -f "$UPD/committing" ]; then
      while IFS='	' read -r src dst mode; do
        i=$((i + 1))
        if [ -f "$UPD/old/$i" ]; then mv -f "$UPD/old/$i" "$ENG/$dst" || ok=""
        elif [ -e "$UPD/old/$i.none" ]; then rm -f "$ENG/$dst" || ok=""
        fi
      done <"$UPD/list"
    fi
    if [ -n "$ok" ]; then rm -rf "$UPD"; log "update failed (status $st): the engine's pieces are as they were"
    else log "update failed (status $st) and could not be rolled back: the next Play finishes it"; fi
  fi
  unlock
}

# install_engine [force]: the verified engine unpacked into $ENG (unless it's there already),
# then GW2 on Mac's pieces
install_engine() {
  local dst="$ENG"
  if engine_ok && [ "${1:-}" != force ]; then
    say "The Wine engine ($ENGINE_TITLE, $ENGINE_NAME) is already in place"
  else
    fetch "$ENGINE_URL" "$ENGINE_SHA256" "$ENGINE_SIZE" "Wine engine" "$ENGINE_API_URL"
    say "Unpacking the Wine engine ($ENGINE_TITLE)"
    run rm -rf "$dst.new"
    run mkdir -p "$dst.new"
    run tar -xJf "$FETCHED" -C "$dst.new" --strip-components 1
    if [ -z "$DRY" ]; then
      chmod -R u+w "$dst.new"
      if [ "$ENGINE_CHECKS" = 1 ]; then
        [ "$(sha256 "$dst.new/lib/wine/x86_64-unix/wine")" = "$ENGINE_LOADER_SHA256" ] &&
          [ "$(sha256 "$dst.new/lib/wine/x86_64-unix/ntdll.so")" = "$ENGINE_NTDLL_SHA256" ] ||
          die "The unpacked Wine engine does not match the expected build."
      fi
      # its SDK (headers, Wine's conformance tests, man pages) is not needed to run it
      rm -rf "$dst.new/include" "$dst.new/lib/wine/tests" "$dst.new/share/man"
      echo "$ENGINE_SHA256" >"$dst.new/.gw2om-source"
    fi
    remove_gamemode_links   # they name the old engine's loader
    run rm -rf "$dst"
    run mv "$dst.new" "$dst"
    CREATED="$CREATED engine"
  fi
  install_components
}

# --- Game Mode
#
# macOS turns Game Mode on only for a full-screen process whose executable belongs to a bundle
# with LSSupportsGameMode, and every Wine process runs Wine's loader. As SWGL on Mac and
# scripts/common.zsh do it: while WINEDLLPATH is set, CrossOver's ntdll starts each process from
# a link in $TMPDIR/winetemp-<loader ino>-<size>-<mtime s>-<mtime ns>/ named after its exe, and
# reuses what is there. Steam starts the game, so the link is Gw2-64.exe (APFS is case-
# insensitive) and points at a bundle with an unsigned copy of the loader under that name and an
# ntdll.so link back to the engine.
install_gamemode() {
  local app="$GAMEMODE_APP" new loader="$ENG/lib/wine/x86_64-unix/wine"
  say "Creating the Game Mode bundle"
  new="$APPDIR/gamemode/.GW2.app.new.$$"
  run rm -rf "$new"
  run mkdir -p "$new/Contents/MacOS"
  put "$new/Contents/Info.plist" 644 <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key><string>Gw2-64.exe</string>
	<key>CFBundleIdentifier</key><string>cz.jandrly.gw2onmac.game</string>
	<key>CFBundleName</key><string>Guild Wars 2</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
	<key>CFBundleShortVersionString</key><string>$VERSION</string>
	<key>CFBundleVersion</key><string>$VERSION</string>
	<key>LSApplicationCategoryType</key><string>public.app-category.role-playing-games</string>
	<key>LSSupportsGameMode</key><true/>
	<key>GCSupportsGameMode</key><true/>
</dict>
</plist>
EOF
  run cp -c "$loader" "$new/Contents/MacOS/Gw2-64.exe"
  if [ -z "$DRY" ]; then codesign --remove-signature "$new/Contents/MacOS/Gw2-64.exe" 2>/dev/null || true; fi
  # (relative: Contents/MacOS -> APPDIR/engine/lib/wine/x86_64-unix/ntdll.so)
  run ln -s "../../../../engine/lib/wine/x86_64-unix/ntdll.so" "$new/Contents/MacOS/ntdll.so"
  if [ -z "$DRY" ]; then stat -f '%i-%z-%m' "$loader" >"$new/Contents/.source"; fi
  run rm -rf "$app"
  run mv "$new" "$app"
}
gamemode_current() {
  [ -x "$GAMEMODE_APP/Contents/MacOS/Gw2-64.exe" ] &&
    [ "$(cat "$GAMEMODE_APP/Contents/.source" 2>/dev/null || true)" = "$(stat -f '%i-%z-%m' "$ENG/lib/wine/x86_64-unix/wine" 2>/dev/null || echo none)" ]
}
winetemp_dir() {
  local l="$ENG/lib/wine/x86_64-unix/wine" m
  m=$(stat -f '%Fm' "$l")
  echo "${USER_TMP}winetemp-$(stat -f '%i-%z' "$l")-${m%.*}-$((10#${m#*.}))"
}
# The link for this start (play), and WINEDLLPATH in E
gamemode_link() {
  local dir
  [ "$(setting gamemode)" = on ] || return 0
  E+=("WINEDLLPATH=$ENG/lib/wine")
  if [ -n "$DRY" ]; then echo "[dry-run] link <winetemp of the engine's loader>/Gw2-64.exe -> $GAMEMODE_APP/Contents/MacOS/Gw2-64.exe"; return; fi
  gamemode_current || install_gamemode >/dev/null
  dir=$(winetemp_dir)
  # shellcheck disable=SC2174 # (only the winetemp folder is new: its parent, USER_TMP, exists)
  mkdir -p -m 700 "$dir" && ln -sfn "$GAMEMODE_APP/Contents/MacOS/Gw2-64.exe" "$dir/Gw2-64.exe" || return 0
  # steam.exe, the command's first process, must not run from the game's bundle
  [ -L "$dir/wine" ] && rm -f "$dir/wine"
  echo "$(date '+%F %T') game mode: $dir/Gw2-64.exe -> $GAMEMODE_APP/Contents/MacOS/Gw2-64.exe" >>"$LOGS/gamemode.log"
}
remove_gamemode_links() {
  local l="$ENG/lib/wine/x86_64-unix/wine" dir
  [ -f "$l" ] || return 0
  dir=$(winetemp_dir)
  if [ -L "$dir/Gw2-64.exe" ]; then run rm -f "$dir/Gw2-64.exe"; say "Removed the Game Mode link $dir/Gw2-64.exe"; fi
}

# --- The game

# Steam's library folders in the bottle (the default one, and any added in Steam), as paths on
# this Mac
steam_libraries() {
  echo "$STEAM_DIR/steamapps"
  sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)"[[:space:]]*$/\1/p' "$STEAM_DIR/steamapps/libraryfolders.vdf" 2>/dev/null |
    sed 's/\\\\/\\/g' | while IFS= read -r p; do
      case "$p" in [Cc]:\\*) echo "$BOTTLE/drive_c/$(echo "${p#??}" | sed 's/^\\//; s/\\/\//g')/steamapps" ;; esac
    done | sort -u
}
# acf <file> <key>: a top-level value of a Steam appmanifest
acf() { sed -n "s/^[[:space:]]*\"$2\"[[:space:]]*\"\(.*\)\"[[:space:]]*$/\1/p" "$1" 2>/dev/null | head -1; }
# Steam remembers a login: a user in its config/loginusers.vdf with "RememberPassword" "1" (Steam
# signs in by itself; without one, it asks in its window)
steam_remembers_login() {
  awk -F'"' 'tolower($2) == "rememberpassword" && $4 == "1" { f = 1 } END { exit !f }' "$STEAM_DIR/config/loginusers.vdf" 2>/dev/null
}

# game_state: sets GAME (yes|no), GAME_DIR, GAME_EXE (its Windows path), GAME_BYTES, GAME_TOTAL
game_state() {
  local lib m dir flags exe
  GAME=no GAME_DIR="" GAME_EXE="" GAME_BYTES="" GAME_TOTAL=""
  case "$(state route)" in
    steam)
      for lib in $(steam_libraries | tr ' ' '\001'); do
        lib=$(echo "$lib" | tr '\001' ' ')
        m="$lib/appmanifest_$GW2_APPID.acf"
        [ -f "$m" ] || continue
        dir="$lib/common/$(acf "$m" installdir)"
        flags=$(acf "$m" StateFlags)
        GAME_DIR=$dir
        GAME_BYTES=$(acf "$m" BytesDownloaded)
        GAME_TOTAL=$(acf "$m" BytesToDownload)
        # 4: fully installed (Steam's StateFlags)
        if [ "$flags" = 4 ] && [ -f "$dir/Gw2-64.exe" ]; then GAME=yes; fi
        break
      done ;;
    arenanet)
      dir=$(state game_dir)
      if [ -z "$dir" ] || [ ! -f "$dir/Gw2-64.exe" ]; then
        dir="$BOTTLE/drive_c/Program Files/Guild Wars 2"
        if [ ! -f "$dir/Gw2-64.exe" ]; then
          exe=$(find "$BOTTLE/drive_c" -maxdepth 5 -iname Gw2-64.exe -not -path '*/Steam/*' 2>/dev/null | head -1 || true)
          [ -z "$exe" ] || dir=$(dirname "$exe")
        fi
      fi
      if [ -f "$dir/Gw2-64.exe" ]; then
        GAME_DIR=$dir
        GAME_BYTES=$(stat -f %z "$dir/Gw2.dat" 2>/dev/null || echo 0)
        # ArenaNet's installer gives no completion record: the game is there once Gw2.dat has
        # data and neither the installer nor the game's own launcher still runs
        if [ "$GAME_BYTES" -gt 1000000000 ] && ! printf '%s\n' "$(proc_list)" | grep -q -e '^installer ' -e '^game '; then
          GAME=yes
        fi
      fi ;;
  esac
  if [ -n "$GAME_DIR" ]; then
    GAME_EXE="C:\\$(echo "${GAME_DIR#"$BOTTLE/drive_c/"}" | sed 's/\//\\/g')\\Gw2-64.exe"
  fi
}

# --- The interface addon (addon/ui-scale: version.dll and gw2-ui-scale.ini in the game folder)
UI_MARK='gw2-on-mac ui-scale'
uiscale_state() {
  local dll
  game_state
  [ -n "$GAME_DIR" ] || { [ "$(setting uiscale)" = on ] && echo nogame || echo off; return; }
  dll="$GAME_DIR/version.dll"
  if [ -f "$dll" ] && ! grep -aq "$UI_MARK" "$dll"; then echo foreign; return; fi
  if [ "$(setting uiscale)" != on ]; then echo off; return; fi
  if [ -f "$dll" ]; then echo on; else echo missing; fi
}
write_uiscale_ini() {
  sed -e "s/^scale=.*/scale=$(setting uiscale_size)/" \
    -e "s/^sans=.*/sans=$([ "$(setting uiscale_sans)" = on ] && echo cronos || echo keep)/" \
    -e "s/^cinema=.*/cinema=$([ "$(setting uiscale_cinema)" = on ] && echo 1 || echo 0)/" \
    "$COMP/ui-scale/gw2-ui-scale.ini" | put "$1" 644
}
# The addon in or out of the game folder, as the setting says (another program's version.dll is
# never touched); the registry override follows (apply_registry)
sync_uiscale() {
  local dll
  game_state
  [ -n "$GAME_DIR" ] || return 0
  dll="$GAME_DIR/version.dll"
  if [ -f "$dll" ] && ! grep -aq "$UI_MARK" "$dll"; then
    [ "$(setting uiscale)" != on ] || warn "The game folder has another version.dll (another addon?); the larger interface stays off."
    return 0
  fi
  if [ "$(setting uiscale)" = on ]; then
    say "The larger interface: version.dll and gw2-ui-scale.ini in the game folder"
    run install -m 644 "$COMP/ui-scale/version.dll" "$dll"
    write_uiscale_ini "$GAME_DIR/gw2-ui-scale.ini"
  else
    if [ -f "$dll" ]; then run rm -f "$dll"; say "Removed the larger interface's version.dll"; fi
    if [ -f "$GAME_DIR/gw2-ui-scale.ini" ]; then run rm -f "$GAME_DIR/gw2-ui-scale.ini"; fi
    if [ -f "$GAME_DIR/gw2-ui-scale.log" ] && [ -z "$DRY" ]; then
      mkdir -p "$LOGS" && mv -f "$GAME_DIR/gw2-ui-scale.log" "$LOGS/gw2-ui-scale-$(date '+%Y%m%d-%H%M%S').log"
    fi
  fi
}

# --- arcdps (deltaconnected's addon; Settings › Interface): downloaded on request from
# deltaconnected.com (never hosted or changed by GW2 on Mac) into the game folder as d3d11.dll,
# where it loads first (the d3d11/dxgi order for Gw2-64.exe, apply_registry) and passes the game's
# Direct3D 11 on to DXMT. It updates itself, so it is recognised by what it is, not by a hash: a PE
# whose export table has arcdps's extension API (addextension2) and that names arcdps. As dxgi.dll
# it counts too, and at the chain path (below). Its settings (addons/arcdps/) stay when it goes.
# Another file at those places (Nexus, a ReShade the app didn't place...) is never touched: state
# foreign.
ARCDPS_URL=https://www.deltaconnected.com/arcdps/x64
[ -z "$ROOT" ] || ARCDPS_URL="${GW2_ON_MAC_ARCDPS_URL:-$ARCDPS_URL}"
ARC_CHAIN=addons/arcdps/chain/d3d11.dll
ARCDPS_DLLS="d3d11.dll dxgi.dll $ARC_CHAIN"
# arcdps and the app's ReShade in one game folder. ADDONS_LAYOUT=together (addon_dll): alone, each
# is d3d11.dll; with both in, ReShade is d3d11.dll and arcdps is ARC_CHAIN, which ReShade loads
# itself through the [PROXY] keys of the ReShade folder's ReShade.ini (proxy_sync). Next to
# ReShade, arcdps as dxgi.dll didn't load in my sessions (#205, #208), so an arcdps that 0.1.4's
# development builds left as dxgi.dll moves to ARC_CHAIN too. ADDONS_LAYOUT=exclusive: each counts the other as a file in its
# way, and its switch refuses until the other is off.
ADDONS_LAYOUT=together
[ -z "$ROOT" ] || ADDONS_LAYOUT="${GW2_ON_MAC_ADDONS_LAYOUT:-$ADDONS_LAYOUT}"
PROXY_ON=0
# addon_dll <arcdps|reshade> <the other one in: on|off>: the addon's path in the game folder
addon_dll() { case "$1 $2 $ADDONS_LAYOUT" in "arcdps on together") echo "$ARC_CHAIN" ;; *) echo d3d11.dll ;; esac; }
# our_reshade <file>: the app's ReShade (the pinned file)
our_reshade() { [ -f "$1" ] && [ "$(sha256 "$1")" = "$RESHADE_DLL_SHA256" ]; }

pe32() { od -An -tu4 -j "$2" -N4 "$1" 2>/dev/null | tr -d ' ' || true; }   # <file> <offset>
pe16() { od -An -tu2 -j "$2" -N2 "$1" 2>/dev/null | tr -d ' ' || true; }
# pe_export_names <file>: the strings of a PE's export directory (the DLL's name and its export
# names, one a line); nothing for a file that isn't a PE or exports nothing
pe_export_names() {
  local f=$1 pe opt nsec optsz dd rva size s i va vs rs raw off=""
  [ "$(head -c 2 "$f" 2>/dev/null || true)" = MZ ] || return 0
  pe=$(pe32 "$f" 60)
  [ "$(bytes "$f" "${pe:-0}" 4 | od -An -tx1 | tr -d ' \n' || true)" = 50450000 ] || return 0
  nsec=$(pe16 "$f" $((pe + 6))) optsz=$(pe16 "$f" $((pe + 20))) opt=$((pe + 24))
  case "$(pe16 "$f" "$opt")" in
    523) dd=$((opt + 112)) ;;   # PE32+
    267) dd=$((opt + 96)) ;;    # PE32
    *) return 0 ;;
  esac
  rva=$(pe32 "$f" "$dd") size=$(pe32 "$f" $((dd + 4)))
  [ "${rva:-0}" -gt 0 ] && [ "${size:-0}" -gt 0 ] && [ "$size" -le 65536 ] || return 0
  s=$((opt + ${optsz:-0})) i=0
  while [ "$i" -lt "${nsec:-0}" ] && [ "$i" -lt 96 ]; do
    vs=$(pe32 "$f" $((s + 8))) va=$(pe32 "$f" $((s + 12))) rs=$(pe32 "$f" $((s + 16))) raw=$(pe32 "$f" $((s + 20)))
    vs=${vs:-0} va=${va:-0} rs=${rs:-0} raw=${raw:-0}
    [ "$vs" -ge "$rs" ] || vs=$rs
    if [ "$rva" -ge "$va" ] && [ "$rva" -lt $((va + vs)) ]; then off=$((raw + rva - va)); break; fi
    s=$((s + 40)) i=$((i + 1))
  done
  [ -n "$off" ] || return 0
  bytes "$f" "$off" "$size" | LC_ALL=C tr '\0' '\n' || true
}
# is_arcdps <file>
is_arcdps() {
  local names nl='
'
  [ -f "$1" ] || return 1
  names=$(pe_export_names "$1")
  case "$nl$names$nl" in *"${nl}addextension2${nl}"*) ;; *) return 1 ;; esac
  LC_ALL=C grep -aq arcdps "$1"
}
# arcdps_state: ARC (on: arcdps is in the game folder, as d3d11.dll or dxgi.dll; off; foreign:
# another program's d3d11.dll or dxgi.dll, ARC_FOREIGN its names, the app's ReShade too in the
# exclusive layout; nogame), ARC_DLL (arcdps's files)
arcdps_state() {
  local n
  ARC=off ARC_FOREIGN="" ARC_DLL=""
  game_state
  [ -n "$GAME_DIR" ] || { ARC=nogame; return 0; }
  for n in $ARCDPS_DLLS; do
    [ -f "$GAME_DIR/$n" ] || continue
    if is_arcdps "$GAME_DIR/$n"; then ARC=on ARC_DLL=${ARC_DLL:+$ARC_DLL }$n
    elif [ "$ADDONS_LAYOUT" = together ] && [ "$n" != "$ARC_CHAIN" ] && our_reshade "$GAME_DIR/$n"; then :
    else ARC_FOREIGN=${ARC_FOREIGN:+$ARC_FOREIGN }$n
    fi
  done
  [ "$ARC" = on ] || [ -z "$ARC_FOREIGN" ] || ARC=foreign
  return 0
}

# arcdps_move <from> <to>: arcdps renamed in the game folder, checked first (the file is arcdps,
# <to> is free; else nothing changes, status 1). One rename, so arcdps is under one name or the
# other whenever the script stops. ARC_MOVED: the new name.
arcdps_move() {
  local from="$GAME_DIR/$1" to="$GAME_DIR/$2"
  if ! is_arcdps "$from" || [ -e "$to" ] || [ -L "$to" ]; then
    log "arcdps: not renamed from $1 to $2 (not arcdps, or $2 is taken)"
    return 1
  fi
  [ -d "$(dirname "$to")" ] || run mkdir -p "$(dirname "$to")" || return 1
  run mv -n "$from" "$to" || return 1
  if [ -z "$DRY" ] && { [ -e "$from" ] || ! is_arcdps "$to"; }; then
    log "arcdps: the rename from $1 to $2 didn't happen"
    return 1
  fi
  ARC_MOVED=$2
  log "arcdps: $1 renamed to $2"
}

# arcdps_tidy <ReShade in: on|off>: arcdps under the name addon_dll gives (the caller holds the
# session's lock, and no session runs). arcdps updates itself and may write a new d3d11.dll while
# ReShade loads it from ARC_CHAIN: under two or three names, the newest file stays and the others
# go (all are arcdps; the name addon_dll gives wins a tie). A name that is taken leaves arcdps where
# it is. ARC_MOVED: the name arcdps was renamed to, if any.
arcdps_tidy() {
  local want newer n
  ARC_MOVED=""
  arcdps_state
  [ "$ARC" = on ] || return 0
  want=$(addon_dll arcdps "$1")
  case "$ARC_DLL" in
    *" "*)
      case " $ARC_DLL " in *" $want "*) newer=$want ;; *) newer=${ARC_DLL%% *} ;; esac
      for n in $ARC_DLL; do [ ! "$GAME_DIR/$n" -nt "$GAME_DIR/$newer" ] || newer=$n; done
      log "arcdps: in the game folder as ${ARC_DLL// / and } (it updated itself); keeping the newer $newer (sha256 $(sha256 "$GAME_DIR/$newer"))"
      for n in $ARC_DLL; do
        [ "$n" = "$newer" ] || { log "arcdps: removing $n (sha256 $(sha256 "$GAME_DIR/$n"))"; run rm -f "$GAME_DIR/$n"; }
      done
      ARC_DLL=$newer ;;
  esac
  [ "$ARC_DLL" = "$want" ] || arcdps_move "$ARC_DLL" "$want" || true
}

# proxy_sync [off]: ReShade's [PROXY] keys in the ReShade folder's ReShade.ini (ReShade reads them
# from its own ini at its start, source/dll_main.cpp at v6.8.0), on exactly when the app's ReShade
# is d3d11.dll and arcdps is ARC_CHAIN in the together layout: EnableProxyLibrary=1 and
# ProxyLibrary=ARC_CHAIN's Windows path, so ReShade loads arcdps in place of system32's d3d11.dll.
# Else EnableProxyLibrary=0 where the file has the key (with off: always, before a step takes
# either file away). The keys on with no arcdps there would leave the game without Direct3D 11, so
# the files go in before the keys go on, and the keys go off before a file goes. Only those keys
# change (ini_set); the caller holds the session's lock. PROXY_ON: 1 when on. Status 1 when the
# ini can't be written.
proxy_sync() {
  local want=0 ini="$RS/ReShade.ini"
  if [ "${1:-}" != off ] && [ "$ADDONS_LAYOUT" = together ] && our_reshade "$GAME_DIR/d3d11.dll" &&
    is_arcdps "$GAME_DIR/$ARC_CHAIN"; then want=1; fi
  PROXY_ON=0
  if [ "$want" = 1 ]; then
    rs_safe "$ini" || return 1
    reshade_folder
    set -- EnableProxyLibrary=1 "ProxyLibrary=$(proxy_path)"
  else
    [ -f "$ini" ] && grep -q EnableProxyLibrary "$ini" || return 0
    rs_safe "$ini" || return 1
    set -- EnableProxyLibrary=0
  fi
  if [ ! -f "$ini" ]; then
    [ -n "$DRY" ] || return 1
    echo "[dry-run] $* in $ini"
  elif ! ini_set "$ini" PROXY "$@" | cmp -s - "$ini"; then
    ini_set "$ini" PROXY "$@" | put "$ini" 644 || return 1
    log "ReShade.ini: [PROXY] $*"
  fi
  PROXY_ON=$want
}
# proxy_path: ARC_CHAIN as the game sees it (C:\ in the bottle, else Z:\; a comma doubled, as
# ReShade's ini reads it)
proxy_path() {
  case "$GAME_DIR" in
    "$BOTTLE/drive_c/"*) printf 'C:\\%s' "${GAME_DIR#"$BOTTLE/drive_c/"}/$ARC_CHAIN" | tr '/' '\\' | sed 's/,/,,/g' ;;
    *) winpath "$GAME_DIR/$ARC_CHAIN" ;;
  esac
}
# proxy_enabled <ini>: [PROXY] EnableProxyLibrary is on in it, as ReShade 6.8.0 reads it
# (source/ini_file.cpp, ini_file.hpp): a repeated key appends its values and ReShade takes the
# first, a value splits at a single comma, an empty value adds nothing, and a bool is on when
# strtol gives a number other than 0 or the value is true, True or TRUE
proxy_enabled() {
  LC_ALL=C awk '
    function strip(s, c) {
      while (s != "" && index(c, substr(s, 1, 1))) s = substr(s, 2)
      while (s != "" && index(c, substr(s, length(s), 1))) s = substr(s, 1, length(s) - 1)
      return s }
    { t = strip($0, " \t\r"); if (NR == 1 && substr(t, 1, 3) == "\357\273\277") t = substr(t, 4)
      if (substr(t, 1, 1) == "[") { i = index(t, "]"); sec = strip(i ? substr(t, 1, i - 1) : t, " \t[]"); next }
      i = index(t, "=")
      if (found || sec != "PROXY" || !i || strip(substr(t, 1, i - 1), " \t") != "EnableProxyLibrary") next
      v = strip(substr(t, i + 1), " \t")
      if (v == "") next
      j = index(v, ","); if (j) v = substr(v, 1, j - 1)
      found = 1 }
    END {
      on = v == "true" || v == "True" || v == "TRUE"
      if (!on && match(v, /^[+-]?[0-9]+/)) { d = substr(v, 1, RLENGTH); gsub(/[^0-9]/, "", d); on = d ~ /[1-9]/ }
      exit !on }' "$1"
}
# proxy_safe: ReShade won't look for arcdps where it isn't: the app's ReShade isn't d3d11.dll, or its
# keys are off, or they are on with arcdps at their path. Only reads; Play checks it before the
# start, since a game whose ReShade loads a missing file has no Direct3D 11.
proxy_safe() {
  local ini="$RS/ReShade.ini"
  our_reshade "$GAME_DIR/d3d11.dll" && [ -f "$ini" ] && proxy_enabled "$ini" || return 0
  is_arcdps "$GAME_DIR/$ARC_CHAIN" && ini_set "$ini" PROXY EnableProxyLibrary=1 "ProxyLibrary=$(proxy_path)" | cmp -s - "$ini"
}
# proxy_refusal <what stays>: the sentence for an ini that can't be written
proxy_refusal() { echo "GW2 on Mac couldn't change ReShade's settings ($RS/ReShade.ini), so $1. Try again (details in $LOGS/install.log)."; }

# sync_arcdps: arcdps under the name addon_dll gives, and ReShade's [PROXY] keys to match the files
# (proxy_sync), before Play, at Install and at Repair; never while a session runs or starts. Keys
# that stay on with no arcdps at their path stop the start.
sync_arcdps() {
  [ -n "$DRY" ] || [ -x "$LOCKER" ] || return 0
  registry_lock || return 0
  if session_running; then registry_unlock; return 0; fi
  reshade_state
  arcdps_tidy "$([ "$RSH" = on ] && echo on || echo off)"
  if ! proxy_sync; then
    proxy_safe || die "$(proxy_refusal "ReShade would look for arcdps where it isn't, and the game would have no Direct3D 11")"
    warn "$(proxy_refusal "ReShade doesn't load arcdps this time")"
  fi
  registry_unlock
}

# set arcdps on|off (cmd_set): only while no session runs or starts (the session's lock, as the
# registry writes take it)
set_arcdps() {
  local dir="$CACHE/downloads/arcdps" sum want got n tmp gone=""

  arcdps_state
  [ "$ARC" != nogame ] || die "Guild Wars 2 is not installed yet: arcdps goes into its folder once it is."
  ! session_running || die "Quit Guild Wars 2 and Steam first: arcdps goes into or out of the game folder only while they are closed."
  registry_lock || die "A game session is starting. Try again once Guild Wars 2 and Steam have quit."
  if [ "$1" = off ]; then
    # (ReShade's keys off first: they never point at a file that is gone)
    proxy_sync off || die "$(proxy_refusal "arcdps stays in")"
    for n in $ARCDPS_DLLS; do
      if is_arcdps "$GAME_DIR/$n"; then run rm -f "$GAME_DIR/$n"; gone=${gone:+$gone and }$n; fi
    done
    registry_unlock
    apply_registry
    if [ -n "$gone" ]; then
      say "arcdps removed from the game folder ($gone); its settings stay in addons/arcdps"
      echo "@done arcdps is off: its $gone is out of the game folder. Its settings stay in addons/arcdps for next time."
    elif [ -n "$ARC_FOREIGN" ]; then
      echo "@done arcdps isn't in the game folder. The other $ARC_FOREIGN there (another addon?) stays as it is."
    else
      echo "@done arcdps isn't in the game folder."
    fi
    return 0
  fi
  case "$ARC" in
    on)
      proxy_sync || die "$(proxy_refusal "ReShade doesn't load arcdps")"
      registry_unlock; echo "@done arcdps is already in the game folder ($ARC_DLL)."; return 0 ;;
    foreign)
      reshade_state
      case "$RSH" in
        on) [ "$ADDONS_LAYOUT" != exclusive ] || die "ReShade is in the game folder as $RSH_DLL. Turn ReShade off first, then turn arcdps on." ;;
        foreign) die "The game folder has a ReShade that GW2 on Mac didn't put there ($RSH_DLL). GW2 on Mac leaves it alone, so it can't add arcdps: remove that file first." ;;
      esac
      die "The game folder has another $ARC_FOREIGN (Nexus or another addon?). GW2 on Mac leaves it alone, so it can't add arcdps: remove that file, or add arcdps through that addon." ;;
  esac
  # (its place: ARC_CHAIN next to the app's ReShade in the together layout)
  reshade_state
  n=$(addon_dll arcdps "$([ "$RSH" = on ] && echo on || echo off)")
  tmp="$GAME_DIR/$(dirname "$n")/.$(basename "$n").gw2om-new"
  if [ -n "$DRY" ]; then
    echo "[dry-run] download $ARCDPS_URL/d3d11.dll, check it against $ARCDPS_URL/d3d11.dll.md5sum, put it into $GAME_DIR/$n"
    echo "@done arcdps would be in the game folder."
    return 0
  fi
  trap 'rm -rf "$CACHE/downloads/arcdps"; unlock' EXIT
  step "Downloading arcdps from deltaconnected.com"
  rm -rf "$dir" && mkdir -p "$dir"
  sum=$(curl -fsSL --connect-timeout 20 --max-time 60 --max-filesize 4096 "$ARCDPS_URL/d3d11.dll.md5sum" 2>>"$LOGFILE") ||
    die "The download of arcdps's checksum from $ARCDPS_URL/d3d11.dll.md5sum failed. Check your internet connection and try again."
  want=$(printf '%s\n' "$sum" | awk 'NR == 1 { print tolower($1) }')
  case "$want" in
    *[!0-9a-f]*|"") die "$ARCDPS_URL/d3d11.dll.md5sum is not a checksum (a captive portal, proxy or content filter in the way?). Try again." ;;
  esac
  [ ${#want} = 32 ] || die "$ARCDPS_URL/d3d11.dll.md5sum is not a checksum (a captive portal, proxy or content filter in the way?). Try again."
  download "$ARCDPS_URL/d3d11.dll" "$dir/d3d11.dll" arcdps
  got=$(md5 -q "$dir/d3d11.dll")
  [ "$got" = "$want" ] ||
    die "The arcdps download is not the file deltaconnected.com publishes: its md5 is $got, the published one $want. Something on the way changes it (a proxy, VPN, antivirus or content filter), or arcdps was updated meanwhile. Try again."
  is_arcdps "$dir/d3d11.dll" || die "The file from $ARCDPS_URL/d3d11.dll is not arcdps. Try again later."
  # (no session can start meanwhile: this holds its lock)
  arcdps_state
  [ "$ARC" = off ] && [ ! -e "$GAME_DIR/$n" ] && [ ! -L "$GAME_DIR/$n" ] || die "The game folder changed during the download ($ARC). Try again."
  [ -d "$(dirname "$tmp")" ] || run mkdir -p "$(dirname "$tmp")"
  run install -m 644 "$dir/d3d11.dll" "$tmp"
  run mv -f "$tmp" "$GAME_DIR/$n"
  log "arcdps: $ARCDPS_URL/d3d11.dll into $GAME_DIR/$n (md5 $got, sha256 $(sha256 "$GAME_DIR/$n"))"
  # (the file is in: now ReShade's keys; if they can't go on, arcdps goes out again)
  if ! proxy_sync; then
    run rm -f "$GAME_DIR/$n"
    die "$(proxy_refusal "arcdps stays out")"
  fi
  registry_unlock
  apply_registry
  echo "@done arcdps is in the game folder ($n from deltaconnected.com). It loads the next time the game starts, and from then on it updates itself.$([ "$PROXY_ON" = 0 ] || echo " ReShade loads arcdps itself now, so both load.")"
}

# --- ReShade (crosire's post-processing; Settings › Interface): downloaded on request, never hosted
# or changed by GW2 on Mac. Three files go into the game folder: ReShade64.dll as d3d11.dll, where
# it loads first (the d3d11/dxgi order, apply_registry) and passes the game's Direct3D 11 on to
# DXMT; Microsoft's d3dcompiler_47.dll, because Wine's own compiler can't compile ReShade's effects
# (under Wine ReShade loads it by name, so the game folder's copy wins with the native-first
# override, apply_registry); and a ReShade.ini with only [INSTALL] BasePath, which ReShade reads
# next to the game's exe before anything else (get_base_path, source/dll_main.cpp at v6.8.0). It
# points at the ReShade folder in the app's folder, so ReShade's own ini, log, presets, shaders,
# textures and screenshots live outside the bottle: a new bottle, Repair or Steam's file check
# costs the player nothing, and Uninstall leaves them. One pinned version per app release: the
# ReShade in the game folder is the app's when it is that exact file, and any other DLL exporting
# ReShadeRegisterAddon is a ReShade the app didn't place (foreign), never touched.
RESHADE_VERSION=6.8.0
RESHADE_URL=https://reshade.me/downloads/ReShade_Setup_6.8.0.exe
RESHADE_SIZE=4075064
RESHADE_SHA256=207aea16205fbf952bc8fe1879966672454cf04002e7ad34237c7990a5b3c0b4
RESHADE_DLL_SHA256=b2945c29e7095491a901746b400e58db9b1592ab092bacf2a888ce37f02d08da
# Microsoft's compiler (10.0.17134.12, Microsoft-signed), when the game has no copy in bin64/cef
COMPILER_URL=https://raw.githubusercontent.com/mozilla/fxc2/9aba9b11079303d5577e0e3eb455f4d00f3b5946/dll/d3dcompiler_47.dll
COMPILER_SIZE=4346120
COMPILER_SHA256=4432bbd1a390874f3f0a503d45cc48d346abc3a8c0213c289f4b615bf0ee84f3
# The two packs ReShade's installer picks by default, at fixed commits: crosire's standard effects
# (the slim branch: ReShade.fxh and ReShadeUI.fxh, which almost every effect includes) and SweetFX
RESHADE_SHADERS_URL=https://github.com/crosire/reshade-shaders/archive/fd0022170615ce0d8162d219bff07232fa6dd84f.zip
SWEETFX_URL=https://github.com/CeeJayDK/SweetFX/archive/93ddf39b357f5da534ed6d34ba4ec8cc7dcfa361.zip
PACK_DOWNLOAD_MAX=$((64 * 1048576))
PACK_LIMIT=$((256 * 1048576))
PACK_MAX_FILES=10000
if [ -n "$ROOT" ]; then
  RESHADE_URL="${GW2_ON_MAC_RESHADE_URL:-$RESHADE_URL}" RESHADE_SIZE="${GW2_ON_MAC_RESHADE_SIZE:-$RESHADE_SIZE}"
  RESHADE_SHA256="${GW2_ON_MAC_RESHADE_SHA256:-$RESHADE_SHA256}" RESHADE_DLL_SHA256="${GW2_ON_MAC_RESHADE_DLL_SHA256:-$RESHADE_DLL_SHA256}"
  COMPILER_URL="${GW2_ON_MAC_COMPILER_URL:-$COMPILER_URL}" COMPILER_SIZE="${GW2_ON_MAC_COMPILER_SIZE:-$COMPILER_SIZE}"
  COMPILER_SHA256="${GW2_ON_MAC_COMPILER_SHA256:-$COMPILER_SHA256}"
  RESHADE_SHADERS_URL="${GW2_ON_MAC_RESHADE_SHADERS_URL:-$RESHADE_SHADERS_URL}" SWEETFX_URL="${GW2_ON_MAC_SWEETFX_URL:-$SWEETFX_URL}"
  PACK_LIMIT="${GW2_ON_MAC_PACK_LIMIT:-$PACK_LIMIT}" PACK_MAX_FILES="${GW2_ON_MAC_PACK_MAX_FILES:-$PACK_MAX_FILES}"
fi
RS="$APPDIR/ReShade"                  # ReShade's folder (its BasePath)
RS_CACHE="$CACHE/reshade"             # its compiled effects (IntermediateCachePath)
RS_DOWNLOADS="$CACHE/downloads/reshade"   # the checked ReShade64.dll (and fxc2's compiler) for Play and Repair
RS_PACKS="$RS/.packs"                 # "SweetFX" once an On has brought it: not again after a player deleted it
# the sha256 of the d3dcompiler_47.dll the app put next to Gw2-64.exe (Off removes only that one)
RS_COMPILER_RECORD="$APPDIR/reshade-compiler"

pe_has_export() {   # <file> <name>
  local nl='
'
  case "$nl$(pe_export_names "$1")$nl" in *"$nl$2$nl"*) return 0 ;; esac
  return 1
}
pe_is64() {   # <file>: an x86_64 PE (PE32+)
  local pe
  [ "$(head -c 2 "$1" 2>/dev/null || true)" = MZ ] || return 1
  pe=$(pe32 "$1" 60)
  [ "$(bytes "$1" "${pe:-0}" 4 | od -An -tx1 | tr -d ' \n' || true)" = 50450000 ] &&
    [ "$(pe16 "$1" $((pe + 4)))" = 34404 ] && [ "$(pe16 "$1" $((pe + 24)))" = 523 ]
}
is_reshade() { [ -f "$1" ] && pe_has_export "$1" ReShadeRegisterAddon; }
# winpath <path>: the path as Wine sees it through Z: (a comma doubled, as ReShade's ini reads it)
winpath() { printf 'Z:%s' "$1" | tr '/' '\\' | sed 's/,/,,/g'; }
reshade_game_ini() { printf '[INSTALL]\nBasePath=%s\n' "$(winpath "$RS")"; }
# the game folder's ReShade.ini is the app's: the two lines it writes and nothing else
our_game_ini() {
  awk 'NR == 1 && $0 == "[INSTALL]" { a = 1 } NR == 2 && /^BasePath=/ { b = 1 } END { exit !(a && b && NR == 2) }' "$GAME_DIR/ReShade.ini" 2>/dev/null
}

# reshade_state: RSH (on: the app's ReShade is in the game folder, as d3d11.dll or dxgi.dll;
# foreign: another ReShade is; blocked: another program's d3d11.dll or dxgi.dll is in the way, arcdps
# too in the exclusive layout; off; nogame), RSH_DLL (the ReShade's file), RSH_BLOCKER (the other
# files' names)
reshade_state() {
  local n foreign=""
  RSH=off RSH_DLL="" RSH_BLOCKER=""
  game_state
  [ -n "$GAME_DIR" ] || { RSH=nogame; return 0; }
  for n in $ARCDPS_DLLS; do
    [ -f "$GAME_DIR/$n" ] || continue
    if [ "$n" != "$ARC_CHAIN" ] && our_reshade "$GAME_DIR/$n"; then RSH_DLL=${RSH_DLL:+$RSH_DLL }$n
    elif [ "$n" != "$ARC_CHAIN" ] && is_reshade "$GAME_DIR/$n"; then foreign=${foreign:+$foreign }$n
    elif [ "$ADDONS_LAYOUT" = together ] && is_arcdps "$GAME_DIR/$n"; then :
    else RSH_BLOCKER=${RSH_BLOCKER:+$RSH_BLOCKER }$n
    fi
  done
  if [ -n "$RSH_DLL" ]; then RSH=on
  elif [ -n "$foreign" ]; then RSH=foreign RSH_DLL=$foreign
  elif [ -n "$RSH_BLOCKER" ]; then RSH=blocked
  fi
  return 0
}
# reshade_refusal: why ReShade can't go in (foreign, blocked)
reshade_refusal() {
  case "$RSH" in
    foreign) echo "The game folder has a ReShade that GW2 on Mac didn't put there ($RSH_DLL). GW2 on Mac leaves it alone: remove that file to turn ReShade on here." ;;
    blocked)
      arcdps_state
      if [ "$ADDONS_LAYOUT" = exclusive ] && [ "$ARC" = on ]; then
        echo "arcdps is in the game folder as $ARC_DLL. Turn arcdps off first, then turn ReShade on."
      else
        echo "The game folder has another ${RSH_BLOCKER// / and } (Nexus or another addon?). GW2 on Mac leaves it alone, so it can't add ReShade: remove that file first."
      fi ;;
  esac
}
reshade_lines() {   # (status, settings)
  reshade_state
  echo "reshade_state=$RSH"
  echo "reshade_version=$RESHADE_VERSION"
  echo "reshade_dll=$RSH_DLL"
  echo "reshade_blocker=$RSH_BLOCKER"
  echo "reshade_folder=$RS"
  echo "addons_layout=$ADDONS_LAYOUT"
}

# check_download <file> <label> <magic, hex> [<size> <sha256>]: a download is the file: not a web
# page or something else, and a pinned one is that exact file (else it is removed and the player
# told what failed)
check_download() {
  local f=$1 label=$2 magic=$3 size=${4:-} sha=${5:-} got start actual
  got=$(stat -f %z "$f")
  if [ "$(head -c $((${#magic} / 2)) "$f" | od -An -tx1 | tr -d ' \n')" != "$magic" ]; then
    start=$(head -c 200 "$f" | LC_ALL=C tr -c '[:print:]' ' ' | tr -s ' ')
    log "not the file: $got bytes starting with: $start"
    rm -f "$f"
    case "$start" in
      *[Hh][Tt][Mm][Ll]*|*'<?xml'*) die "The download of $label brought a web page instead of the file. A captive portal (hotel or public Wi-Fi), a proxy, a VPN or a content filter is in the way: log in to the network or turn it off, then try again." ;;
    esac
    die "The download of $label brought something else than the file. A proxy, VPN or content filter may be in the way. Try again."
  fi
  [ -n "$sha" ] || return 0
  actual=$(sha256 "$f")
  if [ "$got" != "$size" ] || [ "$actual" != "$sha" ]; then
    log "not the expected file: $got bytes (expected $size), sha256 $actual (expected $sha)"
    rm -f "$f"
    die "The download of $label is not the file GW2 on Mac expects: $(thousands "$got") bytes with a sha256 starting ${actual:0:12}, instead of $(thousands "$size") bytes starting ${sha:0:12}. Something on the way changes it (a proxy, VPN, antivirus or content filter). Try again."
  fi
}

# unpack_pack <zip or folder> <pack> <into> [import]: a pack of ReShade effects into
# <into>/Shaders/<pack>/ and <into>/Textures/<pack>/, which must not exist yet (a staging folder of
# the caller's, moved into the ReShade folder afterwards): the contents of each folder named Shaders
# or Textures in it, at any depth, which is the layout of every pack on ReShade's list. Only regular
# files, and of those only .fx and .fxh from Shaders and images from Textures; at most PACK_LIMIT
# bytes, from a pack of at most PACK_MAX_FILES files. A path that climbs out (..), an absolute path
# or a link in a zip refuses the whole pack (what was written by then stays in <into>). Nothing is
# extracted by its own path: each file is read on its own (unzip -p) into a path made here.
# With import (reshade import), also the files outside those folders: .fx and .fxh into
# Shaders/<pack>/ and images into Textures/<pack>/ by their names, every .ini into <into>/Presets/
# by its name (for the caller to check), and no refusal of a pack without effects.
# PACK_FILES, PACK_IMAGES, PACK_PRESETS: the effect files, images and .ini files unpacked.
unpack_pack() {
  local src=$1 pack=$2 into=$3 mode=${4:-} list plan line kind rel name dest n rc left tab nl
  tab=$(printf '\t') nl='
'
  case "$pack" in ""|.*|*[!A-Za-z0-9._\ -]*) die "\"$pack\" can't be the name of a pack of effects: use letters, digits, spaces, dots, dashes and underscores." ;; esac
  # (made here, so no link in them leads elsewhere)
  for n in Shaders Textures; do
    [ ! -e "$into/$n/$pack" ] && [ ! -L "$into/$n/$pack" ] || die "GW2 on Mac unpacks $pack only into a new folder, and $into/$n/$pack is there already."
  done
  # "<kind> <bytes> <path>" lines (kind f: a file, d: a folder, l: a link; "+" alone: more than
  # PACK_MAX_FILES files)
  if [ -d "$src" ] && [ ! -L "$src" ]; then
    # (find doesn't follow links, so a linked folder's files aren't in it; a name with a line break
    # would break the lines. Unreadable folders are left out.)
    list=$(cd "$src" && find . -type f ! -path "*$nl*" 2>>"$LOGFILE" |
      LC_ALL=C awk -v max="$PACK_MAX_FILES" 'NR > max { print "+"; exit } { sub(/^\.\//, ""); print "f 0 " $0 }') || true
  else
    n=$(unzip -Zt "$src" 2>>"$LOGFILE" | sed -n 's/^\([0-9][0-9]*\) files*,.*/\1/p') || true
    [ -n "$n" ] || die "$pack is not a zip archive GW2 on Mac can read. Try again."
    if [ "$n" -gt "$PACK_MAX_FILES" ]; then list="+"
    else
      list=$(unzip -Z "$src" 2>>"$LOGFILE" | LC_ALL=C awk '$2 ~ /^[0-9]+\.[0-9]+$/ && NF >= 9 {
          name = $0; sub(/^[^ ]+ +[^ ]+ +[^ ]+ +[^ ]+ +[^ ]+ +[^ ]+ +[^ ]+ +[^ ]+ /, "", name)
          k = substr($1, 1, 1)
          print (k == "l" ? "l" : (k == "d" || name ~ /\/$/) ? "d" : "f"), $4, name }') ||
        die "$pack is not a zip archive GW2 on Mac can read. Try again."
    fi
  fi
  # what goes where: "<S|T|P> <bytes> <path in the pack's folder><tab><path>", after a "= <bytes>"
  # line; "x"/"l" and the path alone, or "+", for a refusal
  plan=$(printf '%s\n' "$list" | LC_ALL=C awk -v imp="$mode" '
    { k = $1; name = $0; sub(/^[^ ]+ [^ ]+ /, "", name)
      if (k == "") next
      if (k == "+") { refused = "+"; exit }
      if (substr(name, 1, 1) == "/" || index("/" name "/", "/../")) { refused = "x " name; exit }
      if (k == "l") { refused = "l " name; exit }
      if (k != "f") next
      # (unzip may take a backslash for an escape; control characters would break the lines)
      if (index(name, "\\") || name ~ /[[:cntrl:]]/) next
      n = split(name, p, "/"); d = ""
      for (i = 1; i <= n; i++) if (p[i] == "" || p[i] == ".") next
      if (index(p[n], ".") == 0) next
      e = tolower(p[n]); sub(/^.*\./, "", e)
      if (imp != "" && e == "ini") { total += $2; out = out "P " $2 " " p[n] "\t" name "\n"; next }
      for (i = 1; i < n; i++) { q = tolower(p[i]); if (q == "shaders" || q == "textures") { d = q; break } }
      if (d != "") { rel = p[i + 1]; for (j = i + 2; j <= n; j++) rel = rel "/" p[j] }
      else if (imp != "") { rel = p[n]; d = (e == "fx" || e == "fxh") ? "shaders" : "textures" }
      else next
      if (d == "shaders" && e != "fx" && e != "fxh") next
      if (d == "textures" && e !~ /^(png|jpg|jpeg|bmp|tga|dds|hdr)$/) next
      total += $2; out = out (d == "shaders" ? "S" : "T") " " $2 " " rel "\t" name "\n" }
    END { if (refused != "") print refused; else printf "= %.0f\n%s", total, out }')
  case "$plan" in
    +) die "$pack has more than $PACK_MAX_FILES files in it, so GW2 on Mac doesn't unpack it." ;;
    x\ *) die "$pack has a file whose path leaves its folder (${plan#x }), so GW2 on Mac doesn't unpack it." ;;
    l\ *) die "$pack has a link in it (${plan#l }), so GW2 on Mac doesn't unpack it." ;;
  esac
  left=$PACK_LIMIT
  n=$(printf '%s\n' "$plan" | sed -n '1s/^= //p')
  [ "${n:-0}" -le "$left" ] || die "$pack unpacks to more than $(mb "$PACK_LIMIT") MB, so GW2 on Mac doesn't unpack it."
  PACK_FILES=0 PACK_IMAGES=0 PACK_PRESETS=0
  while IFS= read -r line; do
    kind=${line%% *}
    case "$kind" in S) dest="$into/Shaders/$pack" ;; T) dest="$into/Textures/$pack" ;; P) dest="$into/Presets" ;; *) continue ;; esac
    line=${line#* }; line=${line#* }
    rel=${line%%"$tab"*} name=${line#*"$tab"}
    dest="$dest/$rel"
    mkdir -p "$(dirname "$dest")" 2>/dev/null || die "$pack has files GW2 on Mac can't unpack ($name)."
    rc=0
    if [ -d "$src" ]; then
      head -c $((left + 1)) <"$src/$name" >"$dest" 2>>"$LOGFILE" || rc=$?
    else
      # (unzip takes the name for a pattern, and a leading dash for an option: each of those
      # characters in brackets matches only itself)
      unzip -p "$src" "$(printf '%s' "$name" | sed 's/[[*?]/[&]/g; s/^-/[-]/')" 2>>"$LOGFILE" | head -c $((left + 1)) >"$dest" || rc=$?
    fi
    n=$(stat -f %z "$dest")
    [ "$n" -le "$left" ] || die "$pack unpacks to more than $(mb "$PACK_LIMIT") MB, so GW2 on Mac doesn't unpack it."
    [ "$rc" = 0 ] || die "$pack is damaged: $name could not be read. Try again."
    left=$((left - n))
    case "$kind" in S) PACK_FILES=$((PACK_FILES + 1)) ;; T) PACK_IMAGES=$((PACK_IMAGES + 1)) ;; P) PACK_PRESETS=$((PACK_PRESETS + 1)) ;; esac
  done <<EOF
$plan
EOF
  [ "$PACK_FILES" -gt 0 ] || [ -n "$mode" ] || die "$pack has no ReShade effects in it (no .fx or .fxh files in a Shaders folder)."
  log "unpacked $pack from $src: $PACK_FILES effect files, $PACK_IMAGES images, $PACK_PRESETS .ini files, $((PACK_LIMIT - left)) bytes in all"
}

# reshade_fetch: the checked ReShade64.dll in the cache, downloaded (the installer, checked, then the
# DLL out of the zip appended to it) unless it is there
reshade_dll_cached() { [ -f "$RS_DOWNLOADS/ReShade64.dll" ] && [ "$(sha256 "$RS_DOWNLOADS/ReShade64.dll")" = "$RESHADE_DLL_SHA256" ]; }
reshade_fetch() {
  local exe dll="$RS_DOWNLOADS/ReShade64.dll" rc=0
  exe="$RS_DOWNLOADS/$(basename "$RESHADE_URL")"
  if reshade_dll_cached; then say "ReShade: using the checked ReShade64.dll in the cache"; return 0; fi
  step "Downloading ReShade $RESHADE_VERSION from reshade.me"
  download "$RESHADE_URL" "$exe" ReShade "$RESHADE_SIZE"
  check_download "$exe" ReShade 4d5a "$RESHADE_SIZE" "$RESHADE_SHA256"
  # (unzip warns about the installer's own bytes in front of the zip: status 1)
  unzip -p "$exe" ReShade64.dll 2>>"$LOGFILE" | head -c 67108864 >"$dll.part" || rc=$?
  log "unzip ReShade64.dll: status $rc, $(stat -f %z "$dll.part") bytes"
  rm -f "$exe"
  [ -s "$dll.part" ] || { rm -f "$dll.part"; die "The ReShade installer from reshade.me has no ReShade64.dll in it. Try again later."; }
  if [ "$(sha256 "$dll.part")" != "$RESHADE_DLL_SHA256" ] || ! is_reshade "$dll.part"; then
    log "ReShade64.dll is not the expected one: sha256 $(sha256 "$dll.part")"
    rm -f "$dll.part"
    die "The ReShade64.dll in the installer from reshade.me is not the ReShade $RESHADE_VERSION GW2 on Mac expects. Try again later."
  fi
  mv -f "$dll.part" "$dll"
  log "ReShade: $dll checked (sha256 $RESHADE_DLL_SHA256)"
}

# reshade_compiler [download]: COMPILER_SRC, the d3dcompiler_47.dll to put next to Gw2-64.exe: the
# game's own (bin64/cef, which comes with the game's Chromium) if it is an x86_64 DLL that exports
# D3DCompile, else mozilla/fxc2's in the cache, downloaded with "download"; empty without one
reshade_compiler() {
  local cef="$GAME_DIR/bin64/cef/d3dcompiler_47.dll" f="$RS_DOWNLOADS/d3dcompiler_47.dll"
  COMPILER_SRC=""
  if [ -f "$cef" ] && pe_is64 "$cef" && pe_has_export "$cef" D3DCompile; then COMPILER_SRC=$cef; return 0; fi
  if [ -f "$f" ] && [ "$(sha256 "$f")" = "$COMPILER_SHA256" ]; then COMPILER_SRC=$f; return 0; fi
  [ "${1:-}" = download ] || return 0
  step "Downloading Microsoft's shader compiler from github.com/mozilla/fxc2"
  download "$COMPILER_URL" "$f" "Microsoft's shader compiler" "$COMPILER_SIZE"
  check_download "$f" "Microsoft's shader compiler" 4d5a "$COMPILER_SIZE" "$COMPILER_SHA256"
  COMPILER_SRC=$f
}

# The ReShade folder, its compiled effects' folder (ReShade uses %TEMP% when that one is missing)
# and, if it has none, a starting ReShade.ini (ReShade's and the player's from then on; keys as
# ReShade 6.8.0 reads them, source/runtime.cpp and runtime_gui.cpp). Relative paths start at the
# folder. The overlay key is Home (fn + Left Arrow on a MacBook).
reshade_folder() {
  local d
  for d in "$RS" "$RS/Presets" "$RS/Shaders" "$RS/Textures" "$RS/Screenshots" "$RS_CACHE"; do
    [ -d "$d" ] || run mkdir -p "$d"
  done
  [ ! -e "$RS/ReShade.ini" ] || return 0
  {
    printf '[GENERAL]\n'
    printf '%s\n' 'EffectSearchPaths=.\Shaders\**' 'TextureSearchPaths=.\Textures\**' 'PresetPath=.\Presets\ReShadePreset.ini'
    printf 'IntermediateCachePath=%s\n' "$(winpath "$RS_CACHE")"
    printf '\n[INPUT]\nKeyOverlay=36,0,0,0\n\n[SCREENSHOT]\n'
    printf '%s\n' 'SavePath=.\Screenshots'
  } | put "$RS/ReShade.ini" 644
}

# reshade_place: what is missing of the three into the game folder, the DLL last (RSH, COMPILER_SRC
# set). A d3dcompiler_47.dll there stays as it is, the player's or the app's. The last steps move
# arcdps to its place next to ReShade (ARC_CHAIN), put ReShade's DLL in, and turn ReShade's
# [PROXY] keys on (proxy_sync); if a step fails, the ones before are undone.
reshade_place() {
  local n tmp
  if [ ! -e "$GAME_DIR/d3dcompiler_47.dll" ] && [ -n "$COMPILER_SRC" ]; then
    run install -m 644 "$COMPILER_SRC" "$GAME_DIR/.d3dcompiler_47.dll.gw2om-new"
    run mv -f "$GAME_DIR/.d3dcompiler_47.dll.gw2om-new" "$GAME_DIR/d3dcompiler_47.dll"
    [ -n "$DRY" ] || sha256 "$GAME_DIR/d3dcompiler_47.dll" >"$RS_COMPILER_RECORD"
    log "ReShade: $COMPILER_SRC into $GAME_DIR/d3dcompiler_47.dll"
  fi
  [ -e "$GAME_DIR/ReShade.ini" ] || reshade_game_ini | put "$GAME_DIR/ReShade.ini" 644
  [ "$RSH" = off ] || return 0
  n=$(addon_dll reshade on)
  tmp="$GAME_DIR/.$n.gw2om-new"
  arcdps_tidy on
  test_pause arcdps-moved
  # (checked one by one: errexit doesn't stop a failing step inside a condition)
  if { [ -z "$DRY" ] && { [ -e "$GAME_DIR/$n" ] || [ -L "$GAME_DIR/$n" ]; }; } ||
    ! run install -m 644 "$RS_DOWNLOADS/ReShade64.dll" "$tmp" || ! run mv -f "$tmp" "$GAME_DIR/$n"; then
    rm -f "$tmp"
    [ -z "$ARC_MOVED" ] || arcdps_move "$ARC_MOVED" "$(addon_dll arcdps off)" || true
    die "GW2 on Mac couldn't put ReShade into the game folder as $n. Try again (details in $LOGS/install.log)."
  fi
  log "ReShade: ReShade64.dll $RESHADE_VERSION into $GAME_DIR/$n"
  if ! proxy_sync; then
    run rm -f "$GAME_DIR/$n"
    [ -z "$ARC_MOVED" ] || arcdps_move "$ARC_MOVED" "$(addon_dll arcdps off)" || true
    die "$(proxy_refusal "ReShade stays out of the game folder")"
  fi
}

# set reshade on|off (cmd_set): only while no session runs or starts (the session's lock, as set
# arcdps). On downloads and checks everything first, then makes the ReShade folder, and touches the
# game folder last.
set_reshade() {
  local stage="$RS_DOWNLOADS/packs" d p gone="" std sfx
  reshade_state
  [ "$RSH" != nogame ] || die "Guild Wars 2 is not installed yet: ReShade goes into its folder once it is."
  ! session_running || die "Quit Guild Wars 2 and Steam first: ReShade goes into or out of the game folder only while they are closed."
  registry_lock || die "A game session is starting. Try again once Guild Wars 2 and Steam have quit."
  if [ "$1" = off ]; then
    # (ReShade's keys off first: they never point at a file that is gone)
    proxy_sync off || die "$(proxy_refusal "ReShade stays in")"
    if [ "$RSH" = on ]; then
      for p in $RSH_DLL; do run rm -f "$GAME_DIR/$p"; gone=${gone:+$gone and }$p; done
    fi
    ! our_game_ini || run rm -f "$GAME_DIR/ReShade.ini"
    if [ -f "$RS_COMPILER_RECORD" ]; then
      if [ -f "$GAME_DIR/d3dcompiler_47.dll" ] && [ "$(sha256 "$GAME_DIR/d3dcompiler_47.dll")" = "$(cat "$RS_COMPILER_RECORD")" ]; then
        run rm -f "$GAME_DIR/d3dcompiler_47.dll"
      fi
      run rm -f "$RS_COMPILER_RECORD"
    fi
    write_settings reshade off
    # (last: arcdps back to the name it has alone)
    ARC_MOVED=""
    [ -z "$gone" ] || arcdps_tidy off
    registry_unlock
    apply_registry
    if [ -n "$gone" ]; then
      say "ReShade removed from the game folder ($gone); its folder stays: $RS"
      echo "@done ReShade is off: its $gone is out of the game folder.$([ -z "$ARC_MOVED" ] || echo " arcdps is $ARC_MOVED again.") Your presets and shaders stay in $RS."
    elif [ "$RSH" = foreign ]; then
      echo "@done GW2 on Mac didn't put the ReShade in the game folder ($RSH_DLL), so it stays as it is."
    elif [ "$RSH" = blocked ]; then
      echo "@done ReShade isn't in the game folder. The other ${RSH_BLOCKER// / and } there stays as it is."
    else
      echo "@done ReShade isn't in the game folder."
    fi
    return 0
  fi
  case "$RSH" in foreign|blocked) die "$(reshade_refusal)" ;; esac
  [ ! -e "$GAME_DIR/ReShade.ini" ] || our_game_ini ||
    die "The game folder has a ReShade.ini of its own. GW2 on Mac leaves it alone, so it can't add ReShade: move that file away first (ReShade's settings go into $RS)."
  if [ "$RSH" = on ] && [ -e "$GAME_DIR/d3dcompiler_47.dll" ] && [ -e "$GAME_DIR/ReShade.ini" ]; then
    reshade_folder
    proxy_sync || die "$(proxy_refusal "ReShade doesn't load arcdps")"
    write_settings reshade on
    registry_unlock
    apply_registry
    echo "@done ReShade is already in the game folder ($RSH_DLL)."
    return 0
  fi
  if [ -n "$DRY" ]; then
    echo "[dry-run] download $RESHADE_URL, check it, put its ReShade64.dll into $GAME_DIR/d3d11.dll with d3dcompiler_47.dll and ReShade.ini; the ReShade folder $RS"
    echo "@done ReShade would be in the game folder."
    return 0
  fi
  trap 'rm -rf "$RS_DOWNLOADS/packs"; rm -f "$RS_DOWNLOADS"/*.part "$RS_DOWNLOADS"/*.zip "$RS_DOWNLOADS"/*.exe; unlock' EXIT
  mkdir -p "$RS_DOWNLOADS"
  rm -rf "$stage"
  [ "$RSH" = on ] || reshade_fetch
  COMPILER_SRC=""
  [ -e "$GAME_DIR/d3dcompiler_47.dll" ] || reshade_compiler download
  # The standard effects whenever Shaders has no ReShade.fxh, which almost every effect includes
  # (an import may have filled Shaders before the first On); SweetFX only until an On has brought
  # it (RS_PACKS), so one a player deleted stays deleted. A pack's folder that is there stays as it is.
  std="" sfx=""
  [ -n "$(find "$RS/Shaders" -type f -iname ReShade.fxh 2>/dev/null | head -1)" ] || [ -e "$RS/Shaders/Standard" ] || std=1
  grep -qx SweetFX "$RS_PACKS" 2>/dev/null || [ -e "$RS/Shaders/SweetFX" ] || sfx=1
  case "$std$sfx" in
    11) p="ReShade's standard effects and SweetFX" ;;
    1) if [ -n "$std" ]; then p="ReShade's standard effects"; else p=SweetFX; fi ;;
    *) p="" ;;
  esac
  if [ -n "$p" ]; then
    mkdir -p "$stage"
    step "Downloading $p from github.com"
  fi
  if [ -n "$std" ]; then
    download "$RESHADE_SHADERS_URL" "$RS_DOWNLOADS/Standard.zip" "ReShade's standard effects" "$PACK_DOWNLOAD_MAX"
    check_download "$RS_DOWNLOADS/Standard.zip" "ReShade's standard effects" 504b0304
    unpack_pack "$RS_DOWNLOADS/Standard.zip" Standard "$stage"
  fi
  if [ -n "$sfx" ]; then
    download "$SWEETFX_URL" "$RS_DOWNLOADS/SweetFX.zip" SweetFX "$PACK_DOWNLOAD_MAX"
    check_download "$RS_DOWNLOADS/SweetFX.zip" SweetFX 504b0304
    unpack_pack "$RS_DOWNLOADS/SweetFX.zip" SweetFX "$stage"
  fi
  # Everything is here and checked: the ReShade folder, then the game folder (no session can start
  # meanwhile: this holds its lock)
  reshade_folder
  for d in Shaders Textures; do
    for p in "$stage/$d"/*; do
      [ -d "$p" ] || continue
      [ -e "$RS/$d/$(basename "$p")" ] || [ -L "$RS/$d/$(basename "$p")" ] || mv "$p" "$RS/$d/"
    done
  done
  reshade_state
  case "$RSH" in on|off) ;; *) die "The game folder changed during the download ($RSH). Try again." ;; esac
  ARC_MOVED=""
  reshade_place
  if ! grep -qx SweetFX "$RS_PACKS" 2>/dev/null && rs_safe "$RS_PACKS"; then
    { if [ -f "$RS_PACKS" ]; then cat "$RS_PACKS"; fi; echo SweetFX; } | put "$RS_PACKS" 644
  fi
  write_settings reshade on
  registry_unlock
  apply_registry
  echo "@done ReShade $RESHADE_VERSION is in the game folder as d3d11.dll. It loads the next time the game starts.$([ "$PROXY_ON" = 0 ] || echo " ReShade loads arcdps itself now, so both load.")"
}

# sync_reshade [download]: with the setting on, puts ReShade's missing files back into the game
# folder (after Steam's file check or in a new bottle) from the cache, before Play, at Install and
# at Repair; only Repair ("download") downloads what the cache lacks. Never while a session runs
# or starts. A ReShade or another DLL the app didn't place keeps it out.
sync_reshade() {
  [ "$(setting reshade)" = on ] || return 0
  reshade_state
  case "$RSH" in
    nogame) return 0 ;;
    foreign|blocked) warn "ReShade stays out of the game folder. $(reshade_refusal)"; return 0 ;;
  esac
  if [ -e "$GAME_DIR/ReShade.ini" ] && ! our_game_ini; then
    warn "ReShade stays out of the game folder: it has a ReShade.ini of its own. Move that file away, then click Repair."
    return 0
  fi
  [ -n "$DRY" ] || [ -x "$LOCKER" ] || return 0
  registry_lock || { log "ReShade's files wait for the next start without a running session"; return 0; }
  if session_running; then registry_unlock; return 0; fi
  reshade_folder
  if [ "$RSH" = on ] && [ -e "$GAME_DIR/d3dcompiler_47.dll" ] && [ -e "$GAME_DIR/ReShade.ini" ]; then registry_unlock; return 0; fi
  reshade_compiler
  if { [ "$RSH" = off ] && ! reshade_dll_cached; } || { [ ! -e "$GAME_DIR/d3dcompiler_47.dll" ] && [ -z "$COMPILER_SRC" ]; }; then
    if [ "${1:-}" != download ]; then
      registry_unlock
      warn "ReShade's files are not in the cache any more, so the game starts without ReShade this time. Click Repair to download them again."
      return 0
    fi
    if [ -n "$DRY" ]; then echo "[dry-run] download ReShade and its compiler again"; registry_unlock; return 0; fi
    mkdir -p "$RS_DOWNLOADS"
    [ "$RSH" != off ] || reshade_fetch
    [ -e "$GAME_DIR/d3dcompiler_47.dll" ] || reshade_compiler download
  fi
  say "ReShade: its files back into the game folder"
  reshade_place
  registry_unlock
}

# --- Blish HUD (the overlay with modules, Settings › Interface; docs/adr/0053): downloaded on request,
# never hosted or changed by the app. It is a .NET program of its own that draws over the game's
# window, so it needs Wine Mono in the bottle and nothing in the game folder: a d3d11.dll next to its
# exe stops its start. Its settings, modules and logs are in Documents/Guild Wars 2/addons/blishhud,
# which nothing here removes. BLISHHUD_RECORD in its folder says that the app placed it (the version
# it placed: Blish HUD updates itself after that, and keeps the file); a folder without it is the
# player's own (foreign), never started, replaced or removed.
BLISHHUD_VERSION=1.3.2
BLISHHUD_URL=https://github.com/blish-hud/Blish-HUD/releases/download/v1.3.2/Blish.HUD.zip
BLISHHUD_SIZE=16170871
BLISHHUD_SHA256=adabee69ab2c9b761b2504fca387d16a00ceaa48913081903b08c31c941088e4
# (the version the engine's Wine asks for: MONO_VERSION in its dlls/appwiz.cpl/addons.c)
MONO_VERSION=10.4.1
MONO_URL=https://dl.winehq.org/wine/wine-mono/10.4.1/wine-mono-10.4.1-x86.msi
MONO_SIZE=85504000
MONO_SHA256=071f4b2887e1c97a11d791ff3d65be9429eed6dec4c2708888bfd546ba358e23
if [ -n "$ROOT" ]; then
  BLISHHUD_URL="${GW2_ON_MAC_BLISHHUD_URL:-$BLISHHUD_URL}" BLISHHUD_SIZE="${GW2_ON_MAC_BLISHHUD_SIZE:-$BLISHHUD_SIZE}"
  BLISHHUD_SHA256="${GW2_ON_MAC_BLISHHUD_SHA256:-$BLISHHUD_SHA256}"
  MONO_URL="${GW2_ON_MAC_MONO_URL:-$MONO_URL}" MONO_SIZE="${GW2_ON_MAC_MONO_SIZE:-$MONO_SIZE}"
  MONO_SHA256="${GW2_ON_MAC_MONO_SHA256:-$MONO_SHA256}"
fi
BLISHHUD="$BOTTLE/drive_c/Blish HUD"
BLISHHUD_NEW="$BOTTLE/drive_c/.Blish HUD.gw2om-new"
BLISHHUD_RECORD=.gw2om-blishhud
BLISHHUD_EXE='C:\Blish HUD\Blish HUD.exe'
BLISHHUD_DATA="Guild Wars 2/addons/blishhud"      # in the Windows user's Documents
BLISHHUD_DOWNLOADS="$CACHE/downloads/blishhud"
MONO="$BOTTLE/drive_c/windows/mono/mono-2.0"

# blishhud_state: BH, on (the app's, with its exe), off, foreign, or nogame without a bottle
blishhud_state() {
  BH=off
  if [ ! -f "$BOTTLE/system.reg" ]; then BH=nogame
  elif blishhud_ours; then [ ! -f "$BLISHHUD/Blish HUD.exe" ] || BH=on
  elif [ -e "$BLISHHUD" ] || [ -L "$BLISHHUD" ]; then BH=foreign
  fi
}
blishhud_ours() { [ ! -L "$BLISHHUD" ] && [ -f "$BLISHHUD/$BLISHHUD_RECORD" ]; }
blishhud_lines() {   # (status, settings)
  blishhud_state
  echo "blishhud_state=$BH"
  # (the version the app placed, or would place)
  echo "blishhud_version=$(if [ "$BH" = on ]; then head -1 "$BLISHHUD/$BLISHHUD_RECORD"; else echo "$BLISHHUD_VERSION"; fi)"
}
blishhud_refusal() {
  echo "The bottle has a Blish HUD that GW2 on Mac didn't put there ($BLISHHUD). GW2 on Mac leaves it alone: move that folder away to turn Blish HUD on here."
}
# nativefs_state: ok, or off:<reason> (macOS shows no other program's window over a Space of the
# game's own)
nativefs_state() {
  if [ "$(setting blishhud)" = on ]; then echo "off:Blish HUD can't show over the game in a Space of its own. Turn Blish HUD off first."; else echo ok; fi
}

# remove_blishhud: the app's Blish HUD folder, if it is there. One with a Settings folder holds the
# player's settings and modules (Blish HUD's portable mode), so it stays.
remove_blishhud() {
  blishhud_ours || return 0
  { [ ! -e "$BLISHHUD/Settings" ] && [ ! -L "$BLISHHUD/Settings" ]; } ||
    die "Blish HUD keeps your settings and modules in its own folder ($BLISHHUD/Settings), so GW2 on Mac doesn't remove it. Move that Settings folder away first, then try again."
  safe_rm "$BLISHHUD" || die "GW2 on Mac couldn't remove Blish HUD ($BLISHHUD). Details in $LOGS/install.log."
}

# install_blishhud: Wine Mono and Blish HUD, whichever is missing (BH set, the session's lock held),
# each downloaded and checked before Wine or the bottle sees it. The folder is unpacked next to its
# place, with the record, and renamed into it. Every step says its own failure: errexit is off where
# the move back calls this.
install_blishhud() {
  local zip="$BLISHHUD_DOWNLOADS/Blish.HUD.zip" msi="$BLISHHUD_DOWNLOADS/wine-mono-$MONO_VERSION-x86.msi"
  if [ -n "$DRY" ]; then
    [ -d "$MONO" ] || echo "[dry-run] download $MONO_URL, check it, and install it: wine msiexec /i $msi /qn"
    [ "$BH" = on ] || echo "[dry-run] download $BLISHHUD_URL, check it, and unpack it to $BLISHHUD"
    return 0
  fi
  if [ "$BH" != on ]; then
    step "Downloading Blish HUD $BLISHHUD_VERSION from github.com"
    download "$BLISHHUD_URL" "$zip" "Blish HUD" "$BLISHHUD_SIZE"
    check_download "$zip" "Blish HUD" 504b0304 "$BLISHHUD_SIZE" "$BLISHHUD_SHA256"
  fi
  if [ ! -d "$MONO" ]; then
    step "Downloading Wine Mono $MONO_VERSION from winehq.org"
    download "$MONO_URL" "$msi" "Wine Mono" "$MONO_SIZE"
    check_download "$msi" "Wine Mono" d0cf11e0a1b11ae1 "$MONO_SIZE" "$MONO_SHA256"
    step "Installing Wine Mono, which Blish HUD runs on"
    wine_do msiexec /i "$(printf 'Z:%s' "$msi" | tr / '\\')" /qn ||
      { stop_wine; die "Wine Mono's installer failed (details in $LOGS/install.log). Try again."; }
    wait_wine
    [ -d "$MONO" ] || die "Wine Mono's installer ended without installing it (details in $LOGS/install.log). Try again."
  fi
  if [ "$BH" != on ]; then
    # (what is left of a run that was killed, or of the app's folder without its exe)
    safe_rm --quiet "$BLISHHUD_NEW" || die "GW2 on Mac couldn't remove $BLISHHUD_NEW. Try again."
    remove_blishhud
    # (one of the player's own may have come while this downloaded)
    { [ ! -e "$BLISHHUD" ] && [ ! -L "$BLISHHUD" ]; } || die "$(blishhud_refusal)"
    mkdir -p "$BLISHHUD_NEW" && unzip -q "$zip" -d "$BLISHHUD_NEW" >>"$LOGFILE" 2>&1 &&
      [ -f "$BLISHHUD_NEW/Blish HUD.exe" ] && echo "$BLISHHUD_VERSION" >"$BLISHHUD_NEW/$BLISHHUD_RECORD" &&
      run mv "$BLISHHUD_NEW" "$BLISHHUD" ||
      die "GW2 on Mac couldn't unpack Blish HUD into the bottle (details in $LOGS/install.log). Try again."
    log "Blish HUD: $BLISHHUD_VERSION in $BLISHHUD"
  fi
  safe_rm --quiet "$BLISHHUD_DOWNLOADS" || true
}

# set blishhud on|off (cmd_set): only while no session runs or starts, as set reshade. On turns
# Native fullscreen off, whose Space no overlay can cover, and nativefs_state holds it off.
set_blishhud() {
  local fs="" busy="Quit Guild Wars 2 and Steam first: Blish HUD goes in or out only while they are closed."
  blishhud_state
  [ "$BH" != nogame ] || die "Guild Wars 2 is not installed yet: Blish HUD goes into its bottle once it is."
  registry_lock || die "$busy"
  if session_running; then registry_unlock; die "$busy"; fi
  if [ "$1" = off ]; then
    remove_blishhud
    write_settings blishhud off
    registry_unlock
    if [ "$BH" = foreign ]; then
      echo "@done GW2 on Mac didn't put the Blish HUD in the bottle there ($BLISHHUD), so it stays as it is."
    else
      echo "@done Blish HUD is off and out of the bottle. Its settings and modules stay in Documents/$BLISHHUD_DATA."
    fi
    return 0
  fi
  [ "$BH" != foreign ] || die "$(blishhud_refusal)"
  trap 'safe_rm --quiet "$BLISHHUD_DOWNLOADS" "$BLISHHUD_NEW" || true; unlock' EXIT
  install_blishhud
  if [ "$(setting nativefs)" = on ]; then
    write_settings nativefs off
    fs=" Native fullscreen is off now: an overlay can't show over the game in a Space of its own."
  fi
  write_settings blishhud on
  registry_unlock
  apply_registry
  echo "@done Blish HUD $BLISHHUD_VERSION is in the bottle. It starts with the game and closes after it.$fs"
}

# sync_blishhud: with the setting on, what is missing of Blish HUD and Wine Mono downloaded and
# installed again (Repair, and after a move back from 0.2)
sync_blishhud() {
  [ "$(setting blishhud)" = on ] || return 0
  blishhud_state
  case "$BH" in
    nogame) return 0 ;;
    foreign) warn "Blish HUD doesn't start with the game. $(blishhud_refusal)"; return 0 ;;
  esac
  [ "$BH" != on ] || [ ! -d "$MONO" ] || return 0
  registry_lock || { log "Blish HUD waits for a Repair without a running session"; return 0; }
  if session_running; then registry_unlock; return 0; fi
  install_blishhud
  registry_unlock
}

# back_blishhud (install move-back, after its commit, the locks held): what the bottle lacks of a Blish
# HUD that is on, Wine Mono above all: 0.2's is for another Wine. The move is done, so nothing here
# fails it: a download that doesn't come, or a Cancel, is a warning, and Repair tries again. In a
# process of its own, so a Cancel ends it and the move still finishes.
back_blishhud() {
  local p
  ( die() { warn "Blish HUD isn't ready yet. $* Click Repair to set it up again."; exit 1; }
    trap 'trap "" TERM INT HUP; [ -z "${FETCH_PID:-}" ] || { kill "$FETCH_PID"; wait "$FETCH_PID"; } 2>/dev/null || true; safe_rm --quiet "$BLISHHUD_DOWNLOADS" "$BLISHHUD_NEW" || true' EXIT
    trap 'die "It was cancelled."' TERM INT HUP
    sync_blishhud ) &
  p=$!
  trap 'kill "$p" 2>/dev/null || true' TERM INT HUP
  # (every signal ends a wait before the process has: the locks stay until it is gone)
  while kill -0 "$p" 2>/dev/null; do wait "$p" 2>/dev/null || true; done
  trap '' TERM INT HUP
}

# blishhud_wine <args...>: Wine for Blish HUD in the running session, detached, without the session's
# lock (fd 9) and with none of the game's tuning
blishhud_wine() {
  local E debug=-all
  [ "$(setting debug)" != on ] || debug=err+all,fixme-all
  E=("WINEPREFIX=$BOTTLE" "WINEDEBUG=$debug" WINEMSYNC=1 "WINE_COMPATDB=$COMPATDB" "ROSETTA_X87_PATH="
    "DXMT_LOG_PATH=$LOGS" "DXMT_CACHE_DIR=$CACHE" DXMT_LAYER_ALPHA=1)
  echo "=== $(date '+%F %T') $*" >>"$LOGS/wine.log"
  ( cd "$BOTTLE" && env -u WINELOADER -u WINESERVER -u WINEDLLPATH -u DYLD_FALLBACK_LIBRARY_PATH "${E[@]}" \
      nohup "$ENG/bin/wine" "$@" </dev/null >>"$LOGS/wine.log" 2>&1 9>&- & )
}

# start_blishhud, stop_blishhud: the watcher's steps, when the game has started and when it has quit
# (WL: its last look at the processes). Neither ever stops the watcher. Ending it asks its window to
# close, so Blish HUD saves its settings, then kills what is still there after 5 s.
start_blishhud() {
  [ "$(setting blishhud)" = on ] && ! has_kind blishhud "$WL" || return 0
  blishhud_state
  if [ "$BH" != on ] || [ ! -d "$MONO" ]; then
    log "session: Blish HUD stays out: $([ "$BH" != on ] && echo "it isn't the app's in the bottle ($BH)" || echo "the bottle has no Wine Mono")"
    return 0
  fi
  (wine_allowed) >/dev/null || return 0
  log "session: starting Blish HUD"
  blishhud_wine "$BLISHHUD_EXE"
}
stop_blishhud() {
  local pids
  [ "$(setting blishhud)" = on ] && has_kind blishhud "$WL" && (wine_allowed) >/dev/null || return 0
  log "session: asking Blish HUD to close (taskkill)"
  blishhud_wine taskkill /IM "Blish HUD.exe"
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    sleep 0.5
    WL=$(proc_list)
    has_kind blishhud "$WL" || { log "session: Blish HUD closed"; return 0; }
  done
  pids=$(printf '%s\n' "$WL" | awk '$1 == "blishhud" { print $2 }')
  log "session: Blish HUD didn't close; ending it (pids $(echo "$pids" | tr '\n' ' '))"
  # shellcheck disable=SC2086
  kill -9 $pids 2>/dev/null || true
  WL=$(proc_list)
}

# --- ReShade's presets and shaders (reshade import; Settings › Interface: a drop on the Settings
# window or Add preset or shaders…): presets, zips and folders into the ReShade folder, whether
# ReShade is on, off or was never on, and while the game runs (it only adds files there, and never
# touches the game folder). Each source is unpacked into a staging folder in the cache first
# (unpack_pack and its rules: only effects, images and presets, no link, no path out, the size and
# file limits), then moved in, through real folders only. Shaders and textures go into
# Shaders/<name>/ and Textures/<name>/, named after the source; presets into Presets/, where a
# preset of the same name is replaced only by one from a source of the same name (RS_IMPORTS
# records where each came from), else kept. reshade use makes one ReShade's current preset.
RS_IMPORTS="$RS/.imports"   # "<preset><tab><source's name>" lines; the last one for a preset counts
RS_REPORT_NAMES=5           # the file names a sentence of the report lists before "and N more"

# import_name <file name>: a source's name for its folders: without .zip or .ini; letters, digits,
# spaces, dots, dashes and underscores (anything else becomes _); no dot or space at either end
# (Windows drops a trailing one); at most 64 characters
import_name() {
  local n=$1
  case "$n" in *.[Zz][Ii][Pp]|*.[Ii][Nn][Ii]) n=${n%.*} ;; esac
  n=$(printf '%s' "$n" | LC_ALL=C tr -c 'A-Za-z0-9._ -' '_' | LC_ALL=C cut -c 1-64 | sed 's/^[. ]*//; s/[. ]*$//')
  printf '%s\n' "${n:-Import}"
}
# preset_name <file name>: a preset's name in Presets: control characters and the characters
# Windows doesn't allow in a file name (<>:"\|?*) become _, and .INI .ini (ReShade takes a
# preset's extension only in lower case, resolve_preset_path)
preset_name() {
  local n
  n=$(printf '%s' "$1" | LC_ALL=C tr '\001-\037\177<>:"\\|?*' '_')
  case "$n" in *.[Ii][Nn][Ii]) n="${n%.*}.ini" ;; esac
  printf '%s\n' "$n"
}

# preset_effects <file>: the effect files (File.fx) its Techniques list names, once each; fails
# when the file is no preset, as ReShade tells (a Techniques key before any section,
# resolve_preset_path in source/runtime.cpp at v6.8.0; ini_file.cpp reads ",," as a comma)
preset_effects() {
  LC_ALL=C awk '
    function strip(s, c) {
      while (s != "" && index(c, substr(s, 1, 1))) s = substr(s, 2)
      while (s != "" && index(c, substr(s, length(s), 1))) s = substr(s, 1, length(s) - 1)
      return s }
    { line = $0; if (NR == 1 && substr(line, 1, 3) == "\357\273\277") line = substr(line, 4)
      line = strip(line, " \t\r"); c = substr(line, 1, 1)
      if (line == "" || c == ";" || c == "/" || c == "#") next
      if (c == "[") { i = index(line, "]"); sec = strip(i ? substr(line, 1, i - 1) : line, " \t[]"); next }
      i = index(line, "=")
      if (sec != "" || i == 0 || strip(substr(line, 1, i - 1), " \t") != "Techniques") next
      found = 1; v = strip(substr(line, i + 1), " \t")
      gsub(/,,/, "\001", v); n = split(v, t, ",")
      for (j = 1; j <= n; j++) {
        a = index(t[j], "@"); if (!a) continue
        f = substr(t[j], a + 1); gsub(/\001/, ",", f)
        if (f != "" && !(f in seen)) { seen[f] = 1; print f } } }
    END { exit !found }' "$1"
}

# imported_from <preset>: the name of the source a preset in Presets came from, or nothing
imported_from() {
  [ -f "$RS_IMPORTS" ] && [ ! -L "$RS_IMPORTS" ] || return 0
  N=$1 LC_ALL=C awk 'BEGIN { FS = "\t"; n = ENVIRON["N"] } $1 == n { s = $2 } END { print s }' "$RS_IMPORTS"
}

# rs_safe <path in the ReShade folder>: the ReShade folder and each folder on the way to it is a
# real folder (no link, no file), and it isn't a folder itself, nor a link to one (mv would move
# into it); RS_BAD: the first that isn't. rs_refuse: the sentence for it.
rs_safe() {
  local rest=${1#"$RS"/} at="$RS"
  RS_BAD_FILE=""
  if [ -L "$RS" ] || { [ -e "$RS" ] && [ ! -d "$RS" ]; }; then RS_BAD=$RS; return 1; fi
  while :; do
    case "$rest" in */*) at="$at/${rest%%/*}" rest=${rest#*/} ;; *) break ;; esac
    if [ -L "$at" ] || { [ -e "$at" ] && [ ! -d "$at" ]; }; then RS_BAD=$at; return 1; fi
  done
  if [ -d "$1" ]; then RS_BAD=$1 RS_BAD_FILE=1; return 1; fi
}
rs_refuse() {
  [ "$RS_BAD" != "$RS" ] || die "The ReShade folder is a link or a file ($RS), so GW2 on Mac adds nothing to it. Put a folder in its place, then try again."
  [ -z "$RS_BAD_FILE" ] || die "${RS_BAD#"$RS"/} in the ReShade folder is a folder or a link to one, where GW2 on Mac puts a file. Move it out of $RS, then try again."
  die "${RS_BAD#"$RS"/} in the ReShade folder is a link or a file where GW2 on Mac puts a folder, so it adds nothing. Move it out of $RS, then try again."
}

# For the report: <lines> counted; listed ("a, b and c"; past <max> names, RS_REPORT_NAMES
# without one, "a, b, c, d, e and 3 more"); <count> <word> with an s unless 1
lines_count() { printf '%s' "$1" | LC_ALL=C awk '$0 != "" { n++ } END { print n + 0 }'; }
names_list() {
  printf '%s\n' "$1" | LC_ALL=C awk -v max="${2:-$RS_REPORT_NAMES}" '$0 != "" { a[++n] = $0 }
    END { m = n > max ? max : n
      for (i = 1; i <= m; i++) s = s (i == 1 ? "" : i == n ? " and " : ", ") a[i]
      if (n > max) s = s " and " (n - max) " more"
      print s }'
}
counted() { if [ "$1" = 1 ]; then echo "1 $2"; else echo "$1 $2s"; fi; }

# reshade import <path>...: each a preset (.ini), a zip or a folder. Refused as a whole when one
# can't be read or has nothing to add, or when a place in the ReShade folder is a link or a file.
# Prints "@preset <name>" for each preset that came in, and the report as @done.
reshade_import() {
  local p i=0 n kind base name stage="$RS_DOWNLOADS/import" d f pn rel files line from dest tab nl
  local parts="" moves="" presets="" kept="" records="" used have missing depth report s
  local -a names
  tab=$(printf '\t') nl='
'
  [ $# -gt 0 ] || die "Name the presets, zips or folders to add."
  open_log
  log "---- reshade import $*"
  if [ -n "$DRY" ]; then
    for p in "$@"; do echo "[dry-run] add $p to $RS"; done
    echo "@done Nothing was added (a dry run)."
    return 0
  fi
  lock
  trap 'rm -rf "$RS_DOWNLOADS/import"; unlock' EXIT
  rm -rf "$stage"
  mkdir -p "$stage"
  # Each source into its own staging folder, with only what it may bring
  for p in "$@"; do
    i=$((i + 1))
    # (a relative path with a leading dash isn't an option to unzip; the name in sentences without
    # control characters)
    while :; do case "$p" in ?*/) p=${p%/} ;; ?*/.) p=${p%/.} ;; *) break ;; esac; done
    case "$p" in -*) p="./$p" ;; esac
    base=$(printf '%s' "${p##*/}" | LC_ALL=C tr '\001-\037\177' '_')
    [ ! -L "$p" ] || die "$base is a link. Add the file or folder it leads to instead."
    [ -e "$p" ] || die "$base is not there any more."
    name=$(import_name "$base")
    names[i]=$name
    mkdir "$stage/$i"
    kind=other
    if [ -d "$p" ]; then kind=folder
    elif [ -f "$p" ]; then case "$base" in *.[Zz][Ii][Pp]) kind=zip ;; *.[Ii][Nn][Ii]) kind=preset ;; esac
    fi
    case "$kind" in
      folder|zip) unpack_pack "$p" "$name" "$stage/$i" import ;;
      preset)
        mkdir "$stage/$i/Presets"
        # (staged by its name in Presets: the moves are lines)
        f="$stage/$i/Presets/$(preset_name "$base")"
        head -c $((PACK_LIMIT + 1)) <"$p" >"$f" 2>>"$LOGFILE" || die "$base could not be read."
        [ "$(stat -f %z "$f")" -le "$PACK_LIMIT" ] || die "$base is larger than $(mb "$PACK_LIMIT") MB, which no ReShade preset is."
        preset_effects "$f" >/dev/null ||
          die "$base is not a ReShade preset: it has no Techniques line, which every preset has. GW2 on Mac adds presets, and zips and folders of shaders."
        PACK_FILES=0 PACK_IMAGES=0 ;;
      *) die "$base is not a preset (.ini), a zip or a folder, so GW2 on Mac doesn't add it." ;;
    esac
    # (an .ini that isn't a preset stays out)
    n=0
    for f in "$stage/$i/Presets"/*; do
      [ -f "$f" ] || continue
      if preset_effects "$f" >/dev/null; then n=$((n + 1)); else rm -f "$f"; fi
    done
    [ $((PACK_FILES + PACK_IMAGES + n)) -gt 0 ] || die "$base has no ReShade presets, shaders or textures in it."
  done
  # Where each staged file goes ("<staged file><tab><place>" lines), and what the report says
  n=$i i=0
  while [ "$i" -lt "$n" ]; do
    i=$((i + 1)) name=${names[i]}
    for d in Shaders Textures; do
      [ -d "$stage/$i/$d/$name" ] || continue
      files=$(cd "$stage/$i/$d/$name" && find . -type f | sed 's|^\./||')
      while IFS= read -r rel; do
        [ -z "$rel" ] || moves="$moves$stage/$i/$d/$name/$rel$tab$RS/$d/$name/$rel$nl"
      done <<EOF
$files
EOF
      if [ "$d" = Shaders ]; then s="shader file"; else s=image; fi
      parts="$parts$(counted "$(lines_count "$files")" "$s") to $d/$name$nl"
    done
    for f in "$stage/$i/Presets"/*; do
      [ -f "$f" ] || continue
      pn=$(preset_name "${f##*/}")
      # (one of that name came in from an earlier source of this import)
      case "$nl$presets$kept" in *"$nl$pn$nl"*) continue ;; esac
      dest="$RS/Presets/$pn"
      if { [ -e "$dest" ] || [ -L "$dest" ]; } && [ "$(imported_from "$pn")" != "$name" ]; then
        kept="$kept$pn$nl"
        continue
      fi
      moves="$moves$f$tab$dest$nl" presets="$presets$pn$nl" records="$records$pn$tab$name$nl"
    done
  done
  # Nothing moves before every place is checked: no link and no file where a folder belongs
  while IFS= read -r line; do
    [ -z "$line" ] || rs_safe "${line#*"$tab"}" || rs_refuse
  done <<EOF
$moves
EOF
  [ -z "$records" ] || rs_safe "$RS_IMPORTS" || rs_refuse
  for d in Presets Shaders Textures Screenshots; do
    rs_safe "$RS/$d/-" || rs_refuse
  done
  reshade_folder
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    from=${line%%"$tab"*} dest=${line#*"$tab"}
    mkdir -p "$(dirname "$dest")"
    # (a link there is replaced, never written through)
    if [ -L "$dest" ]; then rm -f "$dest"; fi
    mv -f "$from" "$dest"
  done <<EOF
$moves
EOF
  if [ -n "$records" ]; then
    { if [ -f "$RS_IMPORTS" ] && [ ! -L "$RS_IMPORTS" ]; then cat "$RS_IMPORTS"; fi; printf '%s' "$records"; } | put "$RS_IMPORTS" 644
  fi
  # The report: what went where, what of Presets stayed, and what the presets need
  [ -z "$presets" ] || parts="$(counted "$(lines_count "$presets")" preset) to Presets$nl$parts"
  [ -z "$parts" ] || report="Added $(names_list "$parts" 100000)."
  if [ -n "$kept" ]; then
    if [ "$(lines_count "$kept")" = 1 ]; then s="kept it, not the new one"; else s="kept them, not the new ones"; fi
    report="${report:+$report }Presets already had $(names_list "$kept") from elsewhere, so GW2 on Mac $s."
  fi
  if [ -n "$presets" ]; then
    used=""
    while IFS= read -r pn; do
      [ -z "$pn" ] || used="$used$(preset_effects "$RS/Presets/$pn" || true)$nl"
    done <<EOF
$presets
EOF
    used=$(printf '%s' "$used" | LC_ALL=C awk '$0 != "" && !seen[$0]++')
    have=$(cd "$RS/Shaders" && find . -type f 2>>"$LOGFILE" | sed 's|.*/||') || true
    missing=$(HAVE="$have" USED="$used" LC_ALL=C awk 'BEGIN { n = split(ENVIRON["HAVE"], h, "\n"); for (i = 1; i <= n; i++) got[h[i]] = 1
      n = split(ENVIRON["USED"], u, "\n"); for (i = 1; i <= n; i++) if (u[i] != "" && !(u[i] in got)) print u[i] }')
    n=$(lines_count "$presets")
    if [ "$n" = 1 ]; then s="This preset uses"; else s="These $n presets use"; fi
    n=$(lines_count "$used")
    if [ "$n" = 0 ]; then s="$s no effects."
    elif [ -z "$missing" ]; then
      if [ "$n" = 1 ]; then s="$s 1 effect, which is in Shaders."; else s="$s $n effects, all of them in Shaders."; fi
    else
      n=$(lines_count "$missing")
      if [ "$n" = 1 ]; then s="$s $(counted "$(lines_count "$used")" effect). 1 is missing: $(names_list "$missing")."
      else s="$s $(counted "$(lines_count "$used")" effect). $n are missing: $(names_list "$missing")."; fi
      say "Effects missing from $RS/Shaders: $(names_list "$missing" 100000)"
    fi
    report="$report $s"
    depth=$(printf '%s\n' "$used" | LC_ALL=C awk '{ l = tolower($0) } l ~ /mxao|dof|rtgi/ || l == "displaydepth.fx"')
    if [ -n "$depth" ]; then
      if [ "$(lines_count "$depth")" = 1 ]; then s="reads the depth buffer: it stays"; else s="read the depth buffer: they stay"; fi
      report="$report $(names_list "$depth") $s off in online games with this build of ReShade."
    fi
    if session_running; then report="$report Guild Wars 2 is running: pick the preset in ReShade's menu (Home key)."; fi
    while IFS= read -r pn; do [ -z "$pn" ] || echo "@preset $pn"; done <<EOF
$presets
EOF
  fi
  log "report: $report"
  echo "@done $report"
}

# ini_set <ini> <section> <key=value>...: the ini on stdout with those keys set in that section and
# nothing else changed (its other lines and line ends byte for byte). Keys and sections as
# ReShade's ini_file.cpp reads them: trimmed, ; / # start a comment. A missing key goes under the
# section's first header, and a missing section goes at the end, with the file's line ends.
ini_set() {
  local ini=$1 sec=$2 nl=0
  shift 2
  [ "$(tail -c 1 "$ini" | od -An -tx1 | tr -d ' \n')" != 0a ] || nl=1
  S=$sec KV="$(printf '%s\n' "$@")" NL=$nl LC_ALL=C awk '
    function strip(s, c) {
      while (s != "" && index(c, substr(s, 1, 1))) s = substr(s, 2)
      while (s != "" && index(c, substr(s, length(s), 1))) s = substr(s, 1, length(s) - 1)
      return s }
    BEGIN { s = ENVIRON["S"]; nl = ENVIRON["NL"]; n = split(ENVIRON["KV"], kv, "\n")
      for (k = 1; k <= n; k++) key[k] = substr(kv[k], 1, index(kv[k], "=") - 1) }
    { line = $0; cr = ""; out[NR] = $0
      if (substr(line, length(line), 1) == "\r") { cr = "\r"; line = substr(line, 1, length(line) - 1) }
      if (NR == 1) { firstcr = cr; if (substr(line, 1, 3) == "\357\273\277") line = substr(line, 4) }
      t = strip(line, " \t"); c = substr(t, 1, 1)
      if (c == "[") {
        i = index(t, "]"); sec = strip(i ? substr(t, 1, i - 1) : t, " \t[]")
        if (sec == s && !g) { g = NR; gcr = cr }
        next }
      if (sec != s || c == ";" || c == "/" || c == "#") next
      i = index(t, "=")
      if (!i) next
      name = strip(substr(t, 1, i - 1), " \t")
      for (k = 1; k <= n; k++) if (name == key[k]) { out[NR] = kv[k] cr; set[k] = 1 } }
    END {
      for (j = 1; j <= NR; j++) {
        printf "%s", out[j]
        if (j == g) for (k = 1; k <= n; k++) if (!set[k]) printf "\n%s%s", kv[k], gcr
        if (j < NR || nl) printf "\n" }
      if (!g) {
        if (NR && !nl) printf "\n"
        printf "[%s]%s\n", s, firstcr
        for (k = 1; k <= n; k++) printf "%s%s\n", kv[k], firstcr } }' "$ini"
}

# reshade use <preset>: PresetPath in the ReShade folder's ReShade.ini, the one key and nothing else
# of the file (ini_set); only while no session runs or starts, since ReShade writes its ini while it
# runs (the session's lock, as set reshade)
reshade_use() {
  local name=${1:-} f ini="$RS/ReShade.ini" value
  case "$name" in ""|*/*|.|..|*[[:cntrl:]]*) die "Name a preset in $RS/Presets." ;; esac
  f="$RS/Presets/$name"
  [ -f "$f" ] || die "$name is not in $RS/Presets."
  preset_effects "$f" >/dev/null || die "$name is not a ReShade preset: it has no Techniques line."
  # (relative to the ReShade folder, as ReShade writes it; a comma doubled)
  value=$(printf '.\\Presets\\%s' "$name" | sed 's/,/,,/g')
  open_log
  log "---- reshade use $name"
  if [ -n "$DRY" ]; then echo "[dry-run] PresetPath=$value in $ini"; echo "@done ReShade would start with $name."; return 0; fi
  lock
  trap 'unlock' EXIT
  ! session_running || die "Guild Wars 2 is running, and ReShade rewrites its settings while it runs. Pick $name in ReShade's menu (Home key) instead."
  registry_lock || die "A game session is starting. Pick $name in ReShade's menu (Home key) once the game runs."
  rs_safe "$ini" || rs_refuse
  reshade_folder
  ini_set "$ini" GENERAL "PresetPath=$value" | put "$ini" 644
  registry_unlock
  log "ReShade.ini: PresetPath=$value"
  echo "@done ReShade starts with $name the next time the game starts."
}

cmd_reshade() {
  case "${1:-}" in
    import) shift; reshade_import "$@" ;;
    use) shift; reshade_use "$@" ;;
    *) echo "@error Unknown command: reshade ${1:-}"; exit 2 ;;
  esac
}

# --- Existing game files (install import): another Wine app's Guild Wars 2, cloned into the bottle
# (the same disk: APFS clonefile, instant and without extra space) or copied (another disk). The
# source is only read: its files, its bottle and its app stay as they are.

# Where a bottle keeps the game: Steam's default library, ArenaNet's default folder
GAME_RELS=("Program Files (x86)/Steam/steamapps/common/Guild Wars 2" "Program Files/Steam/steamapps/common/Guild Wars 2"
  "Program Files/Guild Wars 2" "Program Files (x86)/Guild Wars 2")

# The drive_c of every bottle other Wine apps keep in their known places: CrossOver's bottles,
# Whisky's, app wrappers (Sikarugir, Kegworks, Wineskin, Porting Kit: <app>/Contents/...),
# Heroic's prefixes, ~/.wine; GameHub doesn't document where it keeps its bottles, so its folders
# are looked through (a few levels). Anything else: Choose folder… (check-game).
wine_places() {
  local d a
  for d in "$H/Library/Application Support/CrossOver/Bottles"/*/drive_c \
    "$H/Library/Containers/com.isaacmarovitz.Whisky/Bottles"/*/drive_c \
    "$H/Library/Containers/com.isaacmarovitz.Whisky/Data/Bottles"/*/drive_c \
    "$H/Games/Heroic/Prefixes"/*/drive_c "$H/Games/Heroic/Prefixes"/*/*/drive_c "$H/.wine/drive_c"; do
    if [ -d "$d" ]; then echo "$d"; fi
  done
  for a in "$H/Applications"/*.app "$H/Applications"/*/*.app "$SYS_APPS"/*.app "$SYS_APPS"/*/*.app; do
    [ -d "$a/Contents" ] || continue
    for d in "$a/Contents/SharedSupport/prefix/drive_c" "$a/Contents/drive_c" "$a/Contents/Resources/drive_c"; do
      if [ -d "$d" ]; then echo "$d"; fi
    done
  done
  for d in "$H/Library/Application Support"/[Gg]ame[Hh]ub* "$H/Library/Containers"/*[Gg]ame[Hh]ub*; do
    if [ -d "$d" ]; then find "$d" -maxdepth 6 -type d -name drive_c -prune 2>/dev/null || true; fi
  done
}

# source_label <game dir>: the app it belongs to, as the window shows it ("CrossOver · Steam")
source_label() {
  local p=$1 r n
  case "$p" in
    "$H/Library/Application Support/CrossOver/Bottles/"*)
      r=${p#"$H/Library/Application Support/CrossOver/Bottles/"}; echo "CrossOver · ${r%%/*}" ;;
    "$H/Library/Containers/com.isaacmarovitz.Whisky/"*)
      r=${p#*/Bottles/}; r=${r%%/*}
      n=$(plutil -extract name raw -o - "${p%%/Bottles/*}/Bottles/$r/Metadata.plist" 2>/dev/null || true)
      echo "Whisky · ${n:-$r}" ;;
    "$H/Games/Heroic/"*) echo "Heroic · $(basename "${p%%/drive_c/*}")" ;;
    "$H/.wine/"*) echo "Wine · ~/.wine" ;;
    *[Gg]ame[Hh]ub*) echo "GameHub · $(basename "${p%%/drive_c/*}")" ;;
    *.app/Contents/*) r=${p%%.app/Contents/*}; echo "Wrapper · $(basename "$r")" ;;
    *) echo "Folder · $(basename "$(dirname "$p")")" ;;
  esac
}

# game_ok <dir>: a complete Guild Wars 2 (its launcher, and a Gw2.dat with more than 1 GB)
game_ok() { [ -f "$1/Gw2-64.exe" ] && [ "$(stat -f %z "$1/Gw2.dat" 2>/dev/null || echo 0)" -gt 1000000000 ]; }
# game_route_of <game dir>: steam if Steam's record of it is there (steamapps/appmanifest_1284210.acf),
# else arenanet
game_route_of() { if [ -f "$1/../../appmanifest_$GW2_APPID.acf" ]; then echo steam; else echo arenanet; fi; }
folder_bytes() { find "$1" -type f -exec stat -f %z {} + 2>/dev/null | awk '{ s += $1 } END { printf "%.0f\n", s }'; }
volume_of() { local d=$1; while [ ! -d "$d" ] && [ "$d" != / ]; do d=$(dirname "$d"); done; stat -f %d "$d"; }
# the game folder is on the disk of the app's folder (it can be cloned)
same_volume() { [ -z "$IMPORT_COPY" ] && [ "$(volume_of "$1")" = "$(volume_of "$APPDIR")" ]; }
# settings_source <game dir>: the newest users/*/AppData/Roaming/Guild Wars 2 of its bottle that has
# the game's settings (Local.dat, GFXSettings.Gw2-64.exe.xml)
settings_source() {
  local c d f t best="" bt=0
  case "$1" in */drive_c/*) c="${1%%/drive_c/*}/drive_c" ;; *) return 1 ;; esac
  for d in "$c/users"/*/"AppData/Roaming/Guild Wars 2"; do
    for f in Local.dat GFXSettings.Gw2-64.exe.xml; do
      [ -f "$d/$f" ] || continue
      t=$(stat -f %m "$d/$f")
      if [ "$t" -gt "$bt" ]; then bt=$t; best=$d; fi
    done
  done
  [ -n "$best" ] || return 1
  echo "$best"
}
# game_dir_of <path>: the Guild Wars 2 folder at <path>, or in the bottle (or wrapper) at <path>
game_dir_of() {
  local p=${1:-} b rel
  [ -n "$p" ] && [ -d "$p" ] || return 1
  for b in "$p" "$p/Guild Wars 2" "$p/common/Guild Wars 2" "$p/steamapps/common/Guild Wars 2"; do
    if game_ok "$b"; then (cd "$b" && pwd -P); return 0; fi
  done
  for b in "$p" "$p/drive_c" "$p/Contents/SharedSupport/prefix/drive_c" "$p/Contents/drive_c"; do
    for rel in "${GAME_RELS[@]}"; do
      if game_ok "$b/$rel"; then (cd "$b/$rel" && pwd -P); return 0; fi
    done
  done
  return 1
}
# game_line <game dir>: what the window lists, tab-separated:
#   game <source> <route> <bytes> <same disk yes|no> <settings yes|no> <path>
game_line() {
  local d=$1
  case "$d/" in "$BOTTLE/"*) return 0 ;; esac
  printf 'game\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(source_label "$d")" "$(game_route_of "$d")" "$(folder_bytes "$d")" \
    "$(same_volume "$d" && echo yes || echo no)" "$(settings_source "$d" >/dev/null && echo yes || echo no)" "$d"
}

cmd_scan() {
  local c rel
  wine_places | while IFS= read -r c; do
    for rel in "${GAME_RELS[@]}"; do
      if game_ok "$c/$rel"; then game_line "$(cd "$c/$rel" && pwd -P)"; fi
    done
  done | awk -F'\t' '!seen[$NF]++'
  echo "@done scanned"
}

cmd_check_game() {
  local d
  d=$(game_dir_of "${1:-}") || { echo "@error This folder has no Guild Wars 2 in it: it needs Gw2-64.exe and a Gw2.dat of more than 1 GB."; exit 1; }
  case "$d/" in "$BOTTLE/"*) echo "@error That is GW2 on Mac's own copy of the game."; exit 1 ;; esac
  game_line "$d"
  echo "@done $d"
}

# A Guild Wars 2 runs, in any Wine (its files may change while they are copied). In a sandbox only
# the sandbox's own count.
game_runs_anywhere() {
  local l
  l=$(ps -axww -o args= 2>/dev/null || true)
  printf '%s\n' "$l" | awk -v r="${ROOT:+$ROOT/}" 'tolower($0) ~ /gw2-64\.exe/ && (r == "" || index($0, r)) { f = 1 } END { exit !f }'
}

# import_game <source dir> <bottle's game dir>: the folder cloned (same disk) or copied (with a
# free-space check and progress); my own addon's files (version.dll with its mark,
# gw2-ui-scale.*) are left out, and so is a ReShade (its d3d11.dll or dxgi.dll, and the ReShade.ini
# next to Gw2-64.exe, which points into the other install: RESHADE_LEFT names them); any other addon
# comes along as it is (ADDONS names them)
import_game() {
  local src=$1 dst=$2 total pid n
  RESHADE_LEFT=""
  total=$(folder_bytes "$src")
  if [ -e "$dst" ]; then
    [ -z "$(ls -A "$dst" 2>/dev/null)" ] ||
      die "The game's bottle already has a Guild Wars 2 folder ($dst). Uninstall GW2 on Mac first to use your own game files."
    run rmdir "$dst"
  fi
  if [ -n "$DRY" ]; then
    echo "[dry-run] $(same_volume "$src" && echo clone || echo copy) $src ($total bytes) to $dst"
    IMPORT_HOW=cloned ADDONS=""
    return
  fi
  run mkdir -p "$(dirname "$dst")"
  IMPORT_DST=$dst IMPORT_HOW=""
  if same_volume "$src"; then
    say "Cloning the game's files from $src: the same disk, so it takes no extra space"
    if run cp -Rpc "$src" "$dst" 2>>"$LOGFILE"; then
      IMPORT_HOW=cloned
    else
      log "cloning failed; copying instead"
      rm -rf "$dst"
    fi
  fi
  if [ -z "$IMPORT_HOW" ]; then
    local free
    free=$(free_kb)
    [ "$(( ${free:-0} * 1024 ))" -ge "$((total + 1000000000))" ] ||
      die "Not enough free disk space to copy the game's files: they need $(( (total + 999999999) / 1000000000 )) GB (and 1 GB to spare), $(( ${free:-0} / 1000000 )) GB are free."
    say "Copying the game's files from $src ($(( (total + 500000000) / 1000000000 )) GB, from another disk)"
    { printf '+ cp -Rp %q %q\n' "$src" "$dst"; } >>"$LOGFILE"
    cp -Rp "$src" "$dst" 2>>"$LOGFILE" &
    pid=$!
    FETCH_PID=$pid
    while kill -0 "$pid" 2>/dev/null; do
      echo "@progress Guild Wars 2 $(folder_bytes "$dst") $total"
      sleep 1
    done
    wait "$pid" || { FETCH_PID=; die "Copying the game's files failed (details in $LOGS/install.log)."; }
    FETCH_PID=
    IMPORT_HOW=copied
  fi
  echo "@progress Guild Wars 2 $total $total"
  if [ -f "$dst/version.dll" ] && grep -aq "$UI_MARK" "$dst/version.dll"; then run rm -f "$dst/version.dll"; fi
  run rm -f "$dst/gw2-ui-scale.ini" "$dst/gw2-ui-scale.log"
  for n in d3d11.dll dxgi.dll ReShade.ini; do
    if { [ "$n" = ReShade.ini ] && [ -f "$dst/$n" ]; } || is_reshade "$dst/$n"; then
      run rm -f "$dst/$n"
      RESHADE_LEFT=${RESHADE_LEFT:+$RESHADE_LEFT, }$n
    fi
  done
  [ -z "$RESHADE_LEFT" ] || say "ReShade stayed behind in $src ($RESHADE_LEFT): GW2 on Mac puts in its own when you turn ReShade on in Settings › Interface"
  chmod -R u+w "$dst"
  ADDONS=$( (cd "$dst" && ls -d ./*.dll addons bin64/d3d9.dll 2>/dev/null || true) | sed 's|^\./||' | tr '\n' ',' | sed 's/,$//; s/,/, /g')
  [ -z "$ADDONS" ] || say "Addons that came along with the game's files: $ADDONS (GW2 on Mac leaves them as they are)"
  log "game files $IMPORT_HOW: $src -> $dst ($total bytes)"
}

# The bottle's Windows user (CrossOver's engine: crossover)
bottle_user() {
  local u
  for u in "$BOTTLE/drive_c/users"/*; do
    [ -d "$u" ] || continue
    case "$(basename "$u")" in Public|public) continue ;; esac
    basename "$u"; return
  done
  echo crossover
}

# import_settings <source game dir>: the game's settings (Local.dat: options and the remembered
# login; GFXSettings.Gw2-64.exe.xml: graphics) from the source bottle's AppData into ours; any the
# bottle had already go to a backup folder next to them
import_settings() {
  local from to backup f
  SETTINGS_IMPORTED=no
  from=$(settings_source "$1") || { say "No game settings next to these files: the game starts with its defaults"; return 0; }
  to="$BOTTLE/drive_c/users/$(bottle_user)/AppData/Roaming/Guild Wars 2"
  say "Your game settings from $from"
  if [ -n "$DRY" ]; then echo "[dry-run] copy Local.dat and GFXSettings.Gw2-64.exe.xml to $to"; return 0; fi
  backup="$to/GW2 on Mac backup $(date '+%Y-%m-%d %H%M%S')"
  run mkdir -p "$to"
  for f in GFXSettings.Gw2-64.exe.xml Local.dat; do
    [ -f "$from/$f" ] || continue
    if [ -f "$to/$f" ]; then run mkdir -p "$backup"; run mv -f "$to/$f" "$backup/$f"; fi
    run cp -p "$from/$f" "$to/$f"
    SETTINGS_IMPORTED=yes
  done
  if [ -d "$backup" ]; then say "The bottle's own game settings are kept in $backup"; fi
}

# install import, after the engine and the bottle: Steam (for Steam's files), the game's files and
# settings, then the finishing touches. Steam's record comes along with its files: Steam may check
# them at the first Play. If its record says the game isn't complete, Steam's install step follows
# as usual (it continues from the files).
install_imported() {
  local route=$1 src=$2 with_settings=$3 dst m="" how label
  label=$(source_label "$src")
  phase 3
  if [ "$route" = steam ]; then
    install_steam
    phase 4
    m="$src/../../appmanifest_$GW2_APPID.acf"
    dst="$STEAM_DIR/steamapps/common/$(acf "$m" installdir)"
    [ "$dst" != "$STEAM_DIR/steamapps/common/" ] || dst="$STEAM_DIR/steamapps/common/Guild Wars 2"
  else
    dst="$BOTTLE/drive_c/Program Files/Guild Wars 2"
  fi
  step "Your game files, from $label"
  import_game "$src" "$dst"
  if [ -n "$m" ]; then
    run cp -p "$m" "$STEAM_DIR/steamapps/appmanifest_$GW2_APPID.acf"
    IMPORT_ACF="$STEAM_DIR/steamapps/appmanifest_$GW2_APPID.acf"
  fi
  SETTINGS_IMPORTED=no
  if [ "$with_settings" = yes ]; then import_settings "$src"; fi
  if [ -z "$DRY" ]; then
    set_state route "$route"
    set_state origin import
    [ "$route" = steam ] || set_state game_dir "$dst"
  fi
  write_manifest
  game_state
  how="cloned from $label (no extra space)"
  [ "$IMPORT_HOW" != copied ] || how="copied from $label"
  if [ "$GAME" = yes ] || [ -n "$DRY" ]; then
    if [ "$route" = steam ]; then phase 5; else phase 4; fi
    step "Finishing touches"
    finish_touches
    IMPORT_DST="" IMPORT_ACF=""
    log "install import complete"
    echo "@done Guild Wars 2 is ready: its files were $how$([ "$SETTINGS_IMPORTED" = yes ] && echo ", with your game settings").$([ -z "$ADDONS" ] || echo " Addons that came along: $ADDONS; GW2 on Mac leaves them as they are.")$([ -z "$RESHADE_LEFT" ] || echo " ReShade stayed behind: turn it on in Settings › Interface.")$([ "$route" = steam ] && echo " Steam may check the files at the first Play.") Press Play."
  else
    step "Steam opens: sign in, and it brings Guild Wars 2 up to date"
    launch "$STEAM_EXE" "steam://install/$GW2_APPID"
    set_state stage waiting_game
    IMPORT_DST="" IMPORT_ACF=""
    log "install import: Steam's record of the game is not complete; waiting for Steam"
    echo "@done Your game files were $how. Steam is starting: sign in, and it brings the game up to date; this window follows it."
  fi
}

# --- The move back (install move-back): GW2 on Mac 0.2's install into this app, on the same disk
#
# 0.2 (its own folder, ARM_APPDIR) runs the game in an arm64 Wine bottle, which this app's engine
# can't open, so only what a bottle holds for the player comes along: the Steam folder (or
# ArenaNet's game folder), renamed, never copied; and clones of the small folders next to it (Steam's
# and the game's in the profile, ReShade with its presets). This app's bottle is the one 0.1.x left
# when its game moved to 0.2, or a new one (wineboot, Valve's installer for Steam's registry). As in
# 0.2's own move (its docs/adr/0020) one rename(2) moves the game, a journal (MOVE_UNDO) written before
# the first change says how to undo everything, and the record (BACK_RECORD), written atomically once
# the game and the registry are checked at the new place, is the commit. Before it a failure, a
# cancel or a kill puts 0.2's install and this app's own files back as they were; after it, 0.2's
# hollow engine and bottle go, and a failure there never undoes the move (docs/adr/0049).

ADDON_FILES="d3d11.dll dxgi.dll d3dcompiler_47.dll ReShade.ini version.dll gw2-ui-scale.ini gw2-ui-scale.log addons/arcdps/chain/d3d11.dll"
ADDON_DIRS="addons/arcdps/chain addons/arcdps addons"
# This app's own files the move changes (the snapshot has them), next to the bottle's registry and
# the profile's folders
BACK_FILES="settings.conf state install-manifest.json dxmt.conf reshade-compiler moved-from-0.2 ReShade"
# What of 0.2's folder goes after the move, in this order: without its manifest, its record and its
# bottle, 0.2 and later see no install there. (.session.lock and metal-cache-moved stay, as 0.2's own
# Uninstall leaves them.)
ARM_FILES="install-manifest.json moved-from-0.1 bottle state engine gamemode settings.conf dxmt.conf compatdb.rules compatdb.local dev-switches.conf engine.new bottle.new session session.req reshade-compiler ReShade 0.1-addons callsites bisect.conf"
BACK_STUCK="A move of Guild Wars 2 from $ARM_LABEL didn't finish, and GW2 on Mac couldn't undo it yet. Quit Steam and the game in both, then open GW2 on Mac again. Nothing changes until then (details in $LOGS/install.log)."

# arm_state <key>, arm_record <key>: a line of 0.2's state, of its record of the move from 0.1.x;
# undo_key <key>, back_key <key>: a line of MOVE_UNDO, of BACK_RECORD
arm_state() { sed -n "s/^$1=//p" "$ARM_APPDIR/state" 2>/dev/null | tail -1 || true; }
arm_record() { sed -n "s/^$1=//p" "$ARM_APPDIR/moved-from-0.1" 2>/dev/null | tail -1 || true; }
undo_key() { sed -n "s/^$1=//p" "$MOVE_UNDO" 2>/dev/null | tail -1 || true; }
back_key() { sed -n "s/^$1=//p" "$BACK_RECORD" 2>/dev/null | tail -1 || true; }
# back_unfinished: a move back was stopped before its commit (MOVE_UNDO, or only its snapshot yet), or
# 0.2's leftovers are still to go
back_unfinished() { [ -f "$MOVE_UNDO" ] || [ -d "$MOVE_SNAP" ] || [ "$(back_key cleanup)" = pending ]; }

# safe_rm [--quiet] <path>...: a recursive removal that never takes a game with it. A folder with a
# file named Gw2.dat or Gw2-64.exe anywhere inside (but for the Game Mode bundle's, a copy of Wine's
# loader: install_gamemode) stays, and so does one find can't look through and
# one with another volume mounted inside; the log says why, and safe_rm returns 1 once it has done
# the rest. A leftover folder can be removed later; a renamed game can't be had back. --quiet: no
# "+ rm" line in the log (scratch folders).
safe_rm() {
  local quiet="" p hit dev devs st=0
  if [ "${1:-}" = --quiet ]; then quiet=yes; shift; fi
  for p in "$@"; do
    { [ -e "$p" ] || [ -L "$p" ]; } || continue
    if [ -d "$p" ] && [ ! -L "$p" ]; then
      dev=$(stat -f %d "$p")
      devs=$(find "$p" -xdev -type d -exec stat -f %d {} + 2>/dev/null) ||
        { log "$p stays: find couldn't look through all of it"; st=1; continue; }
      if printf '%s\n' "$devs" | awk -v d="$dev" '$0 != d { f = 1 } END { exit !f }'; then
        log "$p stays: another volume is mounted inside it"; st=1; continue
      fi
      hit=$(find "$p" -xdev -type f \( -iname Gw2.dat -o -iname Gw2-64.exe \) ! -path '*/GW2.app/Contents/MacOS/Gw2-64.exe' -print -quit 2>/dev/null) ||
        { log "$p stays: find couldn't look through all of it for a game"; st=1; continue; }
      [ -z "$hit" ] || { log "$p stays: a game is in it ($hit)"; st=1; continue; }
    fi
    if [ -n "$quiet" ]; then rm -rfx "$p" || st=1; else run rm -rfx "$p" || st=1; fi
  done
  return $st
}

# path_under <path> <folder>: <path> is inside <folder> (a case of its own: bash 3.2 can't parse a
# case pattern's parenthesis inside a $(...))
path_under() { case "$1" in "$2/"?*) return 0 ;; esac; return 1; }
# in_drive_c <path> <bottle>: inside the bottle's drive_c, with no "." or ".." on the way
in_drive_c() { path_under "$1" "$2/drive_c" && case "/$1/" in */../*|*/./*) return 1 ;; esac; }
# back_pair <path> <path> [<game>]: one is in 0.2's bottle's drive_c, the other in this app's: the
# only two places a rename read from MOVE_UNDO may join
back_pair() {
  case "/${3:-}/" in */../*|*/./*) return 1 ;; esac
  { in_drive_c "$1" "$ARM_BOTTLE" && in_drive_c "$2" "$BOTTLE"; } || { in_drive_c "$1" "$BOTTLE" && in_drive_c "$2" "$ARM_BOTTLE"; }
}
# no_link <folder>: a folder under the home folder with no link anywhere on the way from the home
# folder to it: its resolved path is its own path
no_link() {
  local h
  path_under "$1" "$H" && [ -d "$1" ] || return 1
  h=$(cd "$H" && pwd -P) || return 1
  [ "$(cd "$1" 2>/dev/null && pwd -P)" = "$h${1#"$H"}" ]
}
# there <path>: the nearest folder on the way to <path> that exists
there() { local d=$1; while [ ! -d "$d" ] && [ ! -L "$d" ] && [ "$d" != / ]; do d=$(dirname "$d"); done; echo "$d"; }
# same_disk <folder> <folder>: both on one volume, so a rename moves between them (not in the
# sandbox's other-disk test, GW2_ON_MAC_IMPORT_COPY)
same_disk() { [ -z "$IMPORT_COPY" ] && [ "$(stat -L -f %d "$1")" = "$(stat -L -f %d "$2")" ]; }
# rename_dir <from> <to>: rename(2) itself, through macOS's perl. Unlike mv it never copies (another
# volume fails with EXDEV) and never moves a folder into one that is there. Its command line says
# gw2om-rename (backend_alive). Logged as "+ rename".
rename_dir() {
  { printf '+ rename'; printf ' %q' "$1" "$2"; printf '\n'; } >>"$LOGFILE"
  /usr/bin/perl -e 'rename($ARGV[1], $ARGV[2]) or die "rename: $!\n"' gw2om-rename "$1" "$2" 2>>"$LOGFILE"
}
# move_ok <from> <to> <game>: the rename may go ahead, there or back: between the two bottles, <from>
# a folder and <to>'s folder a folder with no link on the way, <to> not there, both on one volume;
# else 1, and MOVE_WHY says why
move_ok() {
  MOVE_WHY=""
  if ! back_pair "$1" "$2" "$3"; then MOVE_WHY="GW2 on Mac moves the game only between $ARM_LABEL's bottle and its own, not $1 to $2."
  elif ! no_link "$1"; then MOVE_WHY="$1 isn't a folder, or is reached through a link, so GW2 on Mac doesn't move it."
  elif [ -e "$2" ] || [ -L "$2" ]; then MOVE_WHY="$2 is there already, so GW2 on Mac doesn't move the game there."
  elif ! no_link "${2%/*}"; then MOVE_WHY="${2%/*} isn't a folder, or is reached through a link, so GW2 on Mac doesn't move the game there."
  elif ! same_disk "$1" "${2%/*}"; then MOVE_WHY="$1 is on another disk than ${2%/*}. GW2 on Mac moves the game only by renaming it, never by copying it."
  fi
  [ -z "$MOVE_WHY" ]
}
# is_folder <path> <inode>: that very folder, not a link to it
is_folder() { [ -n "$2" ] && [ -d "$1" ] && [ ! -L "$1" ] && [ "$(stat -f %i "$1")" = "$2" ]; }
# back_clone <from> <to>: a small folder or file cloned (same disk: no extra space), else copied
back_clone() {
  run cp -Rpc "$1" "$2" 2>>"$LOGFILE" && return 0
  safe_rm --quiet "$2" || return 1
  run cp -Rp "$1" "$2" 2>>"$LOGFILE"
}

# addon_real <game dir> <file>: no folder on the way to <file> inside the game folder is a link
addon_real() {
  local d=${2%/*}
  [ "$d" != "$2" ] || return 0
  while [ -n "$d" ] && [ "$d" != . ]; do
    [ ! -L "$1/$d" ] || return 1
    case "$d" in */*) d=${d%/*} ;; *) d="" ;; esac
  done
}
# addon_link <game dir>: the first ADDON_FILES name in it that is a link or behind a linked folder
# (its file, which the move may rewrite, wouldn't come back with an undo)
addon_link() {
  local f
  for f in $ADDON_FILES; do
    if [ -L "$1/$f" ] || { ! addon_real "$1" "$f" && [ -e "$1/$f" ]; }; then echo "$1/$f"; return 0; fi
  done
}
# addons_save <game dir> <folder>: ADDON_FILES as the game folder has them, copied file by file into
# <folder>/files, and in <folder>/list what was there: "file", or "dir" for ADDON_DIRS
addons_save() {
  local g=$1 d=$2 f
  mkdir -p "$d/files" || return 1
  : >"$d/list.new" || return 1
  for f in $ADDON_FILES; do
    [ -f "$g/$f" ] || continue
    mkdir -p "$(dirname "$d/files/$f")" && cp -p "$g/$f" "$d/files/$f" && echo "file $f" >>"$d/list.new" || return 1
  done
  for f in $ADDON_DIRS; do [ ! -d "$g/$f" ] || echo "dir $f" >>"$d/list.new" || return 1; done
  mv -f "$d/list.new" "$d/list"
}
# addons_restore <game dir> <folder> <root>: ADDON_FILES as addons_save found them: each file put
# back (its content, mode and time), one that wasn't there removed; then the folders of ADDON_DIRS
# that weren't there, if empty. Only inside <root>, the renamed folder, once links are resolved.
addons_restore() {
  local g=$1 d=$2 r f
  [ -f "$d/list" ] || return 1
  r=$(cd "$3" 2>/dev/null && pwd -P) || return 1
  f=$(cd "$g" 2>/dev/null && pwd -P) || return 1
  [ "$f" = "$r" ] || path_under "$f" "$r" || { log "$g leads out of $3: its addon files stay as they are"; return 1; }
  for f in $ADDON_FILES; do
    addon_real "$g" "$f" || return 1
    if grep -qxF "file $f" "$d/list"; then
      # (a copy beside it, then a rename over it: the file is never missing)
      mkdir -p "$(dirname "$g/$f")" && cp -p "$d/files/$f" "$g/$f.gw2om-new.$$" && mv -f "$g/$f.gw2om-new.$$" "$g/$f" ||
        { rm -f "$g/$f.gw2om-new.$$"; return 1; }
    elif [ -f "$g/$f" ] || [ -L "$g/$f" ]; then
      rm -f "$g/$f" || return 1
    fi
  done
  for f in $ADDON_DIRS; do
    grep -qxF "dir $f" "$d/list" || rmdir "$g/$f" 2>/dev/null || true
  done
  log "the addon files of $g as $ARM_LABEL had them ($d)"
}

# move_paths <ini>: 0.2's folders in it, as ReShade's ini spells them (Z:\...\GW2 on Mac arm64, a
# comma doubled), now this app's: its BasePath, IntermediateCachePath and any path a player set by
# hand. A name is replaced where it ends: at a backslash, a quote, a comma, a semicolon or the
# line's end.
move_paths() {
  local f=$1 tmp="$1.gw2om-new.$$"
  [ -f "$f" ] || return 0
  [ ! -L "$f" ] || return 1
  OA="$(winpath "$ARM_APPDIR")" NA="$(winpath "$APPDIR")" OC="$(winpath "$ARM_CACHE")" NC="$(winpath "$CACHE")" LC_ALL=C awk '
    function rep(s, a, b,   i, o, c) {
      o = ""
      while ((i = index(s, a)) > 0) {
        c = substr(s, i + length(a), 1)
        if (c == "" || c == "\\" || c == "\"" || c == "," || c == ";" || c == "\r") o = o substr(s, 1, i - 1) b
        else o = o substr(s, 1, i - 1 + length(a))
        s = substr(s, i + length(a))
      }
      return o s
    }
    { print rep(rep($0, ENVIRON["OA"], ENVIRON["NA"]), ENVIRON["OC"], ENVIRON["NC"]) }' "$f" >"$tmp" || { rm -f "$tmp"; return 1; }
  if cmp -s "$tmp" "$f"; then rm -f "$tmp"; return 0; fi
  chmod 644 "$tmp" && mv -f "$tmp" "$f" || { rm -f "$tmp"; return 1; }
  log "$f: $ARM_LABEL's folders renamed to this app's"
}

# --- What can move (status, and the command before and again under its locks)

# back_library: a library folder 0.2's Steam has besides its own (its libraryfolders.vdf), if any
back_library() {
  sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)"[[:space:]]*$/\1/p' "$ARM_STEAM/steamapps/libraryfolders.vdf" 2>/dev/null |
    sed 's/\\\\/\\/g' | awk 'tolower($0) != "c:\\program files (x86)\\steam" { print; exit }'
}
back_blocked() { BACK=blocked BACK_WHY=$1; }
# back_target_busy: this app's place for the folder has something in it that isn't Steam as
# Valve's installer leaves it (a game, a download, a record), or for ArenaNet's folder anything
back_target_busy() {
  { [ -e "$BACK_DST" ] || [ -L "$BACK_DST" ]; } || return 1
  [ -d "$BACK_DST" ] && [ ! -L "$BACK_DST" ] || return 0
  if [ "$BACK_ROUTE" = steam ]; then steam_library_used "$BACK_DST"; else [ -n "$(ls -A "$BACK_DST")" ]; fi
}
steam_library_used() {   # <Steam folder>: a game, a download or a record of one is in its library
  local f
  [ ! -L "$1/steamapps" ] || return 0
  for f in "$1"/steamapps/appmanifest_*.acf; do [ ! -e "$f" ] || return 0; done
  for f in common downloading; do
    [ -z "$(ls -A "$1/steamapps/$f" 2>/dev/null)" ] || return 0
  done
  return 1
}

# back_look (after game_state): BACK: yes (0.2 has a complete Guild Wars 2 and this app has none:
# it can move), blocked (it has, and something is in the way) or no (nothing to move); BACK_WHY, the
# sentence for blocked and no; BACK_ROUTE; BACK_SRC, the folder the move renames (Steam's, or
# ArenaNet's game folder), BACK_DST, its place in this app's bottle, BACK_GAME, the game folder's path
# in it (empty: the folder is the game's) and BACK_FROM, the game folder in 0.2; BACK_BOTTLE: reused
# (this app's own, from before 0.2) or fresh; BACK_PRIOR: 0.2's record says that very folder came from
# here; BACK_NEED: the free space it needs (KB). A few stats: status runs it.
back_look() {
  local m v d own=no
  BACK=no BACK_ROUTE="" BACK_SRC="" BACK_DST="" BACK_GAME="" BACK_FROM="" BACK_BOTTLE="" BACK_PRIOR=no BACK_NEED=0
  BACK_WHY="There is no $ARM_LABEL install with a complete Guild Wars 2 on this Mac to move."
  if [ -f "$MOVE_UNDO" ]; then back_blocked "${BACK_UNDO_WHY:-$BACK_STUCK}"; return 0; fi
  [ -f "$ARM_APPDIR/install-manifest.json" ] && [ -f "$ARM_BOTTLE/system.reg" ] || return 0
  if [ "$GAME" = yes ] || { [ -n "$GAME_DIR" ] && game_ok "$GAME_DIR"; }; then own=yes; fi
  # (0.2's own move, or its Rollback, stopped halfway: the game may be on either side)
  if [ -e "$ARM_APPDIR/move-undo" ] || [ -L "$ARM_APPDIR/move-undo" ]; then
    [ "$own" = no ] || return 0
    back_blocked "$ARM_LABEL has a move of its own that didn't finish. Open $ARM_LABEL once, so it can finish or undo it, then try again here."
    return 0
  fi
  BACK_ROUTE=$(arm_state route)
  case "$BACK_ROUTE" in
    steam)
      m="$ARM_STEAM/steamapps/appmanifest_$GW2_APPID.acf"
      if [ ! -f "$m" ]; then
        [ -n "$(back_library)" ] && [ "$own" = no ] || return 0
        back_blocked "$ARM_LABEL's Steam keeps its games in another library folder ($(back_library)), and GW2 on Mac moves only Steam's own. Move Guild Wars 2 into Steam's own library in $ARM_LABEL first (Properties › Installed Files › Move install folder)."
        return 0
      fi
      v=$(acf "$m" installdir)
      BACK_SRC=$ARM_STEAM BACK_DST=$STEAM_DIR BACK_GAME="steamapps/common/$v"
      BACK_FROM="$BACK_SRC/$BACK_GAME"
      case "$v" in
        ''|.|..|*/*|*\\*)
          [ "$own" = yes ] || back_blocked "$ARM_LABEL's Steam doesn't say where Guild Wars 2 is ($m), so GW2 on Mac doesn't move it."
          return 0 ;;
      esac ;;
    arenanet)
      d=$(arm_state game_dir)
      [ -n "$d" ] || d="$ARM_BOTTLE/drive_c/Program Files/Guild Wars 2"
      if ! in_drive_c "$d" "$ARM_BOTTLE" || [ "$d" != "${d%/}" ]; then
        [ "$own" = yes ] || back_blocked "$ARM_LABEL's game folder isn't in its bottle ($d), so GW2 on Mac doesn't move it."
        return 0
      fi
      BACK_SRC=$d BACK_FROM=$d BACK_DST="$BOTTLE/drive_c/${d#"$ARM_BOTTLE/drive_c/"}" ;;
    *) return 0 ;;
  esac
  game_ok "$BACK_FROM" || return 0
  if [ "$own" = yes ]; then
    BACK_WHY="GW2 on Mac and $ARM_LABEL each have a complete Guild Wars 2, so GW2 on Mac moves neither. Uninstall in the one you don't want to keep."
    return 0
  fi
  if next_macos; then
    BACK_WHY="This Mac runs macOS $(macos_version), which GW2 on Mac $NEXT_VERSION is for. $ARM_LABEL's install stays as it is, and GW2 on Mac $NEXT_VERSION takes it over."
    return 0
  fi
  if [ -f "$BOTTLE/system.reg" ] && [ -f "$BOTTLE/user.reg" ]; then BACK_BOTTLE=reused; else BACK_BOTTLE=fresh; fi
  BACK_NEED=3000000
  if [ "$BACK_BOTTLE" = reused ] && engine_ok; then BACK_NEED=1000000; fi
  if [ "$(head -1 "$ARM_APPDIR/moved-from-0.1" 2>/dev/null || true)" = moved ] && [ "$(arm_record old)" = "$BACK_DST" ] &&
    [ "$(arm_record new)" = "$BACK_SRC" ] && is_folder "$BACK_SRC" "$(arm_record inode)"; then BACK_PRIOR=yes; fi
  v=$(json_get "$ARM_APPDIR/install-manifest.json" version)
  case "$v" in
    0.2.*) ;;
    *) back_blocked "The install in $ARM_APPDIR is of GW2 on Mac ${v:-an unknown version}, not 0.2, so GW2 on Mac $VERSION doesn't move it."; return 0 ;;
  esac
  [ "$(uname -m)" = arm64 ] || { back_blocked "GW2 on Mac needs a Mac with Apple silicon."; return 0; }
  rosetta_ok || { back_blocked "GW2 on Mac $VERSION runs the game through Rosetta, and Rosetta isn't installed. Install it (softwareupdate --install-rosetta in Terminal), then try again."; return 0; }
  [ -x "$LOCKER" ] || { back_blocked "GW2 on Mac's session helper is missing ($LOCKER). Reinstall GW2 on Mac, then try again."; return 0; }
  if [ "$BACK_ROUTE" = steam ] && [ -n "$(back_library)" ]; then
    back_blocked "$ARM_LABEL's Steam has another library folder ($(back_library)), and GW2 on Mac moves only Steam's own. Remove that library in Steam's settings in $ARM_LABEL (Storage), then try again."
    return 0
  fi
  # (a game under the bottle's user folders: the profile's folders there are cloned, not renamed)
  case "$BACK_SRC/" in "$ARM_BOTTLE/drive_c/users/"*) back_blocked "$ARM_LABEL's game folder is inside its Windows user's folder ($BACK_SRC), so GW2 on Mac doesn't move it."; return 0 ;; esac
  no_link "$BACK_SRC" && no_link "$BACK_FROM" ||
    { back_blocked "$BACK_FROM is a link or is reached through one, so GW2 on Mac doesn't move it: the move would leave the game's real folder behind."; return 0; }
  # (a bottle without its registry: install_bottle would make it anew, and an undo couldn't bring the old one back)
  if { [ -e "$BOTTLE" ] || [ -L "$BOTTLE" ]; } && [ "$BACK_BOTTLE" != reused ]; then
    back_blocked "GW2 on Mac's own bottle is incomplete (system.reg or user.reg is missing in $BOTTLE), so nothing moves into it. Move that folder away in Finder, then try again."
    return 0
  fi
  d=$(there "$BACK_DST")
  if [ "$d" = "$BACK_DST" ]; then d=${d%/*}; fi
  no_link "$d" || { back_blocked "$d is a link or is reached through one, so GW2 on Mac doesn't move the game there."; return 0; }
  same_disk "$BACK_SRC" "$d" ||
    { back_blocked "$ARM_LABEL's game is on another disk than GW2 on Mac's folder. GW2 on Mac moves the game only by renaming it, never by copying about 75 GB."; return 0; }
  if back_target_busy; then
    back_blocked "$BACK_DST is there already with files in it, so GW2 on Mac doesn't move the game there. Move that folder away in Finder, then try again."
    return 0
  fi
  v=$(free_kb)
  [ "${v:-0}" -ge "$BACK_NEED" ] ||
    { back_blocked "Not enough free disk space: the move needs $((BACK_NEED / 1000000)) GB (the game itself needs none), and $(awk -v k="${v:-0}" 'BEGIN { printf "%.1f", k / 1000000 }') GB are free."; return 0; }
  BACK=yes BACK_WHY=""
}

# back_busy: BACK_BUSY (none, or what runs on either side: game, steam, installer, blishhud, session) and
# BACK_WAIT, the sentence for it. Leftovers (Wine processes without their wineserver) can't write the
# game's files and don't count.
back_busy() {
  local l
  l=$(proc_list)
  BACK_BUSY=$(busy_of "$l") BACK_WAIT=""
  case "$BACK_BUSY" in game|steam|installer|blishhud|session) BACK_WAIT=$(busy_message "$BACK_BUSY" "$l"); return 0 ;; esac
  arm_busy
}
arm_busy() {
  local l
  l=$(proc_list arm)
  BACK_BUSY=$(busy_of "$l") BACK_WAIT=""
  case "$BACK_BUSY" in
    game) BACK_WAIT="Guild Wars 2 is running in $ARM_LABEL. Quit it first." ;;
    steam) BACK_WAIT="Steam is running in $ARM_LABEL. Quit Steam there first (Steam > Exit)." ;;
    installer) BACK_WAIT="ArenaNet's installer is running in $ARM_LABEL. Let it finish or quit it first." ;;
    blishhud) BACK_WAIT="Blish HUD is running in $ARM_LABEL. Quit it first (the menu of its icon)." ;;
    session) BACK_WAIT="$ARM_LABEL's Wine is still running ($(proc_names "$l" session engine)). It ends by itself a few seconds after Steam and the game have quit; try again then." ;;
    *) BACK_BUSY=none ;;
  esac
}

back_lines() {   # (status)
  BACK_BUSY=none BACK_WAIT=""
  back_look
  if [ "$BACK" != no ]; then back_busy; fi
  echo "move_back=$BACK"
  echo "move_back_why=$([ "$BACK" != blocked ] || echo "$BACK_WHY")"
  echo "move_back_route=$BACK_ROUTE"
  echo "move_back_bottle=$BACK_BOTTLE"
  echo "move_back_busy=$BACK_BUSY"
  echo "move_back_wait=$BACK_WAIT"
  echo "move_back_disk_needed=$((BACK_NEED * 1024))"
}

# back_link <folder>...: the first link in them that isn't a relative one to a file inside the same
# folder: any other would lead back into 0.2's folder, which goes after the move, or out of both
back_link() {
  local d l p r
  for d in "$@"; do
    [ -d "$d" ] || continue
    if [ -L "$d" ]; then echo "$d"; continue; fi
    r=$(cd "$d" && pwd -P)
    find "$d" -type l 2>/dev/null | while IFS= read -r l; do
      p=$(realpath "$l" 2>/dev/null) || p=""
      [ "$(readlink "$l" | cut -c1)" != / ] && [ -n "$p" ] && [ -f "$p" ] && path_under "$p" "$r" || echo "$l"
    done
  done | head -1 || true
}
# user_of <bottle>: its Windows user (both engines: crossover)
user_of() {
  local u
  if [ -d "$1/drive_c/users/crossover" ]; then echo crossover; return; fi
  for u in "$1/drive_c/users"/*; do
    case "${u##*/}" in Public|public|'*') continue ;; esac
    if [ -d "$u" ]; then echo "${u##*/}"; return; fi
  done
  echo crossover
}

# back_check: back_look and back_busy, and what takes longer than a status may: a Guild Wars 2
# anywhere in this app's bottle, links in what moves, addon files that are links. Dies with the
# sentence; nothing has changed.
back_check() {
  local l u d
  game_state
  back_look
  [ "$BACK" = yes ] || die "$BACK_WHY"
  back_busy
  [ "$BACK_BUSY" = none ] || die "$BACK_WAIT"
  if [ -d "$BOTTLE" ]; then
    l=$(find "$BOTTLE" \( -iname Gw2.dat -o -iname Gw2-64.exe \) -print 2>/dev/null | head -1) || true
    [ -z "$l" ] || die "GW2 on Mac's own bottle has files of a Guild Wars 2 too ($l), so GW2 on Mac doesn't move another one in. Move that folder away in Finder, then try again."
  fi
  l=$(addon_link "$BACK_FROM")
  [ -z "$l" ] || die "$l is a link, so GW2 on Mac couldn't put $ARM_LABEL's addon files back exactly if the move failed, and doesn't move this install. Put the file itself there, then try again."
  u="$ARM_BOTTLE/drive_c/users/$(user_of "$ARM_BOTTLE")"
  l=$(back_link "$BACK_SRC" "$u/AppData/Local/Steam" "$u/AppData/Roaming/Guild Wars 2" "$ARM_APPDIR/ReShade")
  [ -z "$l" ] || die "$l is a link that would lead nowhere after the move, so GW2 on Mac doesn't move this install. Put the file or folder itself there, then try again."
  if [ "$BACK_BOTTLE" = reused ]; then
    d="$BOTTLE/drive_c/users/$(user_of "$BOTTLE")"
    for l in "$d" "$d/AppData/Local" "$d/AppData/Roaming"; do
      l=$(there "$l")
      no_link "$l" || die "$l is a link or is reached through one, so GW2 on Mac doesn't move the game's settings there."
    done
  fi
}

# --- The transaction

# backend_alive: a rename helper (gw2om-rename) or another run of this backend that changes things
# is still running: not this process, nor a subshell of it
backend_alive() {
  local l
  l="$(pgrep -f 'gw2om-rename' 2>/dev/null || true) $(pgrep -f 'gw2om\.sh (install|repair|uninstall|reinstall-engine)( |$)' 2>/dev/null || true)"
  l=$(printf '%s' "$l" | tr -s ' \n' ',,' | sed 's/^,//; s/,$//')
  [ -n "$l" ] || return 1
  ps -o pid=,ppid= -p "$l" 2>/dev/null | awk -v me="$$" '$1 != me && $2 != me { f = 1 } END { exit !f }'
}
# arm_session: 0.2's session lock, on fd 7: no Play of 0.2 starts meanwhile
arm_session() {
  exec 7>>"$ARM_APPDIR/.session.lock"
  "$LOCKER" take 7 2>/dev/null && return 0
  exec 7>&-
  return 1
}
# back_session: nothing runs on either side (this app's leftovers are ended), and both sessions'
# locks are held until back_locks_end, so no Play of either starts Wine. SESSION_LOCKED=move: the
# registry writes on the way don't let go of this app's.
back_session() {
  end_leftovers
  back_busy
  [ "$BACK_BUSY" = none ] || die "$BACK_WAIT"
  stop_watcher
  registry_lock || die "A session of Guild Wars 2 is starting or ending. Quit the game and Steam, then try again."
  SESSION_LOCKED=move
  arm_session || die "A session of Guild Wars 2 is starting or ending in $ARM_LABEL. Quit the game and Steam there, then try again."
  back_busy
  [ "$BACK_BUSY" = none ] || die "$BACK_WAIT"
}
back_locks_end() {
  exec 7>&-
  if [ "${SESSION_LOCKED:-}" = move ]; then SESSION_LOCKED=""; registry_unlock; fi
  arm_unlock
  unlock
}
# back_arm_idle: nothing of 0.2 has started since (before the rename, and around the clones)
back_arm_idle() { arm_busy; [ "$BACK_BUSY" = none ] || die "$ARM_LABEL started while the move ran, so the move stopped and undid what it had done. $BACK_WAIT"; }
# back_fail <step>: the sandbox's failure at that step (GW2_ON_MAC_BACK_FAIL)
back_fail() {
  [ -n "$ROOT" ] && [ "${GW2_ON_MAC_BACK_FAIL:-}" = "$1" ] || return 0
  die "The move failed at $1 (GW2_ON_MAC_BACK_FAIL, a test)."
}

# back_profile: the profile's folders that come along, as "<folder>" lines under the Windows user:
# Steam's (its route only), the game's settings, and the game's folder in Documents
back_profile() {
  if [ "$BACK_ROUTE" = steam ]; then echo "AppData/Local/Steam"; fi
  echo "AppData/Roaming/Guild Wars 2"
  echo "Documents/Guild Wars 2"
}

# back_save: MOVE_SNAP, everything an undo needs, before the first change: of this app's own files
# (saved/, and in list "have <path>" or "none <path>" for each), and 0.2's addon files in the game
# folder (addons/)
back_save() {
  local f u=""
  safe_rm --quiet "$MOVE_SNAP" || die "GW2 on Mac couldn't remove what an earlier move left ($MOVE_SNAP; details in $LOGS/install.log)."
  mkdir -p "$MOVE_SNAP/saved"
  {
    for f in engine gamemode bottle; do
      if [ -e "$APPDIR/$f" ] || [ -L "$APPDIR/$f" ]; then echo "skip $f"; else echo "none $f"; fi
    done
    { for f in $BACK_FILES; do echo "$f"; done
      if [ "$BACK_BOTTLE" = reused ]; then
        for f in user.reg system.reg userdef.reg; do echo "bottle/$f"; done
        u="bottle/drive_c/users/$(user_of "$BOTTLE")"
        back_profile | while IFS= read -r f; do
          # (never through a link: Wine may point Documents at the Mac's own)
          if no_link "$(there "$APPDIR/$u/${f%/*}")"; then echo "$u/$f"; fi
        done
      fi; } | while IFS= read -r f; do
      if [ -e "$APPDIR/$f" ] || [ -L "$APPDIR/$f" ]; then
        mkdir -p "$(dirname "$MOVE_SNAP/saved/$f")" && back_clone "$APPDIR/$f" "$MOVE_SNAP/saved/$f" || exit 1
        echo "have $f"
      else
        # (the folder on the way to it that isn't there either: an undo leaves no empty one)
        while [ ! -e "$APPDIR/$(dirname "$f")" ]; do f=$(dirname "$f"); done
        echo "none $f"
      fi
    done
  } >"$MOVE_SNAP/list" || die "GW2 on Mac couldn't keep a copy of its own settings before the move, so nothing changed (details in $LOGS/install.log)."
  addons_save "$BACK_FROM" "$MOVE_SNAP/addons" ||
    die "GW2 on Mac couldn't keep a copy of $ARM_LABEL's addon files before the move, so nothing changed (details in $LOGS/install.log)."
}
# back_journal <id>: MOVE_UNDO: the folder's two places and its inode, the game folder's path in it,
# and whether something is at the new place already (target=kept: it goes to MOVE_SNAP/target)
back_journal() {
  printf 'kind=back\nid=%s\nfrom=%s\nto=%s\ninode=%s\ngame=%s\ntarget=%s\n' "$1" "$BACK_SRC" "$BACK_DST" "$(stat -f %i "$BACK_SRC")" \
    "$BACK_GAME" "$(if [ -e "$BACK_DST" ]; then echo kept; else echo none; fi)" | put "$MOVE_UNDO" 644
}
# list_ok: every line of the snapshot's list is one back_save writes: a path inside this app's folder,
# with no empty, "." or ".." part, under a name the snapshot covers, and its copy there for a "have".
# An undo removes those paths.
list_ok() {
  local what p
  [ -s "$MOVE_SNAP/list" ] || return 1
  while read -r what p || [ -n "$what" ]; do
    case "$what" in have|none|skip) ;; *) return 1 ;; esac
    case "/$p/" in *//*|*/./*|*/../*) return 1 ;; esac
    path_under "$APPDIR/$p" "$APPDIR" && in_list "${p%%/*}" "engine gamemode bottle $BACK_FILES" || return 1
    [ "$what" != have ] || [ -e "$MOVE_SNAP/saved/$p" ] || [ -L "$MOVE_SNAP/saved/$p" ] || return 1
  done <"$MOVE_SNAP/list"
}
# journal_ok: MOVE_UNDO is one back_journal wrote, whole, and its snapshot is there
journal_ok() {
  local i
  i=$(undo_key inode)
  [ "$(undo_key kind)" = back ] && [ -n "$(undo_key id)" ] && list_ok && [ -f "$MOVE_SNAP/addons/list" ] || return 1
  case "$i" in ''|*[!0-9]*) return 1 ;; esac
  case "$(undo_key target)" in kept|none) ;; *) return 1 ;; esac
  in_drive_c "$(undo_key from)" "$ARM_BOTTLE" && back_pair "$(undo_key from)" "$(undo_key to)" "$(undo_key game)"
}
# back_where: where MOVE_UNDO's folder is, by its path and its inode: to, from, or empty (neither)
back_where() {
  if is_folder "$(undo_key to)" "$(undo_key inode)"; then echo to
  elif is_folder "$(undo_key from)" "$(undo_key inode)"; then echo from
  fi
}
# back_committed: MOVE_UNDO's move is done: the record names it by its id (a record of an earlier
# move back doesn't)
back_committed() {
  [ "$(head -1 "$BACK_RECORD" 2>/dev/null || true)" = moved ] && [ -n "$(undo_key id)" ] && [ "$(back_key id)" = "$(undo_key id)" ]
}

# back_undo: MOVE_UNDO's move undone: the folder found by its inode; 0.2's addon files put back while
# it is still here, then the folder renamed back; what was at the new place and this app's own files
# as the snapshot has them, and what the move made removed. Every step can run again after a kill. 1
# if the folder is at neither place, or a step fails: then MOVE_UNDO and the snapshot stay.
back_undo() {
  local f t g what p
  journal_ok || { log "$MOVE_UNDO or its snapshot ($MOVE_SNAP) isn't whole; everything stays"; return 1; }
  f=$(undo_key from) t=$(undo_key to) g=$(undo_key game)
  case "$(back_where)" in
    to)
      move_ok "$t" "$f" "$g" || { log "$t can't be renamed back to $f: $MOVE_WHY Everything stays."; return 1; }
      addons_restore "$t${g:+/$g}" "$MOVE_SNAP/addons" "$t" || { log "the addon files of $t${g:+/$g} couldn't all be put back; $MOVE_UNDO stays"; return 1; }
      rename_dir "$t" "$f" || { log "$t couldn't be renamed back to $f; everything stays"; return 1; }
      log "renamed $t back to $f"
      test_pause back-undo ;;
    from) log "$f is where $ARM_LABEL has it" ;;
    *) log "the folder of $MOVE_UNDO is at neither $f nor $t with inode $(undo_key inode); everything stays"; return 1 ;;
  esac
  # (kept, and not in the snapshot: the move had not set it aside yet)
  if [ "$(undo_key target)" = none ] || [ -e "$MOVE_SNAP/target" ]; then
    safe_rm "$t" || return 1
    if [ -e "$MOVE_SNAP/target" ]; then mkdir -p "$(dirname "$t")" && rename_dir "$MOVE_SNAP/target" "$t" || return 1; fi
  fi
  while read -r what p; do
    case "$what" in
      have)
        safe_rm --quiet "$APPDIR/$p" && mkdir -p "$(dirname "$APPDIR/$p")" && back_clone "$MOVE_SNAP/saved/$p" "$APPDIR/$p" ||
          { log "$APPDIR/$p couldn't be put back; $MOVE_UNDO stays"; return 1; } ;;
      none) safe_rm "$APPDIR/$p" || { log "$APPDIR/$p couldn't be removed; $MOVE_UNDO stays"; return 1; } ;;
    esac
  done <"$MOVE_SNAP/list"
  safe_rm --quiet "$ENG.new" "$BOTTLE.new" "$APPDIR/gamemode"/.GW2.app.new.* || true
  log "the move back is undone: $ARM_LABEL's install and GW2 on Mac's own files are as they were"
}
# back_end: MOVE_UNDO goes (the move is undone), its snapshot after it
back_end() { rm -f "$MOVE_UNDO"; safe_rm --quiet "$MOVE_SNAP" || true; }

# back_settle: after the commit: this app's settings, ReShade folder and profile from before the
# move stay in BACK_KEPT/<id> (0.2's took their place), the rest of the snapshot goes, and MOVE_UNDO
# with it. Runs again after a kill.
back_settle() {
  local id t="$MOVE_SNAP/target"
  id=$(undo_key id)
  if [ -d "$MOVE_SNAP" ]; then
    # (a Steam nobody signed in to is Valve's installer's own files: nothing to keep)
    if [ -z "$(ls -A "$t/userdata" 2>/dev/null)" ]; then safe_rm --quiet "$t" || true; fi
    safe_rm --quiet "$MOVE_SNAP/addons" || true
    rm -f "$MOVE_SNAP/saved/state" "$MOVE_SNAP/saved/install-manifest.json" "$MOVE_SNAP/saved/moved-from-0.2" "$MOVE_SNAP/saved/reshade-compiler" \
      "$MOVE_SNAP/saved/dxmt.conf" "$MOVE_SNAP/saved/bottle"/*.reg
    if [ -e "$t" ] || [ -n "$(find "$MOVE_SNAP/saved" ! -type d 2>/dev/null | head -1)" ]; then
      mkdir -p "$BACK_KEPT"
      if rename_dir "$MOVE_SNAP" "$BACK_KEPT/$id"; then log "this app's own files from before the move: $BACK_KEPT/$id"; fi
    fi
  fi
  back_end
}

# move_recover (lock, with the install lock held): a MOVE_UNDO here belongs to a move back that was
# killed, since a running one would hold the lock. Nothing happens while its rename helper or another
# run of this backend is alive, or Wine runs on either side (the next start tries again); else, under
# the locks of both apps, a committed move is settled and any other undone. MOVE_UNDO goes last, so a
# kill in the middle of this runs it again.
move_recover() {
  if [ ! -f "$MOVE_UNDO" ]; then
    # (a snapshot without its journal: nothing had changed yet, or everything was put back. Its run
    # had 0.2's install lock too, which goes unless 0.2 has it now; $$ is this process's in ( ) too)
    if [ -d "$MOVE_SNAP" ]; then
      safe_rm --quiet "$MOVE_SNAP" || true
      if [ -d "$ARM_APPDIR/.lock" ] && (arm_lock) >/dev/null; then arm_unlock; fi
    fi
    return 0
  fi
  log "a move back that was stopped left $MOVE_UNDO"
  trap back_locks_end EXIT
  if backend_alive; then die "GW2 on Mac is still finishing a move of the game. Try again in a few seconds."; fi
  # (arm_lock would make 0.2's folder: without it the game can't go back there)
  back_committed || [ -d "$ARM_APPDIR" ] || { log "$ARM_APPDIR isn't there any more"; die "$BACK_STUCK"; }
  if [ -d "$ARM_APPDIR" ]; then arm_lock; else mkdir -p "$ARM_APPDIR"; fi
  back_session
  if back_committed; then
    log "its move was done; it stays"
    back_settle
  else
    back_undo || die "$BACK_STUCK"
    back_end
  fi
  exec 7>&-
  SESSION_LOCKED=""
  registry_unlock
  arm_unlock
  trap - EXIT
}

# on_back_exit: install move-back's end: a failure or a cancel before the commit is undone here,
# after it the move stays; then every lock goes
on_back_exit() {
  local st=$?
  trap '' TERM INT HUP   # (a second Cancel doesn't stop the undo)
  if [ $st -ne 0 ]; then
    if [ -n "${FETCH_PID:-}" ]; then kill "$FETCH_PID" 2>/dev/null || true; wait "$FETCH_PID" 2>/dev/null || true; fi
    if [ -f "$MOVE_UNDO" ]; then
      stop_wine >/dev/null 2>&1 || true
      if back_committed; then back_settle
      elif back_undo; then back_end
      else log "the undo didn't finish; $MOVE_UNDO stays for the next start"
      fi
    elif [ "${BACK_STARTED:-}" = yes ]; then
      safe_rm --quiet "$MOVE_SNAP" || true
    fi
    log "install move-back ended with status $st"
  fi
  back_locks_end
}

# arm_setting <key>: 0.2's value of a setting both have, else its default there (the same as here,
# but for uiscale_cinema); a value this version doesn't know becomes this version's default. 0.2.4 and
# earlier have no Blish HUD: then this app's own blishhud stays
arm_setting() {
  local v=""
  if grep -q "^$1=" "$ARM_APPDIR/settings.conf" 2>/dev/null; then
    v=$(sed -n "s/^$1=//p" "$ARM_APPDIR/settings.conf" | tail -1)
    if setting_valid "$1" "$v"; then echo "$v"; return; fi
  elif [ "$1" = uiscale_cinema ]; then echo off; return
  elif [ "$1" = blishhud ]; then setting blishhud; return
  fi
  setting_default "$1"
}
# back_settings: settings.conf with 0.2's values. What only this version's engine has (coolworkers,
# fastlocks' spins, Game Mode's bundle) keeps the value it has here. With both on, Native fullscreen
# goes off, as set_blishhud does it.
back_settings() {
  local k v
  say "Your settings, from $ARM_LABEL"
  for k in $SETTING_KEYS; do
    case "$k" in coolworkers|fastlocks|gamemode) v=$(setting "$k") ;; *) v=$(arm_setting "$k") ;; esac
    echo "$k=$v"
  done >"$SETTINGS.move.$$"
  { echo "# GW2 on Mac settings (change them in the app: GW2 on Mac > Settings…)"; cat "$SETTINGS.move.$$"; } | put "$SETTINGS" 644
  rm -f "$SETTINGS.move.$$"
  if [ "$(setting blishhud)" = on ] && [ "$(setting nativefs)" = on ]; then write_settings nativefs off; fi
}

# back_steam: the bottle's registry knows Steam (Valve's installer, run once), and the place for
# 0.2's Steam folder is free
back_steam() {
  if ! grep -qi '^\[Software\\\\Valve\\\\Steam\]' "$BOTTLE/user.reg" 2>/dev/null; then
    install_steam
    stop_wine
  fi
  [ -e "$STEAM_DIR" ] || return 0
  if steam_library_used "$STEAM_DIR"; then die "The Steam folder Valve's installer made has a game in its library ($STEAM_DIR), so GW2 on Mac doesn't replace it."; fi
  safe_rm "$STEAM_DIR" || die "GW2 on Mac couldn't remove the empty Steam folder Valve's installer made (details in $LOGS/install.log)."
}

# back_clones: 0.2's small folders into this app: the profile's, and ReShade's with the record of the
# compiler next to Gw2-64.exe. What was here goes (the snapshot has it): 0.2's are the newer ones.
back_clones() {
  local from to f
  from="$ARM_BOTTLE/drive_c/users/$(user_of "$ARM_BOTTLE")" to="$BOTTLE/drive_c/users/$(user_of "$BOTTLE")"
  back_profile >"$MOVE_SNAP/profile"
  while IFS= read -r f; do
    [ -d "$from/$f" ] && no_link "$from/$f" || continue
    if ! no_link "$(there "$to/${f%/*}")"; then log "$to/${f%/*} is reached through a link: $from/$f isn't cloned there"; continue; fi
    back_arm_idle
    say "Your ${f##*/} folder from $ARM_LABEL ($f)"
    safe_rm "$to/$f" && run mkdir -p "$(dirname "$to/$f")" && back_clone "$from/$f" "$to/$f" ||
      die "GW2 on Mac couldn't copy $from/$f (details in $LOGS/install.log)."
    echo "$f" >>"$MOVE_SNAP/cloned"
  done <"$MOVE_SNAP/profile"
  # (0.2's Documents/Guild Wars 2 has taken this app's place: without a Blish HUD folder in it, this
  # app's own settings and modules of Blish HUD come back from the snapshot)
  f="$MOVE_SNAP/saved/bottle/drive_c/users/$(user_of "$BOTTLE")/Documents/$BLISHHUD_DATA" to="$to/Documents/$BLISHHUD_DATA"
  if [ -d "$f" ] && [ ! -e "$to" ] && [ ! -L "$to" ] && no_link "$(there "${to%/*}")"; then
    run mkdir -p "${to%/*}" && back_clone "$f" "$to" || die "GW2 on Mac couldn't copy $f (details in $LOGS/install.log)."
  fi
  if [ -d "$ARM_APPDIR/ReShade" ]; then
    say "ReShade's folder from $ARM_LABEL, with your presets"
    safe_rm "$RS" && back_clone "$ARM_APPDIR/ReShade" "$RS" || die "GW2 on Mac couldn't copy $ARM_APPDIR/ReShade (details in $LOGS/install.log)."
    move_paths "$RS/ReShade.ini" || die "GW2 on Mac couldn't change ReShade's settings ($RS/ReShade.ini; details in $LOGS/install.log)."
  fi
  rm -f "$RS_COMPILER_RECORD"
  if [ -f "$ARM_APPDIR/reshade-compiler" ]; then run cp -p "$ARM_APPDIR/reshade-compiler" "$RS_COMPILER_RECORD"; fi
  back_arm_idle
}

# back_verify: the move is whole, before its commit: the very folder at its new place, the game
# complete in it and where this app looks for it, the engine, the bottle and its registry
back_verify() {
  local bad=""
  is_folder "$BACK_DST" "$(undo_key inode)" || bad="$BACK_DST isn't the folder that was moved"
  [ -n "$bad" ] || game_ok "$BACK_DST${BACK_GAME:+/$BACK_GAME}" || bad="Guild Wars 2 isn't complete in $BACK_DST"
  game_state
  [ -n "$bad" ] || [ "$GAME_DIR" = "$BACK_DST${BACK_GAME:+/$BACK_GAME}" ] || bad="the game's folder reads as ${GAME_DIR:-none}"
  [ -n "$bad" ] || { engine_ok && [ -z "$(components_missing | head -1)" ]; } || bad="the engine isn't whole"
  [ -n "$bad" ] || { [ -f "$BOTTLE/system.reg" ] && [ -f "$MANIFEST" ]; } || bad="the bottle isn't whole"
  [ -n "$bad" ] || { [ "$(get_reg "$REG_GW2_DLLS" d3d11)" = native,builtin ] && [ "$(get_reg "$REG_GW2_DLLS" dxgi)" = native,builtin ] &&
    [ "$(get_reg "$REG_MAC" RetinaMode)" = "$([ "$(setting retina)" = on ] && echo y || echo n)" ] &&
    [ "$(get_reg "$REG_GW2_MAC" RawMouseWhenCursorHidden)" = "$([ "$(setting rawmouse)" = on ] && echo y || echo n)" ] &&
    [ "$(get_reg "$REG_GW2_MAC" NativeFullscreen)" = "$([ "$(setting nativefs)" = on ] && echo y || echo n)" ]; } || bad="the bottle's registry settings aren't in"
  [ -z "$bad" ] || die "The move didn't come out whole ($bad), so GW2 on Mac undid it: $ARM_LABEL's install is as it was."
}

# back_commit: the record, written atomically: from here the move is done. cleanup=pending until 0.2's
# leftovers are gone, each named with its inode (retire=), so what a later install of 0.2 makes there
# is never taken for them; docs=no when the game's Documents folder of 0.2 has no clone here
back_commit() {
  local n docs=yes
  if [ -d "$ARM_BOTTLE/drive_c/users/$(user_of "$ARM_BOTTLE")/Documents/Guild Wars 2" ] &&
    ! grep -qxF "Documents/Guild Wars 2" "$MOVE_SNAP/cloned" 2>/dev/null; then docs=no; fi
  { printf 'moved\nid=%s\nold=%s\nnew=%s\ngame=%s\ninode=%s\ncleanup=pending\ndocs=%s\n' "$(undo_key id)" "$BACK_SRC" "$BACK_DST" "$BACK_GAME" "$(undo_key inode)" "$docs"
    for n in $ARM_FILES; do
      if [ -e "$ARM_APPDIR/$n" ] && [ ! -L "$ARM_APPDIR/$n" ]; then echo "retire=$(stat -f %i "$ARM_APPDIR/$n") $n"; fi
    done; } | put "$BACK_RECORD" 644
}

# --- 0.2's leftovers, after the commit

# player_files <bottle>: the first file in it that may be the player's own and has no clone here: in
# the Windows user's folders (Documents, Desktop, ...; not shortcuts, and the game's Documents
# folder only when it wasn't cloned), or a folder next to Windows' and Steam's own in drive_c and the
# two Program Files. The Blish HUD that 0.2 placed isn't the player's, unless it has a Settings folder
# (their settings and modules)
player_files() {
  local u c="$1/drive_c" d f n
  u="$c/users/$(user_of "$1")"
  for d in Documents Desktop Downloads Music Pictures Videos "Saved Games"; do
    [ -d "$u/$d" ] && [ ! -L "$u/$d" ] || continue
    find "$u/$d" -type f ! -iname '*.lnk' ! -iname '*.url' ! -iname desktop.ini ! -name .DS_Store 2>/dev/null | while IFS= read -r f; do
      if [ "$(back_key docs)" = yes ] && path_under "$f" "$u/Documents/Guild Wars 2"; then continue; fi
      echo "$f"
    done | head -1
  done
  for d in "$c" "$c/Program Files" "$c/Program Files (x86)"; do
    for f in "$d"/*; do
      n=$(printf '%s' "${f##*/}" | tr '[:upper:]' '[:lower:]')
      case "$n" in
        windows|users|programdata|'program files'|'program files (x86)'|'common files'|'internet explorer'|'windows media player'|'windows nt'|windowspowershell|desktop.ini) continue ;;
      esac
      if [ "$f" = "$c/Blish HUD" ] && [ -f "$f/$BLISHHUD_RECORD" ] && [ ! -L "$f" ] && [ ! -e "$f/Settings" ] && [ ! -L "$f/Settings" ]; then continue; fi
      if [ -f "$f" ]; then echo "$f"; elif [ -d "$f" ]; then find "$f" -type f 2>/dev/null | head -1; fi
    done
  done
}
# back_done [<kept folder>]: BACK_RECORD with cleanup=done
back_done() {
  { sed '/^cleanup=/d; /^retire=/d; /^docs=/d; /^kept=/d' "$BACK_RECORD"; echo cleanup=done; [ -z "${1:-}" ] || echo "kept=$1"; } | put "$BACK_RECORD" 644
}
# back_cleanup (0.2's install lock and session lock held, nothing of it running): only once the
# move is committed and the game is here: the very folder, complete. 0.2's leftovers, by the inodes
# the record has, are first renamed into one folder (its manifest, record and bottle first, so no
# empty install of 0.2 is ever half there), then removed (safe_rm); a bottle with a game or a
# player's files in it stays in that folder. BACK_LEFT: the folder, if it stays. 1 if it has to run
# again later; the move stays either way.
back_cleanup() {
  local id left i n f new game hit=""
  BACK_LEFT=""
  id=$(back_key id) new=$(back_key new) game=$(back_key game)
  [ "$(head -1 "$BACK_RECORD" 2>/dev/null || true)" = moved ] && [ "$(back_key cleanup)" = pending ] && [ -n "$id" ] || return 0
  case "$id" in *[!0-9-]*) log "$BACK_RECORD isn't whole: $ARM_LABEL's leftovers stay"; return 1 ;; esac
  in_drive_c "$new" "$BOTTLE" && is_folder "$new" "$(back_key inode)" && game_ok "$new${game:+/$game}" && [ -f "$MANIFEST" ] && [ -f "$BOTTLE/system.reg" ] ||
    { log "the moved game isn't complete in $new: $ARM_LABEL's leftovers stay"; return 1; }
  no_link "$ARM_APPDIR" || { log "$ARM_APPDIR isn't a folder, or is reached through a link: $ARM_LABEL's leftovers stay"; return 1; }
  left="$ARM_APPDIR/left-by-move-$id"
  mkdir -p "$left" && no_link "$left" || return 1
  sed -n 's/^retire=//p' "$BACK_RECORD" >"$left/.list" || return 1
  while read -r i n; do
    in_list "$n" "$ARM_FILES" || continue
    f="$ARM_APPDIR/$n"
    [ -e "$f" ] && [ ! -L "$f" ] && [ ! -e "$left/$n" ] || continue
    [ "$(stat -f %i "$f")" = "$i" ] || { log "$f isn't the one the move left: it stays"; continue; }
    rename_dir "$f" "$left/$n" || return 1
  done <"$left/.list"
  test_pause back-retired
  [ "${GW2_ON_MAC_BACK_FAIL:-}" != retired ] || [ -z "$ROOT" ] || return 1
  if [ -d "$left/bottle" ]; then hit=$(player_files "$left/bottle" | head -1) || true; fi
  for f in "$left"/*; do
    [ -e "$f" ] || [ -L "$f" ] || continue
    if [ "$f" = "$left/bottle" ] && [ -n "$hit" ]; then log "$f stays: it has files that may be yours ($hit)"; continue; fi
    safe_rm "$f" || true
  done
  # (a later install of 0.2 has its caches there)
  if [ ! -f "$ARM_APPDIR/install-manifest.json" ]; then safe_rm "$ARM_CACHE" || true; fi
  rm -f "$left/.list"
  rmdir "$left" 2>/dev/null || BACK_LEFT=$left
  back_done "$BACK_LEFT"
  log "$ARM_LABEL's engine, bottle and caches are gone${BACK_LEFT:+, but for $BACK_LEFT}"
}

# back_finish (this app's install lock held): a committed move's cleanup, if it is still to do. Dies
# if it can't run now: the record keeps it pending. The caller lets go of 0.2's locks (back_locks_end).
back_finish() {
  [ "$(back_key cleanup)" = pending ] || return 0
  if [ ! -d "$ARM_APPDIR" ]; then back_done; return 0; fi
  arm_lock
  arm_session || die "A session of Guild Wars 2 is starting or ending in $ARM_LABEL. Quit the game and Steam there, then try again."
  arm_busy
  [ "$BACK_BUSY" = none ] || die "$BACK_WAIT"
  back_cleanup || die "What $ARM_LABEL left in $ARM_APPDIR couldn't be removed. Move that folder away in Finder, then try again (details in $LOGS/install.log)."
}

# recover: a killed move back undone (lock does it), or what its commit left to do done
cmd_recover() {
  [ -z "$DRY" ] && back_unfinished || { echo "@done Nothing to finish."; return 0; }
  open_log
  log "---- recover $VERSION root=${ROOT:-/}"
  lock
  trap back_locks_end EXIT
  back_finish
  echo "@done Finished what a stopped move of Guild Wars 2 left."
}

# install move-back
install_back() {
  local id what="" kept=""
  FETCH_PID="" CREATED="" BACK_STARTED=""
  open_log
  log "---- install move-back $VERSION (dxmt $DXMT_VERSION, engine $ENGINE_NAME) root=${ROOT:-/} dry=${DRY:-0}"
  phase 1
  step "Checking your Mac"
  # (before the locks, so a refusal changes nothing; with a stopped move here, after lock has undone it)
  [ -f "$MOVE_UNDO" ] || back_check
  if [ -n "$DRY" ]; then
    [ "${BACK:-}" = yes ] || back_check
    echo "[dry-run] $BACK_BOTTLE bottle; rename $BACK_SRC to $BACK_DST; then remove $ARM_LABEL's engine, bottle and caches"
    echo "@done Guild Wars 2 can move from $ARM_LABEL (a dry run: nothing changed)."
    return 0
  fi
  lock
  trap on_back_exit EXIT
  trap 'exit 143' TERM INT HUP
  arm_lock
  back_session
  back_check
  log "move back: route $BACK_ROUTE, $BACK_BOTTLE bottle, moved from here before: $BACK_PRIOR, $BACK_SRC to $BACK_DST"
  id="$(date +%s)-$$"
  BACK_STARTED=yes
  back_save
  test_pause back-snapshot
  back_fail snapshot
  back_journal "$id"
  test_pause back-journal
  back_fail journal
  step "The Wine engine"
  install_engine
  phase 2
  step "The game's own bottle"
  if [ -e "$BACK_DST" ]; then
    rename_dir "$BACK_DST" "$MOVE_SNAP/target" || die "GW2 on Mac couldn't set $BACK_DST aside (details in $LOGS/install.log)."
  fi
  back_settings
  install_bottle
  if [ "$BACK_ROUTE" = steam ]; then phase 3; back_steam; fi
  test_pause back-bottle
  back_fail bottle
  if [ "$BACK_ROUTE" = steam ]; then phase 4; else phase 3; fi
  step "Your install, from $ARM_LABEL"
  back_clones
  test_pause back-cloned
  back_fail cloned
  run mkdir -p "${BACK_DST%/*}"
  move_ok "$BACK_SRC" "$BACK_DST" "$BACK_GAME" || die "$MOVE_WHY"
  say "Moving $BACK_SRC to $BACK_DST: a rename on the same disk, so it takes no extra space"
  rename_dir "$BACK_SRC" "$BACK_DST" || die "GW2 on Mac couldn't rename $BACK_SRC to $BACK_DST (details in $LOGS/install.log)."
  is_folder "$BACK_DST" "$(undo_key inode)" || die "$BACK_DST isn't the folder GW2 on Mac renamed (details in $LOGS/install.log)."
  test_pause back-renamed
  back_fail renamed
  set_state route "$BACK_ROUTE"
  set_state origin move
  set_state game_dir "$BACK_DST${BACK_GAME:+/$BACK_GAME}"
  move_paths "$BACK_DST/${BACK_GAME:+$BACK_GAME/}ReShade.ini" || die "GW2 on Mac couldn't change ReShade's settings in the game folder (details in $LOGS/install.log)."
  if [ "$BACK_ROUTE" = steam ]; then phase 5; else phase 4; fi
  step "Finishing touches"
  game_state
  finish_touches
  # (Steam's record says it has something to bring first: the window follows Steam, as at an install)
  [ "$GAME" = yes ] || set_state stage waiting_game
  test_pause back-touched
  back_fail touched
  back_verify
  back_commit
  trap '' TERM INT HUP   # (done: a Cancel from here on would only leave the cleanup for later)
  test_pause back-committed
  back_settle
  if ! back_cleanup; then warn "$ARM_LABEL's leftovers ($ARM_APPDIR) couldn't be removed yet. GW2 on Mac tries again when it opens."; fi
  log "install move-back complete ($BACK_SRC renamed to $BACK_DST)"
  back_blishhud
  back_locks_end
  trap - EXIT TERM INT HUP
  arcdps_state
  reshade_state
  [ "$ARC" != on ] || what=arcdps
  [ "$RSH" != on ] || what="${what:+$what, }ReShade with your presets"
  [ "$(uiscale_state)" != on ] || what="${what:+$what, }the larger interface"
  blishhud_state
  [ "$BH" != on ] || what="${what:+$what, }Blish HUD"
  [ -z "$BACK_LEFT" ] || kept=" Some of $ARM_LABEL's files may be yours (or couldn't be removed), so they are kept in $BACK_LEFT."
  if [ "$GAME" = yes ]; then
    echo "@done Guild Wars 2 moved from $ARM_LABEL, on this disk, with your settings${what:+ and addons ($what)}.$kept$([ "$BACK_ROUTE" != steam ] || echo " Steam may ask you to sign in once.") Press Play."
  else
    step "Steam opens: it brings Guild Wars 2 up to date"
    launch "$STEAM_EXE" "steam://install/$GW2_APPID"
    echo "@done Guild Wars 2 moved from $ARM_LABEL, on this disk.$kept Steam is starting: it brings the game up to date, and may ask you to sign in once; this window follows it."
  fi
}

# --- check-setup: ArenaNet's Gw2Setup-64.exe, checked without new tools (macOS's own openssl):
# a PE x86_64 executable with an Authenticode signature that is valid (the signer's signature over
# its signed attributes; their message digest over the SpcIndirectData content), covers this very
# file (its PE hash, recomputed here) and was made with a certificate issued to ArenaNet by one of
# SIGNER_CAS. Those stand for the chain, which ends in roots macOS doesn't have; nor are its dates
# checked (the installer was signed in 2016 and carries a timestamp of then).

le32() { od -An -tu4 -j "$2" -N4 "$1" | tr -d ' '; }   # <file> <offset>
le16() { od -An -tu2 -j "$2" -N2 "$1" | tr -d ' '; }
bytes() { dd if="$1" bs=1 skip="$2" count="$3" 2>/dev/null; }   # <file> <offset> <count>
setup_bad() { echo "@error $*"; exit 1; }
# A signature's DER is read by position, from its bytes: asn1parse prints whatever is in there, so a
# search of its text also finds what no one signed.
# der_at <file> <offset> <end>: the element there, which must end by <end>: DER_AT, DER_TAG, DER_BODY
# (where its content starts) and DER_END
der_at() {
  local file=$1 end=$3 n b
  DER_AT=$2
  [ "$DER_AT" -lt "$end" ] || return 1
  # shellcheck disable=SC2046 # (one number a byte, split on purpose)
  set -- $(od -An -v -tu1 -j "$DER_AT" -N5 "$file")
  [ $# -ge 2 ] || return 1
  DER_TAG=$1
  case "$2:$#" in
    129:[345]) n=$3 b=3 ;;
    130:[45]) n=$(($3 * 256 + $4)) b=4 ;;
    131:5) n=$((($3 * 256 + $4) * 256 + $5)) b=5 ;;
    *) [ "$2" -lt 128 ] || return 1; n=$2 b=2 ;;
  esac
  DER_BODY=$((DER_AT + b)) DER_END=$((DER_AT + b + n))
  [ "$DER_END" -le "$end" ]
}
# der_child <file> <start> <end> <n> <tag>: the <n>th element from <start> on, and it has that tag
der_child() {
  local at=$2 i=1
  while der_at "$1" "$at" "$3"; do
    if [ $i = "$4" ]; then [ "$DER_TAG" = "$5" ]; return; fi
    at=$DER_END i=$((i + 1))
  done
  return 1
}
# der_hex <file>: the content of the element der_at or der_child found
der_hex() { od -An -v -tx1 -j "$DER_BODY" -N $((DER_END - DER_BODY)) "$1" | tr -d ' \n'; }
# sig_read <folder>: takes Authenticode's parts out of its sig.der, each from its one place there. SIG_ALG
# (sha256) and SIG_HASH: the PE hash; SIG_MD: the signed messageDigest; spc.bin: the content it is of;
# attrs.der: the signed attributes as they were signed (a SET); sig.bin: the signature over them
sig_read() {
  local t=$1 f="$1/sig.der" b e sb se n
  # ContentInfo { signedData, [0] { SignedData } }, then only the zeros that align it to 8 bytes (the
  # PE hash covers neither the table nor its length)
  e=$(stat -f %z "$f")
  der_child "$f" 0 "$e" 1 48 && [ $((e - DER_END)) -lt 8 ] &&
    [ -z "$(tail -c +$((DER_END + 1)) "$f" | od -An -v -tx1 | tr -d ' \n0')" ] || return 1
  b=$DER_BODY e=$DER_END
  der_child "$f" "$b" "$e" 1 6 && [ "$(der_hex "$f")" = 2a864886f70d010702 ] &&
    der_child "$f" "$b" "$e" 2 160 && der_child "$f" "$DER_BODY" "$DER_END" 1 48 || return 1
  sb=$DER_BODY se=$DER_END
  # its third: { SPC_INDIRECT_DATA, [0] { SpcIndirectDataContent { data, { { algorithm }, hash } } } }
  der_child "$f" "$sb" "$se" 3 48 && b=$DER_BODY e=$DER_END &&
    der_child "$f" "$b" "$e" 1 6 && [ "$(der_hex "$f")" = 2b060104018237020104 ] &&
    der_child "$f" "$b" "$e" 2 160 && der_child "$f" "$DER_BODY" "$DER_END" 1 48 || return 1
  b=$DER_BODY e=$DER_END
  bytes "$f" "$b" $((e - b)) >"$t/spc.bin"
  der_child "$f" "$b" "$e" 2 48 && b=$DER_BODY e=$DER_END &&
    der_child "$f" "$b" "$e" 2 4 && SIG_HASH=$(der_hex "$f") &&
    der_child "$f" "$b" "$e" 1 48 && der_child "$f" "$DER_BODY" "$DER_END" 1 6 || return 1
  case "$(der_hex "$f")" in
    2b0e03021a) SIG_ALG=sha1 ;;
    608648016503040201) SIG_ALG=sha256 ;;
    608648016503040202) SIG_ALG=sha384 ;;
    608648016503040203) SIG_ALG=sha512 ;;
    *) return 1 ;;
  esac
  # the signers, after the certificates and the revocation lists if there are any; the first one's
  # fourth is the signed attributes, its sixth the signature
  n=4
  until der_child "$f" "$sb" "$se" $n 49; do n=$((n + 1)); [ $n -le 6 ] || return 1; done
  der_child "$f" "$DER_BODY" "$DER_END" 1 48 && sb=$DER_BODY se=$DER_END &&
    der_child "$f" "$sb" "$se" 6 4 || return 1
  bytes "$f" "$DER_BODY" $((DER_END - DER_BODY)) >"$t/sig.bin"
  der_child "$f" "$sb" "$se" 4 160 || return 1
  sb=$DER_BODY se=$DER_END
  { printf '\061'; bytes "$f" $((DER_AT + 1)) $((DER_END - DER_AT - 1)); } >"$t/attrs.der"
  # (messageDigest, there once)
  SIG_MD=""
  while [ "$sb" -lt "$se" ]; do
    der_child "$f" "$sb" "$se" 1 48 || return 1
    b=$DER_BODY e=$DER_END sb=$DER_END
    der_child "$f" "$b" "$e" 1 6 || return 1
    [ "$(der_hex "$f")" = 2a864886f70d010904 ] || continue
    [ -z "$SIG_MD" ] && der_child "$f" "$b" "$e" 2 49 && der_child "$f" "$DER_BODY" "$DER_END" 1 4 || return 1
    SIG_MD=$(der_hex "$f")
  done
  [ -n "$SIG_MD" ] && [ -n "$SIG_HASH" ]
}
# issued_by_ca <certificate> <folder with cert*.pem>: one of those certificates is in SIGNER_CAS, and
# its key signed this one
issued_by_ca() {
  local t=$2 b e ca sum alg
  /usr/bin/openssl x509 -in "$1" -outform DER -out "$t/leaf.der" 2>/dev/null || return 1
  # (a certificate: what is signed, the algorithm, and the signature, a BIT STRING whose first byte
  # counts its unused bits)
  der_child "$t/leaf.der" 0 "$(stat -f %z "$t/leaf.der")" 1 48 || return 1
  b=$DER_BODY e=$DER_END
  der_child "$t/leaf.der" "$b" "$e" 1 48 || return 1
  bytes "$t/leaf.der" "$DER_AT" $((DER_END - DER_AT)) >"$t/tbs.der"
  der_child "$t/leaf.der" "$b" "$e" 3 3 || return 1
  bytes "$t/leaf.der" $((DER_BODY + 1)) $((DER_END - DER_BODY - 1)) >"$t/leaf.sig"
  for ca in "$t"/cert*.pem; do
    sum=$(/usr/bin/openssl x509 -in "$ca" -outform DER 2>/dev/null | shasum -a 256 | cut -d' ' -f1)
    in_list "$sum" "$SIGNER_CAS" || continue
    /usr/bin/openssl x509 -in "$ca" -pubkey -noout >"$t/ca.key" 2>/dev/null || continue
    for alg in sha256 sha384 sha512; do
      ! /usr/bin/openssl dgst -$alg -verify "$t/ca.key" -signature "$t/leaf.sig" "$t/tbs.der" >/dev/null 2>&1 || return 0
    done
  done
  return 1
}
cmd_check_setup() {
  local f=${1:-} pe opt cs dd certoff certlen size t got ok="" cert subject
  # (its pipes stop reading early on purpose: grep -m1, head -c)
  set +o pipefail
  [ ! -L "$f" ] || setup_bad "That is a link to a file. Use Gw2Setup-64.exe itself."
  [ -f "$f" ] || setup_bad "That file is not there."
  size=$(stat -f %z "$f")
  [ "$(head -c 2 "$f")" = MZ ] || setup_bad "This is not a Windows program."
  pe=$(le32 "$f" 60)
  [ "$(bytes "$f" "$pe" 4 | od -An -tx1 | tr -d ' \n')" = 50450000 ] || setup_bad "This is not a Windows program."
  [ "$(le16 "$f" $((pe + 4)))" = 34404 ] || setup_bad "This is not the 64-bit installer (Gw2Setup-64.exe)."
  opt=$((pe + 24))
  [ "$(le16 "$f" "$opt")" = 523 ] || setup_bad "This is not a 64-bit Windows program."
  cs=$((opt + 64))                    # CheckSum
  dd=$((opt + 112 + 4 * 8))           # the data directory's Certificate Table entry (PE32+)
  certoff=$(le32 "$f" "$dd")
  certlen=$(le32 "$f" $((dd + 4)))
  [ "$certoff" -ge $((dd + 8)) ] && [ "$certlen" -gt 8 ] && [ $((certoff + certlen)) -le "$size" ] ||
    setup_bad "This program is not signed. Download Gw2Setup-64.exe again from ArenaNet's site."
  # (nothing after the signature, which the PE hash below doesn't cover)
  [ $((certoff + certlen)) = "$size" ] || setup_bad "This file was changed after it was signed. Download Gw2Setup-64.exe again from ArenaNet's site."
  t=$(mktemp -d "${TMPDIR:-/tmp}/gw2om-check.XXXXXX"); CHECK_TMP=$t
  trap 'rm -rf "$CHECK_TMP"' EXIT
  # WIN_CERTIFICATE: dwLength, wRevision, wCertificateType, then the PKCS#7 SignedData (DER)
  bytes "$f" $((certoff + 8)) $((certlen - 8)) >"$t/sig.der"
  sig_read "$t" || setup_bad "The signature of this file can't be read. Download Gw2Setup-64.exe again from ArenaNet's site."
  # this file's PE hash: all of it but the checksum, the certificate table entry and the table
  got=$( { head -c "$cs" "$f"; bytes "$f" $((cs + 4)) $((dd - cs - 4))
           tail -c +$((dd + 8 + 1)) "$f" | head -c $((certoff - dd - 8)); } | shasum -a "${SIG_ALG#sha}" | cut -d' ' -f1)
  [ "$SIG_HASH" = "$got" ] || setup_bad "This file was changed after it was signed. Download Gw2Setup-64.exe again from ArenaNet's site."
  # the signed attributes hold the digest of the content that hash is in, and the signature is over them
  [ "$SIG_MD" = "$(shasum -a "${SIG_ALG#sha}" "$t/spc.bin" | cut -d' ' -f1)" ] || setup_bad "The signature of this file is not valid."
  # the certificate whose key made it, and its organisation
  /usr/bin/openssl pkcs7 -inform DER -in "$t/sig.der" -print_certs >"$t/certs.pem" 2>/dev/null || true
  awk -v d="$t" '/-----BEGIN CERTIFICATE-----/ { n++ } n { print > (d "/cert" n ".pem") }' "$t/certs.pem"
  for cert in "$t"/cert*.pem; do
    [ -f "$cert" ] || continue
    /usr/bin/openssl x509 -in "$cert" -pubkey -noout >"$t/key.pem" 2>/dev/null || continue
    if /usr/bin/openssl dgst -"$SIG_ALG" -verify "$t/key.pem" -signature "$t/sig.bin" "$t/attrs.der" >/dev/null 2>&1; then
      ok=$cert; break
    fi
  done
  [ -n "$ok" ] || setup_bad "The signature of this file is not valid. Download Gw2Setup-64.exe again from ArenaNet's site."
  subject=$(/usr/bin/openssl x509 -in "$ok" -noout -subject -nameopt multiline 2>/dev/null | sed -n 's/^ *organizationName *= *//p' | head -1)
  case "$subject" in
    "$SIGNER"|"$SIGNER "*|"$SIGNER,"*)
      issued_by_ca "$ok" "$t" ||
        setup_bad "The certificate that signed this file isn't from an authority ArenaNet uses. Use Gw2Setup-64.exe from ArenaNet's official site."
      echo "@done $(basename "$f") · signed by $subject" ;;
    *) setup_bad "This file is signed by ${subject:-someone else}, not by $SIGNER. Use Gw2Setup-64.exe from ArenaNet's official site." ;;
  esac
}

# --- Status

status() {
  local free b l installed=no
  # (a move back that was killed is undone, or its cleanup finished, before anything is reported; in a
  # process of its own, since the lock's owner is its pid. A run that holds the lock is still at work.)
  if [ -z "$DRY" ] && back_unfinished; then
    BACK_UNDO_WHY=$(/bin/bash "$0" recover 2>/dev/null </dev/null | sed -n 's/^@error //p' | tail -1) || true
  fi
  echo "version=$VERSION"
  echo "engine=$ENGINE_NAME"
  echo "engine_title=$ENGINE_TITLE"
  echo "dxmt=$DXMT_VERSION"
  echo "root=${ROOT:-/}"
  echo "app_dir=$APPDIR"
  echo "rosetta=$(rosetta_ok && echo yes || echo no)"
  echo "arch=$(uname -m)"
  echo "macos=$(macos_version)"
  echo "next_version=$(next_macos && echo "$NEXT_VERSION" || true)"
  [ -f "$MANIFEST" ] && engine_ok && [ -f "$BOTTLE/system.reg" ] && installed=yes
  echo "installed=$installed"
  echo "installed_version=$(json_get "$MANIFEST" version)"
  echo "engine_installed=$(engine_ok && echo yes || echo no)"
  echo "graphics=$(graphics_state)"
  if [ "$(setting gamemode)" != on ]; then echo "gamemode=off"
  elif gamemode_current; then echo "gamemode=yes"; else echo "gamemode=no"; fi
  echo "route=$(state route)"
  echo "origin=$(state origin)"
  echo "steam=$([ -f "$STEAM_DIR/steam.exe" ] && echo yes || echo no)"
  game_state
  echo "game=$GAME"
  echo "game_dir=$GAME_DIR"
  echo "game_bytes=$GAME_BYTES"
  echo "game_total=$GAME_TOTAL"
  echo "stage=$(state stage)"
  free=$(free_kb)
  echo "disk_free=$(( ${free:-0} * 1024 ))"
  echo "disk_needed=$DISK_NEEDED"
  l=$(proc_list)
  b=$(busy_of "$l")
  echo "busy=$b"
  case "$b" in none) echo "busy_detail=" ;; *) echo "busy_detail=$(proc_names "$l" "$b")" ;; esac
  echo "uiscale=$(setting uiscale)"
  arcdps_state
  echo "arcdps=$([ "$ARC" = on ] && echo on || echo off)"
  echo "arcdps_state=$ARC"
  echo "arcdps_foreign=$ARC_FOREIGN"
  echo "arcdps_dll=$ARC_DLL"
  echo "reshade=$(setting reshade)"
  reshade_lines
  echo "blishhud=$(setting blishhud)"
  blishhud_lines
  echo "session=$(session_live)"
  back_lines
}

settings() {
  local k
  echo "installed=$([ -f "$MANIFEST" ] && echo yes || echo no)"
  if session_running; then echo "running=yes"; else echo "running=no"; fi
  echo "route=$(state route)"
  for k in $SETTING_KEYS; do echo "$k=$(setting "$k")"; done
  echo "uiscale_state=$(uiscale_state)"
  echo "nativefs_state=$(nativefs_state)"
  arcdps_state
  echo "arcdps=$([ "$ARC" = on ] && echo on || echo off)"
  echo "arcdps_state=$ARC"
  echo "arcdps_foreign=$ARC_FOREIGN"
  echo "arcdps_dll=$ARC_DLL"
  reshade_lines
  blishhud_lines
  echo "cpus=$CPU_MAX"
  echo "steam_login=$(steam_remembers_login && echo yes || echo no)"
}

cmd_set() {
  local key="${1:-}" value="${2:-}"
  # (arcdps: not kept in settings.conf; the game folder says whether it is on, arcdps_state.
  # reshade: the player's wish is kept there, set_reshade writes it)
  { [ "$key" = arcdps ] && { [ "$value" = on ] || [ "$value" = off ]; }; } || setting_valid "$key" "$value" ||
    { echo "@error Unknown setting: $key=$value"; exit 2; }
  [ -f "$MANIFEST" ] || die "GW2 on Mac is not installed."
  open_log
  log "---- set $key=$value"
  lock
  trap 'unlock' EXIT
  if [ "$key" = arcdps ]; then set_arcdps "$value"; return; fi
  if [ "$key" = reshade ]; then set_reshade "$value"; return; fi
  if [ "$key" = blishhud ]; then set_blishhud "$value"; return; fi
  if [ "$key=$value" = nativefs=on ] && [ "$(nativefs_state)" != ok ]; then die "$(nativefs_state | sed 's/^off://')"; fi
  write_settings "$key" "$value"
  case "$key" in
    fpscap) write_dxmt_conf ;;
    uiscale|uiscale_size|uiscale_sans|uiscale_cinema) sync_uiscale; apply_registry ;;
    retina|rawmouse|mousespeed) apply_registry ;;
    nativefs) apply_registry nativefs ;;
    gamemode) [ "$value" = off ] || gamemode_current || install_gamemode ;;
  esac
  if session_running; then
    echo "@done $key=$value. It takes effect the next time the game starts after Steam has quit."
  else
    echo "@done $key=$value. It takes effect the next time the game starts."
  fi
}

# lock: the install lock (no two installs, repairs, uninstalls, settings changes or engine
# updates at once): the folder .lock with its owner's pid. Creating it and publishing the pid,
# taking over one whose owner is gone (killed, the Mac switched off) and removing it all happen
# under the claim: Logs/.lock-claim, a kernel lock (the session helper's flock) that every contender
# must get, held only for those few steps and released before anything else runs, so no child
# (Wine, Steam) ever inherits it. unlock removes .lock only for its owner.
LOCK_CLAIM="$LOGS/.lock-claim"     # (in the logs folder, which uninstall keeps: the same file for good)
LOCK_WAIT=5                       # seconds a contender waits for the claim (held only briefly)
[ -z "$ROOT" ] || LOCK_WAIT="${GW2_ON_MAC_LOCK_WAIT:-$LOCK_WAIT}"
claim() {   # <seconds> [<claim file>]: the claim on fd 6, waiting up to that long
  local i=0 n=$(( $1 * 10 ))
  exec 6>>"${2:-$LOCK_CLAIM}"
  until "$LOCKER" take 6 2>/dev/null; do
    i=$((i + 1))
    [ "$i" -lt "$n" ] || { exec 6>&-; return 1; }
    sleep 0.1
  done
}
unclaim() { exec 6>&-; }
# lock: this app's install lock, then a move back that a killed run left is undone or finished
# (move_recover). arm_lock: GW2 on Mac 0.2's, the same folder and claim in its own folders, so neither
# app installs, repairs or removes anything there meanwhile.
lock() {
  [ -z "$DRY" ] || return 0
  lock_take "$APPDIR" "$LOGS" "Another GW2 on Mac install, repair or uninstall is running."
  move_recover
}
arm_lock() {
  lock_take "$ARM_APPDIR" "$ARM_LOGS" "$ARM_LABEL is still installing, repairing or removing something. Let it finish, then try again."
}
unlock() { unlock_folder "$APPDIR" "$LOCK_CLAIM"; }
arm_unlock() { unlock_folder "$ARM_APPDIR" "$ARM_LOGS/.lock-claim"; }
lock_take() {   # <app folder> <its logs folder> <what to say when another holds it>
  local dir=$1 claim="$2/.lock-claim" busy=$3 p age
  mkdir -p "$dir" "$2"
  if [ ! -x "$LOCKER" ]; then
    # (without the helper: no claim, so no takeover either)
    mkdir "$dir/.lock" 2>/dev/null || die "$busy"
    echo $$ >"$dir/.lock/pid"
    return 0
  fi
  claim "$LOCK_WAIT" "$claim" || die "$busy"
  if mkdir "$dir/.lock" 2>/dev/null; then
    echo $$ >"$dir/.lock/pid"
    unclaim
    test_pause locked
    return 0
  fi
  p=$(cat "$dir/.lock/pid" 2>/dev/null || true)
  test_pause lock-owner-read
  age=$(( $(date +%s) - $(stat -f %m "$dir/.lock" 2>/dev/null || date +%s) ))
  # (gone: its pid no longer runs, which it can't while it holds .lock (unlock needs the claim);
  # or no pid after a minute: its owner killed right after mkdir)
  if [ -d "$dir/.lock" ] && { { [ -n "$p" ] && ! kill -0 "$p" 2>/dev/null; } || { [ -z "$p" ] && [ "$age" -gt 60 ]; }; }; then
    test_pause lock-stale-checked
    log "taking over the install lock left by ${p:-a process} that is gone ($dir)"
    echo $$ >"$dir/.lock/pid"
    unclaim
    test_pause locked
    return 0
  fi
  unclaim
  die "$busy"
}
unlock_folder() {   # <app folder> <claim file>
  [ "$(cat "$1/.lock/pid" 2>/dev/null || true)" = "$$" ] || return 0
  if [ -x "$LOCKER" ]; then
    # (if the claim can't be had, .lock stays: once this process is gone, it is taken over)
    claim 20 "$2" || { log "the install lock's claim stayed busy; $1/.lock is left for a takeover"; return 0; }
  fi
  [ "$(cat "$1/.lock/pid" 2>/dev/null || true)" != "$$" ] || rm -rf "$1/.lock"
  unclaim
}

write_manifest() {
  put "$MANIFEST" 644 <<EOF
{
  "app": "GW2 on Mac",
  "version": "$VERSION",
  "installed": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "route": "$(state route)",
  "engine": "$ENGINE_NAME",
  "engine_sha256": "$ENGINE_SHA256",
  "dxmt": "$DXMT_VERSION",
  "dxmt_d3d11_sha256": "$(sha256 "$COMP/dxmt/x86_64-windows/d3d11.dll")",
  "winemetal_sha256": "$(sha256 "$COMP/dxmt/x86_64-unix/winemetal.so")",
  "ntdll_sha256": "$(sha256 "$COMP/heat/ntdll.so")",
  "wineserver_sha256": "$(sha256 "$COMP/heat/wineserver")",
  "winemac_sha256": "$(sha256 "$COMP/winemac/winemac.so")",
  "winemac_pe64_sha256": "$(sha256 "$COMP/winemac/x86_64-windows/winemac.drv")",
  "winemac_pe32_sha256": "$(sha256 "$COMP/winemac/i386-windows/winemac.drv")",
  "win32u_sha256": "$(sha256 "$COMP/winemac/win32u.so")",
  "app_files": ["$(echo $APP_FILES | sed 's/ /", "/g')"],
  "logs": "$LOGS",
  "caches": ["$CACHE"]
}
EOF
}

# --- Install

on_install_exit() {
  local st=$? c
  if [ $st -ne 0 ] && [ -z "$DRY" ]; then
    if [ -n "${FETCH_PID:-}" ]; then kill "$FETCH_PID" 2>/dev/null || true; fi
    stop_wine >/dev/null 2>&1 || true
    # all or nothing: what this run created goes again (an earlier engine or bottle stays)
    for c in $CREATED; do
      if [ -e "$APPDIR/$c" ]; then rm -rf "${APPDIR:?}/$c"; log "removed $c (install failed)"; fi
    done
    # the game's files this run cloned or copied (and Steam's record of them), if the bottle stays
    if [ -n "${FETCH_PID:-}" ]; then wait "$FETCH_PID" 2>/dev/null || true; fi
    if [ -n "${IMPORT_DST:-}" ] && [ -e "$IMPORT_DST" ]; then rm -rf "$IMPORT_DST"; log "removed $IMPORT_DST (install failed)"; fi
    if [ -n "${IMPORT_ACF:-}" ] && [ -e "$IMPORT_ACF" ]; then rm -f "$IMPORT_ACF"; fi
    rm -rf "$APPDIR"/*.new "$APPDIR/gamemode"/.GW2.app.new.* 2>/dev/null || true
    log "install failed (status $st)"
  fi
  unlock
}

# preflight [import]: (an import checks the space its copy needs itself)
preflight() {
  [ "$(uname -m)" = arm64 ] || die "GW2 on Mac needs a Mac with Apple silicon."
  rosetta_ok || die "Rosetta is not installed. Install it (softwareupdate --install-rosetta in Terminal), then try again."
  check_not_running
  local avail
  avail=$(free_kb)
  [ "${avail:-0}" -gt 3000000 ] || die "Not enough free disk space (the engine and Steam need about 3 GB, the game about 75 GB)."
  [ "${1:-}" = import ] || [ "$((${avail:-0} * 1024))" -ge "$DISK_NEEDED" ] || warn "Only $(( ${avail:-0} / 1000000 )) GB free: Guild Wars 2 needs about 75 GB."
}

# The bottle: created once (wineboot), then its settings (registry, dxmt.conf) and Game Mode
install_bottle() {
  if [ ! -f "$BOTTLE/system.reg" ]; then
    say "Creating the game's bottle (wineboot, about a minute)"
    safe_rm "$BOTTLE" || die "The game's bottle has no system.reg, and a game is in it ($BOTTLE), so GW2 on Mac doesn't make it anew. Move the game out of it first (details in $LOGS/install.log)."
    run mkdir -p "$BOTTLE"
    CREATED="$CREATED bottle"
    # no Mono or Gecko: Steam and the game need neither
    wine_do wineboot --init || { stop_wine; die "Wine could not create the bottle (details in $LOGS/install.log)."; }
    stop_wine
    [ -n "$DRY" ] || [ -f "$BOTTLE/user.reg" ] || die "Wine did not create the bottle (details in $LOGS/install.log)."
  else
    say "The game's bottle is there (the game and its settings in it are kept)"
  fi
  [ -f "$SETTINGS" ] || CREATED="$CREATED settings.conf"
  write_settings
  write_dxmt_conf
  say "Bottle settings: Retina mode $(setting retina)"
  apply_registry
  install_gamemode
}

install_steam() {
  if [ -f "$STEAM_DIR/steam.exe" ]; then
    say "Steam is installed in the bottle"
    return
  fi
  local setup="$CACHE/downloads/SteamSetup.exe"
  step "Steam, from Valve"
  download "$STEAM_SETUP_URL" "$setup" "SteamSetup.exe"
  say "Installing Steam (Valve's installer, silently)"
  wine_do "$setup" /S || { stop_wine; die "Valve's Steam installer failed (details in $LOGS/install.log)."; }
  wait_wine
  [ -n "$DRY" ] || [ -f "$STEAM_DIR/steam.exe" ] || die "Steam's installer ended without installing Steam (details in $LOGS/install.log)."
}

# A new session's logs start afresh; the 4 before stay as <log>.1-.4 (Collect Logs, the session
# report's --compare)
rotate_logs() {
  local f i
  for f in wine.log Gw2-64_d3d11.log "Blish HUD_d3d11.log"; do
    [ -s "$LOGS/$f" ] || continue
    for i in 3 2 1; do [ ! -f "$LOGS/$f.$i" ] || mv -f "$LOGS/$f.$i" "$LOGS/$f.$((i + 1))"; done
    mv -f "$LOGS/$f" "$LOGS/$f.1"
  done
}

# launch <program> <args...>: a program in the bottle with the game's environment, detached; the
# session's environment goes to logs/session.env (Collect Logs, the session report), with ReShade's
# keys (reshade_lines), arcdps (on, off) and the sha256 of the d3dcompiler_47.dll next to Gw2-64.exe
launch() {
  local e
  game_env
  gamemode_link
  if [ -n "$DRY" ]; then
    echo "[dry-run] environment:"; for e in "${E[@]}"; do printf '[dry-run]   %s\n' "$e"; done
    echo "[dry-run] wine $*"
    return
  fi
  wine_allowed
  mkdir -p "$LOGS"
  if ! session_running; then
    rotate_logs
    { echo "STARTED=$(date '+%F %T')"; echo "APP=$VERSION"; echo "ROUTE=$(state route)"; echo "DXMT=$DXMT_VERSION"
      for k in $SETTING_KEYS; do echo "SETTING_$k=$(setting "$k")"; done
      # (ReShade and arcdps as the session starts with them: the session report's ReShade line)
      reshade_lines; arcdps_state; echo "arcdps=$([ "$ARC" = on ] && echo on || echo off)"; echo "arcdps_dll=$ARC_DLL"

      echo "d3dcompiler_47=$([ -z "$GAME_DIR" ] || [ ! -f "$GAME_DIR/d3dcompiler_47.dll" ] || sha256 "$GAME_DIR/d3dcompiler_47.dll")"
      printf '%s\n' "${E[@]}" | grep -v '^WINE_COMPATDB='; } >"$LOGS/session.env"
    printf '%s\n' "${E[@]}" | shasum | cut -c1-12 >"$LOGS/session.key"
  fi
  echo "=== $(date '+%F %T') $*" >>"$LOGS/wine.log"
  ( cd "$BOTTLE" && env -u WINELOADER -u WINESERVER -u DYLD_FALLBACK_LIBRARY_PATH "${E[@]}" \
      nohup "$ENG/bin/wine" "$@" </dev/null >>"$LOGS/wine.log" 2>&1 9>&- & )
  log "started: $*"
}

# --- The session's watcher (watch-session)
#
# Play records the session in $SESSION and starts watch-session detached (nohup: it outlives the
# app's window, which "Quit GW2 on Mac after launching" closes). The watcher follows the session
# through proc_list (only this engine's processes): it waits for Gw2-64.exe, then for its exit and
# a grace, and then, if Play started Steam itself in the background with Quit Steam when the game
# quits on, asks Steam to quit (steam.exe -shutdown), with wineserver -k for this bottle as the
# fallback. Steam that already ran, or whose window showed, is left alone. Everything goes to
# install.log under "---- session".
#
# One writer: Play writes the session's first version while it holds the lock (before the
# watcher exists); after that only the watcher writes it. Others ask it, by a line appended to
# $SESSION_REQ, which it applies in order at its next look (and counts in `requests`):
#   join <steam_before> <steam_window> <quit_steam>   a Play that joins the running session (while
#                  Steam starts the game, or in the grace after it quit): the watcher waits for
#                  the game again; if no Steam ran before that Play, the session's Steam is that
#                  Play's (its window and decision). Refused once Steam is quitting.
#   shown          Steam's window was brought up (Show Steam): Steam stays open after the game
# Who decides about Steam: Play, from proc_list before it starts Steam. The bottle's Steam starts
# only through Play (which refuses while the game runs and says in its join whether Steam ran
# before it), so a steam.exe that is replaced without a request is Steam restarting itself (after
# an update) and stays the session's.
#
# The keys (lane B's session-status reads them too):
#   route          steam|arenanet
#   started_steam  yes: no Steam of the bottle ran before Play
#   steam_window   hidden (-silent) | shown (Steam's window; empty on the ArenaNet route)
#   quit_steam     yes: the watcher quits Steam after the game
#   watcher_pid    the watcher's pid
#   stage          waiting_game|playing|grace|closing_steam|done
#   started, game_started, game_ended, updated   seconds since 1970
#   replay         how many Plays joined the session
#   requests       how many requests the watcher has applied (or refused)
#   result         at done: quit, killed (wineserver -k), left_running, steam_already_gone,
#                  timeout, steam_gone (Steam quit before the game appeared), no_game (ArenaNet:
#                  nothing started), uninstalled, ended (stopped otherwise)
SESSION_KEYS="route started_steam steam_window quit_steam watcher_pid stage started game_started game_ended replay requests updated result"
session_get() { sed -n "s/^$1=//p" "$SESSION" 2>/dev/null | tail -1 || true; }   # (no session yet: empty)
# session_set <key> <value> [<key> <value>...]: changes those keys (and updated), atomically (only
# the lock's holder calls it)
session_set() {
  local k v new
  [ -d "$APPDIR" ] || return 0
  new="updated=$(date +%s)"
  while [ $# -ge 2 ]; do new="$new
$1=$2"; shift 2; done
  { for k in $SESSION_KEYS; do
      case "
$new" in
        *"
$k="*) v=$(printf '%s\n' "$new" | sed -n "s/^$k=//p" | tail -1) ;;
        *) v=$(session_get "$k") ;;
      esac
      echo "$k=$v"
    done; } >"$SESSION.new.$$" 2>/dev/null && mv -f "$SESSION.new.$$" "$SESSION" 2>/dev/null || rm -f "$SESSION.new.$$"
}
# session_request <request...>: appended for the watcher (one short line: a single write); prints
# its number
session_request() { echo "$*" >>"$SESSION_REQ"; wc -l <"$SESSION_REQ" | tr -d ' '; }
# has_kind <kind> <proc_list output>
has_kind() { case "
$2" in *"
$1 "*) return 0 ;; esac; return 1; }
# steam_decision <route> <started_steam> <steam_window>: quit_steam
steam_decision() {
  [ "$1" = steam ] && [ "$2" = yes ] && [ "$3" = hidden ] && [ "$(setting quitsteam)" = on ] && echo yes || echo no
}

# The session's lock: a kernel lock (flock) on the file $WATCH_LOCK, taken on file descriptor 9
# by the app's own helper (helpers/sessionlock; bash has no flock). The lock belongs to the open
# file, so the shell keeps it after the helper exits, the watcher inherits it from Play (the
# handoff), and the kernel releases it when the last holder exits: no stale lock to recover. Wine
# never gets fd 9 (launch: 9>&-).
LOCKER="$RES/helpers/sessionlock"
# lock9: takes the lock on fd 9 (open on $WATCH_LOCK), without waiting
lock9() { "$LOCKER" take 9 2>/dev/null; }
# open_lock: fd 9 on the lock file (one left as a folder by an earlier build goes)
open_lock() { [ ! -d "$WATCH_LOCK" ] || rm -rf "$WATCH_LOCK"; exec 9>>"$WATCH_LOCK"; }
# lock_held: another process holds the lock
lock_held() {
  [ -f "$WATCH_LOCK" ] || return 1
  "$LOCKER" held "$WATCH_LOCK" 2>/dev/null
}
# watcher_proc <pid>: a running watch-session
watcher_proc() { [ -n "$1" ] && ps -p "$1" -o command= 2>/dev/null | grep -q 'gw2om\.sh watch-session'; }
# watcher_alive: the session's watcher runs (the lock is held and the session names it)
watcher_alive() { lock_held && watcher_proc "$(session_get watcher_pid)"; }
# stop_watcher: ends the session's watcher (uninstall) and waits for it
stop_watcher() {
  local p i=0
  # (a watcher that has just started writes its pid first)
  while lock_held && ! watcher_proc "$(session_get watcher_pid)" && [ $i -lt 20 ]; do sleep 0.1; i=$((i + 1)); done
  p=$(session_get watcher_pid)
  watcher_proc "$p" || return 0
  if [ -n "$DRY" ]; then echo "[dry-run] stop the session's watcher (pid $p)"; return 0; fi
  kill "$p" 2>/dev/null || true
  for i in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$p" 2>/dev/null || break; sleep 0.2; done
  log "session: stopped its watcher (pid $p)"
}

# join_session <steam_before> <steam_window> <quit_steam>: Play joins the running session and waits
# for the watcher to apply its join: 0 joined, 1 refused (Steam is quitting), 2 the lock is free
# (Play takes the session itself), 3 no answer (Play doesn't start: fail closed)
join_session() {
  local n h i=0 lim
  # (the watcher looks every WATCH_POLL seconds)
  lim=$(awk -v p="$WATCH_POLL" 'BEGIN { print int((p * 3 + 3) * 10) }')
  # the session's watcher must run (a Play that has just taken the lock is still writing the
  # session and emptying the requests; a watcher that is done is about to release it)
  until watcher_proc "$(session_get watcher_pid)" && [ "$(session_get stage)" != "done" ]; do
    lock_held || return 2
    i=$((i + 1))
    [ $i -lt "$lim" ] || return 3
    sleep 0.1
  done
  n=$(session_request join "$@")
  i=0
  while :; do
    h=$(session_get requests)
    if [ "${h:-0}" -ge "$n" ]; then
      case "$(session_get stage)" in closing_steam|done) return 1 ;; *) return 0 ;; esac
    fi
    lock_held || return 2
    i=$((i + 1))
    [ $i -lt "$lim" ] || return 3
    sleep 0.1
  done
}

# --- The watcher's own steps (it holds the lock)

# watch_stage <stage> [<key> <value>...]
watch_stage() { STAGE=$1; shift; session_set stage "$STAGE" "$@"; }

# apply_requests: the requests appended since the last look, in order
apply_requests() {
  local n h line
  n=$( { wc -l <"$SESSION_REQ" 2>/dev/null || echo 0; } | tr -d ' ')
  h=$REQS
  [ "${n:-0}" -gt "$h" ] || return 0
  while [ "$h" -lt "$n" ]; do
    h=$((h + 1))
    line=$(sed -n "${h}p" "$SESSION_REQ")
    # shellcheck disable=SC2086
    set -- $line
    case "$STAGE:${1:-}" in
      closing_steam:*|done:*) log "session: refused (Steam is quitting): $line" ;;
      *:join)
        JOINS=$((JOINS + 1)) JOINED=$(date +%s)
        if [ "${2:-}" = no ]; then
          session_set started_steam yes steam_window "${3:-}" quit_steam "${4:-no}"
          log "session: Play joined the session and started Steam (steam_window=${3:-} quit_steam=${4:-no})"
        else
          log "session: Play joined the session (Steam was running)"
        fi ;;
      *:shown)
        session_set steam_window shown quit_steam no
        log "session: Steam's window was brought up; Steam stays open after the game" ;;
      *) log "session: unknown request: $line" ;;
    esac
  done
  REQS=$h
  session_set requests "$h" replay "$JOINS"
}

# watch_exit: the watcher's end, however it ends (it holds the lock until it has exited)
watch_exit() {
  # (after an uninstall it writes nothing: the app's folder is going)
  [ "$STAGE" = "done" ] || [ "${WATCH_RESULT:-}" = uninstalled ] || watch_stage "done" result "${WATCH_RESULT:-ended}"
  log "session: done (${WATCH_RESULT:-ended})"
}

# watch_poll: proc_list into WL after a pause, and the requests; false once the app's install is
# gone
watch_poll() {
  sleep "$WATCH_POLL"
  [ -f "$MANIFEST" ] || { WATCH_RESULT=uninstalled; log "session: GW2 on Mac was uninstalled; stopping"; return 1; }
  WL=$(proc_list)
  apply_requests
}

# watch-session [--handoff]: Play starts it with --handoff (it inherits Play's lock on fd 9); by
# hand, it takes the lock or says another watcher follows the session
cmd_watch_session() {
  local i start now last ended back route quit why at_start
  open_log
  if [ -n "$DRY" ]; then echo "[dry-run] watch-session"; return 0; fi
  if [ "${1:-}" = --handoff ]; then
    lock9 || { log "session: the watcher (pid $$) was not handed the session's lock"; return 0; }
  else
    [ -f "$SESSION" ] && [ -x "$LOCKER" ] || { echo "@done No session to follow."; return 0; }
    open_lock
    lock9 || { echo "@done Another watcher follows this session (pid $(session_get watcher_pid))."; return 0; }
    case "$(session_get stage)" in ''|done) echo "@done No session to follow."; return 0 ;; esac
  fi
  WATCH_RESULT="" STAGE=$(session_get stage) JOINS=$(session_get replay) REQS=$(session_get requests) JOINED=0
  JOINS=${JOINS:-0} REQS=${REQS:-0}
  trap watch_exit EXIT
  trap 'exit 143' TERM INT
  route=$(session_get route)
  start=$(date +%s)
  log "---- session $VERSION route=$route started_steam=$(session_get started_steam) steam_window=$(session_get steam_window) quit_steam=$(session_get quit_steam) (watcher pid $$)"
  watch_stage waiting_game watcher_pid $$

  while :; do
    # 1. Guild Wars 2 starts (Steam may update itself and sign in first; a Play that joins starts
    # the wait again). Steam and the bottle's wineserver gone for the grace (Steam restarts itself
    # after an update) without the game means Steam was closed: left as it is.
    last=$start
    while :; do
      watch_poll || return 0
      now=$(date +%s)
      [ "$JOINED" -le "$start" ] || { start=$JOINED; last=$JOINED; }
      has_kind game "$WL" && break
      if has_kind steam "$WL" || has_kind session "$WL"; then last=$now; fi
      if [ $((now - last)) -ge "$WATCH_GRACE" ]; then
        if [ "$route" = steam ]; then
          WATCH_RESULT=steam_gone; log "session: Steam is not running and Guild Wars 2 did not start (Steam was closed or did not start); nothing to quit"
        else
          WATCH_RESULT=no_game; log "session: Guild Wars 2's launcher did not start or quit before the game"
        fi
        return 0
      fi
      if [ $((now - start)) -ge "$WATCH_TIMEOUT" ]; then
        WATCH_RESULT=timeout
        log "session: Guild Wars 2 did not start within $((WATCH_TIMEOUT / 60)) minutes ($WATCH_TIMEOUT s); Steam is left running"
        return 0
      fi
    done

    # 2. The game runs, until it quits and doesn't start again within the grace
    at_start=$JOINS
    watch_stage playing game_started "$now" game_ended ""
    log "session: Guild Wars 2 started ($((now - start)) s after Play)"
    while :; do
      start_blishhud
      while has_kind game "$WL"; do watch_poll || return 0; done
      ended=$(date +%s)
      watch_stage grace game_ended "$ended"
      log "session: Guild Wars 2 quit; waiting $WATCH_GRACE s in case it starts again (its patcher, a restart)"
      back=no
      while :; do
        # (at every look: Blish HUD starts itself anew into the tray when the game quits, if set so in it)
        stop_blishhud
        if has_kind game "$WL"; then back=yes; break; fi
        [ $(( $(date +%s) - ended )) -lt "$WATCH_GRACE" ] || break
        watch_poll || return 0
      done
      [ "$back" = yes ] || break
      at_start=$JOINS   # (a Play that joined in the grace: this is its game)
      watch_stage playing game_ended ""
      log "session: Guild Wars 2 started again within the grace"
    done

    # 3. The decision (the requests up to now applied): a Play that joined after the game started
    # means waiting for its game; else Steam quits if Play started it in the background and the
    # setting is (still) on, or is left alone. A join after this is refused.
    apply_requests
    if [ "$JOINS" -gt "$at_start" ]; then
      start=$(date +%s)
      watch_stage waiting_game
      log "session: Play was pressed again during the grace; waiting for the game again"
      continue
    fi
    quit=$(session_get quit_steam)
    why=""
    if [ "$quit" != yes ]; then
      if [ "$route" != steam ]; then why="the ArenaNet route has no Steam"
      elif [ "$(session_get started_steam)" != yes ]; then why="Steam already ran before Play"
      elif [ "$(session_get steam_window)" != hidden ]; then why="Steam's window was shown (no remembered login, Start Steam in the background off, or Show Steam)"
      else why="Quit Steam when the game quits was off"; fi
    elif [ "$(setting quitsteam)" != on ]; then
      why="Quit Steam when the game quits was turned off during the session"
    fi
    if [ -n "$why" ]; then
      if has_kind steam "$WL"; then WATCH_RESULT=left_running; log "session: Steam stays open: $why"
      else WATCH_RESULT=steam_already_gone; log "session: Steam is not running ($why)"; fi
      return 0
    fi
    if ! has_kind steam "$WL"; then
      WATCH_RESULT=steam_already_gone; log "session: Steam has already quit"; return 0
    fi
    watch_stage closing_steam
    break
  done

  # 4. Steam quits: -shutdown, then wineserver -k for this bottle
  wine_allowed
  game_env
  log "session: asking Steam to quit (steam.exe -shutdown)"
  echo "=== $(date '+%F %T') $STEAM_EXE -shutdown (the game quit)" >>"$LOGS/wine.log"
  ( cd "$BOTTLE" && env -u WINELOADER -u WINESERVER -u DYLD_FALLBACK_LIBRARY_PATH "${E[@]}" \
      nohup "$ENG/bin/wine" "$STEAM_EXE" -shutdown </dev/null >>"$LOGS/wine.log" 2>&1 9>&- & )
  now=$(date +%s)
  while :; do
    watch_poll || return 0
    if has_kind game "$WL"; then
      WATCH_RESULT=left_running; log "session: Guild Wars 2 started again while Steam was quitting; Steam is left as it is"; return 0
    fi
    has_kind steam "$WL" || { WATCH_RESULT=quit; log "session: Steam quit ($(( $(date +%s) - now )) s after -shutdown)"; return 0; }
    [ $(( $(date +%s) - now )) -lt "$WATCH_QUITWAIT" ] || break
  done
  log "session: Steam did not quit within $WATCH_QUITWAIT s; ending the bottle's Wine (wineserver -k)"
  WINEPREFIX="$BOTTLE" "$ENG/bin/wineserver" -k >>"$LOGFILE" 2>&1 || true
  for i in 1 2 3 4 5 6 7 8 9 10; do
    WL=$(proc_list)
    has_kind steam "$WL" || has_kind session "$WL" || break
    sleep 0.5
  done
  end_leftovers >/dev/null
  WATCH_RESULT=killed
}

cmd_install() {
  local route=${1:-} setup=${2:-} want src="" with_settings=yes
  if [ "$route" = move-back ]; then install_back; return; fi
  CREATED="" FETCH_PID="" IMPORT_DST="" IMPORT_ACF=""
  # a first install's state and manifest go too if it fails
  [ -f "$MANIFEST" ] || CREATED="state install-manifest.json"
  case "$route" in steam|arenanet|import) ;; *) echo "@error Usage: gw2om.sh install steam | install arenanet <Gw2Setup-64.exe> | install import <game folder> [--no-settings] | install move-back"; exit 2 ;; esac
  if [ "$route" = import ]; then
    [ "${3:-}" != --no-settings ] || with_settings=no
    src=$(game_dir_of "$setup") || { echo "@error There is no Guild Wars 2 in ${setup:-that folder} (Gw2-64.exe and a Gw2.dat of more than 1 GB)."; exit 2; }
    case "$src/" in "$BOTTLE/"*) echo "@error That is GW2 on Mac's own copy of the game."; exit 2 ;; esac
    route=$(game_route_of "$src")
    if game_runs_anywhere; then echo "@error Guild Wars 2 is running. Quit it first (in every app), so its files don't change while they are copied."; exit 1; fi
  fi
  if [ "$route" = arenanet ] && [ -z "$src" ]; then
    [ -n "$setup" ] || { echo "@error Drop Gw2Setup-64.exe from ArenaNet's site first."; exit 2; }
    want=$(cmd_check_setup "$setup") || true
    want=$(echo "$want" | tail -1)
    case "$want" in "@done "*) ;; *) echo "$want"; exit 1 ;; esac
  fi
  open_log
  log "---- install $route${src:+ import $src} $VERSION (dxmt $DXMT_VERSION, engine $ENGINE_NAME) root=${ROOT:-/} dry=${DRY:-0}"
  phase 1
  step "Checking your Mac"
  preflight ${src:+import}
  lock
  trap on_install_exit EXIT
  trap 'exit 143' TERM INT HUP   # Cancel in the app: roll back through the EXIT trap
  [ -n "$DRY" ] || mkdir -p "$APPDIR"
  step "The Wine engine"
  install_engine
  phase 2
  step "The game's own bottle"
  install_bottle
  if [ -n "$src" ]; then
    install_imported "$route" "$src" "$with_settings"
    return
  fi
  phase 3
  if [ "$route" = steam ]; then
    install_steam
  else
    step "ArenaNet's installer"
    say "$(echo "$want" | sed 's/^@done //')"
    run mkdir -p "$CACHE/downloads"
    run cp "$setup" "$CACHE/downloads/Gw2Setup-64.exe"
  fi
  [ -n "$DRY" ] || { set_state route "$route"; set_state origin download; }
  write_manifest
  phase 4
  if [ "$route" = steam ]; then
    step "Steam opens: sign in, then install Guild Wars 2"
    launch "$STEAM_EXE" "steam://install/$GW2_APPID"
    [ -n "$DRY" ] || set_state stage waiting_game
    log "install: waiting for the game (Steam)"
    echo "@done Steam is starting. Sign in, then install Guild Wars 2 there; this window follows the download."
  else
    step "ArenaNet's installer opens: it downloads the game"
    launch "$CACHE/downloads/Gw2Setup-64.exe"
    [ -n "$DRY" ] || set_state stage waiting_game
    log "install: waiting for the game (ArenaNet's installer)"
    echo "@done ArenaNet's installer is starting. Let it download the game; this window follows it."
  fi
}

# The finishing touches, once the game is there (game_state): the shader cache's folder, the
# interface addon, the registry settings, Game Mode, stage=finished
finish_touches() {
  say "The shader cache: $DXMT_CACHE (DXMT fills it while you play; warming builds ahead)"
  run mkdir -p "$DXMT_CACHE"
  sync_uiscale
  sync_reshade
  sync_arcdps
  apply_registry
  gamemode_current || [ "$(setting gamemode)" != on ] || install_gamemode
  [ -n "$DRY" ] || { set_state stage finished; set_state game_dir "$GAME_DIR"; }
  write_manifest
}

# Phase 5, once the game is there
cmd_finish() {
  open_log
  log "---- finish $VERSION root=${ROOT:-/} dry=${DRY:-0}"
  [ -f "$MANIFEST" ] || die "GW2 on Mac is not installed."
  phase 5
  step "Finishing touches"
  game_state
  [ "$GAME" = yes ] || [ -n "$DRY" ] || die "Guild Wars 2 is not installed yet."
  lock
  trap 'unlock' EXIT
  finish_touches
  log "finish complete"
  echo "@done Guild Wars 2 is ready. Press Play."
}

cmd_stop_waiting() {
  [ "$(state stage)" = waiting_game ] || { echo "@done not waiting"; return; }
  [ -n "$DRY" ] || set_state stage none
  echo "@done Stopped following the game's download. Install picks up from there."
}

# Repair: the engine (unpacked again if it isn't the expected one), GW2 on Mac's pieces in it,
# the bottle's settings and Game Mode; Steam again if it is gone; the game and settings stay
cmd_repair() {
  CREATED="" FETCH_PID=""
  open_log
  log "---- repair $VERSION root=${ROOT:-/} dry=${DRY:-0}"
  [ -f "$MANIFEST" ] || [ -d "$ENG" ] || die "GW2 on Mac is not installed."
  phase 1
  step "Checking your Mac"
  preflight
  lock
  trap on_install_exit EXIT
  trap 'exit 143' TERM INT HUP
  step "The Wine engine"
  if engine_ok && [ "$ENGINE_CHECKS" = 1 ] && [ -f "$ENG/lib/wine/x86_64-unix/wine" ] &&
    [ "$(sha256 "$ENG/lib/wine/x86_64-unix/wine")" != "$ENGINE_LOADER_SHA256" ]; then
    warn "The engine's loader changed; unpacking the engine again"
    install_engine force
  else
    install_engine
  fi
  phase 2
  step "The game's own bottle"
  install_bottle
  phase 3
  if [ "$(state route)" = steam ]; then install_steam; fi
  phase 5
  step "Finishing touches"
  run mkdir -p "$DXMT_CACHE"
  sync_uiscale
  apply_registry
  write_manifest
  # (last: what it can't download fails the repair after the rest is done)
  sync_reshade download
  sync_arcdps
  apply_registry
  sync_blishhud
  log "repair complete"
  echo "@done Repaired: the engine, the graphics, the bottle's settings and Game Mode are set up again."
}

cmd_reinstall_engine() {
  CREATED="" FETCH_PID=""
  open_log
  log "---- reinstall-engine $VERSION"
  [ -d "$ENG" ] || die "GW2 on Mac is not installed."
  check_not_running
  lock
  trap on_install_exit EXIT
  install_engine force
  install_gamemode
  echo "@done The engine was unpacked again with GW2 on Mac's pieces."
}

cmd_reset_shaders() {
  open_log
  log "---- reset-shaders"
  case "$(busy_of "$(proc_list)")" in game) die "Quit Guild Wars 2 first." ;; esac
  if [ -d "$DXMT_CACHE_ROOT" ]; then
    run rm -rf "$DXMT_CACHE_ROOT"
    run mkdir -p "$DXMT_CACHE"
  fi
  # (ReShade's compiled effects: emptied, the folder kept, since ReShade uses %TEMP% without it)
  if [ -d "$RS_CACHE" ]; then
    run rm -rf "$RS_CACHE"
    run mkdir -p "$RS_CACHE"
    echo "@done DXMT's and ReShade's caches for the game are empty. The next sessions build them again."
    return 0
  fi
  echo "@done DXMT's caches for the game are empty. The next sessions build them again."
}

cmd_play() {
  local key
  open_log
  log "---- play $VERSION root=${ROOT:-/} dry=${DRY:-0}"
  # (a move back that was killed is undone first: until then this install isn't one)
  if [ -z "$DRY" ] && [ -f "$MOVE_UNDO" ]; then
    /bin/bash "$0" recover >/dev/null 2>&1 </dev/null || true
    [ ! -f "$MOVE_UNDO" ] || die "$BACK_STUCK"
  fi
  [ -f "$MANIFEST" ] && engine_ok || [ -n "$DRY" ] || die "GW2 on Mac is not installed. Install it first."
  [ "$(state stage)" = finished ] || [ -n "$DRY" ] || die "Guild Wars 2 is not installed yet."
  game_state
  [ "$GAME" = yes ] || [ -n "$DRY" ] || die "Guild Wars 2 is not in the bottle any more. Install it again (Uninstall, then Install)."
  case "$(busy_of "$(proc_list)")" in
    game) echo "@done Guild Wars 2 is already running."; return ;;
    installer) die "ArenaNet's installer is still running. Let it finish first." ;;
    leftovers) end_leftovers ;;
  esac
  # The session (watch-session): a new one (this Play takes the session's lock) unless a watcher
  # still follows the last one. Then this Play joins it (while Steam starts the game, or in the
  # grace after the game quit) and waits until the watcher has it; refused while Steam quits.
  # Whether this Play starts Steam itself is decided here, from the processes before the launch.
  local fresh=no joined=no steam_before=no route silent="" window="" quit=no try rc
  route=$(state route)
  [ "$route" = arenanet ] || route=steam
  if [ "$route" = steam ]; then
    if [ "$(setting steambg)" = on ] && steam_remembers_login; then silent=-silent window=hidden; else window=shown; fi
  fi
  if [ -z "$DRY" ] && [ ! -x "$LOCKER" ]; then
    warn "GW2 on Mac's session helper is missing ($LOCKER): Steam stays open after the game. Reinstall GW2 on Mac."
  elif [ -z "$DRY" ]; then
    open_lock
    for try in 1 2 3; do
      steam_before=no
      has_kind steam "$(proc_list)" && steam_before=yes
      if lock9; then fresh=yes; break; fi
      [ "$(session_get stage)" != closing_steam ] || die "Steam is quitting after your last session. Try again in a few seconds."
      rc=0
      join_session "$steam_before" "$window" "$(steam_decision "$route" yes "$window")" || rc=$?
      case "$rc" in
        0) joined=yes; break ;;
        1) die "Steam is quitting after your last session. Try again in a few seconds." ;;
        3) [ ! -d "$UPD" ] && [ ! -d "$APPDIR/.lock" ] || die "GW2 on Mac is busy putting its new pieces into the engine. Try again in a moment."
           die "GW2 on Mac's last session did not answer. Try again in a few seconds." ;;
      esac
      # (2: the lock is free again: the last watcher has ended, this Play takes the session)
    done
    [ "$fresh" = yes ] || [ "$joined" = yes ] || die "GW2 on Mac is still busy with the last session. Try again in a few seconds."
  fi
  # This Play's own session (it holds the session's lock: no other Play, session or registry write
  # until its watcher takes over), with no Wine of the bottle running: an update's new engine
  # pieces go in (update_components; the manifest follows this version, it names the pieces a later
  # update counts as its own), then the registry and DXMT's options. A Play that joined a session
  # changes nothing; without the session helper the registry waits and so does an update.
  if [ "$fresh" = yes ] && [ -z "$DRY" ]; then SESSION_LOCKED=yes; fi
  if { [ "$fresh" = yes ] || [ -n "$DRY" ] || [ ! -x "$LOCKER" ]; } && ! session_running; then
    GRAPHICS=$(graphics_state)
    test_pause play-classified
    case "$GRAPHICS" in
      update)
        if [ -n "$DRY" ]; then echo "[dry-run] the app's new pieces into the engine"
        elif [ "$fresh" = yes ]; then update_components
        fi ;;
      yes) [ "$(json_get "$MANIFEST" version)" = "$VERSION" ] || [ -n "$DRY" ] || write_manifest ;;
    esac
    sync_reshade
    sync_arcdps
    apply_registry
    write_dxmt_conf
  fi
  # the game starts only on a whole set of GW2 on Mac's pieces (no file missing, no update half done)
  if [ -z "$DRY" ]; then
    MISSING=$(components_missing | head -1)
    [ -z "$MISSING" ] || die "The engine is missing GW2 on Mac's $MISSING. Click Repair (with the game and Steam closed)."
    # (whatever the syncs above did or skipped: ReShade never starts looking for a missing arcdps)
    proxy_safe || die "ReShade's settings ($RS/ReShade.ini) point it at arcdps where arcdps isn't, and the game would have no Direct3D 11. Click Repair (with the game and Steam closed)."

    case "$(graphics_state)" in
      yes) ;;
      update)
        [ ! -d "$UPD" ] || die "GW2 on Mac's update of the engine's pieces is not finished. Quit the game and Steam, then click Play again (or Repair)."
        warn "GW2 on Mac's new pieces for the engine go in at the next Play without a running session." ;;
      *) warn "The engine's graphics are not GW2 on Mac's. Click Repair." ;;
    esac
  fi
  # A running session keeps the settings it started with: Steam passes its own environment on
  if session_running && [ -f "$LOGS/session.key" ]; then
    game_env
    key=$(printf '%s\n' "${E[@]}" | shasum | cut -c1-12)
    [ "$key" = "$(cat "$LOGS/session.key")" ] ||
      echo "@notice Steam is still running with the settings it started with; quit Steam for the new ones."
  fi
  if [ "$route" = arenanet ]; then
    # shellcheck disable=SC2046
    launch "$GAME_EXE" $(setting launchopts)
  else
    # Once Steam remembers a login, it starts without its window (-silent, above): it signs in by
    # itself and starts the game. Before the first sign-in its window shows, as at the install.
    # shellcheck disable=SC2046
    launch "$STEAM_EXE" ${silent:+"$silent"} -applaunch "$GW2_APPID" $(setting launchopts)
  fi
  if [ -n "$DRY" ]; then
    echo "[dry-run] watch-session"
  elif [ "$fresh" = yes ]; then
    # Steam quits after the game only if this Play started it, without its window, and the
    # setting is on
    quit=$(steam_decision "$route" "$([ "$steam_before" = no ] && echo yes || echo no)" "$window")
    { echo "route=$route"; echo "started_steam=$([ "$route" = steam ] && [ "$steam_before" = no ] && echo yes || echo no)"
      echo "steam_window=$window"; echo "quit_steam=$quit"; echo "watcher_pid="; echo "stage=waiting_game"
      echo "started=$(date +%s)"; echo "game_started="; echo "game_ended="; echo "replay=0"; echo "requests=0"
      echo "updated=$(date +%s)"; echo "result="; } >"$SESSION.new.$$"
    mv -f "$SESSION.new.$$" "$SESSION"
    : >"$SESSION_REQ"
    # the watcher, which inherits the lock (fd 9) and writes its pid into the session
    nohup /bin/bash "$RES/gw2om.sh" watch-session --handoff </dev/null >/dev/null 2>&1 &
    exec 9>&-
    log "session: watcher started (pid $!), quit_steam=$quit"
  elif [ "$joined" = yes ]; then
    log "session: this Play joined the running session (watcher pid $(session_get watcher_pid))"
  fi
  echo "@done Starting Guild Wars 2."
}

# --- The session's stages (session-status, which the window polls every second while the game
# starts and runs)
#
# Stages, in order: starting_steam, updating_steam, signing_in, checking_files (Steam's route),
# starting_game, loading, playing; none when no start is under way (Steam on its own, or nothing).
# Steam's logs are read only for their state lines (since the session's start) and nothing of them
# is printed: no account names or IDs ever leave this function.

# since <log> <stamp>: Steam's log lines from "[<stamp>]" on (local time, as Steam writes it)
since() { awk -v t="[$2]" '/^\[2[0-9][0-9][0-9]-/ && substr($0, 1, 21) >= t' "$1" 2>/dev/null || true; }
# etime_seconds <ps etime>: [[dd-]hh:]mm:ss as seconds
etime_seconds() {
  echo "$1" | awk '{ d = 0; t = $0
    if (index(t, "-")) { d = substr(t, 1, index(t, "-") - 1); t = substr(t, index(t, "-") + 1) }
    n = split(t, p, ":"); s = 0; for (i = 1; i <= n; i++) s = s * 60 + p[i]; print d * 86400 + s }'
}

# The game's own Frame Limiter at a value together with vsync: under Wine it lands just under the
# display's rate (58 instead of 60); Unlimited with vsync keeps a steady 60. Sets LIMIT (the
# Frame Limiter's value, or empty) and LIMIT_HINT (yes|no). The game's settings file is only read.
limiter_state() {
  local gfx vsync
  gfx="$BOTTLE/drive_c/users/$(bottle_user)/AppData/Roaming/Guild Wars 2/GFXSettings.Gw2-64.exe.xml"
  LIMIT=$(sed -n 's/.*<OPTION Name="frameLimit"[^>]*Value="\([^"]*\)".*/\1/p' "$gfx" 2>/dev/null | head -1 || true)
  vsync=$(sed -n 's/.*<OPTION Name="verticalSync"[^>]*Value="\([^"]*\)".*/\1/p' "$gfx" 2>/dev/null | head -1 || true)
  LIMIT_HINT=no
  if [ -n "$LIMIT" ] && [ "$LIMIT" != unlimited ] && [ "$vsync" = true ]; then LIMIT_HINT=yes; fi
}

# Steam updating or verifying itself (logs/bootstrap_log.txt since <stamp>): sets UPD (no, update
# or verify) and UPD_PCT. Its verification at each start is usually done within the second; a
# damaged install's takes longer, and is followed by the update that repairs it.
steam_update_state() {
  local last a b
  UPD=no UPD_PCT=""
  last=$(since "$STEAM_DIR/logs/bootstrap_log.txt" "$1" |
    grep -E '\] (Downloading update|Download complete|Extracting package|Installing update|Cleaning up|Update complete|Verifying installation|Verifying file sizes|Verifying all executable|Package file|Unable to read and verify|uninstalled manifest found|Verification complete|Nothing to do|Shutdown|Startup - )' |
    tail -1 | cut -c23- || true)
  case "$last" in
    "Verifying"*|"Package file"*|"Unable to read and verify"*|"uninstalled manifest found"*) UPD=verify; return ;;
  esac
  case "$last" in
    "Downloading update ("*)
      UPD=update
      a=$(echo "$last" | sed -n 's/^Downloading update (\([0-9,]*\) of \([0-9,]*\) KB).*/\1/p' | tr -d ,)
      b=$(echo "$last" | sed -n 's/^Downloading update (\([0-9,]*\) of \([0-9,]*\) KB).*/\2/p' | tr -d ,)
      if [ -n "$a" ] && [ -n "$b" ] && [ "$b" -gt 0 ]; then UPD_PCT=$((a * 100 / b)); fi ;;
    "Downloading update"*) UPD=update ;;
    "Download complete"*|"Extracting package"*|"Installing update"*|"Cleaning up"*) UPD=update UPD_PCT=100 ;;
  esac
}

# Steam checking or updating the game (logs/content_log.txt since <stamp>, its lines for app
# 1284210): sets CONTENT (verify|update|none) and CONTENT_PCT (an update's download, from the
# appmanifest)
steam_content_state() {
  local last
  CONTENT=none CONTENT_PCT=""
  last=$(since "$STEAM_DIR/logs/content_log.txt" "$1" |
    grep -E "AppID $GW2_APPID (state changed|update changed|update started|update queued|scheduler update|finished update|update canceled|update stopped)" |
    tail -1 | cut -c23- || true)
  case "$last" in
    *"finished update"*|*"update canceled"*|*"update stopped"*|*"App Running"*) ;;
    *Validating*|*Verifying*) CONTENT=verify ;;
    *Downloading*|*Staging*|*Committing*|*Preallocating*|*"Update Running"*|*"Running Update"*|*"update started"*|*"Update Queued"*|*"update queued"*|*Reconfiguring*)
      CONTENT=update
      game_state
      if [ -n "$GAME_TOTAL" ] && [ "${GAME_TOTAL:-0}" -gt 0 ] 2>/dev/null; then CONTENT_PCT=$((GAME_BYTES * 100 / GAME_TOTAL)); fi ;;
  esac
}

# Steam is signed in (logs/connection_log.txt since <stamp>): only the state word of its lines
# ("[Logged On, ...]") is read
steam_signed_in() {
  [ "$(since "$STEAM_DIR/logs/connection_log.txt" "$1" | sed -n 's/^\[[^]]*\] \[\([A-Za-z ]*\), .*/\1/p' | tail -1)" = "Logged On" ]
}

# session_live: live while the watcher follows the session (it waits for the game, follows it,
# waits through a restart's grace or closes Steam); none otherwise, Steam idling on its own included
# (the polled paths, session-status and status, tell the watcher by its process alone: probing its
# lock every second could make a Play that is just starting miss it)
session_live() {
  if [ -f "$SESSION" ] && watcher_proc "$(session_get watcher_pid)"; then
    case "$(session_get stage)" in
      waiting_game|playing|grace|closing_steam) echo live; return ;;
    esac
  fi
  echo none
}

cmd_session_status() {
  local since=""
  if [ "${1:-}" = --since ]; then since=${2:-}; fi
  local l now t0="" stamp="" s_stage="" alive=no pending=no gpid et dx
  local stage=none detail="" progress="" elapsed="" game_elapsed="" steam=none game=no closing=no
  local route quit
  l=$(proc_list)
  now=$(date +%s)
  route=$(state route || true)
  # the watcher's session (its file stays after the session; a dead watcher's unfinished one is over)
  if [ -f "$SESSION" ]; then
    s_stage=$(session_get stage)
    t0=$(session_get started)
    if watcher_proc "$(session_get watcher_pid)"; then alive=yes; fi
    [ -z "$(session_get route)" ] || route=$(session_get route)
  fi
  # (without a watcher: the start play recorded in session.env)
  if [ -z "$t0" ] && [ -f "$LOGS/session.env" ]; then
    t0=$(date -j -f '%Y-%m-%d %H:%M:%S' "$(sed -n 's/^STARTED=//p' "$LOGS/session.env" | head -1)" +%s 2>/dev/null || true)
  fi
  # (--since: the window's Play, later than the session's start when that Play joined it)
  case "$since" in ''|*[!0-9]*) ;; *) if [ -z "$t0" ] || [ "$since" -gt "$t0" ]; then t0=$since; fi ;; esac
  if [ -n "$t0" ]; then
    stamp=$(date -r "$t0" '+%Y-%m-%d %H:%M:%S')
    elapsed=$((now - t0))
  fi
  quit=no
  if [ "$alive" = yes ] && [ "$(session_get quit_steam)" = yes ]; then quit=yes; fi
  # A start is under way: the watcher waits for the game, or (no watcher) play ran in the last
  # 15 minutes, the watcher's own wait
  if [ -f "$SESSION" ]; then
    [ "$alive" = yes ] && [ "$s_stage" = waiting_game ] && pending=yes
  elif [ -n "$elapsed" ] && [ "$elapsed" -lt 900 ]; then
    pending=yes
  fi
  if printf '%s\n' "$l" | grep -q '^steam '; then
    steam="bg"
    case "$(session_get steam_window)" in
      shown) steam=window ;;
      hidden) ;;
      *) since "$STEAM_DIR/logs/bootstrap_log.txt" "${stamp:-0000}" | grep 'Startup - Steam Client launched with' | tail -1 |
           grep -q -- ' -silent' || steam=window ;;
    esac
  fi
  gpid=$(printf '%s\n' "$l" | awk '$1 == "game" { print $2; exit }')
  if [ -n "$gpid" ]; then
    game=yes
    dx="$LOGS/Gw2-64_d3d11.log"
    # (DXMT's log of this session: written since its start)
    if [ -f "$dx" ] && { [ -z "$t0" ] || [ "$(stat -f %m "$dx")" -ge "$t0" ]; }; then
      if grep -q -m1 '^info:  Present pacing' "$dx"; then stage=playing
      elif grep -q -m1 'Using feature level' "$dx"; then stage=loading
      else stage=starting_game; fi
    else
      stage=starting_game
    fi
    if [ "$stage" = playing ] && [ -n "$(session_get game_started)" ] && [ "$alive" = yes ]; then
      game_elapsed=$((now - $(session_get game_started)))
    else
      et=$(ps -o etime= -p "$gpid" 2>/dev/null | tr -d ' ' || true)
      [ -z "$et" ] || game_elapsed=$(etime_seconds "$et")
    fi
  elif [ "$pending" = yes ]; then
    if [ "$route" = arenanet ]; then
      stage=starting_game
    elif [ "$steam" = none ]; then
      stage=starting_steam
    else
      steam_update_state "$stamp"
      steam_content_state "$stamp"
      if [ "$UPD" != no ]; then
        stage=updating_steam
        if [ "$UPD" = verify ]; then detail="Steam checks its own files"; else detail="Steam updates itself${UPD_PCT:+ · $UPD_PCT%}"; fi
        progress=$UPD_PCT
      elif [ "$CONTENT" != none ]; then
        stage=checking_files
        if [ "$CONTENT" = verify ]; then detail="Steam verifies Guild Wars 2"; else detail="Steam updates Guild Wars 2"; fi
        detail="$detail${CONTENT_PCT:+ · $CONTENT_PCT%}"
        progress=$CONTENT_PCT
      elif steam_signed_in "$stamp"; then
        stage=starting_game
      elif printf '%s\n' "$l" | grep -qi '^steam .*steamwebhelper'; then
        stage=signing_in
      else
        stage=starting_steam
      fi
    fi
  fi
  # The watcher closes Steam after the game (its grace, then -shutdown)
  if [ "$game" = no ] && [ "$quit" = yes ] && [ "$steam" != none ]; then
    case "$s_stage" in grace|closing_steam) closing=yes ;; esac
  fi
  limiter_state
  echo "stage=$stage"
  echo "detail=$detail"
  echo "progress=$progress"
  echo "elapsed=$elapsed"
  echo "game_elapsed=$game_elapsed"
  echo "route=$route"
  echo "steam=$steam"
  echo "game=$game"
  echo "closing=$closing"
  echo "quit_steam=$quit"
  # (the window keeps polling while it does: a game restarted within the grace shows again)
  echo "watching=$([ "$(session_live)" = live ] && echo yes || echo no)"
  echo "limiter_hint=$LIMIT_HINT"
  echo "limiter_value=$LIMIT"
}

# Show Steam: its main window, through the running Steam (a second steam.exe hands the URL over)
cmd_show_steam() {
  local n h i=0 lim ask
  open_log
  log "---- show-steam"
  [ "$(state route)" = steam ] || die "Guild Wars 2 doesn't start through Steam here."
  printf '%s\n' "$(proc_list)" | grep -q '^steam ' || die "Steam isn't running."
  # Steam's window up: the session leaves this Steam open after the game, as a Steam whose window
  # showed from the start. The watcher decides (a "shown" request, as Play's join); while it
  # already quits Steam, the window doesn't come up.
  if lock_held || watcher_proc "$(session_get watcher_pid)"; then
    [ "$(session_get stage)" != closing_steam ] || die "Steam is quitting after the game."
    # Steam's window opens only once the watcher has answered (or is gone, and with it whoever
    # would quit Steam): on no answer it stays shut, so the watcher can't quit a Steam the user
    # brought up. (The watcher looks every WATCH_POLL seconds; as Play's join, it must run and
    # name itself in the session first: a Play that has just taken the lock is still writing the
    # session and emptying the requests.)
    lim=$(awk -v p="$WATCH_POLL" 'BEGIN { print int((p * 3 + 3) * 10) }')
    ask=yes
    until watcher_proc "$(session_get watcher_pid)" && [ "$(session_get stage)" != "done" ]; do
      lock_held || { ask=no; break; }
      i=$((i + 1))
      [ $i -lt "$lim" ] || die "GW2 on Mac is still handing the session over. Try Show Steam again in a moment."
      sleep 0.1
    done
    if [ "$ask" = yes ]; then
      n=$(session_request shown)
      i=0
      while :; do
        h=$(session_get requests)
        if [ "${h:-0}" -ge "$n" ]; then
          [ "$(session_get stage)" != closing_steam ] || die "Steam is quitting after the game."
          log "show-steam: the session leaves Steam open after the game (quit_steam=$(session_get quit_steam))"
          break
        fi
        lock_held || break
        i=$((i + 1))
        if [ $i -ge "$lim" ]; then
          log "show-steam: the watcher did not answer the request; Steam's window stays shut"
          die "GW2 on Mac's session didn't answer. Try Show Steam again in a moment."
        fi
        sleep 0.1
      done
    fi
  fi
  launch "$STEAM_EXE" steam://open/main
  echo "@done Steam's window opens."
}

cmd_env() {
  game_env
  gamemode_link >/dev/null 2>&1 || true
  printf '%s\n' "${E[@]}"
}

cmd_uninstall() {
  local c
  open_log
  log "---- uninstall $VERSION root=${ROOT:-/} dry=${DRY:-0}"
  phase 1
  step "Stopping the game's Wine"
  check_not_running
  lock
  # (the folder itself goes too once empty)
  trap 'back_locks_end; rmdir "$APPDIR" 2>/dev/null || true' EXIT
  # (a move back's cleanup first, or no uninstall: it needs the record and the moved game, and
  # nothing would remove 0.2's leftovers later. fd 7, 0.2's session lock, isn't for the Wine below)
  if [ -z "$DRY" ]; then back_finish; exec 7>&-; arm_unlock; fi
  stop_watcher
  [ -n "$DRY" ] || stop_wine
  remove_gamemode_links
  phase 2
  step "Removing the bottle (Steam and the game in it)"
  if [ -d "$BOTTLE" ]; then run rm -rf "$BOTTLE"; fi
  phase 3
  step "Removing the engine, Game Mode, the settings and caches"
  for c in $APP_FILES; do
    if [ -e "$APPDIR/$c" ]; then run rm -rf "${APPDIR:?}/$c"; fi
  done
  # (DXMT's caches are in it: $CACHE/dxmt)
  if [ -d "$CACHE" ]; then run rm -rf "$CACHE"; say "Removed the caches, DXMT's with them ($CACHE)"; fi
  log "uninstall complete"
  # (the ReShade folder holds the player's presets: it stays)
  if [ -d "$RS" ]; then
    say "The ReShade folder stays: $RS"
    echo "@done GW2 on Mac is removed, with the bottle and the game in it. Logs stay in $LOGS, and your ReShade presets and shaders in $RS."
    return 0
  fi
  echo "@done GW2 on Mac is removed, with the bottle and the game in it. Logs stay in $LOGS."
}

cmd_end_leftovers() {
  open_log
  local l b
  l=$(proc_list)
  b=$(busy_of "$l")
  case "$b" in
    game|steam|installer|blishhud|session) die "$(busy_message "$b" "$l")" ;;
    leftovers) end_leftovers; echo "@done Ended the leftover Wine processes." ;;
    *) echo "@done No leftover Wine processes." ;;
  esac
}

cmd_fetch_engine() {
  open_log
  log "---- fetch-engine $ENGINE_URL"
  trap '[ -z "${FETCH_PID:-}" ] || kill "$FETCH_PID" 2>/dev/null || true' EXIT
  fetch "$ENGINE_URL" "$ENGINE_SHA256" "$ENGINE_SIZE" "Wine engine" "$ENGINE_API_URL"
  echo "@done $FETCHED"
}

case "${1:-}" in
  status) status ;;
  install) shift; cmd_install "$@" ;;
  finish) cmd_finish ;;
  stop-waiting) cmd_stop_waiting ;;
  repair) cmd_repair ;;
  uninstall) cmd_uninstall ;;
  play) cmd_play ;;
  watch-session) shift; cmd_watch_session "$@" ;;
  session-status) shift; cmd_session_status "$@" ;;
  show-steam) cmd_show_steam ;;
  settings) settings ;;
  set) shift; cmd_set "$@" ;;
  check-setup) shift; cmd_check_setup "$@" ;;
  scan) cmd_scan ;;
  check-game) shift; cmd_check_game "$@" ;;
  reset-shaders) cmd_reset_shaders ;;
  reinstall-engine) cmd_reinstall_engine ;;
  end-leftovers) cmd_end_leftovers ;;
  fetch-engine) cmd_fetch_engine ;;
  recover) cmd_recover ;;
  env) cmd_env ;;
  reshade) shift; cmd_reshade "$@" ;;
  *) sed -n '2,/^# Environment/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 2 ;;
esac
