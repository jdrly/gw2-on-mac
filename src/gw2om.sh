#!/bin/bash
# The install, status, play and settings logic behind the app's window. Unlike SWTOR
# on Mac it changes no existing install: it creates its own Wine engine and bottle and installs the
# game through Steam or ArenaNet's own installer. On this line the engine is Mach9's arm64 Wine as
# it ships, with three exceptions: its DXMT tree is my DXMT fork's (components/dxmt), its ntdll.so
# (components/ntdll) and mmdevapi.dll (components/mmdevapi) are my Wine build's, and its winemac.so,
# my Mac driver's (components/macdrv), the engine's own kept
# next to each (`set dxmt engine`, `set wine engine` and `set macdrv engine` switch back, for
# comparisons from Terminal; the Settings window has no row for them). A build that carries Mullion
# (components/mullion) can put it in the DXMT tree's place, only with `set dxmt mullion`
# (docs/adr/0050). A fourth,
# my FEX (components/fex), goes in too when the app carries it, the engine's own kept next to it
# (`set fex engine` switches back; docs/adr/0025). A fifth, my KosmicKrisp (components/kosmickrisp,
# the engine's Vulkan driver built from my Mesa fork, #339), goes in whenever the app carries it, with no setting: the
# engine's own crashes the game on macOS 26. A sixth, my loader (components/loader/wine.app: the
# engine's loader binary in a bundle of mine, docs/adr/0033), replaces wine.app whenever the app
# carries it, the engine's own kept next to it, and Metal's shader cache moves with it. The
# engine lives in wine.app/Contents/SharedSupport/wine; only the replaced components above go into
# its lib/, and the loader bundle's own files stay untouched.
#
#   gw2om.sh status            KEY=VALUE lines describing this Mac (what the window shows)
#   gw2om.sh install steam     phases 1-4: engine, bottle, Steam from Valve, then Steam starts
#                              with Guild Wars 2's install page; the window follows the download
#                              (status: stage=waiting_game) and runs finish once it is complete
#   gw2om.sh install arenanet <Gw2Setup-64.exe>
#                              the same with ArenaNet's installer (checked first, check-setup)
#   gw2om.sh install import <game folder> --copy --confirm-path <path> --confirm-bytes <n> [--no-settings]
#                              uses game files the Mac already has (another Wine app's Guild Wars
#                              2): engine, bottle (and Steam, if the folder is Steam's), then the
#                              folder cloned into the bottle (same disk) or copied, the game's
#                              settings with it, and the finishing touches; the source is only read.
#                              Only with my yes to that folder at that size (the path and bytes
#                              check-game or scan gave), and never 0.1.x's game (import_refused)
#   gw2om.sh install move      GW2 on Mac 0.1.x's install into this app (the window starts it by
#                              itself at the first start, status: move=yes): engine, a new bottle
#                              whose Windows user is crossover as 0.1.x's, Steam from Valve, then
#                              0.1.x's Steam folder (its login and the game) renamed into it, or
#                              on ArenaNet's route its game folder, never copied; the profile's
#                              Steam files, the game's settings, the ReShade folder and the app's
#                              settings (SETTINGS_FROM_01) cloned in; the addons as they were;
#                              refused while 0.1.x's Wine runs (the window waits for it), and from
#                              another disk; of 0.1.x's folders only that one folder is renamed
#   gw2om.sh rollback          Settings › Troubleshooting's Rollback to 0.1.x: the moved Steam or
#                              game folder renamed back to where 0.1.x had it, with the addon files
#                              0.1.x had in the game folder; this app's install stays, without the
#                              game (status: move_game=01); refused while Wine runs
#   gw2om.sh move-in           the main window after a rollback: the game moved in again, as the
#                              move did
#   gw2om.sh recover           a rename a killed install, Rollback or Move in left (move-undo)
#                              undone under the install lock; status runs it
#   gw2om.sh scan              the Guild Wars 2 installs of other Wine apps on this Mac (GW2 on Mac
#                              0.1, CrossOver, Whisky, app wrappers, Heroic, GameHub, ~/.wine), one
#                              "game" line each
#   gw2om.sh check-game DIR    is DIR (or a game folder in it) a Guild Wars 2 install: its "game"
#                              line, or "@error <why>"
#   gw2om.sh finish            phase 5 once the game is there: the shader cache's folder, the
#                              interface addon (if on), the registry settings, the manifest
#   gw2om.sh stop-waiting      the window stops following the game's download (the engine and
#                              the bottle stay; Install picks up from there)
#   gw2om.sh repair            the engine (unpacked again if it isn't the expected one), its DXMT
#                              tree, ntdll.so, winemac.so and FEX as the settings
#                              ask, the bottle's settings; keeps the game and the settings
#   gw2om.sh uninstall         removes everything this app created: the bottle (with the game in
#                              it), the engine, the settings, its caches (DXMT's in them); logs
#                              stay
#   gw2om.sh start-fresh [--before-move|--moved]
#                              Settings › Troubleshooting: the move from 0.1.x no longer starts by
#                              itself, and this app's install goes as uninstall removes it
#                              (--before-move: not if the move has finished meanwhile; after a
#                              move the game goes back to 0.1.x first, as rollback does)
#   gw2om.sh play              starts the game (Steam: steam.exe -applaunch 1284210, -silent once
#                              Steam remembers a login; ArenaNet: Gw2-64.exe) with the settings as
#                              its environment and its compatdb rules (compatdb.rules), and the
#                              session's watcher (watch-session)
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
#   gw2om.sh settings          KEY=VALUE lines: the settings (Settings window), and for each
#                              <key>_state=ok or off:<reason> (setting_state; reshade_state and
#                              blishhud_state are the addons', as arcdps_state)
#   gw2om.sh set K V           change one setting (see setting_valid); refuses one that is off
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
#                              by sha256; never the game folder) with Wine Mono 11.3.0 (from
#                              winehq.org, pinned) if the bottle has no Mono, or out of it (only what
#                              the app placed; its settings and modules in Documents stay), while no
#                              session runs. On turns Native fullscreen off, and holds it off. The
#                              session's watcher starts Blish HUD with the game and ends it after the
#                              game; status and settings print blishhud, blishhud_state
#                              (on|off|foreign|nogame), blishhud_version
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
#                              valid Authenticode signature by ArenaNet ("@done <what>")
#   gw2om.sh check-engine DIR [installed]
#                              is the unpacked engine in DIR this app's, by its files' sha256 and
#                              its signatures (engine_matches; it starts nothing): fresh, or with
#                              installed as Repair checks one with my files in it
#   gw2om.sh reset-shaders     deletes DXMT's caches (shaders, pipelines, recipes; my fork's, the
#                              engine's DXMT's and Mullion's) in the app's own cache folder; never
#                              DXMT's in the per-user cache folder
#   gw2om.sh reinstall-engine  unpacks the engine again
#   gw2om.sh end-leftovers     ends leftover Wine processes of the engine (no session running)
#   gw2om.sh fetch-engine      downloads and verifies the engine into the cache
#   gw2om.sh env               the game's environment as play would set it (for Terminal)
#   gw2om.sh rules             the compatdb rules play would write (for Terminal)
#   gw2om.sh vmmap             while the game runs: FEX's code buffers and the footprint from
#                              macOS's vmmap, into the logs folder (cmd_vmmap; Collect Logs too)
#
# Environment:
#   GW2_ON_MAC_ROOT=/abs/dir   sandbox for tests: the app's files, logs and caches all live under
#                              it ($ROOT/home/Library/...)
#   GW2_ON_MAC_DRY_RUN=1       print what would change and change nothing (no downloads, no Wine,
#                              no log file)
#   In a sandbox only, for scripts/test-sandbox.sh's stand-ins (never the real Wine there):
#   GW2_ON_MAC_ENGINE_URL, GW2_ON_MAC_ENGINE_SHA256, GW2_ON_MAC_ENGINE_SIZE   another engine
#                              archive (a stand-in whose bin/wine only pretends)
#   GW2_ON_MAC_ENGINE_CHECKS=0 don't check the unpacked engine's files against the real engine's
#   GW2_ON_MAC_ENGINE_LOADER_SHA256, GW2_ON_MAC_ENGINE_WINEREALLOC_SHA256,
#   GW2_ON_MAC_ENGINE_NTDLL_SHA256, GW2_ON_MAC_ENGINE_WINEMAC_SHA256,
#   GW2_ON_MAC_ENGINE_WIN32U_SHA256, GW2_ON_MAC_ENGINE_MMDEVAPI_SHA256, GW2_ON_MAC_ENGINE_D3D11_SHA256,
#   GW2_ON_MAC_ENGINE_WINEMETAL_SHA256,
#   GW2_ON_MAC_ENGINE_FEX_DLL_SHA256, GW2_ON_MAC_ENGINE_FEX_SO_SHA256,
#   GW2_ON_MAC_ENGINE_KK_SHA256   a stand-in engine's own files (engine_matches, graphics,
#                              unix_lib, mmdevapi_file, fex_file, kk_file)
#   GW2_ON_MAC_LSREGISTER      a stand-in for macOS's lsregister (ls_register). Without it a
#                              sandbox registers nothing
#   GW2_ON_MAC_FEX_SWITCHES    rows for FEX_SWITCHES, whose table is empty until a switch of mine
#                              has one (the rules check's fork and any rows)
#   GW2_ON_MAC_DXMT_DEFAULTS   another DXMT_DEFAULTS, empty for the rules' pinned texts, which
#                              can't hold what a build's DXMT tree names
#   GW2_ON_MAC_MACOS           the macOS version preflight sees
#   GW2_ON_MAC_MACOS_MIN       another MACOS_MIN (for testing fallback tiers below MACOS_MIN)
#   GW2_ON_MAC_STEAMSETUP_URL  another SteamSetup.exe
#   GW2_ON_MAC_SIGNER          the signer check-setup accepts (default ArenaNet)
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
#   GW2_ON_MAC_TEST_PAUSE, GW2_ON_MAC_TEST_PAUSE_AT   wait at a point while that file is there
#                              (test_pause: locked, lock-owner-read, lock-stale-checked, arcdps-moved,
#                              move-renamed, rollback-renamed, rules-written)
#   GW2_ON_MAC_LOCK_WAIT      how long a contender waits for the install lock's claim (5 s)
#   GW2_ON_MAC_LAUNCH_WAIT=<n>  how long Play's resume of a Steam download waits for Steam to show
#                              (tenths of a second, 1200)
#   GW2_ON_MAC_ALLOW_WINE=1    let the real engine's Wine run in a sandbox (never in the tests)
#   GW2_ON_MAC_IMPORT_COPY=1   install import copies even on the same disk (the other-disk path),
#                              and install move refuses as from another disk
#   GW2_ON_MAC_FREE_KB=<n>     the free space the app's disk reports (KB)
#   GW2_ON_MAC_MOVE_FAIL=<step>  install move fails at that step (engine, settings, bottle, steam,
#                              files, profile, reshade, finish: move_fail)
#   GW2_ON_MAC_WATCH_TIMEOUT, GW2_ON_MAC_WATCH_GRACE, GW2_ON_MAC_WATCH_QUITWAIT,
#   GW2_ON_MAC_WATCH_POLL      watch-session's times in seconds (900, 30, 20, 2)
#   GW2_ON_MAC_VMMAP_TIMEOUT   how long vmmap may take before it is ended, in seconds (60)
#
# Lines for the app start with "@": "@phase <n>" (the timeline: install 1 engine, 2 bottle,
# 3 Steam or ArenaNet's installer, 4 the game's download, 5 finishing touches; install import
# 1 engine, 2 bottle, then Steam's route 3 Steam, 4 the files, 5 finishing touches, or ArenaNet's
# 3 the files, 4 finishing touches; install move the same as install import; uninstall 1 stop,
# 2 bottle, 3 the rest), "@step <text>", "@progress <label> <bytes> <total>", "@warn <text>",
# "@notice <text>", "@error <text>", "@done <text>", "@preset <name>" (reshade import). Everything
# else is plain log text.
# Runs under macOS's /bin/bash 3.2.
set -euo pipefail
# The app's name in its texts and the .app's file name, as 0.1.x's, and the name of its three
# folders in ~/Library (Application Support, Logs, Caches), which stay 0.2's own: 0.2 replaces the
# 0.1.x app and only ever reads 0.1.x's folders (ADR 0018). A text that names a folder uses the
# folder's name. build.sh and the scripts in scripts/ read both from here.
APP_NAME="GW2 on Mac"
APP_FOLDER="GW2 on Mac arm64"
case "$0" in /*) RES=${0%/*}/ ;; */*) RES=./${0%/*} ;; *) RES=. ;; esac
RES="$(cd "$RES" && pwd)"
COMP="$RES/components"
NL=$'\n'
VERSION="" CHANNEL=""
while IFS= read -r property || [ -n "$property" ]; do
  case "$property" in version=*) VERSION=${property#*=} ;; channel=*) CHANNEL=${property#*=} ;; esac
done 2>/dev/null <"$RES/app.properties" || true
VERSION=${VERSION:-dev}
CHANNEL=${CHANNEL:-release}

# --- The engine: athei's Mach9 0.8.1, an arm64 Wine 12.0-rc2 that runs x86_64 Windows code with FEX,
# with his DXMT build, downloaded at install time (never bundled) and used as it ships. Bump name,
# URL, size, sha256 and the files' hashes together.
ENGINE_NAME=mach9-v0.8.1
ENGINE_TITLE="Mach9 0.8.1 · Wine 12.0-rc2"
ENGINE_URL=https://github.com/athei/mach9/releases/download/v0.8.1/wine-v0.8.1-macos-arm64.tar.xz
# the same file through GitHub's API (the release asset's id): the download's second way
ENGINE_API_URL=https://api.github.com/repos/athei/mach9/releases/assets/892388587
ENGINE_SIZE=114815804
ENGINE_SHA256=8919bf14223fe977c82be975122d651f3c5d4e9508d28d2f9ad1a7598b933a25
# Mach9's split -dev archive (headers and import libraries), which jdrly/dxmt builds against
ENGINE_DEV_SHA256=7f54d2cf4fe665c07b5ed93a7cbeb1057517bff7c07b75627af0eda7bb4140a9
# What it was built from (the release page's Components list): status, the manifest and Collect
# Logs print them
ENGINE_WINE=ba2c1c0c41e   # athei/wine, wine-12.0-rc2-99
ENGINE_FEX=a51beb137fe
ENGINE_DXMT=1308b66e930   # athei/dxmt
# Checked after unpacking (engine_matches): the loader, a signed app bundle that every Wine process
# runs as (Mach9 v0.8.0+ keeps the Wine runtime inside wine.app/Contents/SharedSupport/wine and
# links bin/, lib/ and share/ into it; mine, loader_switch, replaces the bundle around
# Contents/SharedSupport), its winerealloc.dylib, and ntdll.so,
# winemac.so and win32u.so, which also tell the engine's own from mine (unix_lib). The DXMT tree's
# d3d11.dll and winemetal.so tell the engine's own DXMT from mine (dxmt_tree).
ENGINE_LOADER_APP=wine.app
ENGINE_LOADER_SHA256=6270944caa25b1c4f286764a28d33a53d1622398c88b501fad99f8b534699521
ENGINE_WINEREALLOC_SHA256=4fa499d75eff2cbd39552d641be95405645992e7dc8e4efa0bbd7e1c5286c4d1
ENGINE_LOADER_ID=app.mach9.loader
ENGINE_TEAM=WLKUUJD25W
ENGINE_NTDLL_SHA256=9cc83a7e206c97eba8c19d602ec18cf027ff12ff02b14650ea8ed21b6189e1b1
ENGINE_WINEMAC_SHA256=42ffb15838e4657eb2d0a7457f12c9bf3f1c958ef7051d2e21c8dc9ab5fea4a9
ENGINE_WIN32U_SHA256=872f8390d0184a6fff8c3f047740831c5506ce9ebd8d9f746e54d7d6ba3c8e5e
# mmdevapi.dll (ARM64X PE, lib/wine/aarch64-windows/mmdevapi.dll), which tells the engine's own
# from mine (mmdevapi_file); the i386 file stays the engine's
ENGINE_MMDEVAPI_SHA256=0dcdf119b79f6554c50cc4ba3baa890b19f0b41fd054615e9342a8c7f2564530
ENGINE_D3D11_SHA256=abf9fca8802fae841e18481b82727b8f8b0b834dd5e8db0f2b1c825bc5900a24
ENGINE_WINEMETAL_SHA256=93e1a609e8f29cc26fe241bc8726fd2adbeda8394b6474369942c9abaae47871
# FEX's ARM64EC half, which tells the engine's own from mine (fex_file): lib/wine/aarch64-windows/
# xtajit64.dll and libarm64ecfex.dll (one file under two names) and aarch64-unix/libarm64ecfex.so
ENGINE_FEX_DLL_SHA256=f55e308f2653a2c974a2cf6404a090469e777e4f418fae02f3a4dfc8deceea21
ENGINE_FEX_SO_SHA256=a08ee193341a38628f5d3bf801cc8c2c6fdca5ff0d6bf309c4f1d90c0646068d
# KosmicKrisp, the engine's Vulkan driver (lib/external/libvulkan_kosmickrisp.dylib), which tells the
# engine's own from mine (kk_file), and the athei/mesa commit it was built from
ENGINE_KK_SHA256=1065a8ec7622caf34ce7b84f2d87187f68581f274ab4bbfa540455c885a42369
ENGINE_MESA=ec4684d478
# My files in components/ are built for one engine, and their records (each VERSION) name it:
# "engine: Mach9 v0.8.1 (wine-v0.8.1-macos-arm64.tar.xz, sha256 <its sha256>)" for Wine, FEX and
# KosmicKrisp, and "wine-v0.8.1-macos-arm64-dev.tar.xz" (ENGINE_DEV_SHA256) for DXMT. A record
# without that line counts as built for Mach9 0.3.1, the engine before 0.4.0. They go into the
# engine only when it is the one this pin names (apply_engine_files): an engine of another release
# runs another wineserver protocol.
ENGINE_PIN_SHA256=$ENGINE_SHA256
ENGINE_0_7_0_SHA256=b161147e6e01605fc6245657f7b8875d249e3a03c0676191186a72c6a51a5fe9
ENGINE_0_3_1_SHA256=90aff9a897ed0ff9aac44d0e06f0aecd3ee985afb38037f3f915451e51fa974e
ENGINE_0_4_0_SHA256=3b81aac9b93d5652872673b400769ec525f3bc2f1f7e2ec82c9f851d0a0db05d
# The app itself opens on 26.0 (build.sh) and gates itself below this
# (macos_gate), and the update feed's item names this value (scripts/release.sh reads it from this line).
MACOS_MIN=27.0
# Valve's Steam installer, from Valve's CDN (Valve updates it in place: not pinned, its sha256
# goes to the log)
STEAM_SETUP_URL=https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe
GW2_APPID=1284210
# Guild Wars 2 needs about 75 GB (the window warns below that)
DISK_NEEDED=75000000000
FETCH_TRIES=3
FETCH_SECOND_TRIES=2
# watch-session: how long Guild Wars 2 may take to appear (Steam updating itself and signing in);
# the grace after it quits (its patcher or a restart starts it again) and after Steam vanishes
# before the game (Steam restarting itself after an update); how long Steam gets to quit after
# -shutdown before wineserver -k; how often it looks
WATCH_TIMEOUT=900 WATCH_GRACE=30 WATCH_QUITWAIT=20 WATCH_POLL=2

# --- Paths
ROOT="${GW2_ON_MAC_ROOT:-}"
DRY="${GW2_ON_MAC_DRY_RUN:-}"
if [ -n "$ROOT" ]; then
  case "$ROOT" in /*) ;; *) echo "@error GW2_ON_MAC_ROOT must be an absolute path"; exit 2 ;; esac
  if [ -d "$ROOT" ]; then ROOT="$(cd "$ROOT" && pwd -P)"; fi
  H="$ROOT/home"
  ENGINE_URL="${GW2_ON_MAC_ENGINE_URL:-$ENGINE_URL}"
  [ -z "${GW2_ON_MAC_ENGINE_URL:-}" ] || ENGINE_API_URL=""
  ENGINE_SHA256="${GW2_ON_MAC_ENGINE_SHA256:-$ENGINE_SHA256}"
  ENGINE_SIZE="${GW2_ON_MAC_ENGINE_SIZE:-$ENGINE_SIZE}"
  ENGINE_CHECKS="${GW2_ON_MAC_ENGINE_CHECKS:-1}"
  ENGINE_LOADER_SHA256="${GW2_ON_MAC_ENGINE_LOADER_SHA256:-$ENGINE_LOADER_SHA256}"
  ENGINE_WINEREALLOC_SHA256="${GW2_ON_MAC_ENGINE_WINEREALLOC_SHA256:-$ENGINE_WINEREALLOC_SHA256}"
  ENGINE_NTDLL_SHA256="${GW2_ON_MAC_ENGINE_NTDLL_SHA256:-$ENGINE_NTDLL_SHA256}"
  ENGINE_WINEMAC_SHA256="${GW2_ON_MAC_ENGINE_WINEMAC_SHA256:-$ENGINE_WINEMAC_SHA256}"
  ENGINE_WIN32U_SHA256="${GW2_ON_MAC_ENGINE_WIN32U_SHA256:-$ENGINE_WIN32U_SHA256}"
  ENGINE_MMDEVAPI_SHA256="${GW2_ON_MAC_ENGINE_MMDEVAPI_SHA256:-$ENGINE_MMDEVAPI_SHA256}"
  ENGINE_D3D11_SHA256="${GW2_ON_MAC_ENGINE_D3D11_SHA256:-$ENGINE_D3D11_SHA256}"
  ENGINE_WINEMETAL_SHA256="${GW2_ON_MAC_ENGINE_WINEMETAL_SHA256:-$ENGINE_WINEMETAL_SHA256}"
  ENGINE_FEX_DLL_SHA256="${GW2_ON_MAC_ENGINE_FEX_DLL_SHA256:-$ENGINE_FEX_DLL_SHA256}"
  ENGINE_FEX_SO_SHA256="${GW2_ON_MAC_ENGINE_FEX_SO_SHA256:-$ENGINE_FEX_SO_SHA256}"
  ENGINE_KK_SHA256="${GW2_ON_MAC_ENGINE_KK_SHA256:-$ENGINE_KK_SHA256}"
  MACOS="${GW2_ON_MAC_MACOS:-}"
  MACOS_MIN="${GW2_ON_MAC_MACOS_MIN:-$MACOS_MIN}"
  STEAM_SETUP_URL="${GW2_ON_MAC_STEAMSETUP_URL:-$STEAM_SETUP_URL}"
  SIGNER="${GW2_ON_MAC_SIGNER:-ArenaNet}"
  SYS_APPS="$ROOT/Applications"
  IMPORT_COPY="${GW2_ON_MAC_IMPORT_COPY:-}"
  FREE_KB="${GW2_ON_MAC_FREE_KB:-}"
  WATCH_TIMEOUT="${GW2_ON_MAC_WATCH_TIMEOUT:-$WATCH_TIMEOUT}" WATCH_GRACE="${GW2_ON_MAC_WATCH_GRACE:-$WATCH_GRACE}"
  WATCH_QUITWAIT="${GW2_ON_MAC_WATCH_QUITWAIT:-$WATCH_QUITWAIT}" WATCH_POLL="${GW2_ON_MAC_WATCH_POLL:-$WATCH_POLL}"
else
  H="$HOME"
  ENGINE_CHECKS=1
  MACOS=""
  SIGNER=ArenaNet
  SYS_APPS=/Applications
  IMPORT_COPY="" FREE_KB=""
fi
APPDIR="$H/Library/Application Support/$APP_FOLDER"
LOGS="$H/Library/Logs/$APP_FOLDER"
CACHE="$H/Library/Caches/$APP_FOLDER"
ENG="$APPDIR/engine"                  # the unpacked engine, as it ships
SWAP="$APPDIR/.engine-swap"
BOTTLE="$APPDIR/bottle"               # the game's Wine prefix (Steam and the game live in it)
SETTINGS="$APPDIR/settings.conf"
STATE="$APPDIR/state"                 # route, stage (none|waiting_game|finished), game_dir,
                                      # origin (download|import|move, moved after the first
                                      # Play of a move)
MANIFEST="$APPDIR/install-manifest.json"
DXMT_CONF="$APPDIR/dxmt.conf"
MULLION_CONF="$APPDIR/mullion.conf"
# What the game is to macOS: a bundle with a name, a bundle id and an icon, and nothing that runs
# (identity_stage, docs/adr/0045). The Dock shows a bundle by its folder's name, so the folder has it
IDENTITY_NAME="Guild Wars 2"
IDENTITY_APP="$APPDIR/$IDENTITY_NAME.app"
IDENTITY_ID=cz.jandrly.gw2onmac.gw2
# The game's compatdb rules (WINE_COMPATDB_FILE): written at each start, read by every process of
# the bottle when it starts. compatdb.local, if I create one, is appended as it is (FEX switches to
# try); nothing of the app writes it.
RULES="$APPDIR/compatdb.rules"
RULES_LOCAL="$APPDIR/compatdb.local"
# A development build's switches, one a line, that I take lines out of (DEV_SWITCHES)
DEV_FILE="$APPDIR/dev-switches.conf"
# A development build's Metal 4 bisect: its step, and the outcomes so far (BISECT_PLAN)
BISECT_FILE="$APPDIR/bisect.conf"
# The last Play's session (watch-session keeps it; key=value lines, SESSION_KEYS), the requests to
# its watcher, and the lock that keeps one watcher per session (a file the watcher holds a flock on)
SESSION="$APPDIR/session"
WATCH_LOCK="$APPDIR/.session.lock"
SESSION_LOCKED=""
SESSION_REQ="$APPDIR/session.req"
# DXMT's caches, in the app's own cache folder instead of the per-user one
# ($(getconf DARWIN_USER_CACHE_DIR)dxmt/, which another DXMT setup of the game on this Mac may use
# and this app never touches), one place for each DXMT: the two translate shaders differently, and
# a switch must not hand one the other's.
#   the engine's DXMT  $CACHE/dxmt/Gw2-64.exe, as 0.2.0-dev.1 had it: the game's rule sets
#                      DXMT_SHADER_CACHE_PATH there (rules_text)
#   my fork            under $FORK_CACHE_BASE: the fork takes its caches' base from
#                      DXMT_CACHE_DIR (game_env) and doesn't read DXMT_SHADER_CACHE_PATH; the rule
#                      names its game folder anyway, $DXMT_CACHE_FORK
DXMT_CACHE_ROOT="$CACHE/dxmt"
DXMT_CACHE="$DXMT_CACHE_ROOT/Gw2-64.exe"
FORK_CACHE_BASE="$CACHE/fork"
DXMT_CACHE_FORK="$FORK_CACHE_BASE/dxmt/Gw2-64.exe"
# Mullion's, one folder a program: its shader databases have DXMT's names (docs/adr/0050)
MULLION_CACHE_ROOT="$CACHE/mullion"
MULLION_CACHE="$MULLION_CACHE_ROOT/Gw2-64.exe"
STEAM_DIR="$BOTTLE/drive_c/Program Files (x86)/Steam"
STEAM_EXE='C:\Program Files (x86)\Steam\steam.exe'
# GW2 on Mac 0.1.x's install, which this app moves into its own folder at its first start (install
# move): 0.1.x's folders by their own name. The move renames 0.1.x's Steam or game folder into
# this app's bottle and writes nothing else of 0.1.x's (docs/adr/0020). 0.1.x's Windows user is
# crossover (CrossOver's Wine names every user so), and every bottle of this app gets that name
# too (bottle_user, docs/adr/0019). MOVE_RECORD's first line says the move happened ("moved") or
# that I chose Start fresh ("skipped"): either way the app doesn't move by itself again. Uninstall
# keeps it. After a move it also names the renamed folder's two places and the game folder in it
# (old=, new=, game=), for Rollback and Move in. MOVE_ADDONS: the addon files 0.1.x had in the
# game folder (ADDON_FILES), which Rollback puts back. MOVE_UNDO: the rename in flight, written
# before it and removed once it is done or undone; one left by a run that was killed is undone
# under the next install lock (move_recover).
OLD_LABEL="GW2 on Mac 0.1"
OLD_APPDIR="$H/Library/Application Support/GW2 on Mac"
OLD_CACHE="$H/Library/Caches/GW2 on Mac"
OLD_ENG="$OLD_APPDIR/engine"
OLD_BOTTLE="$OLD_APPDIR/bottle"
OLD_STEAM="$OLD_BOTTLE/drive_c/Program Files (x86)/Steam"
WIN_USER=crossover
MOVE_RECORD="$APPDIR/moved-from-0.1"
MOVE_ADDONS="$APPDIR/0.1-addons"
MOVE_UNDO="$APPDIR/move-undo"
MOVE_SNAP="$APPDIR/move-undo.addons"
MOVING="" UNINSTALL_WITH=""
# how long Play's resume of a Steam download waits for Steam to show, in tenths of a second
LAUNCH_POLLS=1200
[ -z "$ROOT" ] || LAUNCH_POLLS="${GW2_ON_MAC_LAUNCH_WAIT:-$LAUNCH_POLLS}"
# the last 0.1.x release: Rollback's version, and its DMG (a release asset, notarized)
LAST_01=0.1.4
LAST_01_DMG="https://github.com/jdrly/gw2-on-mac/releases/download/v$LAST_01/GW2-on-Mac-$LAST_01.dmg"
# Fallback releases below MACOS_MIN, highest macOS floor first ("<min-macos>:<version>").
# Below MACOS_MIN, macos_fallback picks the first row whose floor is below MACOS_MIN and at or below
# this Mac's macOS (or the lowest active row if this Mac is older still). At MACOS_MIN=26.5 only
# 26.0 -> LAST_01 is below MACOS_MIN; setting MACOS_MIN=27.0 activates 26.5 -> 0.2.4 (docs/adr/0040).
MACOS_FALLBACKS="26.5:0.2.4 26.0:$LAST_01"
# What uninstall removes in APPDIR (the folder itself goes too once empty; gamemode is what a build
# of this line before the Mach9 engine made). Not .session.lock: a lock file stays, held or not.
# IDENTITY_APP goes too, apart from these, since it is unregistered first (identity_remove).
APP_FILES="engine bottle gamemode settings.conf state install-manifest.json dxmt.conf compatdb.rules compatdb.local dev-switches.conf engine.new bottle.new session session.req reshade-compiler 0.1-addons callsites bisect.conf mullion.conf"
LOGFILE=/dev/null

# --- Output and logging
log() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >>"$LOGFILE"; }
say() { echo "$*"; log "$*"; }
step() { echo "@step $*"; log "== $*"; }
phase() { echo "@phase $1"; }
warn() { echo "@warn $*"; log "WARNING: $*"; }
# (DIE_NOTE, when set, ends the text: install_engine's while it replaces an engine of another release)
DIE_NOTE=""
die() { echo "@error $*${DIE_NOTE:+ $DIE_NOTE}"; log "ERROR: $*${DIE_NOTE:+ $DIE_NOTE}"; exit 1; }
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

sha256() {
  "$RES/helpers/callsites" sha256 "$1" 2>/dev/null || shasum -a 256 "$1" | cut -d' ' -f1
}
# A $(...) is a fork, which costs about as much as the rest of a small helper together, and a status
# or a settings call used to make hundreds of them. So what those and the rules read most has a form
# that leaves its answer in a variable of the caller's, in this process: <name>_into <variable>
# <arguments>. The plain <name>, where there is one, prints the same answer. The locals of an _into
# function start with _ and its own name, since one that had the caller's variable's name would take
# the answer (docs/adr/0047).
# read_file_into <variable> <file>: what $(<file) gives (no newlines at the end), or nothing for a
# file that can't be read
read_file_into() {
  local _read_file="" _read_file_line
  while IFS= read -r _read_file_line || [ -n "$_read_file_line" ]; do _read_file=$_read_file$_read_file_line$NL; done 2>/dev/null <"$2" || true
  while [ "${_read_file%"$NL"}" != "$_read_file" ]; do _read_file=${_read_file%"$NL"}; done
  printf -v "$1" %s "$_read_file"
}
# first_line_into <variable> <file>: its first line, or nothing
first_line_into() {
  local _first_line=""
  IFS= read -r _first_line 2>/dev/null <"$2" || true
  printf -v "$1" %s "$_first_line"
}
json_get() { plutil -extract "$2" raw -o - "$1" 2>/dev/null || true; }   # <file> <keypath>
mb() { echo $((($1 + 524288) / 1048576)); }
thousands() { echo "$1" | sed -e :a -e 's/^\([0-9]\{1,\}\)\([0-9]\{3\}\)/\1,\2/;ta'; }   # 234978748 -> 234,978,748
in_list() { local w; for w in $2; do [ "$w" = "$1" ] && return 0; done; return 1; }
release_dmg() { printf 'https://github.com/jdrly/gw2-on-mac/releases/download/v%s/GW2-on-Mac-%s.dmg\n' "$1" "$1"; }
macos_version() { if [ -n "$MACOS" ]; then echo "$MACOS"; else sw_vers -productVersion 2>/dev/null || echo 0; fi; }
# macos_at_least <ver> <min>: ver is min or later (major and minor compared as numbers)
macos_at_least() {
  local a b x y
  [ -n "${1:-}" ] && [ -n "${2:-}" ] || return 1
  IFS=. read -r a b _ <<<"$1"
  IFS=. read -r x y _ <<<"$2"
  case "$a${b:-0}$x${y:-0}" in *[!0-9]*) return 1 ;; esac
  [ -n "$a" ] && [ -n "$x" ] || return 1
  [ "$a" -gt "$x" ] || { [ "$a" -eq "$x" ] && [ "${b:-0}" -ge "${y:-0}" ]; }
}
# macos_ok: this Mac's macOS is MACOS_MIN or later (major and minor compared as numbers)
macos_ok() {
  local v=$MACOS
  [ -n "$v" ] || v=$(macos_version)
  macos_at_least "$v" "$MACOS_MIN"
}
# macos_fallback: the fallback release for this Mac's macOS below MACOS_MIN (from MACOS_FALLBACKS,
# highest floor first), or empty when macos_ok is true
macos_fallback() {
  macos_ok && return 0
  local cur pair floor ver lowest=""
  cur=$(macos_version)
  for pair in $MACOS_FALLBACKS; do
    floor=${pair%%:*}
    ver=${pair#*:}
    macos_at_least "$floor" "$MACOS_MIN" && continue
    lowest=$ver
    if macos_at_least "$cur" "$floor"; then
      echo "$ver"
      return 0
    fi
  done
  [ -z "$lowest" ] || echo "$lowest"
}
# free_kb: free space (KB) on the volume the app's folder is (or will be) on
free_kb() {
  local d="$APPDIR" kb
  if [ -n "$FREE_KB" ]; then echo "$FREE_KB"; return; fi
  while [ ! -d "$d" ] && [ "$d" != / ]; do d=$(dirname "$d"); done
  # (the second line's fourth field)
  { read -r _ && read -r _ _ _ kb _ && echo "$kb"; } <<<"$(df -k "$d" 2>/dev/null || true)" || true
}

# state <key>: a value of the state file; set_state <key> <value>
state_into() { # <variable> <key>
  local _state_text="" _state_value=""
  if [ -f "$STATE" ] && [ -r "$STATE" ]; then
    read_file_into _state_text "$STATE"
    _state_text=$NL$_state_text
    _state_value=${_state_text##*"$NL$2="}
    if [ "$_state_value" = "$_state_text" ]; then _state_value=""; else _state_value=${_state_value%%"$NL"*}; fi
  fi
  printf -v "$1" %s "$_state_value"
}
state() { local v; state_into v "$1"; printf '%s\n' "$v"; }
set_state() {
  local k
  { for k in route stage game_dir game_exe origin; do
      if [ "$k" = "$1" ]; then echo "$k=$2"; else echo "$k=$(state "$k")"; fi
    done; } | put "$STATE" 644
}

# --- Processes
#
# Programs are told by their real executable (helpers/procpaths, the resolved path): Wine rewrites
# argv[0], so ps shows C:\...\name.exe for its processes, while their executable is the engine's
# loader in wine.app. Only this engine's processes count (another Wine, a Mach9.app elsewhere,
# another sandbox's test or my own setup never stop this one).
#
# proc_list old: GW2 on Mac 0.1.x's processes instead, as 0.1.x's own proc_list tells them (main's
# src/gw2om.sh): an executable in its folder (the engine, or the Game Mode bundle's copy of the
# loader, gamemode/GW2.app, which the game runs as with Game Mode on), or a winetemp link to the
# engine's loader (tagged by the loader's inode and size); its wineserver, or the stock one kept
# next to mine (wineserver.stock), is the session.
proc_list() {
  local helper="$RES/helpers/procpaths" e="$ENG/" s="$ENG/bin/wineserver" s2="$ENG/$ENGINE_LOADER_APP/Contents/SharedSupport/wine/bin/wineserver" t="" old="" l
  if [ "${1:-}" = old ]; then
    e="$OLD_APPDIR/" s="$OLD_ENG/bin/wineserver" s2="" old=yes l="$OLD_ENG/lib/wine/x86_64-unix/wine"
    [ ! -f "$l" ] || t="/winetemp-$(stat -f '%i-%z' "$l")-"
  fi
  { if [ -x "$helper" ]; then "$helper" 2>/dev/null | sed 's/^/P /'; fi
    ps -axww -o pid=,comm= 2>/dev/null | sed 's/^ */C /'; } |
  awk -v e="$e" -v s="$s" -v s2="$s2" -v t="$t" -v old="$old" '
    $1 == "P" { x = $0; sub(/^P [0-9]+ /, "", x); real[$2] = x; next }
    { pid = $2; prog = $0; sub(/^C [0-9]+ /, "", prog)
      exe = (pid in real) ? real[pid] : prog
      if (old != "") sub(/\/lib\/wine\/\.\.\/\.\.\/bin\//, "/bin/", exe)
      if (index(exe, e) != 1 && (t == "" || !index(exe, t))) next
      p = tolower(prog) }
    exe == s || (s2 != "" && exe == s2) || (old != "" && exe ~ /\/bin\/wineserver(\.stock)?$/) { print "session", pid, prog; next }
    p ~ /[\/\\]gw2-64\.exe$/ || (old != "" && exe ~ /\/Gw2-64\.exe$/) { print "game", pid, prog; next }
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
    if has_kind "$k" "$1"; then echo "$k"; return; fi
  done
  if has_kind engine "$1"; then echo leftovers; else echo none; fi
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
# old_busy: OLD_BUSY (none, or what of 0.1.x runs: game, steam, installer, blishhud, session) and OLD_WAIT, the
# sentence for it. The move waits while any of them runs, since they may write the files it
# clones. Leftovers (Wine processes without their wineserver) can't, and may never end: they don't
# count.
old_busy() {
  local l
  l=$(proc_list old)
  OLD_BUSY=$(busy_of "$l") OLD_WAIT=""
  case "$OLD_BUSY" in
    game) OLD_WAIT="Guild Wars 2 is running in $OLD_LABEL. Quit it, and the move starts." ;;
    steam) OLD_WAIT="Steam is running in $OLD_LABEL. Quit Steam there (Steam > Exit), and the move starts." ;;
    installer) OLD_WAIT="ArenaNet's installer is running in $OLD_LABEL. Let it finish or quit it, and the move starts." ;;
    blishhud) OLD_WAIT="Blish HUD is running in $OLD_LABEL. Quit it, and the move starts." ;;
    session) OLD_WAIT="$OLD_LABEL's Wine is still running ($(proc_names "$l" session engine)). It ends a few seconds after Steam and the game have quit, and the move starts then." ;;
    *) OLD_BUSY=none ;;
  esac
}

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
    warn "$(basename "$f") in $dir is not the $label. It has $(thousands "$(stat -f %z "$f")") bytes and a sha256 starting ${have:0:12}, the $label has $(thousands "$size") bytes and a sha256 starting ${sha:0:12}. $APP_NAME renamed your file to $(basename "$f").wrong and downloads the $label itself."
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
  [ "$rc" != 63 ] || { rm -f "$out.part"; die "The download of $label is not the file $APP_NAME expects: it is larger than that file. Something on the way changes it (a proxy, VPN, antivirus or content filter). Try again."; }
  [ "$rc" -eq 0 ] && [ -s "$out.part" ] || { rm -f "$out.part"; die "The download of $label from $url failed (curl status $rc). Check your internet connection and try again."; }
  echo "@progress $label $(stat -f %z "$out.part") $(stat -f %z "$out.part")"
  mv -f "$out.part" "$out"
  log "downloaded $url: $(stat -f %z "$out") bytes, sha256 $(sha256 "$out")"
}

# --- Wine

# The real engine's Wine never runs in a sandbox (a stand-in engine's does, for the tests):
# wine_allowed refuses it, real_wine_in_sandbox says so without stopping
real_wine_in_sandbox() { [ -n "$ROOT" ] && [ "$ENGINE_CHECKS" != 0 ] && [ "${GW2_ON_MAC_ALLOW_WINE:-}" != 1 ]; }
wine_allowed() {
  ! real_wine_in_sandbox ||
    die "Refusing to run the real Wine engine in a sandbox (GW2_ON_MAC_ROOT): use a stand-in engine or GW2_ON_MAC_DRY_RUN=1."
}

# Variables of the engine's compatdb that would change what every process of the bottle does, if
# the app inherited them (the engine's own rules give Steam and the game what they need)
unset WINE_HEAT_NO_AVX
COMPATDB_UNSET=(-u WINE_COMPATDB -u WINE_COMPATDB_FILE -u WINE_LARGE_ADDRESS_AWARE -u WINE_PROF_SERVICE)

# wine_do <args...>: Wine in the bottle for the install's own steps (output to the log), as the
# bottle's Windows user (USER, bottle_user)
wine_do() {
  local u E
  u=$(bottle_user)
  if [ -n "$DRY" ]; then echo "[dry-run] wine (USER=$u) $*"; return; fi
  wine_allowed
  loader_settled
  log "+ wine (USER=$u) $*"
  E=("USER=$u" "WINEPREFIX=$BOTTLE" WINEDEBUG=-all WINEMSYNC=1 WINEDLLOVERRIDES=winemenubuilder.exe=d)
  wine_cpu_env
  env -u WINELOADER -u WINESERVER -u WINEDLLPATH -u DYLD_FALLBACK_LIBRARY_PATH "${COMPATDB_UNSET[@]}" \
    "${E[@]}" \
    "$ENG/bin/wine" "$@" </dev/null >>"$LOGFILE" 2>&1
}

# End the bottle's Wine session and make sure nothing of it stays running
stop_wine() {
  [ -n "$DRY" ] && { echo "[dry-run] wineserver -k"; return; }
  [ -x "$ENG/bin/wineserver" ] && ! real_wine_in_sandbox || return 0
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
  ! real_wine_in_sandbox || return 0
  WINEPREFIX="$BOTTLE" "$ENG/bin/wineserver" -w >>"$LOGFILE" 2>&1 || true
}

# set_reg <key> <name> <data>: a value in HKCU, written straight into the bottle's user.reg (Wine
# reads it when its wineserver starts: only while no session runs). <key> as in user.reg's section
# headers, with doubled backslashes; <data> as user.reg spells it ("y" with its quotes for a
# string, dword:00000000 for a number).
set_reg() {
  local reg="$BOTTLE/user.reg"
  if [ -n "$DRY" ]; then echo "[dry-run] $2=$3 under $1 in $reg"; return; fi
  [ -f "$reg" ] || die "The game's bottle is incomplete ($reg is missing). Click Repair."
  log "+ $2=$3 under $1 in $reg"
  K="[$1]" N="\"$2\"=" V="$3" T="$(date +%s)" awk '
    BEGIN { k = ENVIRON["K"]; n = ENVIRON["N"]; line = n ENVIRON["V"] }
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
# get_reg <key> <name>: its value, if set
get_reg() {
  K="[$1]" N="\"$2\"=\"" awk '
    BEGIN { k = ENVIRON["K"]; n = ENVIRON["N"] }
    index($0, "[") == 1 { insec = (substr($0, 1, length(k)) == k && substr($0, length(k) + 1, 1) == " ") }
    insec && index($0, n) == 1 { v = substr($0, length(n) + 1); sub(/"$/, "", v); print v }' "$BOTTLE/user.reg" 2>/dev/null || true
}
REG_MAC='Software\\Wine\\Mac Driver'
REG_GW2_MAC='Software\\Wine\\AppDefaults\\Gw2-64.exe\\Mac Driver'
REG_BLISH_MAC='Software\\Wine\\AppDefaults\\Blish HUD.exe\\Mac Driver'
REG_X11='Software\\Wine\\X11 Driver'
REG_WINEDBG='Software\\Wine\\WineDbg'

registry_lock() {
  [ -z "$DRY" ] || return 0
  [ -z "${SESSION_LOCKED:-}" ] || return 0
  [ -x "$LOCKER" ] || { warn "$APP_NAME's session helper is missing ($LOCKER): registry settings wait for it. Reinstall $APP_NAME."; return 1; }
  [ ! -d "$WATCH_LOCK" ] || safe_rm --quiet "$WATCH_LOCK"
  exec 8>>"$WATCH_LOCK"
  "$LOCKER" take 8 2>/dev/null && launch_lock && return 0
  exec 8>&-
  return 1
}
registry_unlock() { [ -z "$DRY" ] && [ -z "${SESSION_LOCKED:-}" ] || return 0; exec 7>&- 8>&-; }

launch_lock() {
  exec 7>>"$LOGS/.launch-lock"
  "$LOCKER" take 7 2>/dev/null && return 0
  exec 7>&-
  return 1
}

# write_nativefs <on|off>: Native fullscreen's two values, always together: NativeFullscreen for
# Gw2-64.exe, and MonitorBelowHousing for the whole bottle, as RetinaMode is, since its processes
# share their monitors. With it my Mac driver starts the monitor below a MacBook's camera housing,
# where a fullscreen Space starts, so the game's picture and its clicks agree (docs/adr/0042).
write_nativefs() {
  local v=n
  [ "$1" != on ] || v=y
  set_reg "$REG_GW2_MAC" NativeFullscreen "\"$v\""
  set_reg "$REG_MAC" MonitorBelowHousing "\"$v\""
}

# The bottle's registry settings: RetinaMode and Native fullscreen's two values (from
# settings.conf), WindowsFloatWhenInactive=all for Blish HUD.exe (its overlay stays above the game's
# window, which is the active one: docs/adr/0051), EmulateModeset off and ShowCrashDialog off.
# Mach9's own launcher writes EmulateModeset on; 0.1.x never writes it. I write it off, as N, so a
# bottle with Y from an earlier 0.2 build loses it (#90). Mach9 0.8.1 turns it on again by a built-in
# compatdb rule, which wins over this value, so the rules turn it off too (rules_text, docs/adr/0008).
# With Y, moving the cursor made the frame interval saw between
# 16.7 and 33 ms, where 0.1.x stays at 16.7: win32u fakes the game's mode set and drops its gamma
# ramp (dlls/win32u/dc.c), so the window server flips the game's frames straight to the display and
# each cursor update blocks a frame's swap (the value is measured in play, the gamma part read from
# samples). The game's Gamma slider did nothing either. Other values under AppDefaults stay as they
# are. Only while no session runs or starts (Wine reads user.reg when its wineserver starts and
# writes it back), else at the next game start that finds none (play).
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
  set_reg "$REG_MAC" RetinaMode "\"$([ "$(setting retina)" = on ] && echo y || echo n)\""
  write_nativefs "$(setting nativefs)"
  set_reg "$REG_BLISH_MAC" WindowsFloatWhenInactive '"all"'
  set_reg "$REG_X11" EmulateModeset '"N"'
  set_reg "$REG_WINEDBG" ShowCrashDialog dword:00000000
  registry_unlock
}

# --- Settings
#
# The keys are 0.1.x's, so settings.conf reads the same on both lines, and dxmt (fork: my DXMT
# fork; engine: the engine's own, to compare; mullion: Mullion, in a build that carries it, only
# from Terminal: docs/adr/0050), wine (mine: my ntdll.so; engine: the engine's own),
# macdrv (mine: my winemac.so; engine: the engine's own),
# fex (mine: my FEX, the default; engine: the engine's own), and jobwakes and eventpool (rows of
# HEAT_SWITCHES, as fastlocks is), and launcher (Launcher size: off, 1.5, 1.75 or 2, the interface
# addon's launcher= while Retina is on, launcher_ini; docs/adr/0035), and metal (3 or 4: the Metal my DXMT fork
# draws with, DXMT_METAL4 in the game's rule; 4 by default, and in a file without the key, with its
# frames presented through a Metal 3 command buffer, metal_present), and vsync (on: my DXMT fork's
# display sync, its default; off: DXMT_DISPLAY_SYNC=0 in the game's rule). A file that has metal=
# keeps it: Install and Repair wrote metal=3 into every file while 3 was the default, and that reads
# as my choice, so no reset. gamemode left the keys in #269: nothing read it on this line, where
# the engine's loader is the Game Mode app, and a file's gamemode= line goes at its next write, as
# coolworkers' did. dxmt, wine, macdrv and fex have no row in the
# Settings window: they are for my comparisons from Terminal (gw2om.sh set …). Nor has imports (on:
# the interface addon's import bodies for the game, also with the larger interface off; off: none,
# and with the larger interface off no addon: #415, docs/adr/0030), which I can ask a player with a
# problem to turn off from Terminal. nativefs (Native fullscreen (own Space), off by default:
# docs/adr/0032) is NativeFullscreen=y|n for Gw2-64.exe in the bottle's registry (write_nativefs),
# which my Mac driver reads (jdrly/gw2-on-mac#422): it moves the game's borderless, screen-covering
# window into a fullscreen Space of its own. MonitorBelowHousing=y|n goes with it for the whole
# bottle (docs/adr/0042). On, the game's WINEDEBUG also takes my driver's nativefs
# channel for Gw2-64.exe (game_env), for its NATIVEFS: lines in wine.log. set changes it only while
# the game and Steam are closed. blishhud (off by default, docs/adr/0051) is whether the watcher starts
# Blish HUD with the game; set_blishhud writes it. On this engine some
# of the keys need pieces of mine that come in later steps: setting_state says so, the Settings
# window greys them with the reason, set refuses them, and they keep what settings.conf says without
# an effect.
SETTING_KEYS="retina fpscap vsync metal metalfx hud warm fastlocks ncpu uiscale uiscale_size uiscale_sans uiscale_cinema launcher imports launchopts rawmouse mousespeed updates debug steambg quitsteam dxmt wine jobwakes macdrv eventpool fex reshade nativefs blishhud"
# settings.conf's version, its line settings_version=. Install and Repair write every key with its
# value, so a file holds the defaults it was written with, as if I had chosen them. A default that
# changes for the files that exist gets a row here, "<version> <keys>": in a file older than
# <version> (or without the line) those keys read as their defaults, and the next write of the
# file (set, Install, Repair) keeps that and writes this version. Version 1: fastlocks starts off
# on this line (#45). Until then the arm64 line wrote on into every file, while its row was greyed
# and set refused it, so no file holds a choice of mine. (It reset coolworkers too, a key since
# removed: write_settings leaves out a line whose key isn't in SETTING_KEYS.) Version 2: dxmt, wine
# and macdrv back to fork, mine and mine, once, as their rows leave the Settings window, so no
# bottle stays on the engine's files with no row that shows it. A later set from Terminal stays.
# Version 3: fastlocks starts on (#372, docs/adr/0027). 0.2.0 and 0.2.1 wrote off into every file,
# and an off chosen there reads on too, once; an off set after it stays.
# Version 4: fex to mine, once, as releases start on my FEX from 0.2.2 (docs/adr/0025). Until then
# every file said fex=engine, the default, and a set from Terminal can't be told from it.
SETTINGS_RESETS="
1 fastlocks
2 dxmt wine macdrv
3 fastlocks
4 fex
"
# What a move from 0.1.x (install move, move_settings) does with each of 0.1.x's settings, one row
# a key: "<key> <what> <0.1.x's default, - for none> <its name in Settings>". kept: 0.1.x's value,
# which means the same here (a key 0.1.x's file doesn't have reads as 0.1.x's default; a value this
# version doesn't take, as this version's default). default: this version's default. dropped: no
# such setting here. 0.1.x's settings.conf has no version line and every key in it, chosen or not
# (main's write_settings), so a kept value is what 0.1.x ran with. Keys of this version that 0.1.x
# doesn't have start at their defaults (vsync, #269). fastlocks: 0.1.x's default was on, a spin in CrossOver's
# msync; here it is another port, with its own default, on since #372. gamemode: always on here, the
# engine's loader is a Game Mode app. coolworkers: none here (docs/adr/0006). mousespeed is a factor
# on GameController's counts here, on the pointer's speed there: the same choice in Settings.
SETTINGS_FROM_01="
retina kept on Retina
fpscap kept off Frame cap
metalfx kept off MetalFX for Subsample
hud kept off Metal HUD
warm kept on Shader warming
coolworkers dropped off Cooler job workers
fastlocks default on Faster locks
ncpu kept 8 CPUs the game sees
uiscale kept off Larger interface
uiscale_size kept 1.75 Interface Size Larger
uiscale_sans kept on Small text in Cronos
uiscale_cinema kept on Cinematic dialogue
gamemode dropped on Game Mode
launchopts kept - Launch options
rawmouse kept on Raw mouse-look
mousespeed kept 1 Mouse-look speed
updates kept on Check for updates automatically
debug kept off Debug logging
steambg kept on Start Steam in the background
quitsteam kept on Quit Steam when the game quits
reshade kept off ReShade
nativefs kept off Native fullscreen (own Space)
blishhud kept off Blish HUD
"
# A development build (CHANNEL=dev) starts with every switch on: I debug from everything on
# backwards. Its rows that are switches go on once, by settings.conf's line dev_version=, as
# SETTINGS_RESETS does for defaults: a row of DEV_ROWS, "<version> <key>=<value> ...", reads as
# that value in a file older than <version> (or without the line), and the next write of the file
# (dev_update, set, Install, Repair) keeps it and writes this version, so a row I turn off
# afterwards stays off. fex left row 1 when mine became its default (docs/adr/0025), so a
# release keeps a fex=engine I set in a development build. A
# development build and the release share the app's folders, so a release build that finds a
# dev_version= line reads the keys of DEV_ROWS as their defaults, and its next write drops the line
# with those values (dev_dropped). A development build after it turns them on again. The switches
# without a row are in dev-switches.conf (DEV_SWITCHES). Row 2: Debug logging, whose default is
# already on in a development build, also over a file that says off (a diagnostic build).
DEV_ROWS="
1 jobwakes=on eventpool=on fastlocks=on warm=on metalfx=on rawmouse=on
2 debug=on
"
# The sandbox's checks of the rest of the app turn this off (GW2_ON_MAC_DEV_SWITCHES=off): they
# check a development build as a release would set it up, apart from Debug logging's default
DEV_ON=""
[ "$CHANNEL" != dev ] || DEV_ON=yes
[ -z "$ROOT" ] || [ "${GW2_ON_MAC_DEV_SWITCHES:-}" != off ] || DEV_ON=""
read_settings() {
  local word version=0 saved
  SETTINGS_TEXT=""
  if [ -f "$SETTINGS" ] && [ -r "$SETTINGS" ]; then read_file_into SETTINGS_TEXT "$SETTINGS"; SETTINGS_TEXT=$NL$SETTINGS_TEXT; fi
  DEV_VERSION=${SETTINGS_TEXT##*"$NL"dev_version=}
  DEV_VERSION=${DEV_VERSION%%"$NL"*}
  case "$DEV_VERSION" in ''|*[!0-9]*) DEV_VERSION=0 ;; esac
  saved=${SETTINGS_TEXT##*"$NL"settings_version=}
  saved=${saved%%"$NL"*}
  case "$saved" in ''|*[!0-9]*) saved=0 ;; esac
  RESET_KEYS="" DEV_ROW_KEYS=""
  for word in $DEV_ROWS; do
    case "$word" in
      *=*) DEV_ROW_KEYS="$DEV_ROW_KEYS ${word%%=*}"
        if [ -n "$DEV_ON" ] && [ "$version" -gt "$DEV_VERSION" ]; then SETTINGS_TEXT="$SETTINGS_TEXT$NL$word"; fi ;;
      *) version=$word ;;
    esac
  done
  DEV_ROWS_VERSION=$version
  if [ "$CHANNEL" != dev ] && [[ "$SETTINGS_TEXT" == *"$NL"dev_version=* ]]; then RESET_KEYS=$DEV_ROW_KEYS; fi
  version=0
  for word in $SETTINGS_RESETS; do
    case "$word" in
      [0-9]*) version=$word ;;
      *) if [ "$version" -gt "$saved" ] && { [ -z "$DEV_ON" ] || ! in_list "$word" "$DEV_ROW_KEYS"; }; then
           RESET_KEYS="$RESET_KEYS $word"
         fi ;;
    esac
  done
  SETTINGS_VERSION=$version
}
FPS_CAPS="off 30 40 60 120"
# Mouse-look speed (mousespeed): 0.1.x's values, there RawMouseGameControllerScale, a factor on
# the macOS pointer's speed (SWTOR on Mac's MOUSE_SPEEDS); here a factor on GameController's counts
MOUSE_SPEEDS="0.5 0.75 1 1.25 1.5 1.75 2 2.5 3"
# CPUs the game sees (ncpu): 2 up to this Mac's logical CPUs, or all
CPU_MAX=$(sysctl -n hw.logicalcpu 2>/dev/null) || CPU_MAX=8
UI_SCALES="1.5 1.75 1.8 2.0"
# Launcher size (launcher): the scale the interface addon gives the launcher, or off
LAUNCHER_SCALES="off 1.5 1.75 2"
setting_default_into() { # <variable> <key>
  local _setting_default=""
  case "$2" in
    retina|vsync|warm|uiscale_sans|imports|rawmouse|updates|steambg|quitsteam|jobwakes|eventpool|fastlocks) _setting_default=on ;;
    metalfx|hud|uiscale|uiscale_cinema|launcher|reshade|nativefs|blishhud) _setting_default=off ;;
    mousespeed) _setting_default=1 ;;
    debug) if [ "$CHANNEL" = dev ]; then _setting_default=on; else _setting_default=off; fi ;;
    fpscap) _setting_default=off ;;
    ncpu) _setting_default=8 ;;
    uiscale_size) _setting_default=1.75 ;;
    launchopts) ;;
    dxmt) _setting_default=fork ;;
    wine|macdrv) _setting_default=mine ;;
    fex) _setting_default=mine ;;
    metal) _setting_default=4 ;;
  esac
  printf -v "$1" %s "$_setting_default"
}
setting_default() { local v; setting_default_into v "$1"; printf '%s\n' "$v"; }
setting_valid() { # <key> <value>
  case "$1" in
    retina|vsync|metalfx|hud|warm|fastlocks|uiscale|uiscale_sans|uiscale_cinema|imports|rawmouse|updates|debug|steambg|quitsteam|jobwakes|eventpool|reshade|nativefs|blishhud)
      [ "$2" = on ] || [ "$2" = off ] ;;
    mousespeed) in_list "$2" "$MOUSE_SPEEDS" ;;
    fpscap) in_list "$2" "$FPS_CAPS" ;;
    ncpu) [ "$2" = all ] || { case "$2" in ''|*[!0-9]*) false ;; *) [ "$2" -ge 2 ] && [ "$2" -le "$CPU_MAX" ] ;; esac; } ;;
    uiscale_size) in_list "$2" "$UI_SCALES" ;;
    launcher) in_list "$2" "$LAUNCHER_SCALES" ;;
    # Gw2-64.exe's arguments: words of letters, digits and -_.:=,/+ only (nothing a shell or Wine
    # would take for something else)
    launchopts) case "$2" in *[!A-Za-z0-9\ _.:=,/+-]*) false ;; *) [ ${#2} -le 200 ] ;; esac ;;
    dxmt) [ "$2" = fork ] || [ "$2" = engine ] || { [ "$2" = mullion ] && mullion_bundled; } ;;
    wine|macdrv|fex) [ "$2" = mine ] || [ "$2" = engine ] ;;
    metal) [ "$2" = 3 ] || [ "$2" = 4 ] ;;
    *) false ;;
  esac
}
setting_into() { # <variable> <key>
  local _setting_value
  _setting_value=${SETTINGS_TEXT##*"$NL$2="}
  if [ "$_setting_value" != "$SETTINGS_TEXT" ] && ! in_list "$2" "$RESET_KEYS"; then
    _setting_value=${_setting_value%%"$NL"*}
    if setting_valid "$2" "$_setting_value"; then printf -v "$1" %s "$_setting_value"; return; fi
  fi
  setting_default_into "$1" "$2"
}
setting() { local v; setting_into v "$1"; printf '%s\n' "$v"; }
# setting_is <key> <value>: it has that value
setting_is() { local v; setting_into v "$1"; [ "$v" = "$2" ]; }
# setting_state <key>: ok, or off:<reason> for a setting this engine can't do yet (the one table of
# them; settings prints it, the window greys the row and shows the reason, set refuses the key)
setting_state_into() { # <variable> <key>
  local _setting_state=ok _setting_state_e _setting_state_l _setting_state_n
  case "$2" in
    mousespeed) setting_is rawmouse on || _setting_state="off:Needs Raw mouse-look, which is off." ;;
    # (an addon from before launcher= ignores it; with Retina off the launcher already shows at its
    # Windows size)
    launcher)
      if ! LC_ALL=C grep -aqF "$UI_LAUNCHER_MARK" "$COMP/ui-scale/version.dll" 2>/dev/null; then _setting_state="off:This build's interface addon can't set the launcher's size."
      elif ! setting_is retina on; then _setting_state="off:Needs Retina, which is off."
      fi ;;
    # (macOS shows no other program's window over a Space of the game's own)
    nativefs) ! setting_is blishhud on || _setting_state="off:Blish HUD can't show over the game in a Space of its own. Turn Blish HUD off first." ;;
  esac
  if [ "$_setting_state" != ok ]; then printf -v "$1" %s "$_setting_state"; return; fi
  case "$2" in
    metal|metalfx|warm|vsync)
      if setting_is dxmt mullion; then _setting_state="off:Needs my DXMT fork, and Mullion is chosen."
      elif ! setting_is dxmt fork; then _setting_state="off:Needs my DXMT fork, and the engine's own DXMT is chosen."
      fi ;;
    wine) lib_bundled wine || mmdevapi_bundled || _setting_state="off:This build of the app has no Wine build of mine." ;;
    macdrv) lib_bundled macdrv || _setting_state="off:This build of the app has no Mac driver of mine." ;;
    fex) fex_bundled || _setting_state="off:This build carries no FEX of mine." ;;
    *)
      fex_switch_row_into _setting_state_e "$2"
      if [ -n "$_setting_state_e" ]; then
        _setting_state=$(fex_switch_state "${_setting_state_e% *}" "${_setting_state_e##* }")
      else
        switch_entry_into _setting_state_e "$2"
        switch_lib_into _setting_state_l "$_setting_state_e"
        [ -z "$_setting_state_l" ] || lib_want_into _setting_state_n "$_setting_state_l"
        if [ -z "$_setting_state_l" ]; then :
        elif [ "$_setting_state_n" != mine ]; then
          if [ "$_setting_state_l" = macdrv ]; then _setting_state_n="my Mac driver"; else _setting_state_n="my Wine build"; fi
          if lib_bundled "$_setting_state_l"; then _setting_state="off:Needs $_setting_state_n, and the engine's own $LIB is chosen."
          else _setting_state="off:Needs $_setting_state_n, which this build of the app doesn't have."
          fi
        elif switch_in_file "$_setting_state_e"; then
          ! dev_sets "$_setting_state_e" || _setting_state="off:Set in dev-switches.conf (${_setting_state_e%%=*}). Take its line out there to use this row."
        else
          lib_commit_into _setting_state_n "$_setting_state_l"
          if [ "$_setting_state_l" = macdrv ]; then _setting_state="off:My Mac driver in this app (jdrly/wine ${_setting_state_n:0:11}) doesn't have this switch."
          else _setting_state="off:My Wine build in this app (jdrly/wine ${_setting_state_n:0:11}) doesn't have this switch."
          fi
        fi
      fi ;;
  esac
  printf -v "$1" %s "$_setting_state"
}
setting_state() { local v; setting_state_into v "$1"; printf '%s\n' "$v"; }
write_settings() { # [<key> <value>]: settings.conf with every key, one of them changed
  local k v d
  d=$DEV_VERSION
  [ -z "$DEV_ON" ] || d=$DEV_ROWS_VERSION
  [ "$CHANNEL" = dev ] || d=0
  for k in $SETTING_KEYS; do
    setting_into v "$k"
    if [ "$k" = "${1:-}" ]; then v=$2; fi
    echo "$k=$v"
  done | {
    echo "# $APP_NAME settings (change them in the app: $APP_NAME > Settings…)"
    echo "settings_version=$SETTINGS_VERSION"
    [ "$d" = 0 ] || echo "dev_version=$d"
    cat
  } | put "$SETTINGS" 644 || return $?
  read_settings
}

# move_settings: this app's settings.conf from 0.1.x's, through SETTINGS_FROM_01, at this version
# (settings_version: no reset of SETTINGS_RESETS applies to it); the keys left out read as this
# version's defaults, and write_settings (install_bottle) writes them all. MOVE_OLD: each key's
# value as 0.1.x ran with it, for move_changes. With both on in 0.1.x, Native fullscreen goes off, as
# set_blishhud does it.
move_settings() {
  local old="$OLD_APPDIR/settings.conf" k how def v lines=""
  MOVE_OLD=""
  while read -r k how def _; do
    [ -n "$k" ] || continue
    [ "$def" != - ] || def=""
    if grep -q "^$k=" "$old" 2>/dev/null; then v=$(sed -n "s/^$k=//p" "$old" | tail -1); else v=$def; fi
    MOVE_OLD="$MOVE_OLD$k=$v
"
    case "$how" in
      kept)
        if setting_valid "$k" "$v"; then lines="$lines$k=$v
"
        else log "settings from $OLD_LABEL: $k=$v isn't a value of this version; its default"
        fi ;;
      default|dropped) log "settings from $OLD_LABEL: $k=$v $how" ;;
    esac
  done <<EOF
$SETTINGS_FROM_01
EOF
  { echo "# $APP_NAME settings (change them in the app: $APP_NAME > Settings…)"
    echo "settings_version=$SETTINGS_VERSION"
    printf '%s' "$lines"
  } | put "$SETTINGS" 644 || return $?
  read_settings
  if setting_is blishhud on && setting_is nativefs on; then write_settings nativefs off; fi
}

# move_changes: MOVE_LOST, the move's sentence for each setting that doesn't run as 0.1.x ran it,
# in SETTINGS_FROM_01's order, with why: a dropped one 0.1.x had off its default, one at this
# version's default, a development build's switch (DEV_ROWS), a value this Mac or this version
# doesn't take. None in a dry run, which writes no settings to compare with.
move_changes() {
  local k how def label old new gone=""
  MOVE_LOST=""
  [ -z "$DRY" ] || return 0
  while read -r k how def label; do
    [ -n "$k" ] || continue
    [ "$def" != - ] || def=""
    old=$(printf '%s' "$MOVE_OLD" | sed -n "s/^$k=//p" | tail -1)
    case "$how" in
      dropped)
        [ "$old" != "$def" ] || continue
        if [ "$k" = gamemode ]; then gone="${gone:+$gone; }$label is always on here"
        else gone="${gone:+$gone; }$label isn't a setting on this engine"
        fi ;;
      *)
        new=$(setting "$k")
        [ "$new" != "$old" ] || continue
        if [ -n "$DEV_ON" ] && in_list "$k" "$DEV_ROW_KEYS"; then gone="${gone:+$gone; }$label is ${new:-none}, as a development build starts"
        elif [ "$how" = default ]; then gone="${gone:+$gone; }$label is ${new:-none}, this version's default"
        elif ! setting_valid "$k" "$old"; then gone="${gone:+$gone; }$label is ${new:-none}: ${old:-none} isn't a choice here"
        else gone="${gone:+$gone; }$label is ${new:-none}, not ${old:-none}"
        fi ;;
    esac
  done <<EOF
$SETTINGS_FROM_01
EOF
  [ -z "$gone" ] || MOVE_LOST="Changed from $OLD_LABEL: $gone."
}

# dxmt.conf: DXMT's options for the game (DXMT_CONFIG_FILE)
write_dxmt_conf() {
  local cap
  cap=$(setting fpscap)
  {
    echo "# DXMT options for Guild Wars 2, written by $APP_NAME from its settings (DXMT_CONFIG_FILE)."
    if [ "$cap" != off ]; then
      echo "# Frame cap: paced by Metal. While display sync paces the game (Vsync and the game's vsync on), only a cap below the refresh acts"
      echo "d3d11.preferredMaxFrameRate = $cap"
    fi
  } | put "$DXMT_CONF" 644
  write_mullion_conf
}
# mullion.conf: Mullion's options for the game (MULLION_CONFIG_FILE), only for a build and a setting
# that use it. The frame cap alone (docs/adr/0050)
write_mullion_conf() {
  local cap
  setting_is dxmt mullion || [ "$(dxmt_in_use)" = mullion ] || return 0
  if [ -d "$MULLION_CONF" ] || [ -L "$MULLION_CONF" ]; then
    die "$MULLION_CONF is a folder or a link, where $APP_NAME writes Mullion's options as a file. Move it away, then try again."
  fi
  cap=$(setting fpscap)
  {
    echo "# Mullion options for Guild Wars 2, written by $APP_NAME from its settings (MULLION_CONFIG_FILE)."
    [ "$cap" = off ] || echo "d3d11.preferredMaxFrameRate = $cap"
  } | put "$MULLION_CONF" 644
}

# The environment of the session's first process (play), from settings.conf; also what `env`
# prints. Steam passes it on to the game, so it is fixed while Steam runs. What only the game gets
# goes into its compatdb rules instead (rules_text), which each process reads when it starts.
# With my DXMT fork in the engine (dxmt_in_use), what it reads (jdrly/dxmt's docs/gw2/README.md):
#   DXMT_CACHE_DIR=$FORK_CACHE_BASE its caches under the app's own cache folder,
#                                   $CACHE/fork/dxmt/<exe>/ (#134), never the per-user one, 0.1.x's
#                                   or the engine's DXMT's
#   DXMT_DEPENDENCY_COMPRESSION=1   the checkpoint chain on Metal 4 (#133; in the mix)
#   DXMT_WARM=all                   warm=on: pipelines built ahead by recent use (#128)
#   DXMT_SUBSAMPLE_METALFX=1        metalfx=on: MetalFX for the Subsample pass (#56)
#   DXMT_STATS=1                    debug=on: the 2 s STATS lines (on by default in the fork; said
#                                   here so the session's record shows it)
# The engine's DXMT reads none of them, so they stay out while it runs. Mullion reads no DXMT_
# variable and gets none, only its own for its files, folders and log level (docs/adr/0050). Its
# shader cache here is Steam's; the rules give the game and CefHost.exe their own. With Debug logging and my
# winemac.so in the engine, WINEDEBUG also takes my Mac driver's channel macsurface for Gw2-64.exe
# (the launcher and the game; Wine's <process>:<channel> form): each window surface's flushes and
# skipped frames every 600 flushes, in wine.log, which the session report reads. With Native
# fullscreen on, with or without Debug logging, it takes my driver's channel nativefs for Gw2-64.exe
# too (its warn class): the driver's NATIVEFS: lines in wine.log, also for the session report. The
# engine's own winemac.so has no such channel and writes none.
game_env() {
  local n debug=-all dxmt level=info
  if [ "$(setting debug)" = on ]; then
    debug=err+all,fixme-all
    [ "$(lib_in_use macdrv)" != mine ] || debug="$debug,Gw2-64.exe:+macsurface"
  fi
  [ "$(setting nativefs)" != on ] || debug="$debug,Gw2-64.exe:warn+nativefs"
  dxmt_in_use_into dxmt
  E=(
    "USER=$(bottle_user)"
    "WINEPREFIX=$BOTTLE"
    "WINEDEBUG=$debug"
    "WINEDLLOVERRIDES=winemenubuilder.exe=d"
    "WINEMSYNC=1"
  )
  if [ "$dxmt" = mullion ]; then
    if setting_is debug on; then level=debug; fi
    E+=("MULLION_CONFIG_FILE=$MULLION_CONF" "MULLION_LOG_PATH=$LOGS" "MULLION_LOG_LEVEL=$level" "MULLION_DIAG_PATH=$LOGS"
      "MULLION_SHADER_CACHE_PATH=$MULLION_CACHE_ROOT/steam")
  else
    E+=("DXMT_CONFIG_FILE=$DXMT_CONF" "DXMT_LOG_PATH=$LOGS")
  fi
  E+=("WINE_COMPATDB_FILE=$RULES")
  wine_cpu_env
  if [ "$dxmt" = fork ]; then
    E+=("DXMT_CACHE_DIR=$FORK_CACHE_BASE" "DXMT_DEPENDENCY_COMPRESSION=1")
    [ "$(setting warm)" != on ] || E+=("DXMT_WARM=all")
    [ "$(setting metalfx)" != on ] || E+=("DXMT_SUBSAMPLE_METALFX=1")
  fi
  n=$(setting ncpu)
  [ "$n" = all ] || E+=("WINENCPU=$n")
  if [ "$dxmt" != mullion ] && [ "$(setting debug)" = on ]; then
    E+=("DXMT_LOG_LEVEL=debug")
    [ "$dxmt" != fork ] || E+=("DXMT_STATS=1")
  fi
  return 0
}

# cdb_value <text>: <text> as a value of a compatdb rule (the crate's wire.rs, encode_into): %, ;
# and every ASCII control character as %XX, everything else as it is
cdb_value_into() { # <variable> <value>
  local _cdb_value=$2 _cdb_value_out="" _cdb_value_c _cdb_value_i LC_ALL=C
  _cdb_value=${_cdb_value//%/%25}
  _cdb_value=${_cdb_value//;/%3B}
  case "$_cdb_value" in
    *[[:cntrl:]]*)
      for ((_cdb_value_i = 0; _cdb_value_i < ${#_cdb_value}; _cdb_value_i++)); do
        _cdb_value_c=${_cdb_value:_cdb_value_i:1}
        case "$_cdb_value_c" in [[:cntrl:]]) printf -v _cdb_value_c '%%%02X' "'$_cdb_value_c" ;; esac
        _cdb_value_out=$_cdb_value_out$_cdb_value_c
      done
      _cdb_value=$_cdb_value_out ;;
  esac
  printf -v "$1" %s "$_cdb_value"
}
cdb_value() { local v; cdb_value_into v "$1"; printf '%s' "$v"; }

# rules_text: the game's compatdb rules, one line each, in the canonical text of Mach9's compatdb
# 0.8.1 (Table's Display: the fields in the order of Key::ALL, words in lowercase), which CI's
# compatdb check reads back byte for byte. The engine's built-in rules already give every process
# DXMT, DPI awareness, raw mouse from GameController and FEX's reduced x87 precision. Gw2-64.exe:
#   gcmouse=false      rawmouse=off: the game's raw input is the pointer's movement, as Wine does
#                      it, not GameController's counts
#   metal_hud=true     the Metal HUD (Settings › Graphics), in the game only
#   dll_overrides      native first, for an addon in the game folder: d3d11 and dxgi while one is
#                      there (arcdps, a ReShade, Nexus), d3dcompiler_47 while a ReShade is
#                      (Microsoft's compiler next to Gw2-64.exe: ReShade loads it by name, and
#                      Wine's own can't compile ReShade's effects), version while the larger
#                      interface is on, or the interface addon is there for its import bodies
#                      or the launcher's size alone (addon_want). With no such file Wine loads
#                      its own (n,b).
#   env                DXMT's shader cache in the app's cache folder (dxmt_cache: my fork's, or
#                      the engine's DXMT's own), with my fork in place the Metal it draws with
#                      (DXMT_METAL4=0 for Metal 3, =1 for Metal 4: the Metal row; the engine's
#                      DXMT doesn't read it) and at Metal 4 its present (metal_present) with the
#                      present's fences (DXMT_MTL4_PRESENT_FENCES=1, while the tree names them,
#                      jdrly/dxmt#358, docs/adr/0028) and all-stage render fences
#                      (DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1, while the tree names them,
#                      jdrly/dxmt#384, jdrly/dxmt ADR 0025, docs/adr/0039), with Vsync
#                      off DXMT_DISPLAY_SYNC=0 (my fork's display sync is on without it), and
#                      DXMT_DEFAULTS while the tree names each, then the switches of my ntdll.so
#                      and my Mac driver (heat_entries), then FEX's (fex_entries), then the addon's import
#                      bodies and their switches (addon_imports), then, in a development build, the lines of
#                      dev-switches.conf (dev_entries) and the Metal 4 bisect's step
#                      (bisect_lines) with its Play's mark (bisect_mark). Right after the cache,
#                      the icon my Mac driver gives the game in the Dock and Cmd+Tab (app_icon),
#                      then its name and bundle (app_identity). With Mullion in place its own
#                      cache instead of every DXMT_ entry (docs/adr/0050)
# CefHost.exe, which the game starts for its launcher and the Trading Post, inherits the game's
# variables: the rule takes the cache path and the switches away from it again (an empty value
# unsets a variable), and the HUD while it is on; Mullion's cache path becomes one of CefHost.exe's
# own, since after an empty one Mullion's cache is in the per-user cache folder. Every process gets emulate_modeset=false: Mach9
# 0.8.1's built-in rules turn it on for all of them, and a rule wins over the registry's
# EmulateModeset=N (apply_registry, docs/adr/0008). It is exe=* because the session's display modes
# are the ones its desktop, explorer.exe, lists, so a rule for the game alone would leave it modes
# the display doesn't have. rundll32.exe gets the game's d3d11 and dxgi
# order while an addon is there, arcdps also at ReShade's chain path (ARC_CHAIN). arcdps does part
# of its work in rundll32 with its own DLL: its crash window, with the entry point
# c_exceptionerrormsg, and very likely its update (c_closeandupdate). In Wine's default order
# rundll32 loads Wine's own d3d11 in place of that file, since arcdps's version block names no
# company (version_heuristics in Wine's loadorder.c), and that d3d11 has no such entry point (#155,
# #209). A line of compatdb.local comes after the rules (write_rules), so its DXMT_METAL4 wins
# over the row's.
rules_text() {
  preload_rules
  local game="exe=Gw2-64.exe" cef="exe=CefHost.exe" rundll="" entries="" removed="" e metal="" present="" fences="" rfence="" sync="" dnames="" dxdef="" dxmt="" v
  setting_is rawmouse on || game="$game;gcmouse=false"
  if setting_is hud on; then game="$game;metal_hud=true" cef="$cef;metal_hud=false"; fi
  arcdps_state
  reshade_state
  case "$ARC $RSH" in
    on\ *|foreign\ *|*\ on|*\ foreign)
      game="$game;dll_overrides=d3d11,dxgi=n,b" rundll="exe=rundll32.exe;dll_overrides=d3d11,dxgi=n,b" ;;
  esac
  case "$RSH" in on|foreign) game="$game;dll_overrides=d3dcompiler_47=n,b" ;; esac
  # (the import bodies alone never put another program's version.dll first: uiscale_state foreign)
  case "$(addon_want)" in
    full) game="$game;dll_overrides=version=n,b" ;;
    imports|launcher) [ "$(uiscale_state)" = foreign ] || game="$game;dll_overrides=version=n,b" ;;
  esac
  dxmt_in_use_into dxmt
  if [ "$dxmt" = fork ]; then
    if setting_is metal 4; then metal=DXMT_METAL4=1; else metal=DXMT_METAL4=0; fi
    present=$(metal_present)
    case "$present" in "in "*) present=${present#in } ;; *) present="" ;; esac
    dnames=$_DXMT_NAMES
    if [ -n "$present" ]; then
      case "$NL$dnames$NL" in *"${NL}DXMT_MTL4_PRESENT_FENCES$NL"*) fences=DXMT_MTL4_PRESENT_FENCES=1 ;; esac
    fi
    if [ "$metal" = DXMT_METAL4=1 ]; then
      case "$NL$dnames$NL" in *"${NL}DXMT_MTL4_RENDER_FENCE_ALL_STAGES$NL"*) rfence=DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 ;; esac
    fi
    setting_is vsync on || sync=DXMT_DISPLAY_SYNC=0
    for e in $DXMT_DEFAULTS; do
      case "$NL$dnames$NL" in *"$NL${e%%=*}$NL"*) dxdef="$dxdef$NL$e" ;; esac
    done
  fi
  while IFS= read -r e; do
    if [ -n "$e" ]; then entries="$entries;env=$e" removed="$removed;env=${e%%=*}="; fi
  done < <(
    app_icon
    app_identity
    printf '%s\n' "$metal" "$present" "$fences" "$rfence" "$sync" "$dxdef"
    cat <(heat_entries) <(fex_entries) <(addon_imports) <(dev_entries) \
      <(bisect_lines | sed -n 's/^in //p') <(bisect_mark) <(sampler_fex)
  )
  if [ "$dxmt" = mullion ]; then
    cdb_value_into v "$MULLION_CACHE"
    echo "$game;env=MULLION_SHADER_CACHE_PATH=$v$entries"
    cdb_value_into v "$MULLION_CACHE_ROOT/CefHost.exe"
    echo "$cef;env=MULLION_SHADER_CACHE_PATH=$v$removed"
  else
    if [ "$dxmt" = engine ]; then v=$DXMT_CACHE; else v=$DXMT_CACHE_FORK; fi
    cdb_value_into v "$v"
    echo "$game;env=DXMT_SHADER_CACHE_PATH=$v$entries"
    echo "$cef;env=DXMT_SHADER_CACHE_PATH=$removed"
  fi
  echo "exe=*;emulate_modeset=false"
  [ -z "$rundll" ] || echo "$rundll"
}
# app_icon: WINE_MAC_APP_ICON for the game's rule (docs/adr/0044): "bundle" while the loader in place
# is mine and has an icon, so the Dock and Cmd+Tab keep the bundle's; else the path of this app's
# AppIcon.icns (Mach9's loader, or one of mine from before it had an icon); nothing without either.
# Without it the driver draws the game's Windows icon, which fills the whole square and looks too
# large next to macOS's own. In the rule and not in the environment, so Steam keeps its own icon. A
# winemac.so that doesn't know the variable ignores it.
app_icon() {
  local r="$LOADER_APP/Contents/Resources"
  if { [ -f "$r/Assets.car" ] || [ -f "$r/AppIcon.icns" ]; } && [ "$(loader_id "$LOADER_APP")" = "$LOADER_ID" ]; then
    echo WINE_MAC_APP_ICON=bundle
  elif [ -f "$RES/AppIcon.icns" ]; then
    cdb_value_into r "$RES/AppIcon.icns"
    echo "WINE_MAC_APP_ICON=$r"
  fi
}
# app_identity: who the game is to macOS, for my Mac driver (docs/adr/0045): WINE_MAC_APP_NAME always,
# and while IDENTITY_APP is there with its Info.plist and an icon, its path and its bundle id. The
# driver gives them to LaunchServices before the game comes to the foreground; without them the Dock
# says "wine". In the rule, as app_icon's, so Steam stays Steam.
app_identity() {
  local v
  cdb_value_into v "$IDENTITY_NAME"
  echo "WINE_MAC_APP_NAME=$v"
  if [ -f "$IDENTITY_APP/Contents/Info.plist" ] &&
    { [ -s "$IDENTITY_APP/Contents/Resources/Assets.car" ] || [ -s "$IDENTITY_APP/Contents/Resources/AppIcon.icns" ]; }; then
    cdb_value_into v "$IDENTITY_APP"
    echo "WINE_MAC_APP_BUNDLE=$v"
    echo "WINE_MAC_APP_BUNDLE_ID=$IDENTITY_ID"
  fi
}
# metal_present: my fork's present on Metal 4 for the game's rule, "in DXMT_MTL4_PRESENT=mtl3", or
# "out DXMT_MTL4_PRESENT=mtl3 (<why>)". On Metal 4 a moving cursor makes macOS hand a present's
# drawable back a refresh late, whatever the order of Metal 4's own present (jdrly/dxmt#223).
# Through a Metal 3 command buffer (jdrly/dxmt#227) it is flat, and Metal 4 with it ran about 58 fps
# median in my Lion's Arch laps, against 50.5 on Metal 3. It goes in with the Metal row at Metal 4,
# in release and development builds alike, while my fork's tree in the engine names the switch
# (dxmt_names, as for the DXMT lines of dev-switches.conf). A line of dev-switches.conf with the same
# variable comes later in the rule and wins.
metal_present() {
  local e=DXMT_MTL4_PRESENT=mtl3 why="" dxmt
  dxmt_in_use_into dxmt
  if [ "$dxmt" != fork ]; then why="$(dev_piece_label dxmt) isn't in the engine"
  elif ! setting_is metal 4; then why="the Metal row is at Metal 3"
  else
    case "$NL$_DXMT_NAMES$NL" in *"${NL}DXMT_MTL4_PRESENT$NL"*) ;; *) why="$(dev_piece_label dxmt) doesn't have it" ;; esac
  fi
  if [ -z "$why" ]; then echo "in $e"; else echo "out $e ($why)"; fi
}

# The switches of my DXMT fork that the game's rule has in every build while the fork's tree in the
# engine names them (dxmt_names, as for a development build's DXMT lines), once lines of
# dev-switches.conf, on in every dev build since 0.2.0 and played on 0.2.2-dev.8 (#418,
# docs/adr/0031): with Shader warming, two speculative jobs while Metal's cache is cold
# (jdrly/dxmt#159), SetShaderResources skipping a slot that already holds the view (jdrly/dxmt#147),
# the compile service's declared policy (jdrly/dxmt#73), the rename queues' trim every 2 s
# (jdrly/dxmt#265), a present without a drawable skipped (jdrly/dxmt#324), the teardown's drain
# waiting for split-off command buffers (jdrly/dxmt#316: it acts on Metal 3 only and stays in at
# Metal 4, where it does nothing, as its line did), and the refresh rate read again and the frame
# limiter's sleeps on QueryPerformanceCounter (jdrly/dxmt#314). The engine's DXMT gets none.
DXMT_DEFAULTS="DXMT_WARM_JOBS=2 DXMT_SKIP_SAME_SRV=1 DXMT_COMPILE_DEMAND=1 DXMT_RENAME_TRIM=600 DXMT_PRESENT_SKIP_NIL=1 DXMT_DRAIN_SPLITS=1 DXMT_REFRESH_REQUERY=1 DXMT_STEADY_SLEEP=1"
# (the sandbox's checks of the rules' pinned texts set it empty: a build's DXMT tree names them or not)
[ -z "$ROOT" ] || DXMT_DEFAULTS="${GW2_ON_MAC_DXMT_DEFAULTS-$DXMT_DEFAULTS}"

# The game's switches in my Wine builds (jdrly/wine; they act on them in Gw2-64.exe only, which is
# the launcher too), one row per setting: "<setting> <entry>". The entry goes into the game's rule
# while the setting isn't off and the file that reads it is mine (heat_entries): WINE_HEAT_* my
# ntdll.so (wine), WINE_MACDRV_* my Mac driver (macdrv; switch_lib). The entry
# also needs that file to have the switch (switch_in_file). An entry ending in = takes the
# setting's value, and stays out at the setting's default. A row whose setting is - has none: its
# entry is always in. A new switch is a new row.
#   -               WINE_HEAT_APFLG=1 (#463, docs/adr/0039): my ntdll.so keeps Apple hardware AF
#                   (NZCV bit 27) in saved and restored ARM64 flags across signals, exceptions, APCs
#                   and thread context switches. Only for an ntdll.so whose switches: line names it
#                   (no line is no)
#   -               launcher frames: my winemac.so hands Cocoa a copy of each frame of a window it
#                   draws with GDI, such as the launcher's, and skips a frame equal to the last
#                   (#57). Its row left Settings in #446 (docs/adr/0035): the game draws through
#                   Metal, so only the launcher's frames change, and every dev build ran with it
#   mousespeed      my winemac.so multiplies GameController's mouse counts by the factor before
#                   the game gets them; only while Raw mouse-look is on, as with it off the game
#                   doesn't get those counts
#   fex            the FEX my ntdll.so's sampler may read (#111): while my FEX is in place, its
#                   libarm64ecfex.dll's build id, age and SizeOfImage from its VERSION
#                   (fex_prof_id). A build id can't tell that a FEX is mine; the app installed it.
#                   Only for an ntdll.so whose switches: line names it (no line is no)
# No row for WINE_HEAT_MSYNC_UNREG: since #104 my ntdll.so unregisters without a switch. An older
# one that still reads it runs with the unregister off, as the engine's own does (#105).
HEAT_SWITCHES="
jobwakes WINE_HEAT_WAKE=one,skip
eventpool WINE_HEAT_EVPOOL=1
fastlocks WINE_HEAT_SPIN=lock=20:game,event=30:game
fex WINE_HEAT_PROF_FEX=
- WINE_HEAT_APFLG=1
- WINE_MACDRV_SURFACE=copy,skip
mousespeed WINE_MACDRV_MOUSE_SCALE=
"
# switch_entry_into: its row's entry, or nothing; switch_lib_into: the unix_lib key whose
# file reads it, or nothing for no entry
switch_entry_into() { # <variable> <setting>
  local _switch_entry=${HEAT_SWITCHES#*"$NL$2 "}
  if [ "$_switch_entry" = "$HEAT_SWITCHES" ]; then _switch_entry=""; fi
  printf -v "$1" %s "${_switch_entry%%"$NL"*}"
}
switch_lib_into() { # <variable> <entry>
  case "$2" in
    '') printf -v "$1" %s "" ;;
    WINE_MACDRV_*) printf -v "$1" %s macdrv ;;
    *) printf -v "$1" %s wine ;;
  esac
}
# switch_in_file <entry>: the file of mine in this app that reads the entry (switch_lib: my ntdll.so
# or my winemac.so) reads its variable. Its VERSION names the commit, not the switches, and a
# commit can't tell which of them it has. So the answer comes from a line "switches: <variable> …"
# (every switch variable the file reads) when VERSION has one, and is yes when it hasn't.
# switch_named <entry>: the same, but no without the line (a development build's lines,
# dev_lines, need the record to name them)
switch_in_file() {
  case "$1" in
    WINE_MACDRV_*) [ -n "$MACDRV_SWITCHES" ] || grep -q ^switches: "$COMP/macdrv/VERSION" 2>/dev/null || return 0 ;;
    *) [ -n "$WINE_SWITCHES" ] || grep -q ^switches: "$COMP/ntdll/VERSION" 2>/dev/null || return 0 ;;
  esac
  switch_named "$1"
}
switch_named() {
  case "$1" in
    WINE_MACDRV_*) in_list "${1%%=*}" "$MACDRV_SWITCHES" ;;
    *) in_list "${1%%=*}" "$WINE_SWITCHES" ;;
  esac
}
# wine_apflg_active: my ntdll.so is in the engine and its VERSION's switches: line names
# WINE_HEAT_APFLG, so the game's rule emits WINE_HEAT_APFLG=1 (heat_entries)
wine_apflg_active() { local lib; lib_in_use_into lib wine; [ "$lib" = mine ] && switch_named WINE_HEAT_APFLG; }
# heat_entries: the entries for the game's rule, one a line and already through cdb_value (a
# newline in the logs folder's path can't split one): the switches that are on and whose file is
# mine and, with Debug logging and my ntdll.so, its counters (WINE_HEAT_COUNT), which it writes to
# the logs folder as heat-<pid>.log every 5 s, and, with my FEX in place too, FEX's counters
# (FEX_PROFILESTATS=1: FEX keeps them per thread, my ntdll.so reads them; each costs FEX a timer
# read around every compile and locked lookup). FEX_PROFILESTATS needs my FEX's VERSION to name
# profilestats-slots on its fixes: line: the engine's own FEX has slots for 35 threads on macOS,
# and its 37th thread faults (#344). None of a file while the engine's own is in place. With
# Debug logging, whichever ntdll.so, FEX_SILENTLOG=0 too: FEX's messages go to wine.log, where the
# session report looks for "FEX: Using hardware TSO".
heat_entries() {
  local k e v l wine macdrv fex
  lib_in_use_into wine wine
  lib_in_use_into macdrv macdrv
  fex_in_use_into fex
  while read -r k e; do
    [ -n "$k" ] || continue
    if [ "$k" = - ]; then v=on; else setting_into v "$k"; [ "$v" != off ] || continue; fi
    if [ "$k" = fex ]; then
      [ "$fex" = mine ] && v=$(fex_prof_id) && [ -n "$v" ] || continue
      grep -q '^switches:' "$COMP/ntdll/VERSION" 2>/dev/null || continue
      e=$e$v
    else
      case "$e" in *=) setting_default_into l "$k"; [ "$v" != "$l" ] || continue; e=$e$v ;; esac
    fi
    [ "$k" != mousespeed ] || setting_is rawmouse on || continue
    switch_lib_into l "$e"
    if [ "$l" = macdrv ]; then [ "$macdrv" = mine ] || continue; else [ "$wine" = mine ] || continue; fi
    if [ "$e" = WINE_HEAT_APFLG=1 ]; then switch_named "$e" || continue; else switch_in_file "$e" || continue; fi
    cdb_value_into e "$e"
    echo "$e"
  done <<<"$HEAT_SWITCHES"
  setting_is debug on || return 0
  if [ "$wine" = mine ]; then
    echo WINE_HEAT_COUNT=1; cdb_value_into v "$LOGS"; echo "WINE_HEAT_LOG=$v"
    if [ "$fex" = mine ] && fex_fixed profilestats-slots; then echo FEX_PROFILESTATS=1; fi
  fi
  echo FEX_SILENTLOG=0
}
# FEX's switches, one row per setting: "<setting> <entry> <needs>", built like HEAT_SWITCHES (an
# entry ending in = takes the setting's value and stays out at its default). <needs> is fork for
# an option only my FEX has (jdrly/FEX), any for one the engine's FEX has too. The entry goes into
# the game's rule while the setting isn't off and, for fork, my FEX is in place (fex_in_use) and
# its VERSION's "switches:" line names the variable: that line lists every FEX_* option my commits
# add, so a build without the option leaves it out. Empty until a switch of mine has a row.
FEX_SWITCHES="
"
[ -z "$ROOT" ] || FEX_SWITCHES="${GW2_ON_MAC_FEX_SWITCHES:-$FEX_SWITCHES}"
# The switches of my FEX that the game's rule has in every build while my FEX is in place and its
# VERSION names them (fex_entries), each once a line of dev-switches.conf:
# FEX_INITIALCODEBUFFERMB=128 (#112, docs/adr/0028), the first code buffer at 128 MB instead of 16,
# so GW2 doesn't throw its translations away twice in its first minutes; the eight of #415
# (docs/adr/0030): a guest address above 4 GB as one ldr of a literal (#391), FPCR read at an exit
# only while AFP is in use (#392), a compare with zero and its jz or jnz as one cbz or cbnz (#395),
# no suspend poll where a call in the same unit returns (#389: if the game hangs in SuspendThread,
# this is the first to turn off, with FEX_SKIPRETURNSITESUSPENDCHECK=0 in compatdb.local), the
# arithmetic flags dead across a call and a return in Gw2-64.exe's .text (#390), a thread's lookup
# cache out of FEX's emulated overcommit before it's freed (#406), the suspend doorbell read from
# the CPU state frame (#407), and hot calls compiled into their caller's unit (#408); the four
# of #418 (docs/adr/0031): hardware memory ordering kept through Wine's system calls (#113), FEX's
# own fixed L1 lookup cache instead of the dynamic one (#47: an option of upstream's, so my FEX's
# record doesn't name it and only my FEX in place counts; it hung once at process start on the
# runner, #132, so if the game doesn't start, FEX_DYNAMICL1CACHE=1 in compatdb.local is the first
# thing to try), no AVX, AVX2, BMI, FMA or F16C for the game (#118: if the game crashes,
# FEX_HOSTFEATURES=enableavx in compatdb.local; joined with enableapflg from #397 whenever
# WINE_HEAT_APFLG=1 is active too, rule_hostfeatures), and a return's L1 lookup out of line (#343);
# and the six of #479 (docs/adr/0039): rep movsb trailing-byte ladder (#393), single-bit test/bt/btc
# jump fold (#454), intra-block copy propagation and shufps broadcast (#455), return-address pop
# elision on single-site safe read-only inlined leaf calls (#456), armed-once indirect call/jump
# cache (#394), and polling-free suspend via SIGUSR1 out-of-line step (#410: if the game hangs in
# SuspendThread, FEX_SUSPENDWITHOUTPOLL=0 in compatdb.local).
FEX_DEFAULTS="FEX_INITIALCODEBUFFERMB=128 FEX_HARDWARETSOSYSCALLS=keep FEX_DYNAMICL1CACHE=0 FEX_HOSTFEATURES=disableavx FEX_RETURNLOOKUPOUTOFLINE=1 FEX_GUESTADDRESSLITERALS=1 FEX_EXITFPCRCHECK=afp FEX_FOLDBRANCHPASTMARKERS=1 FEX_SKIPRETURNSITESUSPENDCHECK=1 FEX_ABIFLAGS=both FEX_LOOKUPCACHEUNMARKFIRST=1 FEX_EXITDOORBELLFROMFRAME=1 FEX_INLINECALLS=256 FEX_MEMCPYTAIL=1 FEX_BITTESTFOLD=1 FEX_COPYPROP=1 FEX_INLINERETELIDE=1 FEX_INDIRECTCALLCACHE=1 FEX_SUSPENDWITHOUTPOLL=1"
# fex_switch_row_into: its row's entry and needs, or nothing
fex_switch_row_into() { # <variable> <setting>
  local _fex_switch_row="" _fex_switch_row_k _fex_switch_row_e _fex_switch_row_n
  case "$FEX_SWITCHES" in
    *"$2"*)
      while read -r _fex_switch_row_k _fex_switch_row_e _fex_switch_row_n _; do
        if [ "$_fex_switch_row_k" = "$2" ]; then _fex_switch_row="$_fex_switch_row_e $_fex_switch_row_n"; break; fi
      done <<<"$FEX_SWITCHES" ;;
  esac
  printf -v "$1" %s "$_fex_switch_row"
}
# fex_in_version <entry>: my FEX's VERSION names the entry's variable on its switches: line. A
# word there can carry a value, such as FEX_HOSTFEATURES=disableavx (jdrly/FEX#12) or
# FEX_HOSTFEATURES=enableapflg (#397: upstream's variable, values only mine honours). With no =
# (e.g. FEX_HOSTFEATURES for hf_local_out), any word for that variable matches. For
# FEX_HOSTFEATURES=<comma list>, VERSION must name FEX_HOSTFEATURES, and every item whose feature
# stem (stripping enable/disable) is a fork-gated FEX_HOSTFEATURES switch (in FEX_DEFAULTS,
# enableapflg, or DEV_SWITCHES) must have a matching FEX_HOSTFEATURES=<enable|disable><stem> word
# on switches:.
fex_in_version() {
  local k val
  k=${1%%=*}
  in_list "$k" "$FEX_KEYS" || return 1
  if [ "$k" != FEX_HOSTFEATURES ] || [ "$1" = "$k" ]; then return 0; fi
  val=${1#*=}
  FEX_HF_VAL="$val" FEX_HF_SW="$FEX_NAMES" FEX_HF_GATED="$FEX_GATED" awk '
    BEGIN {
      n = split(ENVIRON["FEX_HF_GATED"], g, /[ \t]+/)
      for (i = 1; i <= n; i++) if (g[i] != "") need[g[i]] = 1
      n = split(ENVIRON["FEX_HF_SW"], s, /[ \t]+/)
      for (i = 1; i <= n; i++) {
        if (index(s[i], "FEX_HOSTFEATURES=") == 1) {
          m = split(substr(s[i], 18), p, ",")
          for (j = 1; j <= m; j++) {
            v = p[j]; sub(/^(enable|disable)/, "", v)
            if (v != "") have[v] = 1
          }
        }
      }
      n = split(ENVIRON["FEX_HF_VAL"], a, ",")
      for (i = 1; i <= n; i++) {
        if (a[i] == "") continue
        st = a[i]; sub(/^(enable|disable)/, "", st)
        if ((st in need) && !(st in have)) exit 1
      }
      exit 0
    }'
}
# fex_switch_state <entry> <needs>: setting_state for a row of FEX_SWITCHES
fex_switch_state() {
  if [ "$2" != fork ]; then echo ok
  elif ! fex_bundled; then echo "off:Needs my FEX, which this build of the app doesn't have."
  elif ! setting_is fex mine; then echo "off:Needs my FEX, and the engine's own is chosen."
  elif fex_in_version "$1"; then echo ok
  else echo "off:My FEX in this app (jdrly/FEX $(fex_commit | cut -c1-11)) doesn't have this switch."
  fi
}
# rule_hostfeatures: the value of the game rule's own FEX_HOSTFEATURES entry (without the key),
# or nothing when my FEX isn't in place or its VERSION names neither feature. enableapflg (#397)
# joins after disableavx only while WINE_HEAT_APFLG=1 is active in the rule too (wine_apflg_active),
# so FEX never enables Apple hardware PF/AF without Wine preserving AF across signals and thread
# context switches.
rule_hostfeatures() {
  local hf="" fex
  fex_in_use_into fex
  [ "$fex" = mine ] || return 0
  if fex_in_version FEX_HOSTFEATURES=disableavx; then hf=disableavx; fi
  if fex_in_version FEX_HOSTFEATURES=enableapflg && wine_apflg_active; then
    hf=$(hf_join ${hf:+"$hf"} enableapflg)
  fi
  [ -z "$hf" ] || echo "$hf"
}
dev_hostfeatures() {
  local v extra
  extra=$(
    sed -n 's/^FEX_HOSTFEATURES=//p' "$DEV_FILE" | while IFS= read -r v; do
      if fex_in_version "FEX_HOSTFEATURES=$v"; then echo "$v"; fi
    done
  )
  hf_join "$1" "$extra"
}

wine_cpu_env() {
  local hf override
  [ "$(lib_in_use wine)" = mine ] && switch_named WINE_HEAT_NO_AVX || return 0
  hf=$(rule_hostfeatures)
  case ",$hf," in *,disableavx,*) ;; *) return 0 ;; esac
  override=$(local_hostfeatures)
  if [ -n "$override" ]; then
    hf=${override#*=}
  elif [ -n "$DEV_ON" ] && [ -f "$DEV_FILE" ]; then
    hf=$(dev_hostfeatures "$hf")
  fi
  case ",$hf," in
    *,enableavx,*) ;;
    *,disableavx,*) E+=(WINE_HEAT_NO_AVX=1) ;;
  esac
}

# fex_entries: the entries of FEX_SWITCHES for the game's rule, one a line, through cdb_value, then
# FEX_DEFAULTS, each while my FEX is in place and its record names the switch (FEX_DYNAMICL1CACHE,
# upstream's option, while my FEX is in place; FEX_HOSTFEATURES via rule_hostfeatures). They have no
# setting, and the engine's own FEX gets none. A compatdb.local rule for the game that sets
# FEX_HOSTFEATURES comes later and replaces the rule's (hf_local_out says what to write there for
# both). FEX_INLINECALLS=256 also needs a call-site list for the installed game build, shipped or
# found by the app's patterns (callsite_list), which FEX_INLINECALLSITES names right after it
# (inline_sites), and the record to name that one too: without a list FEX would inline every call
# that qualifies, so neither goes in. Steam may update the game after Play wrote the rule, and that
# session reads the last build's list: it picks other call sites or none, and FEX checks each
# callee whatever the list says.
fex_entries() {
  local k e n v fex sites hf
  fex_in_use_into fex
  while read -r k e n; do
    [ -n "$k" ] || continue
    setting_into v "$k"
    [ "$v" != off ] || continue
    case "$e" in *=) setting_default_into hf "$k"; [ "$v" != "$hf" ] || continue; e=$e$v ;; esac
    [ "$n" != fork ] || { [ "$fex" = mine ] && fex_in_version "$e"; } || continue
    cdb_value_into e "$e"
    echo "$e"
  done <<<"$FEX_SWITCHES"
  [ "$fex" = mine ] || return 0
  for e in $FEX_DEFAULTS; do
    if [ "${e%%=*}" = FEX_HOSTFEATURES ]; then
      hf=$(rule_hostfeatures)
      [ -z "$hf" ] || echo "FEX_HOSTFEATURES=$hf"
      continue
    fi
    [ "${e%%=*}" = FEX_DYNAMICL1CACHE ] || fex_in_version "$e" || continue
    if [ "${e%%=*}" = FEX_INLINECALLS ]; then
      fex_in_version FEX_INLINECALLSITES || continue
      sites=$(inline_sites)
      [ -n "$sites" ] || continue
      cdb_value_into sites "FEX_INLINECALLSITES=$sites"
      echo "$e"; echo "$sites"
    else echo "$e"
    fi
  done
}
# hf_local_out: while the rule has its own FEX_HOSTFEATURES (rule_hostfeatures) and a compatdb.local
# rule for the game sets it, which replaces it, a sentence that says so and names the value to write
# there for both, as a development build's lines do (dev_lines); else nothing
hf_local_out() {
  local own lhf
  own=$(rule_hostfeatures)
  [ -n "$own" ] && lhf=$(local_hostfeatures) && [ -n "$lhf" ] || return 0
  echo "compatdb.local's rule for Gw2-64.exe sets $lhf, which replaces the rule's FEX_HOSTFEATURES=$own. For both, write FEX_HOSTFEATURES=$(hf_join "$own" "${lhf#*=}") there"
}

# --- dev-switches.conf: a development build's switches (DEV_ON)
#
# The forks merge each new behaviour with its switch off. A development build turns every one of
# them on: the rows of DEV_ROWS once, and the rest from dev-switches.conf in the app's folder, one
# NAME=value a line, which I take lines out of when something breaks. A line I comment out (#) or
# delete is off. The game's rule gets every line left, after the rows' entries (dev_entries), and
# CefHost.exe has them unset as it has the others. A line of the table below goes in only while
# the file of mine that reads it is in place and has the switch:
#   wine    my ntdll.so, its VERSION's switches: line (switch_named; a VERSION without the line
#           names none)
#   macdrv  my winemac.so, the same
#   fex     my FEX, its VERSION's switches: line (fex_in_version). A FEX_HOSTFEATURES line of mine
#           counts as one too (dev_lines)
#   fexany  FEX's own option, which the engine's FEX has too: always. Since version 24 no row is
#           one
#   dxmt    my DXMT fork. Its build carries no record of its switches: the app looks for the
#           variable's name in the DLLs of the fork's tree in the engine (dxmt_names), where each
#           switch it reads is a string. That tree can be an earlier build of mine while Steam
#           still runs with it, so it's the one read, not this app's.
#   addon   the interface addon (addon/ui-scale), which reads the variable in the game's process:
#           while its version.dll is in the game folder (UI_MARK, whether for the larger interface,
#           the import bodies alone or the launcher's size) and names the variable as a string, as
#           for my DXMT fork. Version 33's GW2_UI_SCALE_QUEUE_LOCKFREE is the only row, in place of
#           version 32's GW2_UI_SCALE_QUEUE_PROBE
# A line that isn't in the table (one I added) goes in as it is. What stays out is said once in the
# log at each start (launch), and status and the session report list what went in.
#
# The table, one switch a row: "<version> <piece> <issue> <played|unplayed> <NAME=value> <what it
# does>". dev_update writes the file at install and when the table's version is newer than the
# file's (its line version=): each row newer than the file whose variable the file doesn't name,
# not even commented out, is added at the end, on. Nothing else in the file changes. A switch goes
# in at the value that turns its new behaviour on. Not in it: diagnostics (Debug logging has
# them), anything that can cap the frame rate below 60 (the lower thread
# priorities DXMT_THREAD_PRIORITY, DXMT_COMPILE_PRIORITY and DXMT_RENDER_THREAD_PRIORITY, which
# are tuning values, and lower priorities cost frames in crowds on 0.1.x; DXMT_BG_POLICY=occlusion,
# which throttles the game whenever another window covers it), a value only I can choose (the
# mouse speed, DXMT_CHUNKS), a switch that brings back upstream's behaviour (DXMT_DEPTH_PFV,
# DXMT_STENCIL_PFV), and the rows' own variables. A row whose variable a line of the file sets is
# greyed while the line is there (dev_sets): the file's entry comes later in the rule and wins. A fork's issues are
# jdrly/<fork>#n, the app's #n. Unplayed: no session of the game has run with it. DXMT_DRAIN_SPLITS
# acts on Metal 3 only and stays in at Metal 4, where it does nothing, as its row did before version
# 24; DXMT_MTL4_RENDER_FENCE_ALL_STAGES (version 28) is gated to Metal 4 and stays out at Metal 3.
# DXMT_MTL4_PRESENT=mtl3 left the table at
# version 4: the game's rule has it at Metal 4 in every build (metal_present). DXMT_MTL4_PRESENT_FENCES=1
# and FEX_INITIALCODEBUFFERMB=128 left it at version 16: the rule has them in every build too
# (rules_text, fex_entries), as it has the nine lines that left at version 23 (fex_entries,
# addon_imports), the twelve that left at version 24 (fex_entries, rules_text), and the eleven that
# left at version 29 (rules_text, heat_entries, fex_entries, addon_imports).
# DXMT_MTL4_LAYER_SET
# (jdrly/dxmt#226), a diagnostic for the same stutter, stays out: I turn it on by hand, so a change
# in play has one cause. My ntdll.so's other changes
# have no line: #99's counts act only with WINE_HEAT_COUNT=1, which Debug logging sets; the app sets
# WINE_HEAT_PROF_FEX itself (#111); #101 and #104 have no switch. FEX_ENTRYHEADERLOOKUP (#162) is on
# in my FEX by default, and off while the rule can start my ntdll.so's sampler (sampler_fex); a line
# of the file that turns it on stays out then.
# FEX_HOSTFEATURES (#118, #397) is a comma list that FEX ORs into one mask, and in a compatdb rule a
# later entry for a variable replaces the earlier one. So the file's FEX_HOSTFEATURES lines go into
# the rule as one entry, joined after the rule's own value (rule_hostfeatures, hf_join), and while a
# rule of compatdb.local for Gw2-64.exe sets it (local_hostfeatures), that rule replaces them: they
# stay out, saying what to write there instead.
DEV_SWITCHES="
1 wine #14,#45,#370 unplayed WINE_HEAT_SPIN=lock=20:game,event=30:game the Faster locks row's two spins, on the game thread only. The job workers stay out of the lock spin (docs/adr/0026). While this line is here, its value replaces the row's.
30 wine #517 unplayed WINE_HEAT_ALERT_PARK=1 I keep early alerts in memory and wake the thread through the kernel only once it starts to park.
30 wine #519 unplayed WINE_HEAT_SEM_ONE_SPIN=20 I let one worker per semaphore spin for up to 20 microseconds on repeated waits.
30 dxmt jdrly/dxmt#412 unplayed DXMT_ELIDE_UNUSED_DS=1 On Metal 4 I skip depth and stencil loads and stores when the pass can safely do without them.
30 dxmt jdrly/dxmt#377 unplayed DXMT_MTL4_BLIT_RESIDENT_SKIP=1 On Metal 4 I skip adding blit resources to the residency set when the device already holds them.
30 fex #518 unplayed FEX_INLINECALLS_FALLTHROUGH=1 I let execution fall through to an inlined leaf function when I can prove it has a single call site, saving a branch and a jump.
30 fex #522 unplayed FEX_TIGHT_CAS=1 I skip redundant operand and result copies when I use ARM64 LSE compare-and-swap for a memory CMPXCHG.
31 dxmt jdrly/dxmt#414 unplayed DXMT_ELIDE_UNUSED_STENCIL=1 On Metal 4 I detach the unused stencil attachment on depth-only passes.
31 wine #527 unplayed WINE_HEAT_SPIN_ISB=1 I pause with ARM64 ISB and read the hardware counter directly while spinning on locks, events and semaphores.
31 fex #528 unplayed FEX_INLINECALLS_SMALL=16 I inline closed, loop-free leaf functions of up to 16 x86 instructions even outside my callsite list.
33 addon #555 unplayed GW2_UI_SCALE_QUEUE_LOCKFREE=1 I give each entry the job workers append to one busy queue a slot of a fixed pool with one atomic increment instead of the queue's lock. The counts are in gw2-ui-scale.log (docs/adr/0043).
"
# Rows taken out of the table, "<version> <issue> <NAME=value> <off value>". dev_update brings a file
# older than <version> up to it (dev_gone): the line as the table wrote it goes, with the comment and
# the empty line above it. A line with another value stays, and like every line of the file it comes
# after the rule's entries and wins. A line I commented out becomes NAME=<off value> under a comment
# saying why, so what I turned off stays off. An off value of - is a switch that left my fork: there
# is nothing to keep off, so a line I commented out stays as it is. Version 4: DXMT_MTL4_PRESENT=mtl3,
# which the game's rule has at Metal 4 (metal_present); mtl4 is my fork's name for Metal 4's own
# present. Version 8: my DXMT fork deletes the PSO archive (jdrly/dxmt#5, #75: with it on the game
# crashed at exit, and Metal's own shader cache already keeps what it saved) and the present
# queue's pace (jdrly/dxmt#157: it gave up at frame 181 in every session).
# Version 9: my DXMT fork has jdrly/dxmt#153, #154 and #204 on by default, and =0 turns each off.
# Version 10: my DXMT fork has jdrly/dxmt#271's wait on by default (jdrly/dxmt#332), and =next turns
# it off. Version 11: my FEX has #161's and #162's lookups on by default (#266), and =0 turns each off.
# Version 13: WINE_HEAT_SPIN's line takes a new value (#368). Its old line as the table wrote it goes,
# and dev_update adds the row's new value at the end. Mine with another value stays, one I commented
# out stays as it is, and one I deleted stays deleted: no new line comes for any of them.
# Version 14: WINE_HEAT_SPIN's line goes back to the row's two spins (#370, docs/adr/0026), the same
# way. A variable can have more than one row here, one for each value it left, so a file at version
# 12 loses version 12's line too.
# Version 15: the topics my forks drop on 2026-11-27 (#373): my Wine fork's macdrv-calls and win32u
# (jdrly/wine#60, with my win32u.so), my FEX's entry-compile-lock and codegen-cuts, and my DXMT
# fork's DXMT_PRESENTER_FREE. Each leaves my fork, so a line I commented out stays as it is.
# Version 16: DXMT_MTL4_PRESENT_FENCES=1 and FEX_INITIALCODEBUFFERMB=128, which the game's rule has in
# every build now (#379, docs/adr/0028). =0 turns the fences off, and 16 is FEX's own first code
# buffer (another number logs an error and means 16).
# Version 18: DXMT_PSO_TABLE=1, which version 17 added and my DXMT fork drops (jdrly/dxmt#370): its
# table saved about 0.02 ms a frame (jdrly/dxmt#366). It leaves my fork, so a line I commented out
# stays as it is.
# Version 23: the lines of versions 19 to 22 that I played on 0.2.2-dev.8, which the game's rule has
# in every build now (#415, docs/adr/0030): my FEX's eight (FEX_DEFAULTS, fex_entries) and the
# addon's GW2_UI_SCALE_IMPORTS (addon_imports). A line I commented out becomes FEX's default
# (always for FEX_EXITFPCRCHECK, off for FEX_ABIFLAGS, 0 for the rest) or GW2_UI_SCALE_IMPORTS=0.
# Version 24: the other twelve lines I played on 0.2.2-dev.8, which the game's rule has in every
# build now too (#418, docs/adr/0031): my FEX's three and FEX's own FEX_DYNAMICL1CACHE, which needs
# my FEX in place now (FEX_DEFAULTS, fex_entries), and my DXMT fork's eight (DXMT_DEFAULTS,
# rules_text). A line I commented out becomes FEX's or my fork's default: switch for
# FEX_HARDWARETSOSYSCALLS, 1 for FEX_DYNAMICL1CACHE and DXMT_WARM_JOBS, enableavx for
# FEX_HOSTFEATURES (FEX's own AVX on an Apple CPU; it joins the rule's disableavx, hf_join, and the
# later item stays), 0 for the rest.
# Version 27: WINE_HEAT_GAME_PRIO=1 (#453), dropped in #473. Live 0.2.3-dev.7 logs showed GW2
# already runs its game thread at THREAD_PRIORITY_HIGHEST (Mach importance 9), so the watcher
# skipped it and promoted a minor background thread to importance 9 instead. It is off without
# this line, so a line I commented out stays as it is.
# Version 29: the eleven switches of 0.2.3-dev.8 that the game's rule has in every build now
# (#479, docs/adr/0039): my FEX's six (FEX_DEFAULTS, fex_entries), the addon's two (addon_imports),
# my ntdll.so's WINE_HEAT_APFLG=1 (HEAT_SWITCHES, heat_entries), my FEX's
# FEX_HOSTFEATURES=enableapflg joined after disableavx while WINE_HEAT_APFLG=1 is active
# (rule_hostfeatures), and my DXMT fork's DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 at Metal 4
# (rules_text). A line I commented out becomes disableapflg for FEX_HOSTFEATURES=enableapflg and 0
# for the other ten.
# Version 33: GW2_UI_SCALE_QUEUE_PROBE=1 (#551), a measurement that is done. GW2_UI_SCALE_QUEUE_LOCKFREE
# (#555, docs/adr/0043) takes its place and patches the same two functions. The probe is off without
# this line, so a line I commented out stays as it is, and one I add again after version 33 works.
DEV_GONE="
4 jdrly/dxmt#227 DXMT_MTL4_PRESENT=mtl3 mtl4
8 jdrly/dxmt#157 DXMT_PRESENT_QUEUE=pace -
8 jdrly/dxmt#5 DXMT_PSO_ARCHIVE=1 -
8 jdrly/dxmt#75 DXMT_PSO_GENERATIONS=1 -
9 jdrly/dxmt#153 DXMT_MTL4_DEVICE_RESIDENCY=1 0
9 jdrly/dxmt#154 DXMT_MTL4_TIMESTAMP_REUSE=1 0
9 jdrly/dxmt#204 DXMT_MTL4_ALLOCATOR_POOL=1 0
10 jdrly/dxmt#271 DXMT_MTL4_SHOWN_WAIT=write next
11 #161 FEX_DISPATCHERL1LOOKUP=1 0
11 #162 FEX_ENTRYHEADERLOOKUP=1 0
13 #14,#45 WINE_HEAT_SPIN=lock=20:game,event=30:game,sem=5:game -
14 #14,#45,#368 WINE_HEAT_SPIN=lock=20:game+halfworkers,event=30:game -
15 #62 WINE_MACDRV_VIEW=changes -
15 #62 WINE_MACDRV_CLIP=changes -
15 #62 WINE_MACDRV_CALL=quiet -
15 #62 WINE_MACDRV_DRAIN=fionread -
15 #61 WINE_WIN32U_SETCURSOR=shm -
15 #61 WINE_WIN32U_PEEK_YIELD=off -
15 jdrly/dxmt#185 DXMT_PRESENTER_FREE=1 -
15 #165 FEX_ENTRYCOMPILELOCK=1 -
15 #164 FEX_LEA32BITADDS=1 -
15 #164 FEX_SIGNEXTENDINGLOADS=1 -
16 jdrly/dxmt#358 DXMT_MTL4_PRESENT_FENCES=1 0
16 #112 FEX_INITIALCODEBUFFERMB=128 16
18 jdrly/dxmt#366 DXMT_PSO_TABLE=1 -
23 #391 FEX_GUESTADDRESSLITERALS=1 0
23 #392 FEX_EXITFPCRCHECK=afp always
23 #395 FEX_FOLDBRANCHPASTMARKERS=1 0
23 #389 FEX_SKIPRETURNSITESUSPENDCHECK=1 0
23 #390 FEX_ABIFLAGS=both off
23 #404 GW2_UI_SCALE_IMPORTS=1 0
23 #406 FEX_LOOKUPCACHEUNMARKFIRST=1 0
23 #407 FEX_EXITDOORBELLFROMFRAME=1 0
23 #408 FEX_INLINECALLS=256 0
24 #113 FEX_HARDWARETSOSYSCALLS=keep switch
24 #47 FEX_DYNAMICL1CACHE=0 1
24 jdrly/dxmt#159 DXMT_WARM_JOBS=2 1
24 jdrly/dxmt#147 DXMT_SKIP_SAME_SRV=1 0
24 jdrly/dxmt#73 DXMT_COMPILE_DEMAND=1 0
24 #118 FEX_HOSTFEATURES=disableavx enableavx
24 jdrly/dxmt#265 DXMT_RENAME_TRIM=600 0
24 jdrly/dxmt#324 DXMT_PRESENT_SKIP_NIL=1 0
24 jdrly/dxmt#316 DXMT_DRAIN_SPLITS=1 0
24 jdrly/dxmt#314 DXMT_REFRESH_REQUERY=1 0
24 jdrly/dxmt#314 DXMT_STEADY_SLEEP=1 0
24 #343 FEX_RETURNLOOKUPOUTOFLINE=1 0
27 #453 WINE_HEAT_GAME_PRIO=1 -
29 #393 FEX_MEMCPYTAIL=1 0
29 #454 FEX_BITTESTFOLD=1 0
29 #455 FEX_COPYPROP=1 0
29 #456 FEX_INLINERETELIDE=1 0
29 #394 FEX_INDIRECTCALLCACHE=1 0
29 #410 FEX_SUSPENDWITHOUTPOLL=1 0
29 #451 GW2_UI_SCALE_BARGE_CS=1 0
29 #452 GW2_UI_SCALE_FAST_QPC=1 0
29 #463 WINE_HEAT_APFLG=1 0
29 #397 FEX_HOSTFEATURES=enableapflg disableapflg
29 jdrly/dxmt#384 DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 0
33 #551 GW2_UI_SCALE_QUEUE_PROBE=1 -
"
DEV_SWITCHES_VERSION=0
while read -r DEV_ROW _; do
  [ -z "$DEV_ROW" ] || [ "$DEV_ROW" -le "$DEV_SWITCHES_VERSION" ] || DEV_SWITCHES_VERSION=$DEV_ROW
done <<<"$DEV_SWITCHES$DEV_GONE"
# dev_piece_label <piece>: what the file and the log call it
dev_piece_label() {
  case "$1" in
    wine) echo "my ntdll.so" ;;
    macdrv) echo "my winemac.so" ;;
    fex) echo "my FEX" ;;
    fexany) echo "FEX's own option" ;;
    dxmt) echo "my DXMT fork" ;;
    addon) echo "the interface addon" ;;
  esac
}
# dev_sets <entry of a row>: in a development build, a line of dev-switches.conf sets the entry's
# variable and goes into the rule (my file's record names it: the row's caller has checked that the
# file is mine)
dev_sets() { [ -n "$DEV_ON" ] && grep -q "^${1%%=*}=" "$DEV_FILE" 2>/dev/null && switch_named "$1"; }
# dev_file_version: dev-switches.conf's version= (0 without the file or the line)
dev_file_version() {
  local v
  v=$(sed -n 's/^version=//p' "$DEV_FILE" 2>/dev/null | head -1)
  case "$v" in ''|*[!0-9]*) echo 0 ;; *) echo "$v" ;; esac
}
# dev_update: in a development build, the rows of DEV_ROWS on once (settings.conf), and
# dev-switches.conf written, or brought up to the table's version (the header above DEV_SWITCHES)
dev_update() {
  [ -n "$DEV_ON" ] || return 0
  local v since piece ref played entry text added="" gone="" replaced=""
  if [ "$DEV_VERSION" -lt "$DEV_ROWS_VERSION" ]; then
    say "Development build: the switch rows on, once: $(printf '%s\n' "$DEV_ROWS" | awk -v v="$DEV_VERSION" 'NF && $1 > v { for (i = 2; i <= NF; i++) { printf "%s%s", s, $i; s = " " } }')"
    write_settings
  fi
  v=$(dev_file_version)
  [ "$v" -lt "$DEV_SWITCHES_VERSION" ] || return 0
  # (#368: the variables whose line, as the table wrote it, left the table since the file's
  # version, where the file has no other line for them, on or commented out; a row of the table for
  # one of them is its new value)
  [ ! -f "$DEV_FILE" ] || replaced=$(GONE_ROWS="$DEV_GONE" awk -v v="$v" '
    BEGIN { n = split(ENVIRON["GONE_ROWS"], r, "\n")
            for (i = 1; i <= n; i++) if (split(r[i], f, " ") >= 4 && f[1] + 0 > v + 0) { k = f[3]; sub(/=.*/, "", k); gone[f[3]] = k; name[k] = 1 } }
    { if ($0 in gone) hit[gone[$0]] = 1; else for (k in name) if ($0 ~ ("^[#[:space:]]*" k "=")) other[k] = 1 }
    END { for (k in hit) if (!(k in other)) print k }' "$DEV_FILE")
  # (the rows newer than the file whose variable it doesn't name, not even commented out, and the
  # rows that replace a line dev_gone takes out)
  added=$(printf '%s\n' "$DEV_SWITCHES" | while read -r since piece ref played entry text; do
    [ -n "$since" ] || continue
    if in_list "${entry%%=*}" "$replaced"; then echo "$entry"; continue; fi
    [ "$since" -gt "$v" ] || continue
    dev_names "$entry" || echo "$entry"
  done)
  # (the rows taken out of the table since the file's version, for an existing file)
  [ ! -f "$DEV_FILE" ] || gone=$(printf '%s\n' "$DEV_GONE" | awk -v v="$v" 'NF && $1 > v { print $3 }')
  {
    if [ ! -f "$DEV_FILE" ]; then
      echo "version=$DEV_SWITCHES_VERSION"
      echo "# My development switches ($APP_NAME, development builds only). One switch a line, NAME=value,"
      echo "# with what it does above it: the piece that reads it, its issue, and whether a session of"
      echo "# the game has run with it (played or unplayed). A line I comment out (#) or delete is off. The"
      echo "# game gets every line left, while the file that reads it is in place and has the switch. A"
      echo "# newer build adds its new switches at the end, on. It changes a line here only when its"
      echo "# switch leaves the list or takes a new value: a line as the build wrote it goes (a new value"
      echo "# comes at the end), a line I commented out stays off."
    elif grep -q '^version=' "$DEV_FILE"; then
      sed "s/^version=.*/version=$DEV_SWITCHES_VERSION/" "$DEV_FILE" | dev_gone "$v"
    else
      echo "version=$DEV_SWITCHES_VERSION"
      dev_gone "$v" <"$DEV_FILE"
    fi
    printf '%s\n' "$DEV_SWITCHES" | while read -r since piece ref played entry text; do
      in_list "$entry" "$added" || continue
      echo
      echo "# $(dev_piece_label "$piece") ($ref), $played: $text"
      echo "$entry"
    done
  } | put "$DEV_FILE" 644
  say "dev-switches.conf: version $DEV_SWITCHES_VERSION, switched on: $(printf '%s' "${added:-nothing}" | tr '\n' ' ')${gone:+; out of the list: $(printf '%s' "$gone" | tr '\n' ' ')}"
}
# dev_names <entry of a row>: dev-switches.conf has a line for the entry's variable, on or commented
# out. For FEX_HOSTFEATURES=<item>, another feature (such as enableavx or enableafp) doesn't count:
# only a line whose comma list names the same feature (enableX or disableX).
dev_names() {
  [ -f "$DEV_FILE" ] || return 1
  if [ "${1%%=*}" != FEX_HOSTFEATURES ]; then
    grep -qE "^[#[:space:]]*${1%%=*}=" "$DEV_FILE"
    return
  fi
  DEV_HF_WANT="${1#*=}" awk '
    BEGIN { want = ENVIRON["DEV_HF_WANT"]; sub(/^(enable|disable)/, "", want) }
    /^[#[:space:]]*FEX_HOSTFEATURES=/ {
      v = $0; sub(/^[#[:space:]]*FEX_HOSTFEATURES=/, "", v)
      n = split(v, a, ",")
      for (i = 1; i <= n; i++) {
        k = a[i]; sub(/^(enable|disable)/, "", k)
        if (k == want) { f = 1; exit }
      }
    }
    END { exit !f }' "$DEV_FILE"
}
# hf_join <value>...: FEX_HOSTFEATURES values (comma lists; an argument can hold several, one a line)
# as one, their items in order. Of two items for one feature (enableX, disableX) the later stays: FEX
# refuses a value with both (ENABLE_DISABLE_OPTION in jdrly/FEX's Source/Common/HostFeatures.cpp). An
# item twice stays once.
hf_join() {
  printf '%s\n' "$@" | tr ',' '\n' | awk '
    NF { k = $0; if (!sub(/^(enable|disable)/, "", k)) k = "=" k
         if (k in at) del[at[k]] = 1
         at[k] = NR; item[NR] = $0 }
    END { for (i = 1; i <= NR; i++) if ((i in item) && !(i in del)) { printf "%s%s", s, item[i]; s = "," } }'
}
# local_hostfeatures: "FEX_HOSTFEATURES=<value>" when a rule of compatdb.local for Gw2-64.exe sets it
# (the last such rule's value), else nothing. Matched as compatdb matches them, without case. That
# rule comes after the app's, so its entry replaces the app's.
local_hostfeatures() {
  [ -f "$RULES_LOCAL" ] || return 0
  awk -F';' -v route="$(state route || true)" '
    /^[[:space:]]*#/ { next }
    { sub(/\r$/, ""); exe = 0; set = 0
      for (i = 1; i <= NF; i++) {
        f = tolower($i)
        if (f == "exe=gw2-64.exe" || (route == "steam" && f == "exe=steam:1284210")) exe = 1
        else if (f ~ /^env=fex_hostfeatures(=|$)/) { set = 1; v = substr($i, 22) }
      }
      if (exe && set) { found = 1; out = v } }
    END { if (found) printf "FEX_HOSTFEATURES=%s", out }' "$RULES_LOCAL"
}
# dev_gone <the file's version>: dev-switches.conf from stdin to stdout, without the rows of DEV_GONE
# newer than the file (the header above DEV_GONE). A line commented out with spaces or more than one
# # counts too, as dev_update's search for a name does. With a line of the variable on, one
# commented out stays as it is. A row whose off value is - never changes a commented-out line. (The
# rows go in through the environment: macOS's awk refuses a -v value with a newline.)
dev_gone() {
  GONE_ROWS="$DEV_GONE" awk -v v="$1" '
    BEGIN {
      n = split(ENVIRON["GONE_ROWS"], r, "\n")
      for (i = 1; i <= n; i++) {
        if (split(r[i], f, " ") < 4 || f[1] + 0 <= v + 0) continue
        m++; k = f[3]; sub(/=.*/, "", k); key[m] = k; line[m] = f[3]; ref[m] = f[2]; off[m] = f[4]; since[m] = f[1]
      }
    }
    { l[NR] = $0 }
    END {
      for (i = 1; i <= NR; i++) if (match(l[i], /^[A-Za-z_][A-Za-z0-9_]*=/)) on[substr(l[i], 1, RLENGTH - 1)] = 1
      for (i = 1; i <= NR; i++) {
        for (j = 1; j <= m; j++) {
          k = key[j]
          if (l[i] == line[j]) {
            drop[i] = 1
            if (i > 1 && index(l[i - 1], "# ") == 1 && index(l[i - 1], "(" ref[j] ")")) {
              drop[i - 1] = 1
              if (i > 2 && l[i - 2] == "") drop[i - 2] = 1
            }
          } else if (off[j] != "-" && !(k in on) && l[i] ~("^[[:space:]]*#[#[:space:]]*" k "=")) {
            if (k == "FEX_HOSTFEATURES") {
              c = l[i]; sub(/^[[:space:]]*#[#[:space:]]*/, "", c); sub(/[[:space:]]*$/, "", c)
              if (c != line[j]) continue
            }
            l[i] = "# Commented out before version " since[j] ". " line[j] " is on without this line now, so this keeps it off. Take this line out to turn it on.\n" k "=" off[j]
            on[k] = 1
          }
        }
      }
      for (i = 1; i <= NR; i++) if (!drop[i]) print l[i]
    }'
}
RULE_INPUTS="" CALLSITE_RESULT=""
preload_rules() {
  [ -z "$RULE_INPUTS" ] || return 0
  local tree
  {
    game_state </dev/null
    read -r FEX_INSTALLED && read -r WINE_FILE && read -r MACDRV_FILE && read -r tree ||
      die "I couldn't read the engine's component versions."
  } < <(cat <(fex_in_place) <(lib_file wine) <(lib_file macdrv) <(dxmt_tree "$DXGI/dxmt"))
  DXMT_SEEN="$NL$DXGI/dxmt=$tree"
  _DXMT_NAMES=""
  dxmt_in_use_into tree
  if [ "$tree" = fork ]; then _DXMT_NAMES=$(dxmt_names); fi
  RULE_INPUTS=yes
}
preload_callsites() {
  if [ "$(fex_in_use)" = mine ] && fex_in_version FEX_INLINECALLS && fex_in_version FEX_INLINECALLSITES; then
    CALLSITE_RESULT=$(callsite_list)
  fi
}
dxmt_names() {
  local d="$DXGI/dxmt/aarch64-windows"
  [ -d "$d" ] || d="$COMP/dxmt/aarch64-windows"
  "$RES/helpers/callsites" dxmt-names "$d" 2>/dev/null && return
  find "$d" -type f -name '*.dll' -exec cat {} + 2>/dev/null | LC_ALL=C tr -cs 'A-Z0-9_' '\n' |
    LC_ALL=C grep -x 'DXMT_[A-Z0-9_]*' | LC_ALL=C sort -u || true
}
# heat_prof_on: the game's rule can start my ntdll.so's sampler: WINE_HEAT_PROF=on or =1, or
# WINE_HEAT_CONTROL, whose file can say prof=on during a session, in a line of dev-switches.conf (a
# development build's) or an env= entry of compatdb.local. Any rule's entry counts: a rule for
# exe=* or the game's Steam app id reaches the game too, and one for another program only costs
# the game FEX_ENTRYHEADERLOOKUP for as long as that line stays (sampler_fex). (awk reads all of
# it: nothing ends the pipe early under pipefail.)
heat_prof_on() {
  { if [ -n "$DEV_ON" ] && [ -f "$DEV_FILE" ]; then cat "$DEV_FILE"; fi
    if [ -f "$RULES_LOCAL" ]; then tr ';' '\n' <"$RULES_LOCAL" | sed -n 's/^env=//p'; fi; } |
    awk '/^WINE_HEAT_PROF=(on|1)$/ || /^WINE_HEAT_CONTROL=./ { f = 1 } END { exit !f }'
}
# sampler_fex: FEX_ENTRYHEADERLOOKUP=0 for the game's rule while the rule can start my ntdll.so's
# sampler (heat_prof_on) and my FEX, whose record names the switch, is in the engine; else nothing.
# With the switch on, FEX no longer stores the block a thread entered last, which the sampler reads
# (jdrly/FEX's GW2Contract.h), and my FEX has it on by default (#266). It comes after the file's
# lines in the rule, so it wins over them. A release too: compatdb.local can start the sampler there.
sampler_fex() {
  local fex
  fex_in_use_into fex
  [ "$fex" = mine ] && fex_in_version FEX_ENTRYHEADERLOOKUP && heat_prof_on || return 0
  echo FEX_ENTRYHEADERLOOKUP=0
}
# callsite_list: the call-site list for the installed Gw2-64.exe (#408, jdrly/FEX's ADR 0019), one
# line. The list names the call sites whose callee FEX_INLINECALLS may compile into the caller's
# unit, as offsets of their return addresses from the image base, so it holds for one build only.
#   shipped <file>             this app's list for the build, callsites/<its sha256>.txt
#   resolved <n> <m> <file>    none shipped: the app's call-site patterns (callsites/*.patterns,
#                              made from a shipped list by helpers/callsites make) found <n> of
#                              that list's <m> sites in this build, at least half (#416). The list
#                              is in the app's folder, callsites/<sha256>.txt, made once a build
#   few <n> <m>                they found fewer than half: no list, and inlining stays off
#   none                       no game, or neither a list nor patterns for it
# helpers/callsites resolve scans the exe once a build (well under 2 s): <sha256>.found records
# "<n> <m> <the patterns' sha256>", written after the list, and other patterns scan again. An exe
# whose sha256 changed during the scan (the game updating) keeps nothing. A dry run, which writes
# nothing, scans nothing either: none until a status or a Play has. FEX checks
# each callee whatever the list says: a list of another build inlines other calls or none.
callsite_list() {
  local exe="$GAME_DIR/Gw2-64.exe" sha f pat psha r n m
  if [ -z "$GAME_DIR" ] || [ ! -f "$exe" ]; then echo none; return 0; fi
  sha=$(sha256 "$exe")
  [ ${#sha} = 64 ] || { echo none; return 0; }
  if [ -f "$RES/callsites/$sha.txt" ]; then echo "shipped $RES/callsites/$sha.txt"; return 0; fi
  pat=""
  for f in "$RES"/callsites/*.patterns; do [ ! -f "$f" ] || pat=$f; done
  [ -n "$pat" ] || { echo none; return 0; }
  f="$APPDIR/callsites/$sha" psha=$(sha256 "$pat")
  [ ${#psha} = 64 ] || { echo none; return 0; }
  r=$(cat "$f.found" 2>/dev/null || true)
  if [ "${r#* * }" != "$psha" ]; then
    # (below the macOS the engine needs, the app writes nothing: docs/adr/0021. Each write is
    # checked: set -e doesn't hold in the $(...) this runs in. The old .found goes first, so no
    # .found ever vouches for another scan's list, and one that is missing scans again)
    { [ -z "$DRY" ] && macos_ok && mkdir -p "$APPDIR/callsites" 2>/dev/null && rm -f "$f.found"; } || { echo none; return 0; }
    r=$("$RES/helpers/callsites" resolve "$exe" "$pat" "$f.txt.new.$$" 2>/dev/null) || r=""
    n=${r% *} m=${r#* }
    case "$n:$m" in [0-9]*:[0-9]*) case "$n$m" in *[!0-9]*) r="" ;; esac ;; *) r="" ;; esac
    [ -n "$r" ] && [ "$(sha256 "$exe")" = "$sha" ] || { rm -f "$f.txt.new.$$"; echo none; return 0; }
    if [ "$n" -gt 0 ] && [ $((2 * n)) -ge "$m" ]; then mv -f "$f.txt.new.$$" "$f.txt"; else rm -f "$f.txt.new.$$" "$f.txt"; fi ||
      { rm -f "$f.txt.new.$$"; echo none; return 0; }
    r="$n $m $psha"
    { printf '%s\n' "$r" >"$f.found.new.$$" && mv -f "$f.found.new.$$" "$f.found"; } || { rm -f "$f.found.new.$$" "$f.txt"; echo none; return 0; }
  fi
  r=${r% *}
  if [ -f "$f.txt" ]; then echo "resolved $r $f.txt"; else echo "few $r"; fi
}
# session_callsites: session.env's CALLSITES=, from the list the rules just written name, as
# callsite_state says it: shipped, or resolved with the count its .found recorded. While they name
# none: callsite_state's "none, only <n> of <m> sites found", or none
session_callsites() {
  local w n m
  w=$(grep -o ';env=FEX_INLINECALLSITES=Z:[^;]*' "$RULES" 2>/dev/null | head -1 | sed 's/^;env=FEX_INLINECALLSITES=Z://' | tr '\\' '/' || true)
  case "$w" in
    "") w=$(callsite_state); case "$w" in "none, only "*) echo "CALLSITES=$w" ;; *) echo CALLSITES=none ;; esac ;;
    "$RES/callsites/"*) echo CALLSITES=shipped ;;
    *)
      n=$(cat "${w%.txt}.found" 2>/dev/null || true) && m=${n#* } && n=${n%% *} && m=${m%% *}
      case "$n:$m" in
        [0-9]*:[0-9]*) echo "CALLSITES=resolved, $(thousands "$n") of $(thousands "$m") sites found" ;;
        *) echo CALLSITES=resolved ;;
      esac ;;
  esac
}
# inline_sites: the Windows path (Z:\...) of the list callsite_list gives, shipped or resolved, or
# nothing
inline_sites() {
  local cs
  cs=${CALLSITE_RESULT:-$(callsite_list)}
  case "$cs" in
    "shipped "*) cs=${cs#shipped } ;;
    "resolved "*) cs=${cs#resolved * * } ;;
    *) return 0 ;;
  esac
  printf 'Z:%s' "$cs" | tr '/' '\\'
}
# callsite_state: which call-site list the game's rule names (status's callsites=, session.env's
# CALLSITES=): shipped, "resolved, <n> of <m> sites found", "none, only <n> of <m> sites found"
# (fewer than half), or none: no game, no list or patterns for its build, or a rule without
# FEX_INLINECALLS (the engine's own FEX, or mine without the switch; fex_entries)
callsite_state() {
  local cs n m fex
  fex_in_use_into fex
  if [ "$fex" != mine ] || ! fex_in_version FEX_INLINECALLS || ! fex_in_version FEX_INLINECALLSITES; then
    echo none; return 0
  fi
  cs=${CALLSITE_RESULT:-$(callsite_list)}
  case "$cs" in
    "shipped "*) echo shipped ;;
    "resolved "*)
      n=${cs#resolved } && m=${n#* } && n=${n%% *} && m=${m%% *}
      echo "resolved, $(thousands "$n") of $(thousands "$m") sites found" ;;
    "few "*)
      n=${cs#few } && m=${n#* } && n=${n% *}
      echo "none, only $(thousands "$n") of $(thousands "$m") sites found" ;;
    *) echo none ;;
  esac
}
version_line_into() { # <variable> <component's folder> <how the line starts>
  local _version_line _version_line_rest=""
  while IFS= read -r _version_line || [ -n "$_version_line" ]; do
    case "$_version_line" in "$3"*) _version_line_rest=${_version_line#"$3"}; break ;; esac
  done 2>/dev/null <"$2/VERSION" || true
  printf -v "$1" %s "$_version_line_rest"
}
version_line() { local v; version_line_into v "$1" "$2"; printf '%s' "$v"; }
# dev_lines: dev-switches.conf's switch lines in a development build, one a line: "in NAME=value"
# for one that goes into the game's rule, "out NAME=value <why>" for one that stays out. The
# FEX_HOSTFEATURES lines that go in are one "in" line, at the first one's place, the rule's own
# value first (hf_join): they come after the rule's entry and replace it.
dev_lines() {
  [ -n "$DEV_ON" ] && [ -f "$DEV_FILE" ] || return 0
  local l piece name wine macdrv fex dxmt why sampler hf lhf hfdone="" addon_dll="" addon_checked=""
  local lib names metal=""
  lib_in_use_into wine wine
  lib_in_use_into macdrv macdrv
  fex_in_use_into fex
  dxmt_in_use_into dxmt
  sampler=$(sampler_fex)
  # (the file's accepted FEX_HOSTFEATURES lines joined after the rule's own value, and
  # compatdb.local's for the game, which replaces them; lines that my FEX doesn't have stay out
  # and never enter the join)
  hf=""
  if [ "$fex" = mine ]; then
    hf=$(dev_hostfeatures "$(rule_hostfeatures)")
  fi
  lhf=$(local_hostfeatures)
  awk '
    NR == FNR {
      key = $5; sub(/=.*/, "", key)
      if (NF >= 5 && !(key in piece)) piece[key] = $2
      next
    }
    /^[A-Za-z_][A-Za-z0-9_]*=/ && !/^version=/ {
      key = $0; sub(/=.*/, "", key)
      print (key in piece ? piece[key] : "none"), $0
    }' - "$DEV_FILE" <<<"$DEV_SWITCHES" | while IFS= read -r l; do
    piece=${l%% *} l=${l#* } name=${l%%=*} why=""
    # (FEX_HOSTFEATURES lines always belong to my FEX and join into one entry, whether in the table or user-added)
    [ "$name" != FEX_HOSTFEATURES ] || piece=fex
    case "$piece" in
      wine|macdrv)
        if [ "$piece" = wine ]; then
          lib=$wine names=$WINE_SWITCHES
        else
          lib=$macdrv names=$MACDRV_SWITCHES
        fi
        if [ "$lib" != mine ]; then why="$(dev_piece_label "$piece") isn't in the engine"
        elif ! in_list "$name" "$names"; then why="$(dev_piece_label "$piece") doesn't have it"
        fi ;;
      fex)
        if [ "$fex" != mine ]; then why="$(dev_piece_label fex) isn't in the engine"
        elif ! fex_in_version "$l"; then why="$(dev_piece_label fex) doesn't have it"
        elif [ "$name" = FEX_HOSTFEATURES ] && [ -n "$lhf" ]; then
          why="compatdb.local's rule for Gw2-64.exe sets $lhf, which comes later and replaces it. For both, write FEX_HOSTFEATURES=$(hf_join "$hf" "${lhf#*=}") there"
        elif [ "$name" = FEX_HOSTFEATURES ]; then
          [ -z "$hfdone" ] || continue
          hfdone=1 l=FEX_HOSTFEATURES=$hf
        fi ;;
      dxmt)
        if [ "$dxmt" != fork ]; then why="$(dev_piece_label dxmt) isn't in the engine"
        elif ! in_list "$name" "$_DXMT_NAMES"; then why="$(dev_piece_label dxmt) doesn't have it"
        elif in_list "$name" "DXMT_ELIDE_UNUSED_DS DXMT_MTL4_BLIT_RESIDENT_SKIP DXMT_ELIDE_UNUSED_STENCIL"; then
          [ -n "$metal" ] || setting_into metal metal
          [ "$metal" = 4 ] || why="the Metal row is at Metal 3"
        fi ;;
      addon)
        if [ -z "$addon_checked" ]; then
          addon_checked=1
          # (game_state in a subshell: it sets the GAME variables; checks UI_MARK directly since the
          # addon also lives in the game folder with uiscale off, for imports or launcher)
          addon_dll=$(game_state; [ -n "$GAME_DIR" ] && [ -f "$GAME_DIR/version.dll" ] &&
            LC_ALL=C grep -aqF "$UI_MARK" "$GAME_DIR/version.dll" && echo "$GAME_DIR/version.dll" || true)
        fi
        if [ -z "$addon_dll" ]; then why="$(dev_piece_label addon) isn't in the game folder"
        elif ! LC_ALL=C grep -aqF "$name" "$addon_dll"; then why="$(dev_piece_label addon) doesn't have it"
        fi ;;
      none)
        if [ "$name" = FEX_ENTRYHEADERLOOKUP ] && [ -n "$sampler" ]; then
          why="the sampler can run (WINE_HEAT_PROF or WINE_HEAT_CONTROL), so the game's rule has FEX_ENTRYHEADERLOOKUP=0 after it"
        fi ;;
    esac
    if [ -z "$why" ]; then echo "in $l"; else echo "out $l ($why)"; fi
  done
}
# dev_entries: the lines of dev_lines that go in, for the game's rule, one a line, through cdb_value
dev_entries() {
  local l
  [ -n "$DEV_ON" ] || return 0
  dev_lines | while IFS= read -r l; do
    case "$l" in "in "*) cdb_value_into l "${l#in }"; echo "$l" ;; esac
  done
}
# dev_session_line <dev_lines' output>: session.env's DEV_SWITCHES= (what went in) and
# DEV_SWITCHES_OUT= (what stayed out, each with why, joined by "; "), which the session report's
# header prints, in a development build only
dev_session_line() {
  [ -n "$DEV_ON" ] || return 0
  echo "DEV_SWITCHES=$(printf '%s\n' "$1" | sed -n 's/^in //p' | tr '\n' ' ' | sed 's/ $//')"
  echo "DEV_SWITCHES_OUT=$(printf '%s\n' "$1" | sed -n 's/^out //p' | awk '{ printf "%s%s", s, $0; s = "; " }')"
}

# --- The Metal 4 bisect: a development build's (#441, docs/adr/0034)
#
# jdrly/dxmt#384 needs a few sessions on a tester's Mac, whose game freezes on Metal 4, to name the
# order between passes that Metal 4 is missing. A development build runs the plan itself, so the
# tester only plays. At each Play at Metal 4 the step's entry goes into the game's rule, after the
# lines of dev-switches.conf (bisect_lines, rules_text). The next Play reads that session's outcome
# from DXMT's log (bisect_outcome) and moves to the step the plan names (bisect_play). The plan, one
# step a row: "<step> <NAME=value> <next when clean> <next when it froze>", stop for its end. Step 8
# is step 6's freeze: DXMT_MTL4_SERIALIZE=1 once more. Once the plan has stopped, the rule keeps
# DXMT_MTL4_SERIALIZE=1, with which the tester's game ran clean for hours, and nothing is judged.
BISECT_PLAN="
1 DXMT_DEPENDENCY_COMPRESSION=0 stop 2
2 DXMT_MTL4_SERIALIZE=barriers 3 6
3 DXMT_MTL4_SERIALIZE=exec 4 stop
4 DXMT_MTL4_SERIALIZE=relays stop 5
5 DXMT_MTL4_SERIALIZE=stages stop stop
6 DXMT_MTL4_SERIALIZE=split,present 7 8
7 DXMT_MTL4_SERIALIZE=present stop stop
8 DXMT_MTL4_SERIALIZE=1 stop stop
"
# (a clean session: this many STATS lines, which my DXMT fork writes once each 2 s of frames)
BISECT_CLEAN=300
# (what a line of the player's makes the plan stand aside for, in the log's words)
BISECT_VARS="DXMT_MTL4_SERIALIZE or DXMT_DEPENDENCY_COMPRESSION"
# bisect.conf, one key a line: step=<1 to 8, or stop> (1 without the file), since=<the time of the
# Play that put the step into the rule, empty when none did; the rule's mark, bisect_mark>, then
# the outcomes so far, one a line: "<step> <outcome> <date> <time>"
bisect_step() {
  local s
  s=$(sed -n 's/^step=//p' "$BISECT_FILE" 2>/dev/null | tail -1 || true)
  case "$s" in [1-8]|stop) echo "$s" ;; *) echo 1 ;; esac
}
# bisect_row <step> <field>: the plan's 2 (the entry), 3 (the step after a clean session) or 4
# (after a freeze)
bisect_row() { printf '%s\n' "$BISECT_PLAN" | awk -v s="$1" -v f="$2" '$1 == s { print $f }'; }
# bisect_entry [<step>]: the step's entry (bisect.conf's step by default), or DXMT_MTL4_SERIALIZE=1
# once the plan has stopped
bisect_entry() {
  local s=${1:-$(bisect_step)}
  if [ "$s" = stop ]; then echo DXMT_MTL4_SERIALIZE=1; else bisect_row "$s" 2; fi
}
# bisect_label <step>: what the log and the session report call it
bisect_label() { if [ "$1" = stop ]; then echo "the plan's end ($(bisect_entry stop))"; else echo "step $1 ($(bisect_entry "$1"))"; fi; }
# bisect_render_fence_source: "compatdb.local", "dev-switches.conf" or "the game's rule" when
# DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 is active for Gw2-64.exe (called at Metal 4 with my DXMT fork
# naming it, where rules_text emits it in the game's rule), else nothing when overridden off.
# Follows compatdb precedence: a Gw2-64.exe or steam:1284210 rule in compatdb.local wins over
# dev-switches.conf (inside the app's Gw2-64.exe rule), which wins over the game's own rule entry
# (and any exe=* rule in compatdb.local). Only =1 enables the switch in my DXMT fork
# (jdrly/dxmt#388, ADR 0025).
bisect_render_fence_source() {
  local local_res="" dev_res=""
  if [ -f "$RULES_LOCAL" ]; then
    local_res=$(awk -F';' '
      /^[[:space:]]*#/ { next }
      { sub(/\r$/, ""); scope = ""; set = 0; val = "0"
        for (i = 1; i <= NF; i++) {
          f = tolower($i)
          if (f == "exe=gw2-64.exe" || f == "exe=steam:1284210") scope = "named"
          else if (f ~ /^env=dxmt_mtl4_render_fence_all_stages(=|$)/) {
            set = 1
            val = (f == "env=dxmt_mtl4_render_fence_all_stages=1") ? "1" : "0"
          }
        }
        if (scope == "named" && set) { named_set = 1; named_val = val }
      }
      END {
        if (named_set) printf "named:%s\n", named_val
      }' "$RULES_LOCAL")
  fi
  case "$NL$local_res$NL" in
    *"${NL}named:1$NL"*) echo "compatdb.local"; return 0 ;;
    *"${NL}named:0$NL"*) return 0 ;;
  esac
  if [ -f "$DEV_FILE" ]; then
    dev_res=$(awk '
      { sub(/\r$/, "") }
      /^DXMT_MTL4_RENDER_FENCE_ALL_STAGES=/ {
        set = 1
        val = ($0 == "DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1") ? "1" : "0"
      }
      END { if (set) print val }' "$DEV_FILE")
  fi
  case "$dev_res" in
    1) echo "dev-switches.conf"; return 0 ;;
    0) return 0 ;;
  esac
  echo "the game's rule"
}
# bisect_lines [<step>]: in a development build, "in <entry>" for the game's rule, or "out <entry>
# (<why>)" when it stands aside: at Metal 3, without my DXMT fork or with a fork that doesn't read
# the variable, when a line of compatdb.local or dev-switches.conf sets either variable of the
# plan (that line wins, as the player wrote it), or when DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 is
# active in the game's rule, dev-switches.conf or compatdb.local for a fork that names it
# (jdrly/dxmt#384, #475, #479). Nothing in a release.
bisect_lines() {
  [ -n "$DEV_ON" ] || return 0
  local e n why="" dnames rf_src="" dxmt
  e=$(bisect_entry "${1:-}") && n=${e%%=*}
  dxmt_in_use_into dxmt
  if [ "$dxmt" != fork ]; then why="$(dev_piece_label dxmt) isn't in the engine"
  elif ! setting_is metal 4; then why="the Metal row is at Metal 3"
  else
    dnames=$_DXMT_NAMES
    case "$NL$dnames$NL" in
      *"$NL$n$NL"*)
        # (either variable: a player's DXMT_MTL4_SERIALIZE hides the freeze step 1 looks for. A rule
        # that can reach the game, matched as compatdb matches it, without case: for Gw2-64.exe, for
        # every program (*) or for GW2's Steam app; an entry with a value or without one, which
        # unsets the variable)
        if [ -f "$RULES_LOCAL" ] && awk -F';' '
            { sub(/\r$/, ""); exe = 0; set = 0
              for (i = 1; i <= NF; i++) {
                f = tolower($i)
                if (f == "exe=gw2-64.exe" || f == "exe=*" || f == "exe=steam:1284210") exe = 1
                else if (f ~ /^env=(dxmt_mtl4_serialize|dxmt_dependency_compression)(=|$)/) set = 1
              }
              if (exe && set) found = 1 }
            END { exit !found }' "$RULES_LOCAL"; then
          why="compatdb.local sets $BISECT_VARS, and its line wins"
        elif [ -f "$DEV_FILE" ] && grep -qE '^(DXMT_MTL4_SERIALIZE|DXMT_DEPENDENCY_COMPRESSION)=' "$DEV_FILE"; then
          why="dev-switches.conf sets $BISECT_VARS, and its line wins"
        else
          case "$NL$dnames$NL" in
            *"${NL}DXMT_MTL4_RENDER_FENCE_ALL_STAGES$NL"*)
              rf_src=$(bisect_render_fence_source)
              [ -z "$rf_src" ] || why="DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1 is active in $rf_src" ;;
          esac
        fi ;;
      *) why="$(dev_piece_label dxmt) doesn't have it" ;;
    esac
  fi
  if [ -z "$why" ]; then echo "in $e"; else echo "out $e ($why)"; fi
}
# bisect_mark: DXMT_BISECT_PLAY=<since> for the game's rule while a Play has put the step in and
# it is still in (a rule written later, Show Steam's say, after a line of the player's came, has
# neither). My fork reads no such variable, but its startup line names it, so the next Play knows
# the session's log among the rotated ones (bisect_ran)
bisect_mark() {
  [ -n "$DEV_ON" ] || return 0
  local s
  s=$(sed -n 's/^since=//p' "$BISECT_FILE" 2>/dev/null | tail -1 || true)
  case "$s" in ''|*[!0-9]*) ;; *) case "$(bisect_lines)" in "in "*) echo "DXMT_BISECT_PLAY=$s" ;; esac ;; esac
}
# bisect_ran <DXMT's log> <step> <since>: the session of the Play at <since> ran the step as the
# plan has it. My fork's startup line ("GW2 fork <version> set: ...", with DXMT_STATS on) names
# every DXMT_* variable the game's process had, the rule's included: that Play's mark, the step's
# entry, and the plan's other variable at the app's own value (step 1: no DXMT_MTL4_SERIALIZE; the
# others: DXMT_DEPENDENCY_COMPRESSION=1, game_env's). A session of another Play, a release's say,
# or one where a player's line won, doesn't count.
bisect_ran() {
  local e want absent=""
  e="$(bisect_entry "$2") DXMT_BISECT_PLAY=$3"
  if [ "$2" = 1 ]; then want=$e absent=DXMT_MTL4_SERIALIZE=; else want="$e DXMT_DEPENDENCY_COMPRESSION=1"; fi
  # (Wine writes the log's lines with CRLF)
  awk -v want="$want" -v absent="$absent" '
    { sub(/\r$/, "") }
    !seen && / set: / && index($0, "GW2 fork ") {
      seen = 1
      n = split(want, w, " "); for (i = 1; i <= n; i++) need[w[i]] = 1
      for (i = 1; i <= NF; i++) {
        if ($i in need) delete need[$i]
        if (absent != "" && index($i, absent) == 1) bad = 1
        if ($i == "DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1") bad = 1
      }
      for (k in need) bad = 1
    }
    END { exit !(seen && !bad) }' "$1"
}
# bisect_outcome <DXMT's log>: froze (a Device error line), clean (none, and at least BISECT_CLEAN
# STATS lines: 10 minutes of frames), short (fewer: the step runs again), or metal3 (no line of
# Metal 4 on: the session drew with Metal 3, which doesn't count)
bisect_outcome() {
  awk -v n="$BISECT_CLEAN" '
    /Device error/ { e = 1 }
    /^info: +Metal 4: on \(DXMT_METAL4=1/ { m = 1 }
    /^info: +STATS / { s++ }
    END { if (!m) print "metal3"; else if (e) print "froze"; else if (s >= n) print "clean"; else print "short" }' "$1"
}
# bisect_play: at Play, in a development build. First the session the last Play put a step in, if
# the game has written a DXMT log in it that ran the step (bisect_ran; the newest, the four rotated
# ones included). The game isn't running: Play returned before this while it runs, and each start
# of the game writes the log anew, so a Play while Steam still runs judges too. Clean or froze
# moves to the step the plan names; short and metal3 keep the step. Then this
# Play's since=: now while the step's entry goes into the rule, empty while it stands aside (which
# the log says) or the plan has stopped. The file is written only when it changes.
bisect_play() {
  [ -n "$DEV_ON" ] || return 0
  local step since dx="$LOGS/Gw2-64_d3d11.log" o next l old outcomes was=0
  step=$(bisect_step)
  since=$(sed -n 's/^since=//p' "$BISECT_FILE" 2>/dev/null | tail -1 || true)
  old=$(cat "$BISECT_FILE" 2>/dev/null || true)
  outcomes=$(grep -E '^[1-8] ' "$BISECT_FILE" 2>/dev/null || true)
  case "$since" in ''|*[!0-9]*) ;; *)
    was=$since
    # (the newest of DXMT's logs, rotated ones too, from that Play's session: a launch in between,
    # of a release say, rotates the session's log and writes its own)
    l=""
    if [ "$step" != stop ]; then
      for dx in "$dx" "$dx.1" "$dx.2" "$dx.3" "$dx.4"; do
        if [ -f "$dx" ] && bisect_ran "$dx" "$step" "$since"; then l=$dx; break; fi
      done
    fi
    if [ -n "$l" ]; then
      o=$(bisect_outcome "$l")
      case "$o" in
        clean) next=$(bisect_row "$step" 3) ;;
        froze) next=$(bisect_row "$step" 4) ;;
        *) next=$step ;;
      esac
      outcomes="$outcomes${outcomes:+$NL}$step $o $(date '+%F %T')"
      log "Metal 4 bisect: $(bisect_label "$step") $o; next: $(bisect_label "$next")"
      step=$next
    fi ;;
  esac
  since=""
  l=$(bisect_lines "$step")
  case "$l" in
    # (a mark the last Play didn't have, in the same second too)
    "in "*) [ "$step" = stop ] || { since=$(date +%s); [ "$since" -gt "$was" ] || since=$((was + 1)); } ;;
    *)
      if [ "$step" = stop ]; then
        log "Metal 4 bisect: $(bisect_label "$step") stands aside: ${l#out }"
      else
        log "Metal 4 bisect: $(bisect_label "$step") stands aside, and this session doesn't count: ${l#out }"
      fi ;;
  esac
  l=$(printf '%s\n' "# The Metal 4 bisect of this development build of $APP_NAME (jdrly/dxmt#384), written at each Play" \
    "step=$step" "since=$since" ${outcomes:+"$outcomes"})
  [ "$l" = "$old" ] || printf '%s\n' "$l" | put "$BISECT_FILE" 644
}
# bisect_session_line <bisect_lines' output>: session.env's BISECT=, which the session report's
# header prints, in a development build only: the step and its entry, or where the plan ended, and
# the outcomes so far
bisect_session_line() {
  [ -n "$DEV_ON" ] || return 0
  local s o
  s=$(bisect_step)
  o=$(grep -E '^[1-8] ' "$BISECT_FILE" 2>/dev/null | awk '{ printf "%s%s %s", c, $1, $2; c = ", " }' || true)
  case "$s:$1" in
    stop:"in "*) echo "BISECT=ended after ${o:-no outcome}; the game's rule keeps ${1#in }" ;;
    stop:*) echo "BISECT=ended after ${o:-no outcome}; not in the game's rule: ${1#out }" ;;
    *:"in "*) echo "BISECT=step $s, ${1#in }; outcomes so far: ${o:-none}" ;;
    *) echo "BISECT=step $s, ${1#out }, so this session doesn't count; outcomes so far: ${o:-none}" ;;
  esac
}
# and a rename, so a process that starts meanwhile reads the old rules or the new, never half)
write_rules() {
  { rules_text; [ ! -f "$RULES_LOCAL" ] || cat "$RULES_LOCAL"; } | put "$RULES" 644
}

# --- Engine

engine_ok() {
  local source
  [ -x "$ENG/bin/wine" ] || return 1
  read_file_into source "$ENG/.gw2om-source"
  [ "$source" = "$ENGINE_SHA256" ]
}
# engine_old: an engine is there, but not this app's: one of another release that an earlier
# version of the app installed (docs/adr/0016). It still counts as installed; Play refuses and
# Repair replaces it.
engine_old() { [ -x "$ENG/bin/wine" ] && ! engine_ok; }
engine_known_old() {
  [ -x "$ENG/bin/wine" ] && ! engine_ok || return 1
  local source
  read_file_into source "$ENG/.gw2om-source"
  case "$source" in
    "$ENGINE_0_7_0_SHA256" | "$ENGINE_0_4_0_SHA256" | "$ENGINE_0_3_1_SHA256") return 0 ;;
    *) return 1 ;;
  esac
}
# engine_label <its tarball's sha256>: the engine by name
engine_label() {
  case "$1" in
    "$ENGINE_SHA256" | "$ENGINE_PIN_SHA256") echo "$ENGINE_TITLE" ;;
    "$ENGINE_DEV_SHA256") echo "$ENGINE_TITLE (dev archive)" ;;
    "$ENGINE_0_7_0_SHA256") echo "Mach9 0.7.0 · Wine 12.0-rc1" ;;
    "$ENGINE_0_4_0_SHA256") echo "Mach9 0.4.0 · Wine 11.21" ;;
    "$ENGINE_0_3_1_SHA256") echo "Mach9 0.3.1 · Wine 11.21" ;;
    *) echo "another build of the engine" ;;
  esac
}
# record_engine <VERSION>: the sha256 of the engine that record of mine is built for (0.3.1's
# without an engine: line)
record_engine() {
  local s
  s=$(sed -n 's/^engine: .*sha256 \([0-9a-f]\{64\}\).*/\1/p' "$1" 2>/dev/null | head -1)
  echo "${s:-$ENGINE_0_3_1_SHA256}"
}
# engine_refusal: why none of my files may go into the engine now, or nothing. Either the engine
# there is not this app's (an earlier version of the app left one of another release: Repair
# replaces it), or one of my files' records names another engine than the pin (ENGINE_DEV_SHA256
# for dxmt and mullion, ENGINE_PIN_SHA256 for the others; mullion's only while it is chosen).
engine_refusal() {
  local d n got want got_label want_label
  if ! engine_ok; then
    echo "The engine here is $(engine_label "$(cat "$ENG/.gw2om-source" 2>/dev/null || true)"), and my files are built for $ENGINE_TITLE, so they stay out of it. Click Repair to put $ENGINE_TITLE in place."
    return
  fi
  for d in dxmt mullion ntdll macdrv mmdevapi fex kosmickrisp; do
    [ -f "$COMP/$d/VERSION" ] || continue
    [ "$d" != mullion ] || setting_is dxmt mullion || continue
    got=$(record_engine "$COMP/$d/VERSION")
    case $d in dxmt|mullion) want=$ENGINE_DEV_SHA256 ;; *) want=$ENGINE_PIN_SHA256 ;; esac
    [ "$got" != "$want" ] || continue
    case $d in dxmt) n="My DXMT fork" ;; mullion) n="Mullion" ;; ntdll) n="My ntdll.so" ;; macdrv) n="My Mac driver" ;; mmdevapi) n="My mmdevapi.dll" ;; fex) n="My FEX" ;; *) n="My KosmicKrisp" ;; esac
    got_label=$(engine_label "$got")
    want_label="$ENGINE_TITLE"
    if [ "$want" = "$ENGINE_DEV_SHA256" ] && [ "$got" = "$ENGINE_PIN_SHA256" ]; then
      got_label="$ENGINE_TITLE (runtime archive)"
      want_label="$ENGINE_TITLE (dev archive)"
    fi
    echo "$n in this app is built for $got_label, not for $want_label, so none of my files go into the engine."
    return
  done
}

# engine_matches <dir> [installed]: the unpacked engine is the expected build: a real
# Contents/SharedSupport/wine directory inside wine.app, the loader's and winerealloc.dylib's
# sha256, the engine's own ntdll.so, winemac.so and win32u.so (in place, or next to mine as
# <file>.engine: every file of unix_lib's rows), FEX's three files and KosmicKrisp (the same,
# FEX_FILES and KK_FILE), and wine.app's signature (codesign reads it and starts nothing).
# On a fresh unpack (no second argument), wine.app is untouched and codesign --verify --strict
# verifies the whole sealed Mach9 bundle. Once installed (second argument "installed", from
# Repair), my files have been overlaid inside wine.app/Contents/SharedSupport/wine/lib/ and my
# loader may hold SharedSupport while wine.app.engine holds Mach9's bundle without it: my loader's
# signature is verified without SharedSupport, and Mach9's loader is verified by its pinned
# MacOS/wine and winerealloc.dylib hashes, codesign --verify --ignore-resources (so damaged
# Info.plist or signatures are still caught without tripping on overlaid SharedSupport files),
# winerealloc.dylib's signature and wine.app's identity.
engine_matches() {
  local app="$1/$ENGINE_LOADER_APP" mode="${2:-fresh}" k f u="$1/lib/wine/aarch64-unix"
  real_dir "$app/Contents/SharedSupport/wine" || return 1
  if [ "$(loader_id "$app")" = "$LOADER_ID" ]; then
    loader_signed_installed "$app" "$LOADER_ID" "$LOADER_TEAM" || return 1
    app="$app.engine"
  fi
  [ "$(sha256 "$app/Contents/MacOS/wine" 2>/dev/null)" = "$ENGINE_LOADER_SHA256" ] || return 1
  [ "$(sha256 "$app/Contents/Frameworks/winerealloc.dylib" 2>/dev/null)" = "$ENGINE_WINEREALLOC_SHA256" ] || return 1
  for k in $UNIX_LIBS; do
    unix_lib "$k"
    for f in $LIB_FILES; do
      [ "$(sha256 "$u/$f" 2>/dev/null)" = "$(lib_pin "$f")" ] || [ "$(sha256 "$u/$f.engine" 2>/dev/null)" = "$(lib_pin "$f")" ] || return 1
    done
  done
  [ "$(sha256 "$1/$MMDEVAPI_FILE" 2>/dev/null)" = "$ENGINE_MMDEVAPI_SHA256" ] || [ "$(sha256 "$1/$MMDEVAPI_FILE.engine" 2>/dev/null)" = "$ENGINE_MMDEVAPI_SHA256" ] || return 1
  for k in $FEX_FILES; do
    [ "$(sha256 "$1/lib/wine/$k" 2>/dev/null)" = "$(fex_pin "$k")" ] || [ "$(sha256 "$1/lib/wine/$k.engine" 2>/dev/null)" = "$(fex_pin "$k")" ] || return 1
  done
  [ "$(sha256 "$1/$KK_FILE" 2>/dev/null)" = "$ENGINE_KK_SHA256" ] || [ "$(sha256 "$1/$KK_FILE.engine" 2>/dev/null)" = "$ENGINE_KK_SHA256" ] || return 1
  if [ "$mode" = installed ]; then
    codesign --verify --ignore-resources "$app" >>"$LOGFILE" 2>&1 || return 1
    loader_signed_dylib "$app/Contents/Frameworks/winerealloc.dylib" "$ENGINE_TEAM" || return 1
    loader_identity "$app" "$ENGINE_LOADER_ID" "$ENGINE_TEAM"
  else
    loader_signed "$app" "$ENGINE_LOADER_ID" "$ENGINE_TEAM"
  fi
}
# loader_identity <path> <identifier> <team>: codesign -dv reports that identifier and team
loader_identity() {
  local info
  info=$(codesign -dv "$1" 2>&1) || return 1
  printf '%s\n' "$info" | grep -qx "Identifier=$2" &&
    printf '%s\n' "$info" | grep -qx "TeamIdentifier=$3"
}
# loader_signed <wine.app> <identifier> <team>: its signature is valid, with that identifier, by
# that team (codesign reads it and starts nothing)
loader_signed() {
  codesign --verify --strict "$1" >>"$LOGFILE" 2>&1 || return 1
  loader_identity "$1" "$2" "$3"
}
# loader_signed_dylib <dylib> <team>: standalone dylib signature is valid, by that team
loader_signed_dylib() {
  local info
  codesign --verify --strict "$1" >>"$LOGFILE" 2>&1 || return 1
  info=$(codesign -dv "$1" 2>&1) || return 1
  printf '%s\n' "$info" | grep -qx "TeamIdentifier=$2"
}
# loader_signed_installed <wine.app> <identifier> <team>: verifies my loader's sealed bundle
# signature without Contents/SharedSupport (which scripts/release.sh never sealed in it)
loader_signed_installed() {
  local tmp item rc=0
  tmp=$(mktemp -d) || return 1
  mkdir -p "$tmp/wine.app/Contents" || { safe_rm --quiet "$tmp"; return 1; }
  for item in "$1/Contents"/* "$1/Contents"/.[!.]* "$1/Contents"/..?*; do
    there "$item" || continue
    [ "${item##*/}" != SharedSupport ] || continue
    ditto "$item" "$tmp/wine.app/Contents/${item##*/}" || { safe_rm --quiet "$tmp"; return 1; }
  done
  loader_signed "$tmp/wine.app" "$2" "$3" || rc=$?
  safe_rm --quiet "$tmp"
  return "$rc"
}

# --- DXMT: my fork (components/dxmt, jdrly/dxmt built for this engine) or the engine's own
#
# Mach9's compatdb gives every process the DXGI tree lib/wine/dxgi/dxmt (its built-in dxgi=dxmt
# rule; Steam's web helper is pinned to it), and Wine loads winemetal.so from the same tree's
# aarch64-unix/. A rule can't point the game at a tree of mine: the dxgi key knows only dxmt and
# wined3d. So the app swaps the tree itself under lib/wine/dxgi (inside
# wine.app/Contents/SharedSupport/wine, leaving the loader's own files untouched). The active one is always
# lib/wine/dxgi/dxmt, and the other waits next to it:
#   dxmt.engine   the engine's own, as it ships (moved aside, never changed)
#   dxmt.fork     the engine's tree with my fork's files over it (components/dxmt: d3d11, dxgi,
#                 d3d10core and winemetal for aarch64-windows and i386-windows, winemetal.so,
#                 VERSION and the licence), marked with $DXMT_MARK. The engine's tree has
#                 aarch64-unix/winemetal.so as a link to lib/wine/aarch64-unix/winemetal.so, the
#                 one .so behind its ARM64X and i386 DLLs: mine replaces the link with its own
#                 file, so the two DXMTs never share one, and the engine's stays as it ships
#   dxmt.mullion  the same with Mullion's files (components/mullion, in a build that carries it;
#                 docs/adr/0050). Its mark starts with "Mullion ". A build without it takes any
#                 marked tree that isn't its fork for an old one and puts its fork back
# Steam's processes get the same DXMT as the game, as on 0.1.x. The setting dxmt (fork|engine|mullion)
# picks the tree; the swap happens only while no session runs or starts (apply_engine_files): at install,
# repair, set dxmt and Play.
DXGI="$ENG/lib/wine/dxgi"
DXMT_MARK=.gw2om-dxmt
# my fork's build: its VERSION's first line (git describe: v0.80-…-g<commit>), the release and
# the commit in it
first_line_into DXMT_VERSION "$COMP/dxmt/VERSION"
DXMT_RELEASE="" DXMT_COMMIT=""
DXMT_PART='v([0-9]+(\.[0-9]+)+)'
if [[ "$DXMT_VERSION" =~ $DXMT_PART ]]; then DXMT_RELEASE=${BASH_REMATCH[1]}; fi
# (the last run of 7 to 40 hex digits)
DXMT_PART='[0-9a-f]{7,40}' DXMT_REST=$DXMT_VERSION
while [[ "$DXMT_REST" =~ $DXMT_PART ]]; do
  DXMT_COMMIT=${BASH_REMATCH[0]} DXMT_REST=${DXMT_REST#*"${BASH_REMATCH[0]}"}
done
# Mullion's build, empty in an app without it
MULLION_VERSION=""
[ ! -f "$COMP/mullion/VERSION" ] || first_line_into MULLION_VERSION "$COMP/mullion/VERSION"
mullion_bundled() { [ -n "$MULLION_VERSION" ]; }
# dxmt_files <component>: its files, relative to components/<component>
dxmt_files() { (cd "$COMP/$1" 2>/dev/null && find . -type f | sed 's|^\./||' | LC_ALL=C sort); }
# dxmt_tree <dir>: engine (the engine's own DXMT: its d3d11.dll and winemetal.so), fork (mine, this
# app's build), oldfork (mine, another build: an earlier version of the app), mullion and oldmullion
# (the same for Mullion), other, none. An
# answer dxmt_look has remembered in this run comes from DXMT_SEEN, without reading the files again.
dxmt_tree_into() { # <variable> <dir>
  local _dxmt_tree=${DXMT_SEEN#*"$NL$2="}
  if [ "$_dxmt_tree" != "$DXMT_SEEN" ]; then _dxmt_tree=${_dxmt_tree%%"$NL"*}; else _dxmt_tree=$(dxmt_tree "$2"); fi
  printf -v "$1" %s "$_dxmt_tree"
}
dxmt_tree() {
  local t=$1 f m s=${DXMT_SEEN#*"$NL$1="}
  if [ "$s" != "$DXMT_SEEN" ]; then echo "${s%%"$NL"*}"; return; fi
  [ -d "$t" ] || { echo none; return; }
  if [ ! -e "$t/$DXMT_MARK" ] && [ "$(sha256 "$t/aarch64-windows/d3d11.dll" 2>/dev/null)" = "$ENGINE_D3D11_SHA256" ] &&
    [ "$(sha256 "$t/aarch64-unix/winemetal.so" 2>/dev/null)" = "$ENGINE_WINEMETAL_SHA256" ]; then
    echo engine; return
  fi
  [ -f "$t/$DXMT_MARK" ] || { echo other; return; }
  first_line_into m "$t/$DXMT_MARK"
  case "$m" in
    "Mullion "*)
      mullion_bundled || { echo oldmullion; return; }
      for f in $(dxmt_files mullion); do cmp -s "$COMP/mullion/$f" "$t/$f" || { echo oldmullion; return; }; done
      echo mullion
      return ;;
  esac
  for f in $(cd "$COMP/dxmt" 2>/dev/null && find . -type f); do cmp -s "$COMP/dxmt/$f" "$t/$f" || { echo oldfork; return; }; done
  echo fork
}
# dxmt_look <dir>: dxmt_tree's answer for <dir>, remembered for the rest of this run. My fork's build
# is tens of MB, and Play and status ask for the active tree up to five times, mostly from $(…),
# whose variables die with it: so the command's own shell calls this first, and the $(…) after it
# inherit DXMT_SEEN. dxmt_switch forgets the answers when it changes a tree.
DXMT_SEEN=""
dxmt_look() {
  case "$DXMT_SEEN" in *"$NL$1="*) return ;; esac
  DXMT_SEEN="$DXMT_SEEN$NL$1=$(dxmt_tree "$1")"
}
# dxmt_in_use: the DXMT the next process loads (fork, engine or mullion; without an engine, the
# setting's)
dxmt_in_use_into() { # <variable>
  local _dxmt_in_use
  dxmt_tree_into _dxmt_in_use "$DXGI/dxmt"
  case "$_dxmt_in_use" in engine) ;; none) setting_into _dxmt_in_use dxmt ;; mullion|oldmullion) _dxmt_in_use=mullion ;; *) _dxmt_in_use=fork ;; esac
  printf -v "$1" %s "$_dxmt_in_use"
}
dxmt_in_use() { local v; dxmt_in_use_into v; printf '%s\n' "$v"; }
# dxmt_cache: the game's shader cache for that DXMT
dxmt_cache() {
  local v
  dxmt_in_use_into v
  case "$v" in engine) echo "$DXMT_CACHE" ;; mullion) echo "$MULLION_CACHE" ;; *) echo "$DXMT_CACHE_FORK" ;; esac
}
# dxmt_label <fork|engine|mullion>: what the window and the log call it
dxmt_label() {
  case "$1" in
    engine) echo "the engine's own DXMT (athei/dxmt $ENGINE_DXMT)" ;;
    mullion) echo "Mullion (${MULLION_VERSION:-another build})" ;;
    *) echo "my DXMT fork ($DXMT_VERSION)" ;;
  esac
}

# Graphics in the engine: yes (the DXMT tree Settings asks for is the active one), switch (it is
# not, and the engine's own tree is there to make it from: apply_engine_files swaps them at the next
# chance), other (something else: Repair unpacks the engine again), no (no engine)
graphics_state() {
  local cur
  [ -x "$ENG/bin/wine" ] || { echo no; return; }
  dxmt_tree_into cur "$DXGI/dxmt"
  if setting_is dxmt "$cur"; then
    echo yes
  elif [ "$cur" != other ] && { [ "$cur" = engine ] || [ "$(dxmt_tree "$DXGI/dxmt.engine")" = engine ]; }; then
    echo switch
  else
    echo other
  fi
}

# dxmt_switch: the tree Settings asks for into place (the caller has made sure that no session runs
# or starts). My fork's or Mullion's tree is made first, from the engine's own; then the active tree
# goes aside (as dxmt.engine, dxmt.fork or dxmt.mullion, an earlier build of the last two away) and the wanted
# one comes in, two renames. Interrupted between them, there is no active tree, and the next
# switch puts it in.
dxmt_switch() {
  local want cur src f comp new mark
  want=$(setting dxmt)
  dxmt_look "$DXGI/dxmt"
  cur=$(dxmt_tree "$DXGI/dxmt")
  [ "$cur" != "$want" ] || return 0
  if [ "$cur" = engine ]; then src="$DXGI/dxmt"
  elif [ "$cur" != other ] && [ "$(dxmt_tree "$DXGI/dxmt.engine")" = engine ]; then src="$DXGI/dxmt.engine"
  else
    # (graphics_state says other: Play and set dxmt say Repair)
    log "DXMT: the engine's tree is neither its own nor mine; $(dxmt_label "$want") waits for Repair"
    return 0
  fi
  DXMT_SEEN="" RULE_INPUTS=""
  if [ "$want" != engine ] && [ "$(dxmt_tree "$DXGI/dxmt.$want")" != "$want" ]; then
    comp=dxmt mark=$DXMT_VERSION new="$DXGI/dxmt.$want.new"
    if [ "$want" = mullion ]; then comp=mullion mark="Mullion $MULLION_VERSION"; fi
    safe_rm "$new" "$DXGI/dxmt.$want"
    run cp -Rp "$src" "$new"
    for f in $(dxmt_files "$comp"); do
      run mkdir -p "$(dirname "$new/$f")"
      # (the engine's winemetal.so is a link into lib/wine/aarch64-unix: removed, never written through)
      run rm -f "$new/$f"
      run cp -p "$COMP/$comp/$f" "$new/$f"
    done
    if [ -z "$DRY" ]; then
      echo "$mark" >"$new/$DXMT_MARK"
      # cp -p copies the quarantine attribute of an app copied out of a browser's download (a dev
      # build is ad hoc signed, not notarized), and the engine's tree has none (install_engine)
      run xattr -dr com.apple.quarantine "$new"
    fi
    run mv "$new" "$DXGI/dxmt.$want"
  fi
  case "$cur" in
    engine|fork|mullion) safe_rm "$DXGI/dxmt.$cur"; run mv "$DXGI/dxmt" "$DXGI/dxmt.$cur" ;;
    oldfork|oldmullion) safe_rm "$DXGI/dxmt" ;;
  esac
  run mv "$DXGI/dxmt.$want" "$DXGI/dxmt"
  dxmt_look "$DXGI/dxmt"
  say "DXMT: $(dxmt_label "$want") draws the game$([ "$want" != engine ] && echo ", the engine's own kept next to it")"
}

# --- My unix libraries: files of the engine's lib/wine/aarch64-unix that a build of mine replaces,
# each key with a setting of its own (mine|engine). One row each in unix_lib:
#   <setting>) LIB=<its main file> LIB_FILES=<the set's files> LIB_COMP=<its folder in components/>
# I bundle winemac.so alone. I keep win32u.so in LIB_FILES to restore the engine's own
# from win32u.so.engine when an earlier build of mine left a replacement.
# Each engine's own file moves aside once, as <file>.engine, and only when its sha256 is the pin's
# (lib_pin); mine is copied in from the components. Every process of the bottle loads the same
# files, Steam's too, so they change only while no session runs or starts (apply_engine_files). A
# build of the app without my file (no components/<folder>) leaves the engine's own in place and
# greys the setting.
UNIX_LIBS="wine macdrv"
UNIX_DIR="$ENG/lib/wine/aarch64-unix"
unix_lib() {
  case "$1" in
    wine) LIB=ntdll.so LIB_FILES=ntdll.so LIB_COMP="$COMP/ntdll" ;;
    macdrv) LIB=winemac.so LIB_FILES="winemac.so win32u.so" LIB_COMP="$COMP/macdrv" ;;
    *) return 1 ;;
  esac
}
# lib_pin_into: the engine's own file's sha256
lib_pin_into() { # <variable> <file>
  case "$2" in
    ntdll.so) printf -v "$1" %s "$ENGINE_NTDLL_SHA256" ;;
    winemac.so) printf -v "$1" %s "$ENGINE_WINEMAC_SHA256" ;;
    win32u.so) printf -v "$1" %s "$ENGINE_WIN32U_SHA256" ;;
    *) printf -v "$1" %s "" ;;
  esac
}
lib_pin() { local v; lib_pin_into v "$1"; printf '%s\n' "$v"; }
# lib_bundled <key>: this app carries my build of it
lib_bundled() { unix_lib "$1" && [ -f "$LIB_COMP/$LIB" ]; }
# lib_commit <key>: the commit of my build in this app (its VERSION's "commit:" line)
lib_commit_into() { unix_lib "$2"; version_line_into "$1" "$LIB_COMP" "commit: "; }   # <variable> <key>
lib_commit() { unix_lib "$1"; version_line "$LIB_COMP" "commit: "; }
# lib_one <file> <path>: what <path> is, for one file of the set unix_lib last named: mine (this
# app's build of <file>), engine (the engine's own, by the pin), other (another build of mine, from
# an earlier version of the app, or anything else), none
lib_one_into() { # <variable> <file> <path>
  local _lib_one _lib_one_pin
  if [ ! -f "$3" ]; then _lib_one=none
  elif [ "$2" = "$LIB" ] && [ -f "$LIB_COMP/$2" ] && cmp -s "$LIB_COMP/$2" "$3"; then _lib_one=mine
  else
    lib_pin_into _lib_one_pin "$2"
    if [ "$(sha256 "$3")" = "$_lib_one_pin" ]; then _lib_one=engine; else _lib_one=other; fi
  fi
  printf -v "$1" %s "$_lib_one"
}
lib_one() { local v; lib_one_into v "$1" "$2"; printf '%s\n' "$v"; }
lib_target() { if [ "$2" = mine ] && [ "$1" = "$LIB" ]; then echo mine; else echo engine; fi; }
# lib_file <key>: the set in the engine: mine or engine when every file is, none when none is there
# (between the renames of a single file), other when its main file is another build of mine and
# the rest are that build's or the engine's own (an earlier version of the app), mix otherwise (a
# switch cut short, or my file next to the engine's own other half). A file this app has no build
# of counts only when it isn't the engine's own.
lib_file_into() { # <variable> <key>
  if [ -n "$RULE_INPUTS" ]; then
    if [ "$2" = wine ]; then printf -v "$1" %s "$WINE_FILE"; else printf -v "$1" %s "$MACDRV_FILE"; fi
  else
    printf -v "$1" %s "$(lib_file "$2")"
  fi
}
lib_file() {
  if [ -n "$RULE_INPUTS" ]; then
    if [ "$1" = wine ]; then echo "$WINE_FILE"; else echo "$MACDRV_FILE"; fi
    return
  fi
  local f t first=yes m=yes e=yes n=yes o=yes
  unix_lib "$1"
  for f in $LIB_FILES; do
    lib_one_into t "$f" "$UNIX_DIR/$f"
    if [ "$f" = "$LIB" ]; then [ "$t" = mine ] || m=no; else [ "$t" = engine ] || m=no; fi
    [ "$t" = engine ] || e=no
    if [ "$t" != engine ] || [ "$f" = "$LIB" ]; then [ "$t" = none ] || n=no; fi
    if [ -n "$first" ]; then [ "$t" = other ] || o=no; first=""
    elif [ "$t" != other ] && [ "$t" != engine ]; then o=no
    fi
  done
  if [ $e = yes ]; then echo engine
  elif [ $m = yes ]; then echo mine
  elif [ $n = yes ]; then echo none
  elif [ $o = yes ]; then echo other
  else echo mix
  fi
}
# lib_want <key>: the set the setting asks for (engine without my build in the app)
lib_want_into() { # <variable> <key>
  if lib_bundled "$2" && setting_is "$2" mine; then printf -v "$1" %s mine; else printf -v "$1" %s engine; fi
}
lib_want() { local v; lib_want_into v "$1"; printf '%s\n' "$v"; }
# lib_in_use <key>: the set the next process loads (lib_file; without an engine, or between a
# single file's renames, the one it will be)
lib_in_use_into() { # <variable> <key>
  local _lib_in_use
  lib_file_into _lib_in_use "$2"
  [ "$_lib_in_use" != none ] || lib_want_into _lib_in_use "$2"
  printf -v "$1" %s "$_lib_in_use"
}
lib_in_use() { local v; lib_in_use_into v "$1"; printf '%s\n' "$v"; }
# lib_commit_of <key> <mine|engine|other|mix|none>: that set's commit (mine: my build's; engine: the
# engine's Wine)
lib_commit_of() { case "$2" in mine) lib_commit "$1" ;; engine) echo "$ENGINE_WINE" ;; esac; }
# lib_release_of_into: <key> <mine|engine|other|mix|none>: the Wine release my build is on (12.0-rc2 from the
# first line of its VERSION, git describe: wine-12.0-rc2-…-g<commit>); empty for the others
lib_release_of_into() { # <variable> <key> <set>
  local _lib_release_of="" _lib_release_of_re='wine-([0-9]+(\.[0-9]+)+(-rc[0-9]+)?)'
  if [ "$3" = mine ]; then
    unix_lib "$2"
    first_line_into _lib_release_of "$LIB_COMP/VERSION"
    if [[ "$_lib_release_of" =~ $_lib_release_of_re ]]; then _lib_release_of=${BASH_REMATCH[1]}; else _lib_release_of=""; fi
  fi
  printf -v "$1" %s "$_lib_release_of"
}
# lib_label <key> <mine|engine|mix|other>: what the window and the log call it
lib_label() {
  unix_lib "$1"
  case "$2" in
    mine) echo "my $LIB (jdrly/wine $(lib_commit "$1" | cut -c1-11))" ;;
    engine) echo "the engine's own $LIB (athei/wine $ENGINE_WINE)" ;;
    mix) echo "a mix of mine and the engine's own ${LIB_FILES// / and }" ;;
    *) echo "another $LIB" ;;
  esac
}
# lib_kept <key>: each of the engine's own files of the set is in place or next to it as
# <file>.engine
lib_kept() {
  local f
  unix_lib "$1"
  for f in $LIB_FILES; do
    [ "$(lib_one "$f" "$UNIX_DIR/$f")" = engine ] || [ "$(lib_one "$f" "$UNIX_DIR/$f.engine")" = engine ] || return 1
  done
}
# lib_state <key>: yes (the set the setting asks for is in place), switch (it is not, and the
# engine's own files are there to make it from: apply_engine_files puts it in at the next chance),
# other (one of the engine's own is nowhere: Repair unpacks the engine again), no (no engine)
lib_state() {
  [ -x "$ENG/bin/wine" ] || { echo no; return; }
  local file want
  lib_file_into file "$1"
  lib_want_into want "$1"
  if [ "$file" = "$want" ]; then echo yes
  elif lib_kept "$1"; then echo switch
  else echo other
  fi
}
# lib_neither <key>: the warning for lib_state other
lib_neither() {
  unix_lib "$1"
  echo "The engine's $LIB is neither its own nor mine. Click Repair."
}
# lib_switch <key>: the set the setting asks for into place (the caller has made sure that no
# session runs or starts). To mine: my files copied next to theirs (<file>.new) first, then, file by
# file, the engine's own aside as <file>.engine when it is the one in place, and mine in. To the
# engine's own: a rename a file. A file already right is left as it is, so the next switch finishes
# one cut short; until then the set is a mix, which Play never starts on.
lib_switch() {
  local want cur f p todo=""
  unix_lib "$1"
  want=$(lib_want "$1")
  cur=$(lib_file "$1")
  # (copies a switch to mine cut short left, whichever way this one goes)
  for f in $LIB_FILES; do [ ! -e "$UNIX_DIR/$f.new" ] || run rm -f "$UNIX_DIR/$f.new"; done
  [ "$cur" != "$want" ] || return 0
  if ! lib_kept "$1"; then
    # (lib_state says other: Play and set say Repair)
    log "$LIB: the engine's own isn't in place or next to it for each; $(lib_label "$1" "$want") waits for Repair"
    return 0
  fi
  [ "$cur" != mix ] || say "${LIB_FILES// / and }: $(lib_label "$1" mix) in the engine, a switch cut short; finishing the switch to $(lib_label "$1" "$want")"
  for f in $LIB_FILES; do [ "$(lib_one "$f" "$UNIX_DIR/$f")" = "$(lib_target "$f" "$want")" ] || todo="$todo $f"; done
  for f in $todo; do
    [ "$(lib_target "$f" "$want")" = mine ] || continue
    run cp -p "$LIB_COMP/$f" "$UNIX_DIR/$f.new"
    # (cp -p copies the quarantine attribute of an app copied out of a browser's download)
    [ -n "$DRY" ] || xattr -d com.apple.quarantine "$UNIX_DIR/$f.new" 2>/dev/null || true
  done
  for f in $todo; do
    p="$UNIX_DIR/$f"
    if [ "$(lib_target "$f" "$want")" = engine ]; then
      run mv -f "$p.engine" "$p"
    else
      [ "$(lib_one "$f" "$p")" != engine ] || run mv -f "$p" "$p.engine"
      run mv -f "$p.new" "$p"
    fi
  done
  if [ "$want" = engine ]; then say "$LIB: $(lib_label "$1" engine) is in the engine"
  else say "$LIB: $(lib_label "$1" mine) is in the engine, the engine's own kept next to it as $LIB.engine"
  fi
}

# --- My mmdevapi.dll: ARM64X PE DLL (components/mmdevapi, jdrly/wine built for this engine) or the
# engine's own
#
# Blish HUD's NAudio gets E_NOTIMPL unregistering an audio session notification on Mach9's own
# mmdevapi.dll (#388). My Wine fork fixes it in lib/wine/aarch64-windows/mmdevapi.dll (mode 644);
# the i386 file stays the engine's. The wine setting (mine|engine) switches it alongside ntdll.so
# (its only off switch, fork ADR 0006): mine goes in whenever this app carries it and wine=mine,
# the engine's own moved aside once as mmdevapi.dll.engine after matching ENGINE_MMDEVAPI_SHA256,
# and a build without components/mmdevapi leaves the engine's own in place (or puts it back).
MMDEVAPI_FILE=lib/wine/aarch64-windows/mmdevapi.dll
MMDEVAPI_COMP="$COMP/mmdevapi"
MMDEVAPI_PATH="$ENG/$MMDEVAPI_FILE"
# mmdevapi_bundled: this app carries my mmdevapi.dll
mmdevapi_bundled() { [ -f "$MMDEVAPI_COMP/mmdevapi.dll" ]; }
# mmdevapi_commit: the commit of my mmdevapi.dll in this app (its VERSION's "commit:" line)
mmdevapi_commit() { version_line "$MMDEVAPI_COMP" "commit: "; }
# mmdevapi_file <path>: what <path> is: mine (this app's build), engine (the engine's own, by the
# pin), other (another build of mine, from an earlier version of the app, or anything else), none
mmdevapi_file() {
  if [ ! -f "$1" ]; then echo none
  elif mmdevapi_bundled && cmp -s "$MMDEVAPI_COMP/mmdevapi.dll" "$1"; then echo mine
  elif [ "$(sha256 "$1")" = "$ENGINE_MMDEVAPI_SHA256" ]; then echo engine
  else echo other
  fi
}
# mmdevapi_want: mine when this app carries it and wine=mine, else the engine's own
mmdevapi_want() { if mmdevapi_bundled && setting_is wine mine; then echo mine; else echo engine; fi; }
# mmdevapi_label <mine|engine|other>: what the log and notices call it
mmdevapi_label() {
  case "$1" in
    mine) echo "my mmdevapi.dll (jdrly/wine $(mmdevapi_commit | cut -c1-11))" ;;
    engine) echo "the engine's own mmdevapi.dll (athei/wine $ENGINE_WINE)" ;;
    *) echo "another mmdevapi.dll" ;;
  esac
}
# mmdevapi_kept: the engine's own file is in place or next to it as mmdevapi.dll.engine
mmdevapi_kept() { [ "$(mmdevapi_file "$MMDEVAPI_PATH")" = engine ] || [ "$(mmdevapi_file "$MMDEVAPI_PATH.engine")" = engine ]; }
# mmdevapi_state: yes (the mmdevapi.dll mmdevapi_want names is in place), switch (it is not, and
# the engine's own file is there to make it from: apply_engine_files puts it in at the next
# chance), other (the engine's own is nowhere: Repair unpacks the engine again), no (no engine)
mmdevapi_state() {
  [ -x "$ENG/bin/wine" ] || { echo no; return; }
  if [ "${1:-$(mmdevapi_file "$MMDEVAPI_PATH")}" = "$(mmdevapi_want)" ]; then echo yes
  elif mmdevapi_kept; then echo switch
  else echo other
  fi
}
# mmdevapi_switch: the mmdevapi.dll mmdevapi_want names into place (the caller has made sure that
# no session runs or starts). To mine: my file copied next to theirs (mmdevapi.dll.new, mode 644)
# first, then the engine's own aside as mmdevapi.dll.engine when it is the one in place, and mine
# in. To the engine's own: a rename.
mmdevapi_switch() {
  local want cur
  want=$(mmdevapi_want)
  cur=$(mmdevapi_file "$MMDEVAPI_PATH")
  # (a copy a switch to mine cut short left, whichever way this one goes)
  [ ! -e "$MMDEVAPI_PATH.new" ] || run rm -f "$MMDEVAPI_PATH.new"
  [ "$cur" != "$want" ] || return 0
  if ! mmdevapi_kept; then
    # (mmdevapi_state says other: Play, set wine and Repair say so)
    log "mmdevapi.dll: the engine's own is neither in place nor next to it; $(mmdevapi_label "$want") waits for Repair"
    return 0
  fi
  if [ "$want" = engine ]; then
    run mv -f "$MMDEVAPI_PATH.engine" "$MMDEVAPI_PATH"
    say "mmdevapi.dll: $(mmdevapi_label engine) is in the engine"
    return 0
  fi
  run cp -p "$MMDEVAPI_COMP/mmdevapi.dll" "$MMDEVAPI_PATH.new"
  run chmod 644 "$MMDEVAPI_PATH.new"
  # (cp -p copies the quarantine attribute of an app copied out of a browser's download)
  [ -n "$DRY" ] || xattr -d com.apple.quarantine "$MMDEVAPI_PATH.new" 2>/dev/null || true
  [ "$cur" != engine ] || run mv -f "$MMDEVAPI_PATH" "$MMDEVAPI_PATH.engine"
  run mv -f "$MMDEVAPI_PATH.new" "$MMDEVAPI_PATH"
  say "mmdevapi.dll: $(mmdevapi_label mine) is in the engine, the engine's own kept next to it as ${MMDEVAPI_FILE##*/}.engine"
}

# --- FEX: my build (components/fex, jdrly/FEX built for this engine) or the engine's own
#
# FEX runs the game's x86_64 code. Its ARM64EC half is three files of the engine that change
# together (FEX_FILES): aarch64-windows/xtajit64.dll, the name Wine loads for an x86_64 process,
# and libarm64ecfex.dll, the same file under FEX's own name, and aarch64-unix/libarm64ecfex.so,
# which the DLL loads by name and calls by index, so the two come from one build. My build has the
# DLL once (components/fex/aarch64-windows/libarm64ecfex.dll), and both names get it. Its WoW64
# half (xtajit.dll, Steam's i386 code) stays the engine's. The setting fex (mine|engine) starts at
# mine (docs/adr/0025), and `set fex engine` takes my FEX out. As for unix_lib's files, each engine's own
# file moves aside once as <file>.engine, and only when its sha256 is the pin's; mine is copied in
# from the components, only while no session runs or starts (apply_engine_files). The three can't
# change in one step: a switch copies all three of mine first ($f.new), then renames back to back.
# Cut short, it leaves a mix, which the next switch finishes and Play never starts on.
FEX_FILES="aarch64-windows/xtajit64.dll aarch64-windows/libarm64ecfex.dll aarch64-unix/libarm64ecfex.so"
FEX_COMP="$COMP/fex"
version_line_into WINE_SWITCHES "$COMP/ntdll" switches:
version_line_into MACDRV_SWITCHES "$COMP/macdrv" switches:
version_line_into FEX_NAMES "$FEX_COMP" switches:
# FEX_GATED: the features (without enable or disable) of every FEX_HOSTFEATURES value that is a
# switch of my fork: enableapflg, FEX_DEFAULTS' and DEV_SWITCHES' own
FEX_GATED="apflg "
fex_gate() { # <NAME=value>
  local f
  case "$1" in FEX_HOSTFEATURES=*) ;; *) return 0 ;; esac
  f=${1#*=},
  while [ -n "$f" ]; do
    case "$f" in enable*) f=${f#enable} ;; disable*) f=${f#disable} ;; esac
    FEX_GATED="$FEX_GATED${f%%,*} " f=${f#*,}
  done
}
for DEV_ROW in $FEX_DEFAULTS; do fex_gate "$DEV_ROW"; done
while read -r _ _ _ _ DEV_ROW _; do fex_gate "$DEV_ROW"; done <<<"$DEV_SWITCHES"
FEX_KEYS=""
for DEV_ROW in $FEX_NAMES; do FEX_KEYS="$FEX_KEYS ${DEV_ROW%%=*}"; done
FEX_DIR="$ENG/lib/wine"
# fex_src <file>: my build's file for one of FEX_FILES
fex_src() { case "$1" in *.dll) echo "$FEX_COMP/aarch64-windows/libarm64ecfex.dll" ;; *) echo "$FEX_COMP/$1" ;; esac; }
# fex_pin <file>: the engine's own file's sha256
fex_pin() { case "$1" in *.dll) echo "$ENGINE_FEX_DLL_SHA256" ;; *) echo "$ENGINE_FEX_SO_SHA256" ;; esac; }
# fex_bundled: this app carries my FEX
fex_bundled() { [ -f "$FEX_COMP/aarch64-windows/libarm64ecfex.dll" ] && [ -f "$FEX_COMP/aarch64-unix/libarm64ecfex.so" ]; }
# fex_commit: the commit of my FEX in this app (its VERSION's "commit:" line)
fex_commit() { version_line "$FEX_COMP" "commit: "; }
# fex_file <file> <path>: what <path> is, for one of FEX_FILES: mine (this app's build), engine (the
# engine's own, by the pin), other (another build of mine, from an earlier version of the app, or
# anything else), none
fex_file() {
  local src pin
  case "$1" in
    *.dll) src=$FEX_COMP/aarch64-windows/libarm64ecfex.dll pin=$ENGINE_FEX_DLL_SHA256 ;;
    *) src=$FEX_COMP/$1 pin=$ENGINE_FEX_SO_SHA256 ;;
  esac
  if [ ! -f "$2" ]; then echo none
  elif [ -f "$src" ] && cmp -s "$src" "$2"; then echo mine
  elif [ "$(sha256 "$2")" = "$pin" ]; then echo engine
  else echo other
  fi
}
# fex_prof_id: <build id>:<age>:<SizeOfImage> of my libarm64ecfex.dll, as its VERSION's line
# "libarm64ecfex.dll: build id <32 hex> age <n>, SizeOfImage <0x hex>" writes them, or nothing
fex_prof_id() {
  sed -n 's/^libarm64ecfex\.dll: build id \([0-9a-f]\{32\}\) age \([0-9]\{1,\}\), SizeOfImage \(0x[0-9a-f]\{1,\}\)$/\1:\2:\3/p' "$FEX_COMP/VERSION" 2>/dev/null | head -1
}
# fex_fixed <id>: my FEX's VERSION names the fix on its fixes: line (jdrly/FEX ADR 0011)
fex_fixed() { in_list "$1" "$(sed -n 's/^fixes://p' "$FEX_COMP/VERSION" 2>/dev/null | head -1)"; }
# fex_want: the FEX the setting asks for (engine without my build in the app)
fex_want_into() { if fex_bundled && setting_is fex mine; then printf -v "$1" %s mine; else printf -v "$1" %s engine; fi; }   # <variable>
fex_want() { local v; fex_want_into v; printf '%s\n' "$v"; }
# fex_in_place: the FEX in the engine: mine or engine when all three files are, other when one is
# neither (an earlier build of mine, or something else), mix otherwise (some mine, some the
# engine's own or missing: a switch cut short)
fex_in_place() {
  if [ -n "$RULE_INPUTS" ]; then echo "$FEX_INSTALLED"; return; fi
  local f k all=""
  for f in $FEX_FILES; do
    k=$(fex_file "$f" "$FEX_DIR/$f")
    [ "$k" != other ] || { echo other; return; }
    [ -z "$all" ] || [ "$all" = "$k" ] || all=mix
    [ "$all" = mix ] || all=$k
  done
  case "$all" in mine|engine) echo "$all" ;; *) echo mix ;; esac
}
# fex_in_use: the FEX the next process loads (fex_in_place; without an engine, the one it will be)
fex_in_use_into() { # <variable>
  if [ ! -x "$ENG/bin/wine" ]; then fex_want_into "$1"
  elif [ -n "$RULE_INPUTS" ]; then printf -v "$1" %s "$FEX_INSTALLED"
  else printf -v "$1" %s "$(fex_in_place)"
  fi
}
fex_in_use() { local v; fex_in_use_into v; printf '%s\n' "$v"; }
# fex_label <mine|engine|mix|other>: what the window and the log call it
fex_label() {
  case "$1" in
    mine) echo "my FEX (jdrly/FEX $(fex_commit | cut -c1-11))" ;;
    engine) echo "the engine's own FEX (athei/FEX $ENGINE_FEX)" ;;
    mix) echo "a mix of my FEX and the engine's own" ;;
    *) echo "another FEX" ;;
  esac
}
# fex_kept: each of the engine's own three files is in place or next to it as <file>.engine
fex_kept() {
  local f
  for f in $FEX_FILES; do
    [ "$(fex_file "$f" "$FEX_DIR/$f")" = engine ] || [ "$(fex_file "$f" "$FEX_DIR/$f.engine")" = engine ] || return 1
  done
}
# fex_state: yes (the FEX the setting asks for is in place, all three files), switch (it is not, and
# the engine's own files are there to make it from: apply_engine_files puts it in at the next
# chance), other (the engine's own is missing: Repair unpacks the engine again), no (no engine)
fex_state() {
  [ -x "$ENG/bin/wine" ] || { echo no; return; }
  if [ "$(fex_in_place)" = "$(fex_want)" ]; then echo yes
  elif fex_kept; then echo switch
  else echo other
  fi
}
# fex_switch: the FEX the setting asks for into place (the caller has made sure that no session
# runs or starts). To mine: my three files copied next to theirs ($f.new) first, then, file by
# file, the engine's own aside as $f.engine when it is the one in place, and mine in. To the
# engine's own: three renames. A file already right is left as it is, so the next switch finishes
# one cut short.
fex_switch() {
  local want cur f p todo=""
  want=$(fex_want)
  cur=$(fex_in_place)
  # (copies a switch to mine cut short left, whichever way this one goes)
  for f in $FEX_FILES; do [ ! -e "$FEX_DIR/$f.new" ] || run rm -f "$FEX_DIR/$f.new"; done
  [ "$cur" != "$want" ] || return 0
  if ! fex_kept; then
    # (fex_state says other: Play and set say Repair)
    log "FEX: the engine's own files are neither in place nor next to them; $(fex_label "$want") waits for Repair"
    return 0
  fi
  [ "$cur" != mix ] || say "FEX: the engine's FEX files are $(fex_label mix), a switch cut short; finishing the switch to $(fex_label "$want")"
  for f in $FEX_FILES; do [ "$(fex_file "$f" "$FEX_DIR/$f")" = "$want" ] || todo="$todo $f"; done
  if [ "$want" = engine ]; then
    for f in $todo; do run mv -f "$FEX_DIR/$f.engine" "$FEX_DIR/$f"; done
    say "FEX: $(fex_label engine) is in the engine"
    return 0
  fi
  for f in $todo; do
    p="$FEX_DIR/$f"
    run cp -p "$(fex_src "$f")" "$p.new"
    # (cp -p copies the quarantine attribute of an app copied out of a browser's download)
    [ -n "$DRY" ] || xattr -d com.apple.quarantine "$p.new" 2>/dev/null || true
  done
  for f in $todo; do
    p="$FEX_DIR/$f"
    [ "$(fex_file "$f" "$p")" != engine ] || run mv -f "$p" "$p.engine"
    run mv -f "$p.new" "$p"
  done
  say "FEX: $(fex_label mine) is in the engine, the engine's own kept next to each of its three files as <file>.engine"
}

# --- KosmicKrisp: my build (components/kosmickrisp, jdrly/mesa built for this engine) or the
# engine's own
#
# KosmicKrisp is the engine's Vulkan driver, one file (KK_FILE) that Vulkan's loader opens by the
# path in share/vulkan/icd.d/kosmickrisp_mesa_icd.aarch64.json, which stays the engine's. The
# engine's own asks Metal for sparseBufferTier, which throws on macOS 26 and ends the game a few
# seconds after Play (#339); mine never asks. It has no setting: mine goes in whenever this app
# carries it, and an app without it leaves the engine's own. As for unix_lib's files, the engine's
# own moves aside once as KK_FILE.engine, and only when its sha256 is the pin's; mine is copied in
# from the components, only while no session runs or starts (apply_engine_files).
KK_FILE=lib/external/libvulkan_kosmickrisp.dylib
KK_COMP="$COMP/kosmickrisp"
KK_PATH="$ENG/$KK_FILE"
# kk_bundled: this app carries my KosmicKrisp
kk_bundled() { [ -f "$KK_COMP/libvulkan_kosmickrisp.dylib" ]; }
# kk_commit: the commit of my KosmicKrisp in this app (its VERSION's "commit:" line)
kk_commit() { version_line "$KK_COMP" "commit: "; }
# kk_file <path>: what <path> is: mine (this app's build), engine (the engine's own, by the pin),
# other (another build of mine, from an earlier version of the app, or anything else), none
kk_file() {
  if [ ! -f "$1" ]; then echo none
  elif kk_bundled && cmp -s "$KK_COMP/libvulkan_kosmickrisp.dylib" "$1"; then echo mine
  elif [ "$(sha256 "$1")" = "$ENGINE_KK_SHA256" ]; then echo engine
  else echo other
  fi
}
# kk_want: mine when this app carries it, else the engine's own
kk_want() { if kk_bundled; then echo mine; else echo engine; fi; }
# kk_in_use: the KosmicKrisp the next process loads (the file in the engine; without an engine, or
# between the renames, the one it will be)
kk_in_use() {
  local f
  f=${1:-$(kk_file "$KK_PATH")}
  if [ ! -x "$ENG/bin/wine" ] || [ "$f" = none ]; then kk_want; else echo "$f"; fi
}
# kk_label <mine|engine|other>: what the window and the log call it
kk_label() {
  case "$1" in
    mine) echo "my KosmicKrisp (jdrly/mesa $(kk_commit | cut -c1-11))" ;;
    engine) echo "the engine's own KosmicKrisp (athei/mesa $ENGINE_MESA)" ;;
    *) echo "another KosmicKrisp" ;;
  esac
}
# kk_kept: the engine's own file is in place or next to it as KK_FILE.engine
kk_kept() { [ "$(kk_file "$KK_PATH")" = engine ] || [ "$(kk_file "$KK_PATH.engine")" = engine ]; }
# kk_state: yes (the KosmicKrisp kk_want names is in place), switch (it is not, and the engine's own
# file is there to make it from: apply_engine_files puts it in at the next chance), other (the
# engine's own is nowhere: Repair unpacks the engine again), no (no engine)
kk_state() {
  [ -x "$ENG/bin/wine" ] || { echo no; return; }
  if [ "${1:-$(kk_file "$KK_PATH")}" = "$(kk_want)" ]; then echo yes
  elif kk_kept; then echo switch
  else echo other
  fi
}
# kk_switch: the KosmicKrisp kk_want names into place (the caller has made sure that no session runs
# or starts). To mine: my file copied next to theirs (KK_FILE.new) first, then the engine's own
# aside as KK_FILE.engine when it is the one in place, and mine in. To the engine's own: a rename.
kk_switch() {
  local want cur
  want=$(kk_want)
  cur=$(kk_file "$KK_PATH")
  # (a copy a switch to mine cut short left, whichever way this one goes)
  [ ! -e "$KK_PATH.new" ] || run rm -f "$KK_PATH.new"
  [ "$cur" != "$want" ] || return 0
  if ! kk_kept; then
    # (kk_state says other: Play and Repair say so)
    log "KosmicKrisp: the engine's own is neither in place nor next to it; $(kk_label "$want") waits for Repair"
    return 0
  fi
  if [ "$want" = engine ]; then
    run mv -f "$KK_PATH.engine" "$KK_PATH"
    say "KosmicKrisp: $(kk_label engine) is in the engine"
    return 0
  fi
  run cp -p "$KK_COMP/libvulkan_kosmickrisp.dylib" "$KK_PATH.new"
  # (cp -p copies the quarantine attribute of an app copied out of a browser's download)
  [ -n "$DRY" ] || xattr -d com.apple.quarantine "$KK_PATH.new" 2>/dev/null || true
  [ "$cur" != engine ] || run mv -f "$KK_PATH" "$KK_PATH.engine"
  run mv -f "$KK_PATH.new" "$KK_PATH"
  say "KosmicKrisp: $(kk_label mine) is in the engine, the engine's own kept next to it as ${KK_FILE##*/}.engine"
}

# --- The loader: mine (components/loader/wine.app) or the engine's own
#
# Every process Wine starts in the bottle runs as the loader, wine.app, Steam's web helper and the
# game too, so macOS names them by its bundle (Mission Control, Activity Monitor), and Metal keeps
# their shader cache under its bundle id. The engine's own is Mach9's: "Mach9", app.mach9.loader.
# Mine is the same binary, athei's, in a bundle of mine: "Guild Wars 2", LOADER_ID, my profile for
# the cross-architecture entitlement embedded, signed with my Developer ID by scripts/release.sh
# (docs/adr/0033). The ad hoc dev builds from GitHub's runners can't carry it. It has no setting:
# mine goes in whenever this app carries it, the engine's own moved aside once as wine.app.engine,
# and an app without it leaves the loader in place as it is, mine from an earlier release too.
#
# Metal's cache is $(getconf DARWIN_USER_CACHE_DIR)<bundle id>/: com.apple.metal (the compiled
# shaders) and com.apple.metalfe (its front end's modules), keyed by hashes of what it compiles and
# not by the bundle id, so a renamed folder is still hit. Once my loader is in place, the cache
# follows it (metal_follow): those two renamed from app.mach9.loader/ into LOADER_ID's folder,
# never copied. app.mach9.loader/ stays, with its com.apple.gpuarchiver, which Metal no longer
# reads. A LOADER_ID folder there before (0.1.x's Game Mode bundle had that id) is renamed aside to
# <it>.0.1 first, and kept; if that is there too, it stays and my loader uses it. METAL_RECORD
# says the folder is mine ("mine") and the move is done ("moved").
#
# Both happen while nothing of the engine runs, leftovers included (loader_settle). Each rename
# leaves a state the next one can tell from the disk, so one cut short is finished from there
# (loader_mend, then metal_follow) before any Wine starts: by the next install lock (lock), status
# and Play (through recover) and apply_engine_files. wine_do and launch refuse to start Wine on a
# loader of mine whose cache hasn't followed, or with no loader in place (loader_settled).
LOADER_APP="$ENG/$ENGINE_LOADER_APP"
LOADER_COMP="$COMP/loader/wine.app"
LOADER_ID=cz.jandrly.gw2onmac.game
LOADER_TEAM=3JT82CY6ZK
# kept, by Uninstall too: Metal's LOADER_ID folder is this app's ("mine"), and the cache has moved
# into it ("moved", the last line)
METAL_RECORD="$APPDIR/metal-cache-moved"
METAL_PARTS="com.apple.metal com.apple.metalfe"
# macOS's tool that records a bundle in LaunchServices (ls_register). A sandbox never gets the
# real one, only the stand-in GW2_ON_MAC_LSREGISTER names, if any
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
[ -z "$ROOT" ] || LSREGISTER="${GW2_ON_MAC_LSREGISTER:-}"
# loader_bundled: this app carries my loader
loader_bundled() { [ -f "$LOADER_COMP/Contents/MacOS/wine" ]; }
# loader_id <wine.app>: its bundle id
loader_id() { plutil -extract CFBundleIdentifier raw -o - "$1/Contents/Info.plist" 2>/dev/null || true; }
# loader_file <wine.app>: what it is: app (this app's loader, file for file outside SharedSupport),
# mine (another loader of mine: an earlier release's), engine (the engine's own, by the pin), other, none
loader_file() {
  if [ ! -f "$1/Contents/MacOS/wine" ]; then echo none
  elif loader_bundled && diff -rq -x SharedSupport "$LOADER_COMP" "$1" >/dev/null 2>&1; then echo app
  elif [ "$(loader_id "$1")" = "$LOADER_ID" ]; then echo mine
  elif [ "$(sha256 "$1/Contents/MacOS/wine")" = "$ENGINE_LOADER_SHA256" ]; then echo engine
  else echo other
  fi
}
# metal_cache <bundle id>: Metal's cache folder for it (1 without the per-user cache folder)
metal_cache() {
  local d
  d=$(getconf DARWIN_USER_CACHE_DIR 2>/dev/null) || return 1
  case "$d" in /*/) echo "$d$1" ;; *) return 1 ;; esac
}
there() { [ -e "$1" ] || [ -L "$1" ]; }
real_dir() { [ -d "$1" ] && [ ! -L "$1" ]; }
metal_moved() { [ "$(tail -1 "$METAL_RECORD" 2>/dev/null)" = moved ]; }
# loader_unsettled: a switch or a cache move is unfinished (what loader_settle finishes).
# Pre-0.8.0 engines kept wine.app under lib/wine/aarch64-unix/, not at $ENG/wine.app, so without
# staging directories (.copy/.new/.old) only this engine's .gw2om-source expects $LOADER_APP.
loader_unsettled() {
  [ -d "${LOADER_APP%/*}" ] || return 1
  if there "$LOADER_APP.copy" || there "$LOADER_APP.new" || there "$LOADER_APP.old"; then return 0; fi
  [ "$(cat "$ENG/.gw2om-source" 2>/dev/null || true)" = "$ENGINE_SHA256" ] || return 1
  if ! there "$LOADER_APP" || ! real_dir "$LOADER_APP/Contents/SharedSupport"; then return 0; fi
  case "$(loader_file "$LOADER_APP")" in app|mine) ! metal_moved ;; *) return 1 ;; esac
}

# ls_register -f|-u <bundle>: the bundle recorded in LaunchServices again, or taken out of it. Never
# in a dry run; a failure changes only what macOS shows.
ls_register() {
  [ -z "$DRY" ] && [ -n "$LSREGISTER" ] || return 0
  "$LSREGISTER" "$1" "$2" >/dev/null 2>&1 || true
}
# loader_register: the loader in place recorded in LaunchServices again, which would keep the record
# of the loader that was there before, with no icon (docs/adr/0044)
loader_register() { ls_register -f "$LOADER_APP"; }

# identity_plist: IDENTITY_APP's Info.plist, with a key for each icon file this app has
identity_plist() {
  local s='\t<key>%s</key>\n\t<string>%s</string>\n'
  echo '<?xml version="1.0" encoding="UTF-8"?>'
  echo '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
  echo '<plist version="1.0">'
  echo '<dict>'
  # shellcheck disable=SC2059
  { printf "$s" CFBundleIdentifier "$IDENTITY_ID" CFBundleName "$IDENTITY_NAME" CFBundleDisplayName "$IDENTITY_NAME" \
      CFBundlePackageType APPL CFBundleShortVersionString 0 CFBundleVersion 0
    [ ! -s "$RES/Assets.car" ] || printf "$s" CFBundleIconName AppIcon
    [ ! -s "$RES/AppIcon.icns" ] || printf "$s" CFBundleIconFile AppIcon.icns
    printf "$s" LSApplicationCategoryType public.app-category.games; }
  printf '\t<key>%s</key>\n\t<true/>\n' LSSupportsGameMode GCSupportsGameMode
  echo '</dict>'
  echo '</plist>'
}
# identity_make <folder>: IDENTITY_APP made there; identity_whole <folder>: it is this app's, the icons
# and Info.plist byte for byte
identity_make() {
  local f
  mkdir -p "$1/Contents/Resources" || return 1
  for f in Assets.car AppIcon.icns; do [ ! -s "$RES/$f" ] || cp "$RES/$f" "$1/Contents/Resources/$f" || return 1; done
  identity_plist >"$1/Contents/Info.plist"
}
identity_whole() {
  local f
  identity_plist | cmp -s - "$1/Contents/Info.plist" || return 1
  for f in Assets.car AppIcon.icns; do [ ! -s "$RES/$f" ] || cmp -s "$RES/$f" "$1/Contents/Resources/$f" || return 1; done
}
# identity_stage: IDENTITY_APP made, or made again when it isn't this app's any more, and registered.
# macOS keeps the blank icon of a bundle id it once met without one, whatever comes later
# (docs/adr/0045), so this id never exists without an icon: the bundle is made whole as <it>.new,
# whose name isn't an app's, renamed into place and only then registered. An app without
# an icon file makes none. The one before goes aside as <it>.old, an empty folder the first time,
# and goes last: while it is there, the next call does it all again. A failure stops nothing: without
# the bundle the game's rule doesn't name one (app_identity).
identity_stage() {
  local new="$IDENTITY_APP.new" old="$IDENTITY_APP.old"
  [ -s "$RES/Assets.car" ] || [ -s "$RES/AppIcon.icns" ] || return 0
  if real_dir "$IDENTITY_APP" && ! there "$new" && ! there "$old" && identity_whole "$IDENTITY_APP"; then return 0; fi
  if [ -n "$DRY" ]; then echo "[dry-run] $IDENTITY_APP ($IDENTITY_ID) with the app's icon"; return 0; fi
  if ! { safe_rm --quiet "$new" "$old" && identity_make "$new" && identity_whole "$new"; } 2>>"$LOGFILE"; then
    log "$IDENTITY_APP couldn't be made"
    safe_rm --quiet "$new" || true
    return 0
  fi
  # (cp takes the quarantine attribute of an app copied out of a browser's download along)
  xattr -dr com.apple.quarantine "$new" 2>/dev/null || true
  if there "$IDENTITY_APP"; then rename_dir "$IDENTITY_APP" "$old"; else mkdir "$old"; fi &&
    rename_dir "$new" "$IDENTITY_APP" || { log "$IDENTITY_APP couldn't be renamed into place"; return 0; }
  test_pause identity-in-place
  ls_register -f "$IDENTITY_APP"
  safe_rm --quiet "$old" || true
  log "$IDENTITY_APP ($IDENTITY_ID) made with the app's icon"
}
# identity_remove: IDENTITY_APP taken out of LaunchServices and removed, with what a staging cut
# short left (Uninstall, and an install that failed)
identity_remove() {
  ! there "$IDENTITY_APP" || ls_register -u "$IDENTITY_APP"
  safe_rm "$IDENTITY_APP" "$IDENTITY_APP.new" "$IDENTITY_APP.old" || true
}
# identity_orphan: it goes when an install that failed or was killed left neither an engine nor a
# manifest behind
identity_orphan() { [ -f "$MANIFEST" ] || there "$ENG" || identity_remove; }

# loader_switch: this app's loader into place (the caller has made sure that nothing of the engine
# runs, and mended what a switch before left): copied next to it as wine.app.copy, renamed to
# wine.app.new once whole, Contents/SharedSupport (a real directory; Wine's ntdll.so resolves
# wineloader via realpath_dirname(ntdll.so)) moved from wine.app into wine.app.new, the loader in
# place renamed aside (wine.app.engine for the engine's own, else wine.app.old, which goes), and
# wine.app.new into its place, then registered (loader_register). 1 if it can't be done now.
loader_switch() {
  local cur a
  if [ -n "$DRY" ]; then
    ! loader_bundled || [ "$(loader_file "$LOADER_APP")" = app ] || echo "[dry-run] my loader ($LOADER_ID) into the engine"
    return 0
  fi
  loader_bundled || return 0
  cur=$(loader_file "$LOADER_APP")
  case "$cur" in
    app) return 0 ;;
    engine|mine) ;;
    *) log "The loader in the engine is neither its own nor mine ($cur); mine waits for Repair"; return 0 ;;
  esac
  real_dir "$LOADER_APP/Contents/SharedSupport" || { log "The loader in the engine has no SharedSupport folder; mine waits for Repair"; return 1; }
  # (Metal's cache follows right after: without the per-user cache folder the switch waits)
  metal_cache "$LOADER_ID" >/dev/null || { log "Metal's cache: no per-user cache folder (getconf DARWIN_USER_CACHE_DIR), so the loader waits"; return 1; }
  run ditto "$LOADER_COMP" "$LOADER_APP.copy" || { safe_rm --quiet "$LOADER_APP.copy"; return 1; }
  # (ditto copies the quarantine attribute of an app copied out of a browser's download)
  xattr -dr com.apple.quarantine "$LOADER_APP.copy" 2>/dev/null || true
  rename_dir "$LOADER_APP.copy" "$LOADER_APP.new" || return 1
  ! there "$LOADER_APP.new/Contents/SharedSupport" || { log "My loader bundle unexpectedly contains SharedSupport"; safe_rm --quiet "$LOADER_APP.new"; return 1; }
  if [ "$cur" = engine ]; then
    a=engine
    # (a copy of it left next to it: the one in place is the same; never remove one holding SharedSupport)
    [ "$(loader_file "$LOADER_APP.engine")" != engine ] || there "$LOADER_APP.engine/Contents/SharedSupport" || safe_rm --quiet "$LOADER_APP.engine"
  else
    a=old
  fi
  if there "$LOADER_APP.$a"; then
    log "the loader in the engine couldn't be renamed aside ($LOADER_APP.$a is already there)"
    safe_rm --quiet "$LOADER_APP.new"
    return 1
  fi
  rename_dir "$LOADER_APP/Contents/SharedSupport" "$LOADER_APP.new/Contents/SharedSupport" || { log "the engine's SharedSupport couldn't be moved into my loader"; return 1; }
  test_pause loader-after-sharedsupport
  rename_dir "$LOADER_APP" "$LOADER_APP.$a" || { log "the loader in the engine couldn't be renamed aside"; return 1; }
  test_pause loader-between-renames
  rename_dir "$LOADER_APP.new" "$LOADER_APP" || { log "my loader couldn't be renamed into place"; return 1; }
  # (before wine.app.old goes: with that left, loader_mend registers it)
  loader_register
  safe_rm --quiet "$LOADER_APP.old"
  say "The loader: mine ($LOADER_ID, \"Guild Wars 2\") is in the engine$([ "$a" != engine ] || echo ", the engine's own kept next to it as wine.app.engine")"
}

# loader_mend: what a switch cut short left, told from the disk, preserving Contents/SharedSupport
# at every interruption point (never deleting any bundle that holds it):
# - wine.app.copy (never receives SharedSupport) goes
# - if wine.app exists without SharedSupport while wine.app.new holds SharedSupport (cut short after
#   moving SharedSupport and before renaming wine.app aside), rename wine.app aside first so the
#   switch finishes forward into wine.app
# - without wine.app, move the bundle holding SharedSupport (preferring wine.app.new, then .old,
#   then .engine) into place
# - then remove wine.app.new and wine.app.old only once confirmed not to hold SharedSupport
# - then register my loader if the switch was finished forward, or cut short right after it
#   (loader_register).
# 1 if a rename fails or SharedSupport is missing.
loader_mend() {
  local a reg=""
  [ -z "$DRY" ] && [ -d "${LOADER_APP%/*}" ] || return 0
  if ! there "$LOADER_APP.copy" && ! there "$LOADER_APP.new" && ! there "$LOADER_APP.old" &&
    [ "$(cat "$ENG/.gw2om-source" 2>/dev/null || true)" != "$ENGINE_SHA256" ]; then
    return 0
  fi
  if there "$LOADER_APP.copy"; then
    ! there "$LOADER_APP.copy/Contents/SharedSupport" || return 1
    safe_rm --quiet "$LOADER_APP.copy" || return 1
  fi
  if there "$LOADER_APP" && ! real_dir "$LOADER_APP/Contents/SharedSupport" &&
    real_dir "$LOADER_APP.new/Contents/SharedSupport"; then
    if [ "$(loader_file "$LOADER_APP")" = engine ]; then
      a=engine
      if [ "$(loader_file "$LOADER_APP.engine")" = engine ] && ! there "$LOADER_APP.engine/Contents/SharedSupport"; then
        safe_rm --quiet "$LOADER_APP.engine" || return 1
      fi
    else
      a=old
      if there "$LOADER_APP.old" && ! there "$LOADER_APP.old/Contents/SharedSupport"; then
        safe_rm --quiet "$LOADER_APP.old" || return 1
      fi
    fi
    if there "$LOADER_APP.$a"; then
      log "the loader: can't rename $LOADER_APP aside ($LOADER_APP.$a is already there); keeping $LOADER_APP.new with SharedSupport"
      return 1
    fi
    rename_dir "$LOADER_APP" "$LOADER_APP.$a" || return 1
  fi
  if ! there "$LOADER_APP"; then
    if [ -d "$LOADER_APP.new" ] && real_dir "$LOADER_APP.new/Contents/SharedSupport"; then
      rename_dir "$LOADER_APP.new" "$LOADER_APP" || return 1
      reg=1
    elif [ -d "$LOADER_APP.old" ] && real_dir "$LOADER_APP.old/Contents/SharedSupport"; then
      rename_dir "$LOADER_APP.old" "$LOADER_APP" || return 1
    elif [ -d "$LOADER_APP.engine" ] && real_dir "$LOADER_APP.engine/Contents/SharedSupport"; then
      rename_dir "$LOADER_APP.engine" "$LOADER_APP" || return 1
    elif [ -d "$LOADER_APP.new" ]; then
      rename_dir "$LOADER_APP.new" "$LOADER_APP" || return 1
      reg=1
    elif [ -d "$LOADER_APP.old" ]; then
      rename_dir "$LOADER_APP.old" "$LOADER_APP" || return 1
    elif [ -d "$LOADER_APP.engine" ]; then
      rename_dir "$LOADER_APP.engine" "$LOADER_APP" || return 1
    fi
    [ -x "$LOADER_APP/Contents/MacOS/wine" ] && real_dir "$LOADER_APP/Contents/SharedSupport" || return 1
    log "the loader: a switch cut short mended ($(loader_file "$LOADER_APP") in place)"
  fi
  if there "$LOADER_APP" && ! real_dir "$LOADER_APP/Contents/SharedSupport"; then
    if real_dir "$LOADER_APP.old/Contents/SharedSupport"; then
      rename_dir "$LOADER_APP.old/Contents/SharedSupport" "$LOADER_APP/Contents/SharedSupport" || return 1
    elif real_dir "$LOADER_APP.engine/Contents/SharedSupport"; then
      rename_dir "$LOADER_APP.engine/Contents/SharedSupport" "$LOADER_APP/Contents/SharedSupport" || return 1
    fi
  fi
  if there "$LOADER_APP.new"; then
    ! there "$LOADER_APP.new/Contents/SharedSupport" || return 1
    safe_rm --quiet "$LOADER_APP.new" || return 1
  fi
  if there "$LOADER_APP.old"; then
    ! there "$LOADER_APP.old/Contents/SharedSupport" || return 1
    safe_rm --quiet "$LOADER_APP.old" || return 1
    reg=1
  fi
  real_dir "$LOADER_APP/Contents/SharedSupport" || return 1
  [ -z "$reg" ] || loader_register
}

# metal_follow: Metal's cache to my loader in place, unless METAL_RECORD says it has moved: the
# LOADER_ID folder renamed aside to <it>.0.1 if it is there and not mine by the record (only while
# nothing of 0.1.x runs, which may write it), the folder made and recorded as mine, the two parts
# renamed in where the folder doesn't have them (a part in both places stays in both, and my
# loader uses its own), then the record says moved. A link at either folder: nothing moves. 1 if
# a step fails or waits.
metal_follow() {
  local from to p
  [ -z "$DRY" ] || return 0
  case "$(loader_file "$LOADER_APP")" in app|mine) ;; *) return 0 ;; esac
  ! metal_moved || return 0
  from=$(metal_cache "$ENGINE_LOADER_ID") && to=$(metal_cache "$LOADER_ID") ||
    { log "Metal's cache: no per-user cache folder (getconf DARWIN_USER_CACHE_DIR)"; return 1; }
  if { there "$from" && ! real_dir "$from"; } || { there "$to" && ! real_dir "$to"; }; then
    log "Metal's cache: $from or $to is a link, so the cache stays where it is"
  else
    if there "$to" && [ "$(head -1 "$METAL_RECORD" 2>/dev/null)" != mine ]; then
      if there "$to.0.1"; then
        log "Metal's cache: $to and $to.0.1 are both there already, so the cache stays in $from and my loader uses $to"
        printf 'mine\nmoved\n' | put "$METAL_RECORD" 644
        return 0
      fi
      old_busy
      [ "$OLD_BUSY" = none ] || { log "Metal's cache: $OLD_LABEL's Wine runs ($OLD_BUSY), so $to stays until it ends"; return 1; }
      rename_dir "$to" "$to.0.1" || { log "Metal's cache: $to couldn't be renamed to $to.0.1"; return 1; }
      say "Metal's cache: $to, from $OLD_LABEL's Game Mode, renamed aside to $to.0.1"
    fi
    # (the folder recorded as mine before it is made: one made and not recorded would look like
    # 0.1.x's to a move cut short and done again)
    [ "$(head -1 "$METAL_RECORD" 2>/dev/null)" = mine ] || printf 'mine\n' | put "$METAL_RECORD" 644
    [ "$(head -1 "$METAL_RECORD" 2>/dev/null)" = mine ] || { log "couldn't write $METAL_RECORD"; return 1; }
    test_pause metal-recorded
    there "$to" || mkdir "$to" || { log "Metal's cache: couldn't make $to"; return 1; }
    for p in $METAL_PARTS; do
      real_dir "$from/$p" || continue
      if there "$to/$p"; then
        log "Metal's cache: $from/$p and $to/$p are both there; both stay, and my loader uses $to/$p"
        continue
      fi
      rename_dir "$from/$p" "$to/$p" || { log "Metal's cache: $from/$p couldn't be renamed to $to/$p"; return 1; }
      say "Metal's cache: $from/$p renamed to $to/$p"
    done
  fi
  printf 'mine\nmoved\n' | put "$METAL_RECORD" 644
  metal_moved
}

# loader_settle: what a switch or a cache move cut short left, finished (loader_mend, metal_follow)
# under the session's lock while nothing of the engine runs; else it waits. lock runs it after
# move_recover, and recover (status, Play) through lock.
loader_settle() {
  [ -z "$DRY" ] && loader_unsettled || return 0
  if ! registry_lock; then
    [ -z "$RECOVERING" ] || { unlock; recovery_busy "session or launch lock"; }
    return 0
  fi
  if [ "$(busy_of "$(proc_list)")" != none ]; then
    registry_unlock
    [ -z "$RECOVERING" ] || { unlock; recovery_busy "engine in use"; }
    return 0
  fi
  if ! { loader_mend && metal_follow; } 7>&- 8>&-; then
    log "Loader or Metal cache recovery failed"
    if [ -n "$RECOVERING" ]; then registry_unlock; unlock; die "Loader or Metal cache recovery failed."; fi
  fi
  registry_unlock
}
# loader_settled: before Wine starts (wine_do, launch): a loader in place, and Metal's cache moved
# if it is mine, or the start stops and says so. (Its caller may hold the session's lock already,
# so it takes no lock itself: lock, status, Play and apply_engine_files settle it before.)
loader_settled() {
  [ -z "$DRY" ] || return 0
  if real_dir "$LOADER_APP/Contents/SharedSupport"; then
    case "$(loader_file "$LOADER_APP")" in
      app|mine) metal_moved && return 0 ;;
      none) ;;
      *) return 0 ;;
    esac
  fi
  die "$APP_NAME couldn't finish putting its loader into the engine, so Wine doesn't start now (details in $LOGS/install.log). Quit Steam and the game, then try again, or click Repair."
}

# apply_engine_files: loader_switch once no process of the engine runs at all, then dxmt_switch,
# lib_switch for each of UNIX_LIBS, mmdevapi_switch, fex_switch and kk_switch, while no session runs
# or starts (the session's lock, as apply_registry takes it), else at the next game start that finds
# none (Play). While this app's loader can't go in, the others wait for it (loader_takes_files).
# The game's own bundle (identity_stage) goes with them, though it isn't in the engine.
# Nothing while engine_refusal says why not: the engine's files stay as they are.
apply_engine_files() {
  local k why
  if [ ! -x "$ENG/bin/wine" ]; then
    if [ -n "$DRY" ]; then
      ! loader_bundled || echo "[dry-run] my loader ($LOADER_ID) in the engine"
      echo "[dry-run] $(dxmt_label "$(setting dxmt)") as the engine's DXMT tree"
      for k in $UNIX_LIBS; do echo "[dry-run] $(lib_label "$k" "$(lib_want "$k")") in the engine"; done
      echo "[dry-run] $(mmdevapi_label "$(mmdevapi_want)") in the engine"
      echo "[dry-run] $(fex_label "$(fex_want)") in the engine"
      echo "[dry-run] $(kk_label "$(kk_want)") in the engine"
      identity_stage
    fi
    return 0
  fi
  why=$(engine_refusal)
  if [ -n "$why" ]; then
    warn "$why"
    return 0
  fi
  if ! registry_lock; then
    log "The engine's DXMT tree, unix libraries, FEX and KosmicKrisp wait for the next start without a running session (its lock is held, or its helper missing)"
    return 0
  fi
  if session_running; then
    registry_unlock
    log "The engine's DXMT tree, unix libraries, FEX and KosmicKrisp wait for the next start without a running session"
    return 0
  fi
  # (my loader first, so that my files go into its SharedSupport and never into Mach9's notarized
  # bundle. The loader and Metal's cache only while nothing of the engine runs, leftovers too: they
  # run as the loader and may have Metal's cache open)
  if [ "$(busy_of "$(proc_list)")" = none ]; then
    loader_mend && loader_switch && metal_follow ||
      warn "$APP_NAME couldn't finish putting its loader into the engine (details in $LOGS/install.log). It tries again at the next start."
  elif loader_bundled || loader_unsettled; then
    log "The loader waits for the next start with nothing of the engine running"
  fi
  if loader_takes_files; then
    dxmt_switch
    for k in $UNIX_LIBS; do lib_switch "$k"; done
    mmdevapi_switch
    fex_switch
    kk_switch
  else
    log "The engine's DXMT tree, unix libraries, FEX and KosmicKrisp wait until my loader is in the engine"
  fi
  identity_stage
  registry_unlock
}
# loader_takes_files: my files may go into the engine's SharedSupport: it is in the loader in
# place, and that isn't Mach9's own while this app carries mine. (An app without mine leaves
# Mach9's loader there and puts them into it.)
loader_takes_files() {
  [ -z "$DRY" ] || return 0
  real_dir "$LOADER_APP/Contents/SharedSupport" || return 1
  ! loader_bundled || [ "$(loader_file "$LOADER_APP")" != engine ]
}
# engine_files_in: each file of the engine that the app swaps is the one Settings asks for
engine_files_in() {
  local k
  for k in $UNIX_LIBS; do [ "$(lib_state "$k")" = yes ] || return 1; done
  [ "$(graphics_state)/$(mmdevapi_state)/$(fex_state)/$(kk_state)" = yes/yes/yes/yes ]
}

# test_pause <point>: the tests' interleavings (a sandbox only): waits at <point> while the file
# GW2_ON_MAC_TEST_PAUSE is there, if GW2_ON_MAC_TEST_PAUSE_AT names that point (<file>.at says it
# got there). Closes the kernel lock fds (6 claim, 8 registry_lock, 9 session) on its children so
# a test's kill -KILL doesn't leave an orphaned sleep holding a flock.
test_pause() {
  [ -n "$ROOT" ] && [ -n "${GW2_ON_MAC_TEST_PAUSE:-}" ] && [ "${GW2_ON_MAC_TEST_PAUSE_AT:-}" = "$1" ] || return 0
  local i=0
  touch "$GW2_ON_MAC_TEST_PAUSE.at" 6>&- 7>&- 8>&- 9>&-
  while [ -e "$GW2_ON_MAC_TEST_PAUSE" ] && [ $i -lt 600 ]; do sleep 0.1 6>&- 7>&- 8>&- 9>&-; i=$((i + 1)); done
}

swap_rename() {
  local rc=0
  if [ -x "$LOCKER" ]; then claim "$LOCK_WAIT" || return 1; fi
  rename_dir "$1" "$2" || rc=$?
  unclaim
  return "$rc"
}

settle_engine() {
  local owner pin
  real_dir "$SWAP" || return 1
  if [ ! -s "$SWAP/owner" ]; then rm -f "$SWAP/owner" && rmdir "$SWAP"; return; fi
  [ -f "$SWAP/owner" ] && [ ! -L "$SWAP/owner" ] || return 1
  owner=$(cat "$SWAP/owner") || return 1
  case "$owner" in ""|*[!0-9]*) return 1 ;; esac
  if there "$SWAP/old" && ! there "$ENG"; then
    swap_rename "$SWAP/old" "$ENG" || return 1
  fi
  if there "$SWAP/new"; then
    ! there "$SWAP/old" || return 1
    rm -f "$SWAP/manifest" || return 1
    safe_rm --quiet "$SWAP/new" || return 1
  elif there "$SWAP/manifest"; then
    pin=$(json_get "$SWAP/manifest" engine_sha256)
    [ -n "$pin" ] && [ -x "$ENG/bin/wine" ] && [ "$(cat "$ENG/.gw2om-source")" = "$pin" ] || return 1
    swap_rename "$SWAP/manifest" "$MANIFEST" || return 1
  fi
  if there "$SWAP/old"; then
    [ -x "$ENG/bin/wine" ] || return 1
    safe_rm --quiet "$SWAP/old" || return 1
  fi
  rm -f "$SWAP/manifest.new.$owner" "$SWAP/owner" && rmdir "$SWAP"
}

# install_engine [force]: the verified engine unpacked into $ENG (unless it's there already). The
# runtime tarball (Mach9 v0.8.0+) already excludes the SDK and seals wine.app as shipped; nothing
# inside $dst/wine.app is changed before engine_matches verifies it. Afterwards only the replaced
# components in lib/ and, in a release, my loader around Contents/SharedSupport change.
install_engine() {
  local dst="$SWAP/new"
  if engine_ok && [ "${1:-}" != force ]; then
    say "The Wine engine ($ENGINE_TITLE) is already in place"
    return
  fi
  if engine_old; then
    say "The engine here is $(engine_label "$(cat "$ENG/.gw2om-source" 2>/dev/null || true)"); $ENGINE_TITLE replaces it"
    DIE_NOTE="The engine here, $(engine_label "$(cat "$ENG/.gw2om-source" 2>/dev/null || true)"), stays in place. Click Repair to try again."
  fi
  fetch "$ENGINE_URL" "$ENGINE_SHA256" "$ENGINE_SIZE" "Wine engine" "$ENGINE_API_URL"
  say "Unpacking the Wine engine ($ENGINE_TITLE)"
  if [ -z "$DRY" ]; then
    mkdir "$SWAP"
    echo $$ >"$SWAP/owner"
  fi
  run mkdir -p "$dst"
  run tar -xJf "$FETCHED" -C "$dst" --strip-components 1 || die "The Wine engine could not be unpacked (the log shows tar's error)."
  if [ -z "$DRY" ]; then
    # An archive downloaded in a browser carries the quarantine attribute and tar copies it onto
    # every file: the loader is notarized and would pass, the engine's ad hoc signed libraries not
    run xattr -dr com.apple.quarantine "$dst"
    if [ "$ENGINE_CHECKS" = 1 ]; then
      engine_matches "$dst" || die "The unpacked Wine engine does not match the expected build."
    fi
    [ -x "$dst/bin/wine" ] && [ -x "$dst/$ENGINE_LOADER_APP/Contents/MacOS/wine" ] && real_dir "$dst/$ENGINE_LOADER_APP/Contents/SharedSupport/wine" || die "The unpacked Wine engine has no executable loader."
    echo "$ENGINE_SHA256" >"$dst/.gw2om-source"
    if [ -f "$MANIFEST" ] || [ "$SESSION_LOCKED" = repair ]; then
      write_manifest "$SWAP/manifest"
      [ "$(json_get "$SWAP/manifest" engine_sha256)" = "$ENGINE_SHA256" ] || die "I couldn't verify the engine manifest."
    fi
    test_pause engine-ready
    if there "$ENG"; then
      swap_rename "$ENG" "$SWAP/old" || die "I couldn't move the previous engine aside."
      DIE_NOTE=""
      test_pause engine-aside
    elif [ ! -f "$MANIFEST" ] && [ "$SESSION_LOCKED" != repair ]; then
      CREATED="$CREATED engine"
    fi
    swap_rename "$dst" "$ENG" || die "I couldn't put the new engine in place. Try Repair again."
    test_pause engine-in-place
    settle_engine || die "The engine change needs recovery. Try Repair again."
  else
    run mv "$dst" "$ENG"
  fi
  log "engine: $ENGINE_NAME (Wine $ENGINE_WINE, FEX $ENGINE_FEX, DXMT $ENGINE_DXMT)"
}

# --- The game

# Steam's library folders in the bottle (the default one, and any added in Steam), as paths on
# this Mac
steam_libraries_into() { # <variable>: one a line
  local _steam_libraries="" _steam_libraries_l _steam_libraries_n=0 _steam_libraries_re='^[[:space:]]*"path"[[:space:]]*"(.*)"[[:space:]]*$'
  while IFS= read -r _steam_libraries_l || [ -n "$_steam_libraries_l" ]; do
    [[ "$_steam_libraries_l" =~ $_steam_libraries_re ]] || continue
    _steam_libraries_l=${BASH_REMATCH[1]//\\\\/\\}
    case "$_steam_libraries_l" in [Cc]:\\*) ;; *) continue ;; esac
    _steam_libraries_l=${_steam_libraries_l#???}
    _steam_libraries="$_steam_libraries$NL$BOTTLE/drive_c/${_steam_libraries_l//\\//}/steamapps" _steam_libraries_n=$((_steam_libraries_n + 1))
  done 2>/dev/null <"$STEAM_DIR/steamapps/libraryfolders.vdf" || true
  [ $_steam_libraries_n -lt 2 ] || _steam_libraries=$NL$(printf '%s\n' "${_steam_libraries#"$NL"}" | sort -u)
  printf -v "$1" %s "$STEAM_DIR/steamapps$_steam_libraries"
}
# acf <file> <key>: a top-level value of a Steam appmanifest
acf_into() { # <variable> <file> <key>
  local _acf_line _acf="" _acf_re="^[[:space:]]*\"$3\"[[:space:]]*\"(.*)\"[[:space:]]*$"
  while IFS= read -r _acf_line || [ -n "$_acf_line" ]; do
    if [[ "$_acf_line" =~ $_acf_re ]]; then _acf=${BASH_REMATCH[1]}; break; fi
  done 2>/dev/null <"$2" || true
  printf -v "$1" %s "$_acf"
}
acf() { local v; acf_into v "$1" "$2"; printf '%s\n' "$v"; }
# Steam remembers a login: a user in its config/loginusers.vdf with "RememberPassword" "1" (Steam
# signs in by itself; without one, it asks in its window)
steam_remembers_login() {
  awk -F'"' 'tolower($2) == "rememberpassword" && $4 == "1" { f = 1 } END { exit !f }' "$STEAM_DIR/config/loginusers.vdf" 2>/dev/null
}

# game_state: sets GAME (yes|no), GAME_DIR, GAME_EXE (its Windows path), GAME_BYTES, GAME_TOTAL
game_state() {
  [ -z "$RULE_INPUTS" ] || return 0
  local lib libs m dir flags exe route
  GAME=no GAME_DIR="" GAME_EXE="" GAME_BYTES="" GAME_TOTAL=""
  state_into route route
  case "$route" in
    steam)
      steam_libraries_into libs
      while IFS= read -r lib; do
        m="$lib/appmanifest_$GW2_APPID.acf"
        [ -f "$m" ] || continue
        acf_into dir "$m" installdir
        dir="$lib/common/$dir"
        acf_into flags "$m" StateFlags
        GAME_DIR=$dir
        acf_into GAME_BYTES "$m" BytesDownloaded
        acf_into GAME_TOTAL "$m" BytesToDownload
        # 4: fully installed (Steam's StateFlags)
        if [ "$flags" = 4 ] && [ -f "$dir/Gw2-64.exe" ]; then GAME=yes; fi
        break
      done <<<"$libs" ;;
    arenanet)
      state_into dir game_dir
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
    dir=${GAME_DIR#"$BOTTLE/drive_c/"}
    GAME_EXE="C:\\${dir//\//\\}\\Gw2-64.exe"
  fi
}

# --- The interface addon (addon/ui-scale: version.dll and gw2-ui-scale.ini in the game folder)
#
# With the larger interface on (uiscale) it draws the game's Larger size larger. Since #415 it also
# goes in with the larger interface off, as enabled=0, for its import bodies alone: eight kernel32
# functions the game calls 33,000 times a frame run as x86 code in the addon instead of leaving FEX
# (docs/adr/0029, docs/adr/0030). imports=off takes the bodies out, and with the larger interface
# off the addon too. That form needs an addon that does nothing else at enabled=0, which says so
# with UI_IMPORTS_MARK; an older one goes in only for the larger interface, as before. Since #446
# it also sets the launcher's size (launcher=, at enabled=0 too: docs/adr/0035), and with the
# larger interface and imports off it goes in for that alone, as an addon that says so with
# UI_LAUNCHER_MARK.
UI_MARK='gw2-on-mac ui-scale'
UI_IMPORTS_MARK='gw2-on-mac ui-scale imports-only'
UI_LAUNCHER_MARK='gw2-on-mac ui-scale launcher-size'
# addon_want: what the game folder should have: full (the larger interface), imports (the import
# bodies alone, and the launcher's size), launcher (the launcher's size alone) or none
addon_want() {
  local v
  launcher_ini_into v
  if setting_is uiscale on; then echo full
  elif setting_is imports on && LC_ALL=C grep -aqF "$UI_IMPORTS_MARK" "$COMP/ui-scale/version.dll" 2>/dev/null; then echo imports
  elif [ "$v" != 0 ] && LC_ALL=C grep -aqF "$UI_LAUNCHER_MARK" "$COMP/ui-scale/version.dll" 2>/dev/null; then echo launcher
  else echo none
  fi
}
# launcher_ini: the ini's launcher=, the Launcher size row while Retina is on, else 0
launcher_ini_into() { # <variable>
  local _launcher_ini
  setting_into _launcher_ini launcher
  if [ "$_launcher_ini" = off ] || ! setting_is retina on; then _launcher_ini=0; fi
  printf -v "$1" %s "$_launcher_ini"
}
launcher_ini() { local v; launcher_ini_into v; printf '%s\n' "$v"; }
# addon_imports: GW2_UI_SCALE_IMPORTS=1, GW2_UI_SCALE_BARGE_CS=1 and GW2_UI_SCALE_FAST_QPC=1 for
# the game's rule while imports is on and the game folder's version.dll is the addon and names each
# variable (older addons omit the ones they predate), else nothing. The ini says imports=1 too: the
# variable wins over it, and a line of dev-switches.conf over both.
addon_imports() {
  local dll k
  setting_is imports on || return 0
  # (game_state in a subshell: it sets the GAME variables)
  dll=$(game_state; [ -n "$GAME_DIR" ] && grep -aq "$UI_MARK" "$GAME_DIR/version.dll" 2>/dev/null && echo "$GAME_DIR/version.dll" || true)
  [ -n "$dll" ] || return 0
  for k in GW2_UI_SCALE_IMPORTS GW2_UI_SCALE_BARGE_CS GW2_UI_SCALE_FAST_QPC; do
    ! LC_ALL=C grep -aqF "$k" "$dll" || echo "$k=1"
  done
}
uiscale_state() {
  local dll
  game_state
  [ -n "$GAME_DIR" ] || { setting_is uiscale on && echo nogame || echo off; return; }
  dll="$GAME_DIR/version.dll"
  if [ -f "$dll" ] && ! grep -aq "$UI_MARK" "$dll"; then echo foreign; return; fi
  if ! setting_is uiscale on; then echo off; return; fi
  if [ -f "$dll" ]; then echo on; else echo missing; fi
}
# write_uiscale_ini <path> <full|imports|launcher>: the ini, enabled=0 for the import bodies or the
# launcher's size alone, then launcher= (launcher_ini) and imports= last as the settings say (an ini
# of the addon from before #404 has no such line)
write_uiscale_ini() {
  { sed -e "s/^enabled=.*/enabled=$([ "$2" = full ] && echo 1 || echo 0)/" \
    -e '/^;*imports=/d' \
    -e '/^;*launcher=/d' \
    -e "s/^scale=.*/scale=$(setting uiscale_size)/" \
    -e "s/^sans=.*/sans=$([ "$(setting uiscale_sans)" = on ] && echo cronos || echo keep)/" \
    -e "s/^cinema=.*/cinema=$([ "$(setting uiscale_cinema)" = on ] && echo 1 || echo 0)/" \
    "$COMP/ui-scale/gw2-ui-scale.ini"
    echo "launcher=$(launcher_ini)"
    echo "imports=$([ "$(setting imports)" = on ] && echo 1 || echo 0)"; } | put "$1" 644
}
# The addon in or out of the game folder, as the settings say (addon_want; another program's
# version.dll is never touched). The game's compatdb rules give version.dll its native-first order
# (rules_text).
sync_uiscale() {
  local dll want
  game_state
  [ -n "$GAME_DIR" ] || return 0
  dll="$GAME_DIR/version.dll"
  if [ -f "$dll" ] && ! grep -aq "$UI_MARK" "$dll"; then
    [ "$(setting uiscale)" != on ] || warn "The game folder has another version.dll (another addon?); the larger interface stays off."
    return 0
  fi
  want=$(addon_want)
  if [ "$want" != none ]; then
    case "$want" in
      full) say "The larger interface: version.dll and gw2-ui-scale.ini in the game folder" ;;
      imports) say "The game's import bodies: the interface addon's version.dll and gw2-ui-scale.ini in the game folder, the interface as the game draws it" ;;
      launcher) say "The launcher's size: the interface addon's version.dll and gw2-ui-scale.ini in the game folder, the interface as the game draws it" ;;
    esac
    # (the ini first: a version.dll without it would read enabled=1 and draw the larger interface)
    write_uiscale_ini "$GAME_DIR/gw2-ui-scale.ini" "$want"
    run install -m 644 "$COMP/ui-scale/version.dll" "$dll"
    # (install copies the quarantine attribute too, as cp -p does in dxmt_switch)
    if [ -z "$DRY" ] && xattr "$dll" | grep -qx com.apple.quarantine; then run xattr -d com.apple.quarantine "$dll"; fi
  else
    if [ -f "$dll" ]; then run rm -f "$dll"; say "Removed the larger interface's version.dll"; fi
    if [ -f "$GAME_DIR/gw2-ui-scale.ini" ]; then run rm -f "$GAME_DIR/gw2-ui-scale.ini"; fi
    if [ -f "$GAME_DIR/gw2-ui-scale.log" ] && [ -z "$DRY" ]; then
      mkdir -p "$LOGS" && mv -f "$GAME_DIR/gw2-ui-scale.log" "$LOGS/gw2-ui-scale-$(date '+%Y%m%d-%H%M%S').log"
    fi
  fi
}

# --- arcdps (deltaconnected's addon; Settings › Interface): downloaded on request from
# deltaconnected.com (never hosted or changed by the app) into the game folder as d3d11.dll,
# where it loads first (the game's compatdb rules give d3d11 and dxgi a native-first order while
# one is there, rules_text) and passes the game's Direct3D 11 on to DXMT. It updates itself, so it
# is recognised by what it is, not by a hash: a PE
# whose export table has arcdps's extension API (addextension2) and that names arcdps. As dxgi.dll
# it counts too, and at the chain path (below). Its settings (addons/arcdps/) stay when it goes.
# Another file at those places (Nexus, a ReShade the app didn't place...) is never touched: state
# foreign.
ARCDPS_URL=https://www.deltaconnected.com/arcdps/x64
[ -z "$ROOT" ] || ARCDPS_URL="${GW2_ON_MAC_ARCDPS_URL:-$ARCDPS_URL}"
ARC_CHAIN=addons/arcdps/chain/d3d11.dll
ARCDPS_DLLS="d3d11.dll dxgi.dll $ARC_CHAIN"
# chain_ok [<game folder>]: ARC_CHAIN's folders are real folders. Through a link (an addons folder
# shared with another install, which the import keeps as a link) the app neither counts arcdps
# there nor puts, moves or removes a file there: the file would be the other folder's.
chain_ok() { local d="${1:-$GAME_DIR}"; [ ! -L "$d/addons" ] && [ ! -L "$d/addons/arcdps" ] && [ ! -L "$d/addons/arcdps/chain" ]; }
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
  "$RES/helpers/callsites" exports "$1" 2>/dev/null && return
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
    [ "$n" != "$ARC_CHAIN" ] || chain_ok || continue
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
  case " $1 $2 " in *" $ARC_CHAIN "*) chain_ok || { log "arcdps: not renamed from $1 to $2 (a folder of $ARC_CHAIN is a link)"; return 1; } ;; esac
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
    chain_ok && is_arcdps "$GAME_DIR/$ARC_CHAIN"; then want=1; fi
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
  chain_ok && is_arcdps "$GAME_DIR/$ARC_CHAIN" && ini_set "$ini" PROXY EnableProxyLibrary=1 "ProxyLibrary=$(proxy_path)" | cmp -s - "$ini"
}
# proxy_refusal <what stays>: the sentence for an ini that can't be written
proxy_refusal() { echo "$APP_NAME couldn't change ReShade's settings ($RS/ReShade.ini), so $1. Try again (details in $LOGS/install.log)."; }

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
      [ "$n" != "$ARC_CHAIN" ] || chain_ok || continue
      if is_arcdps "$GAME_DIR/$n"; then run rm -f "$GAME_DIR/$n"; gone=${gone:+$gone and }$n; fi
    done
    registry_unlock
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
        foreign) die "The game folder has a ReShade that $APP_NAME didn't put there ($RSH_DLL). $APP_NAME leaves it alone, so it can't add arcdps: remove that file first." ;;
      esac
      die "The game folder has another $ARC_FOREIGN (Nexus or another addon?). $APP_NAME leaves it alone, so it can't add arcdps: remove that file, or add arcdps through that addon." ;;
  esac
  # (its place: ARC_CHAIN next to the app's ReShade in the together layout)
  reshade_state
  n=$(addon_dll arcdps "$([ "$RSH" = on ] && echo on || echo off)")
  [ "$n" != "$ARC_CHAIN" ] || chain_ok ||
    die "Next to ReShade, arcdps goes into addons/arcdps/chain in the game folder, and a folder on that path is a link to another folder. $APP_NAME doesn't put files there: make addons/arcdps a folder of its own, then try again."
  tmp="$GAME_DIR/$(dirname "$n")/.$(basename "$n").gw2om-new"
  if [ -n "$DRY" ]; then
    echo "[dry-run] download $ARCDPS_URL/d3d11.dll, check it against $ARCDPS_URL/d3d11.dll.md5sum, put it into $GAME_DIR/$n"
    echo "@done arcdps would be in the game folder."
    return 0
  fi
  trap 'safe_rm --quiet "$CACHE/downloads/arcdps" || true; unlock' EXIT
  step "Downloading arcdps from deltaconnected.com"
  safe_rm --quiet "$dir" && mkdir -p "$dir"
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
  [ "$ARC" = off ] && [ ! -e "$GAME_DIR/$n" ] && [ ! -L "$GAME_DIR/$n" ] && { [ "$n" != "$ARC_CHAIN" ] || chain_ok; } ||
    die "The game folder changed during the download ($ARC). Try again."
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
  echo "@done arcdps is in the game folder ($n from deltaconnected.com). It loads the next time the game starts, and from then on it updates itself.$([ "$PROXY_ON" = 0 ] || echo " ReShade loads arcdps itself now, so both load.")"
}

# --- ReShade (crosire's post-processing; Settings › Interface): downloaded on request, never hosted
# or changed by the app. Three files go into the game folder: ReShade64.dll as d3d11.dll, where
# it loads first (the d3d11/dxgi order, rules_text) and passes the game's Direct3D 11 on to
# DXMT; Microsoft's d3dcompiler_47.dll, because Wine's own compiler can't compile ReShade's effects
# (under Wine ReShade loads it by name, so the game folder's copy wins with the native-first
# override, rules_text); and a ReShade.ini with only [INSTALL] BasePath, which ReShade reads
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
    foreign) echo "The game folder has a ReShade that $APP_NAME didn't put there ($RSH_DLL). $APP_NAME leaves it alone: remove that file to turn ReShade on here." ;;
    blocked)
      arcdps_state
      if [ "$ADDONS_LAYOUT" = exclusive ] && [ "$ARC" = on ]; then
        echo "arcdps is in the game folder as $ARC_DLL. Turn arcdps off first, then turn ReShade on."
      else
        echo "The game folder has another ${RSH_BLOCKER// / and } (Nexus or another addon?). $APP_NAME leaves it alone, so it can't add ReShade: remove that file first."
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
    die "The download of $label is not the file $APP_NAME expects: $(thousands "$got") bytes with a sha256 starting ${actual:0:12}, instead of $(thousands "$size") bytes starting ${sha:0:12}. Something on the way changes it (a proxy, VPN, antivirus or content filter). Try again."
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
    [ ! -e "$into/$n/$pack" ] && [ ! -L "$into/$n/$pack" ] || die "$APP_NAME unpacks $pack only into a new folder, and $into/$n/$pack is there already."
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
    [ -n "$n" ] || die "$pack is not a zip archive $APP_NAME can read. Try again."
    if [ "$n" -gt "$PACK_MAX_FILES" ]; then list="+"
    else
      list=$(unzip -Z "$src" 2>>"$LOGFILE" | LC_ALL=C awk '$2 ~ /^[0-9]+\.[0-9]+$/ && NF >= 9 {
          name = $0; sub(/^[^ ]+ +[^ ]+ +[^ ]+ +[^ ]+ +[^ ]+ +[^ ]+ +[^ ]+ +[^ ]+ /, "", name)
          k = substr($1, 1, 1)
          print (k == "l" ? "l" : (k == "d" || name ~ /\/$/) ? "d" : "f"), $4, name }') ||
        die "$pack is not a zip archive $APP_NAME can read. Try again."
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
    +) die "$pack has more than $PACK_MAX_FILES files in it, so $APP_NAME doesn't unpack it." ;;
    x\ *) die "$pack has a file whose path leaves its folder (${plan#x }), so $APP_NAME doesn't unpack it." ;;
    l\ *) die "$pack has a link in it (${plan#l }), so $APP_NAME doesn't unpack it." ;;
  esac
  left=$PACK_LIMIT
  n=$(printf '%s\n' "$plan" | sed -n '1s/^= //p')
  [ "${n:-0}" -le "$left" ] || die "$pack unpacks to more than $(mb "$PACK_LIMIT") MB, so $APP_NAME doesn't unpack it."
  PACK_FILES=0 PACK_IMAGES=0 PACK_PRESETS=0
  while IFS= read -r line; do
    kind=${line%% *}
    case "$kind" in S) dest="$into/Shaders/$pack" ;; T) dest="$into/Textures/$pack" ;; P) dest="$into/Presets" ;; *) continue ;; esac
    line=${line#* }; line=${line#* }
    rel=${line%%"$tab"*} name=${line#*"$tab"}
    dest="$dest/$rel"
    mkdir -p "$(dirname "$dest")" 2>/dev/null || die "$pack has files $APP_NAME can't unpack ($name)."
    rc=0
    if [ -d "$src" ]; then
      head -c $((left + 1)) <"$src/$name" >"$dest" 2>>"$LOGFILE" || rc=$?
    else
      # (unzip takes the name for a pattern, and a leading dash for an option: each of those
      # characters in brackets matches only itself)
      unzip -p "$src" "$(printf '%s' "$name" | sed 's/[[*?]/[&]/g; s/^-/[-]/')" 2>>"$LOGFILE" | head -c $((left + 1)) >"$dest" || rc=$?
    fi
    n=$(stat -f %z "$dest")
    [ "$n" -le "$left" ] || die "$pack unpacks to more than $(mb "$PACK_LIMIT") MB, so $APP_NAME doesn't unpack it."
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
    die "The ReShade64.dll in the installer from reshade.me is not the ReShade $RESHADE_VERSION $APP_NAME expects. Try again later."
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
    die "$APP_NAME couldn't put ReShade into the game folder as $n. Try again (details in $LOGS/install.log)."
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
    if [ -n "$gone" ]; then
      say "ReShade removed from the game folder ($gone); its folder stays: $RS"
      echo "@done ReShade is off: its $gone is out of the game folder.$([ -z "$ARC_MOVED" ] || echo " arcdps is $ARC_MOVED again.") Your presets and shaders stay in $RS."
    elif [ "$RSH" = foreign ]; then
      echo "@done $APP_NAME didn't put the ReShade in the game folder ($RSH_DLL), so it stays as it is."
    elif [ "$RSH" = blocked ]; then
      echo "@done ReShade isn't in the game folder. The other ${RSH_BLOCKER// / and } there stays as it is."
    else
      echo "@done ReShade isn't in the game folder."
    fi
    return 0
  fi
  case "$RSH" in foreign|blocked) die "$(reshade_refusal)" ;; esac
  [ ! -e "$GAME_DIR/ReShade.ini" ] || our_game_ini ||
    die "The game folder has a ReShade.ini of its own. $APP_NAME leaves it alone, so it can't add ReShade: move that file away first (ReShade's settings go into $RS)."
  if [ "$RSH" = on ] && [ -e "$GAME_DIR/d3dcompiler_47.dll" ] && [ -e "$GAME_DIR/ReShade.ini" ]; then
    reshade_folder
    proxy_sync || die "$(proxy_refusal "ReShade doesn't load arcdps")"
    write_settings reshade on
    registry_unlock
    echo "@done ReShade is already in the game folder ($RSH_DLL)."
    return 0
  fi
  if [ -n "$DRY" ]; then
    echo "[dry-run] download $RESHADE_URL, check it, put its ReShade64.dll into $GAME_DIR/d3d11.dll with d3dcompiler_47.dll and ReShade.ini; the ReShade folder $RS"
    echo "@done ReShade would be in the game folder."
    return 0
  fi
  trap 'safe_rm --quiet "$RS_DOWNLOADS/packs" || true; rm -f "$RS_DOWNLOADS"/*.part "$RS_DOWNLOADS"/*.zip "$RS_DOWNLOADS"/*.exe; unlock' EXIT
  mkdir -p "$RS_DOWNLOADS"
  safe_rm --quiet "$stage"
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

# --- Blish HUD (the overlay with modules, Settings › Interface; docs/adr/0051): downloaded on request,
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
MONO_VERSION=11.3.0
MONO_URL=https://dl.winehq.org/wine/wine-mono/11.3.0/wine-mono-11.3.0-x86.msi
MONO_SIZE=83348992
MONO_SHA256=df2dfc1665c2511882e7cabd56eafd0c0a3d94e5a7e86f969277f6c189d418d3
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
  local v=""
  blishhud_state
  echo "blishhud_state=$BH"
  # (the version the app placed, or would place)
  if [ "$BH" = on ]; then first_line_into v "$BLISHHUD/$BLISHHUD_RECORD"; else v=$BLISHHUD_VERSION; fi
  echo "blishhud_version=$v"
}
blishhud_refusal() {
  echo "The bottle has a Blish HUD that $APP_NAME didn't put there ($BLISHHUD). $APP_NAME leaves it alone: move that folder away to turn Blish HUD on here."
}

# remove_blishhud: the app's Blish HUD folder, if it is there. One with a Settings folder holds the
# player's settings and modules (Blish HUD's portable mode), so it stays.
remove_blishhud() {
  blishhud_ours || return 0
  [ ! -e "$BLISHHUD/Settings" ] ||
    die "Blish HUD keeps your settings and modules in its own folder ($BLISHHUD/Settings), so $APP_NAME doesn't remove it. Move that Settings folder away first, then try again."
  safe_rm "$BLISHHUD" || die "$APP_NAME couldn't remove Blish HUD ($BLISHHUD). Details in $LOGS/install.log."
}

# install_blishhud: Wine Mono and Blish HUD, whichever is missing (BH set, the session's lock held),
# each downloaded and checked before Wine or the bottle sees it. The folder is unpacked next to its
# place, with the record, and renamed into it. Every step says its own failure: errexit is off where
# the move calls this.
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
    # (Wine gets neither lock: its server lives on for a few seconds)
    wine_do msiexec /i "$(printf 'Z:%s' "$msi" | tr / '\\')" /qn 7>&- 8>&- ||
      { stop_wine; die "Wine Mono's installer failed (details in $LOGS/install.log). Try again."; }
    wait_wine
    [ -d "$MONO" ] || die "Wine Mono's installer ended without installing it (details in $LOGS/install.log). Try again."
  fi
  if [ "$BH" != on ]; then
    # (what is left of a run that was killed, or of the app's folder without its exe)
    safe_rm --quiet "$BLISHHUD_NEW" || die "$APP_NAME couldn't remove $BLISHHUD_NEW. Try again."
    remove_blishhud
    # (one of the player's own may have come while this downloaded)
    { [ ! -e "$BLISHHUD" ] && [ ! -L "$BLISHHUD" ]; } || die "$(blishhud_refusal)"
    mkdir -p "$BLISHHUD_NEW" && unzip -q "$zip" -d "$BLISHHUD_NEW" >>"$LOGFILE" 2>&1 &&
      [ -f "$BLISHHUD_NEW/Blish HUD.exe" ] && echo "$BLISHHUD_VERSION" >"$BLISHHUD_NEW/$BLISHHUD_RECORD" &&
      run mv "$BLISHHUD_NEW" "$BLISHHUD" ||
      die "$APP_NAME couldn't unpack Blish HUD into the bottle (details in $LOGS/install.log). Try again."
    log "Blish HUD: $BLISHHUD_VERSION in $BLISHHUD"
  fi
  safe_rm --quiet "$BLISHHUD_DOWNLOADS" || true
}

# set blishhud on|off (cmd_set): only while no session runs or starts, as set reshade. On turns
# Native fullscreen off, whose Space no overlay can cover, and setting_state holds it off.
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
      echo "@done $APP_NAME didn't put the Blish HUD in the bottle there ($BLISHHUD), so it stays as it is."
    else
      echo "@done Blish HUD is off and out of the bottle. Its settings and modules stay in Documents/$BLISHHUD_DATA."
    fi
    return 0
  fi
  [ "$BH" != foreign ] || die "$(blishhud_refusal)"
  trap 'safe_rm --quiet "$BLISHHUD_DOWNLOADS" "$BLISHHUD_NEW" || true; unlock' EXIT
  install_blishhud
  if setting_is nativefs on; then
    write_settings nativefs off
    fs=" Native fullscreen is off now: an overlay can't show over the game in a Space of its own."
  fi
  write_settings blishhud on
  registry_unlock
  apply_registry
  echo "@done Blish HUD $BLISHHUD_VERSION is in the bottle. It starts with the game and closes after it.$fs"
}

# sync_blishhud: with the setting on, what is missing of Blish HUD and Wine Mono downloaded and
# installed again (Repair, and after a move from 0.1.x)
sync_blishhud() {
  setting_is blishhud on || return 0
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

# blishhud_rule: Blish HUD's compatdb rule, in place of the game's (WINE_COMPATDB, not
# WINE_COMPATDB_FILE): DXMT with the overlay's transparent layer, no faked display modes (rules_text
# says why), and none of the game's FEX and Wine switches. Mullion has no switch for the layer
# (docs/adr/0050)
blishhud_rule() {
  local layer=";env=DXMT_LAYER_ALPHA=1"
  [ "$(dxmt_in_use)" != mullion ] || layer=""
  echo "exe=Blish HUD.exe;dxgi=dxmt;emulate_modeset=false$layer"
}

# blishhud_wine <args...>: Wine for Blish HUD in the running session, detached, without the session's
# lock (fd 9)
blishhud_wine() {
  local E debug=-all
  ! setting_is debug on || debug=err+all,fixme-all
  E=("USER=$(bottle_user)" "WINEPREFIX=$BOTTLE" "WINEDEBUG=$debug" WINEMSYNC=1 "WINE_COMPATDB=$(blishhud_rule)")
  if [ "$(dxmt_in_use)" = mullion ]; then
    E+=("MULLION_LOG_PATH=$LOGS" "MULLION_DIAG_PATH=$LOGS" "MULLION_SHADER_CACHE_PATH=$MULLION_CACHE_ROOT/Blish HUD.exe")
  else
    E+=("DXMT_LOG_PATH=$LOGS" "DXMT_CACHE_DIR=$FORK_CACHE_BASE" DXMT_LAYER_ALPHA=1)
  fi
  echo "=== $(date '+%F %T') $*" >>"$LOGS/wine.log"
  ( cd "$BOTTLE" && env -u WINELOADER -u WINESERVER -u WINEDLLPATH -u DYLD_FALLBACK_LIBRARY_PATH "${COMPATDB_UNSET[@]}" "${E[@]}" \
      nohup "$ENG/bin/wine" "$@" </dev/null >>"$LOGS/wine.log" 2>&1 9>&- & )
}

# start_blishhud, stop_blishhud: the watcher's steps, when the game has started and when it has quit
# (WL: its last look at the processes). Neither ever stops the watcher. Ending it asks its window to
# close, so Blish HUD saves its settings, then kills what is still there after 5 s.
start_blishhud() {
  setting_is blishhud on && ! has_kind blishhud "$WL" || return 0
  blishhud_state
  if [ "$BH" != on ] || [ ! -d "$MONO" ]; then
    log "session: Blish HUD stays out: $([ "$BH" != on ] && echo "it isn't the app's in the bottle ($BH)" || echo "the bottle has no Wine Mono")"
    return 0
  fi
  ! real_wine_in_sandbox || return 0
  log "session: starting Blish HUD"
  blishhud_wine "$BLISHHUD_EXE"
}
stop_blishhud() {
  local i pids
  setting_is blishhud on && has_kind blishhud "$WL" && ! real_wine_in_sandbox || return 0
  log "session: asking Blish HUD to close (taskkill)"
  blishhud_wine taskkill /IM "Blish HUD.exe"
  for i in 1 2 3 4 5 6 7 8 9 10; do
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

# move_blishhud <0.1.x's profile> <the new bottle's profile>: 0.1.x's Blish HUD cloned as it is, and
# the folder with its settings, modules and logs if the new bottle's Documents is another folder (Wine
# links both to the Mac's Documents when that is there, and then there is nothing to do). One that is
# there already stays, and so does a folder that is a link or has one in it: what Blish HUD writes
# through it would reach 0.1.x's files. With 0.1.x's setting on, its folder is the app's here too.
move_blishhud() {
  local old="$OLD_BOTTLE/drive_c/Blish HUD" from="$1/Documents" to="$2/Documents"
  if [ -e "$BLISHHUD" ]; then :
  elif plain_tree "$old"; then
    clone_tree "$old" "$BLISHHUD" "Blish HUD" "Blish HUD"
    if setting_is blishhud on && [ ! -e "$BLISHHUD/$BLISHHUD_RECORD" ]; then
      [ -n "$DRY" ] || : >"$BLISHHUD/$BLISHHUD_RECORD"
    fi
  fi
  from=$(cd "$from" 2>/dev/null && pwd -P) && to=$(cd "$to" 2>/dev/null && pwd -P) || return 0
  if [ "$from" = "$to" ] || [ -e "$to/$BLISHHUD_DATA" ] || [ -L "$to/$BLISHHUD_DATA" ]; then return 0; fi
  plain_tree "$from/$BLISHHUD_DATA" || return 0
  run mkdir -p "$to/${BLISHHUD_DATA%/*}"
  # (renamed into place once whole: a move cut short leaves no half of it for the next to find)
  safe_rm --quiet "$to/$BLISHHUD_DATA.gw2om-new"
  clone_tree "$from/$BLISHHUD_DATA" "$to/$BLISHHUD_DATA.gw2om-new" "Blish HUD's settings and modules" "Blish HUD"
  run mv "$to/$BLISHHUD_DATA.gw2om-new" "$to/$BLISHHUD_DATA"
}
# plain_tree <folder>: a folder, not a link, with no link in it
plain_tree() {
  [ -d "$1" ] && [ ! -L "$1" ] || return 1
  [ -z "$(find "$1" -type l -print -quit 2>/dev/null)" ] || { say "$1 has links in it, so it stays in $OLD_LABEL"; return 1; }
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
  [ "$RS_BAD" != "$RS" ] || die "The ReShade folder is a link or a file ($RS), so $APP_NAME adds nothing to it. Put a folder in its place, then try again."
  [ -z "$RS_BAD_FILE" ] || die "${RS_BAD#"$RS"/} in the ReShade folder is a folder or a link to one, where $APP_NAME puts a file. Move it out of $RS, then try again."
  die "${RS_BAD#"$RS"/} in the ReShade folder is a link or a file where $APP_NAME puts a folder, so it adds nothing. Move it out of $RS, then try again."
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
  trap 'safe_rm --quiet "$RS_DOWNLOADS/import" || true; unlock' EXIT
  safe_rm --quiet "$stage"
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
          die "$base is not a ReShade preset: it has no Techniques line, which every preset has. $APP_NAME adds presets, and zips and folders of shaders."
        PACK_FILES=0 PACK_IMAGES=0 ;;
      *) die "$base is not a preset (.ini), a zip or a folder, so $APP_NAME doesn't add it." ;;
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
    report="${report:+$report }Presets already had $(names_list "$kept") from elsewhere, so $APP_NAME $s."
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
# (the same disk: APFS clonefile, instant, but it grows apart from the original at the game's first
# patch) or copied (another disk). Either takes the game's space in the end, so it runs only after
# I said yes to that folder at that size (docs/adr/0020). The source is only read: its files, its
# bottle and its app stay as they are. 0.1.x's game is never taken: the move renames it.

# Where a bottle keeps the game: Steam's default library, ArenaNet's default folder
GAME_RELS=("Program Files (x86)/Steam/steamapps/common/Guild Wars 2" "Program Files/Steam/steamapps/common/Guild Wars 2"
  "Program Files/Guild Wars 2" "Program Files (x86)/Guild Wars 2")

# The drive_c of every bottle other Wine apps keep in their known places: GW2 on Mac 0.1's own
# bottle (the stable line, in its own folder), CrossOver's bottles, Whisky's, app wrappers
# (Sikarugir, Kegworks, Wineskin, Porting Kit: <app>/Contents/...), Heroic's prefixes, ~/.wine;
# GameHub doesn't document where it keeps its bottles, so its folders are looked through (a few
# levels). Anything else: Choose folder… (check-game).
wine_places() {
  local d a
  for d in "$OLD_BOTTLE/drive_c" \
    "$H/Library/Application Support/CrossOver/Bottles"/*/drive_c \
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
    "$OLD_APPDIR/"*) echo "$OLD_LABEL" ;;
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
volume_of() { local d=$1; while [ ! -d "$d" ] && [ "$d" != / ]; do d=$(dirname "$d"); done; stat -L -f %d "$d"; }
# the game folder is on the disk of the app's folder (it can be cloned)
same_volume() { [ -z "$IMPORT_COPY" ] && [ "$(volume_of "$1")" = "$(volume_of "$APPDIR")" ]; }
system_profile() (
  shopt -s nocasematch
  case "$1" in
    Public|Default|"Default User"|"All Users") return 0 ;;
    *) return 1 ;;
  esac
)

# settings_source <game dir>: the newest users/*/AppData/Roaming/Guild Wars 2 of its bottle that has
# the game's settings (Local.dat, GFXSettings.Gw2-64.exe.xml)
settings_source() {
  local c d f t u best="" bt=0
  case "$1" in */drive_c/*) c="${1%%/drive_c/*}/drive_c" ;; *) return 1 ;; esac
  for u in "$c/users"/*; do
    system_profile "${u##*/}" && continue
    d="$u/AppData/Roaming/Guild Wars 2"
    for f in Local.dat GFXSettings.Gw2-64.exe.xml; do
      [ -f "$d/$f" ] || continue
      t=$(stat -f %m "$d/$f")
      if [ "$t" -gt "$bt" ]; then bt=$t; best=$d; fi
    done
  done
  [ -n "$best" ] || return 1
  echo "$best"
}
# game_at <path>: the Guild Wars 2 folder at <path>, or in the bottle (or wrapper) at <path>: GAME_LEX
# as found there, GAME_DIR resolved (pwd -P); 1 if there is none
game_at() {
  local p=${1:-} b rel
  GAME_LEX="" GAME_DIR=""
  [ -n "$p" ] && [ -d "$p" ] || return 1
  for b in "$p" "$p/Guild Wars 2" "$p/common/Guild Wars 2" "$p/steamapps/common/Guild Wars 2"; do
    if game_ok "$b"; then GAME_LEX=$b GAME_DIR=$(cd "$b" && pwd -P); return 0; fi
  done
  for b in "$p" "$p/drive_c" "$p/Contents/SharedSupport/prefix/drive_c" "$p/Contents/drive_c"; do
    for rel in "${GAME_RELS[@]}"; do
      if game_ok "$b/$rel"; then GAME_LEX=$b/$rel GAME_DIR=$(cd "$b/$rel" && pwd -P); return 0; fi
    done
  done
  return 1
}
# in_old <path>: <path> is in 0.1.x's folders: its app and cache folders and every folder on the
# way to where its game may be (GAME_RELS in its bottle, and the game folder its state names), each
# by its own path and resolved, so a link there to a folder elsewhere counts too
in_old() {
  local p rel
  old_install >/dev/null 2>&1 || true
  for p in "$OLD_APPDIR" "$OLD_CACHE" ${OLD_GAME:+"$OLD_GAME"}; do old_under "$1" "$p" && return 0; done
  for rel in "${GAME_RELS[@]}"; do
    p="$OLD_BOTTLE/drive_c/$rel"
    while path_under "$p" "$OLD_APPDIR"; do
      old_under "$1" "$p" && return 0
      p=${p%/*}
    done
  done
  return 1
}
# old_under <path> <folder>: <path> is <folder> or inside it, by <folder>'s own path or resolved
old_under() {
  local r
  { [ "$1" = "$2" ] || path_under "$1" "$2"; } && return 0
  r=$(cd "$2" 2>/dev/null && pwd -P) || return 1
  [ "$1" = "$r" ] || path_under "$1" "$r"
}
# import_refused <game dir as found> <resolved>: the import doesn't take it, and IMPORT_WHY says why:
# anything in 0.1.x's folders by either path (the move renames its game, and a copy would take the
# space twice); a folder that is a link or reached through one (its path isn't its resolved path);
# one with a link anywhere in it (the copy keeps a link, which can lead back to the original's
# files), or that find can't look through
import_refused() {
  local l
  if in_old "$1" || in_old "$2"; then
    IMPORT_WHY="That is $OLD_LABEL's game, and $APP_NAME doesn't copy it."
    if [ "$(head -1 "$MOVE_RECORD" 2>/dev/null || true)" = skipped ]; then
      IMPORT_WHY="$IMPORT_WHY Start fresh was chosen here, so install the game with Steam or ArenaNet's installer."
    elif [ "$(move_game)" = 01 ]; then
      IMPORT_WHY="$IMPORT_WHY Move it in again, in the main window, renames it back into this app without extra space."
    else
      IMPORT_WHY="$IMPORT_WHY At its first start $APP_NAME moves it in by a rename, without extra space."
    fi
    return 0
  fi
  if [ "$1" != "$2" ]; then IMPORT_WHY="$1 is a link or reached through one, so $APP_NAME doesn't copy it. Choose the folder it leads to."; return 0; fi
  l=$(find "$2" -type l -print -quit 2>/dev/null) || { IMPORT_WHY="$APP_NAME couldn't look through all of $2 for links, so it doesn't copy it."; return 0; }
  [ -n "$l" ] || return 1
  IMPORT_WHY="$l is a link, so $APP_NAME doesn't copy the game folder it is in: the copy would keep the link, which can lead to the original's files."
}
# game_line <game dir> [<as found>]: what the window lists, tab-separated (not a folder the import
# refuses, import_refused):
#   game <source> <route> <bytes> <same disk yes|no> <settings yes|no> <path>
game_line() {
  local d=$1
  case "$d/" in "$BOTTLE/"*) return 0 ;; esac
  if import_refused "${2:-$d}" "$d"; then return 0; fi
  printf 'game\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(source_label "$d")" "$(game_route_of "$d")" "$(folder_bytes "$d")" \
    "$(same_volume "$d" && echo yes || echo no)" "$(settings_source "$d" >/dev/null && echo yes || echo no)" "$d"
}

cmd_scan() {
  local c rel
  wine_places | while IFS= read -r c; do
    for rel in "${GAME_RELS[@]}"; do
      if game_ok "$c/$rel"; then game_line "$(cd "$c/$rel" && pwd -P)" "$c/$rel"; fi
    done
  done | awk -F'\t' '!seen[$NF]++'
  echo "@done scanned"
}

cmd_check_game() {
  local d
  game_at "${1:-}" || { echo "@error This folder has no Guild Wars 2 in it: it needs Gw2-64.exe and a Gw2.dat of more than 1 GB."; exit 1; }
  d=$GAME_DIR
  case "$d/" in "$BOTTLE/"*) echo "@error That is $APP_NAME's own copy of the game."; exit 1 ;; esac
  if import_refused "$GAME_LEX" "$d"; then echo "@error $IMPORT_WHY"; exit 1; fi
  game_line "$d" "$GAME_LEX"
  echo "@done $d"
}

# A Guild Wars 2 runs, in any Wine (its files may change while they are copied). In a sandbox only
# the sandbox's own count.
game_runs_anywhere() {
  local l
  l=$(ps -axww -o args= 2>/dev/null || true)
  printf '%s\n' "$l" | awk -v r="${ROOT:+$ROOT/}" 'tolower($0) ~ /gw2-64\.exe/ && (r == "" || index($0, r)) { f = 1 } END { exit !f }'
}

# clone_tree <source> <destination> <what> <progress label> [<bytes>]: the folder cloned (same disk:
# no extra space) or copied (another disk, or GW2_ON_MAC_IMPORT_COPY), the copy after a free-space
# check and with progress. <destination> must not exist; its folder must. Links inside it stay
# links (cp -R). CLONE_HOW: cloned or copied.
clone_tree() {
  local src=$1 dst=$2 what=$3 label=$4 total=${5:-} pid free w
  CLONE_HOW=""
  if [ -n "$DRY" ]; then
    if same_volume "$src"; then CLONE_HOW=cloned; echo "[dry-run] clone $src to $dst"
    else CLONE_HOW=copied; echo "[dry-run] copy $src to $dst"
    fi
    return 0
  fi
  if same_volume "$src"; then
    say "Cloning $what from $src: the same disk, so it takes no extra space"
    if run cp -Rpc "$src" "$dst" 2>>"$LOGFILE"; then
      CLONE_HOW=cloned
      [ -z "$total" ] || echo "@progress $label $total $total"
      return 0
    fi
    log "cloning failed; copying instead"
    w=$(with_game)
    safe_rm --quiet ${w:+"$w"} "$dst" || die "$APP_NAME couldn't remove the clone that failed ($dst), so it doesn't copy over it (details in $LOGS/install.log)."
  fi
  [ -n "$total" ] || total=$(folder_bytes "$src")
  free=$(free_kb)
  [ "$(( ${free:-0} * 1024 ))" -ge "$((total + 1000000000))" ] ||
    die "Not enough free disk space to copy $what: they need $(( (total + 999999999) / 1000000000 )) GB (and 1 GB to spare), $(( ${free:-0} / 1000000 )) GB are free."
  say "Copying $what from $src ($(( (total + 500000000) / 1000000000 )) GB, from another disk)"
  { printf '+ cp -Rp %q %q\n' "$src" "$dst"; } >>"$LOGFILE"
  cp -Rp "$src" "$dst" 2>>"$LOGFILE" &
  pid=$!
  FETCH_PID=$pid
  while kill -0 "$pid" 2>/dev/null; do
    echo "@progress $label $(folder_bytes "$dst") $total"
    sleep 1
  done
  wait "$pid" || { FETCH_PID=; die "Copying $what failed (details in $LOGS/install.log)."; }
  FETCH_PID=
  echo "@progress $label $total $total"
  CLONE_HOW=copied
}

# import_game <source dir> <bottle's game dir>: the folder cloned (same disk) or copied (with a
# free-space check and progress). Left out, and named in LEFT: my own addon's files (version.dll
# with its mark, gw2-ui-scale.*), arcdps (d3d11.dll or dxgi.dll; addons are not cleared for this
# engine yet) and another program's d3d11.dll. A ReShade (its d3d11.dll or dxgi.dll, and the
# ReShade.ini next to Gw2-64.exe, which points into the other install) stays behind too, named in
# RESHADE_LEFT. Any other addon comes along as it is (ADDONS names them).
import_game() {
  local src=$1 dst=$2 total n out="" arc="" other=""
  RESHADE_LEFT=""
  total=$(folder_bytes "$src")
  LEFT=""
  if [ -f "$src/version.dll" ] && grep -aq "$UI_MARK" "$src/version.dll"; then
    out=" version.dll" LEFT=" The larger interface's version.dll stayed behind: this app has its own."
  fi
  for n in $ARCDPS_DLLS; do
    [ -f "$src/$n" ] || continue
    # (arcdps at ReShade's chain path only through real folders: a link there leads to the source's
    # or another folder, and the copy keeps the link, so a removal would reach that file)
    case "$n" in
      "$ARC_CHAIN") chain_ok "$src" || continue ;;
    esac
    if is_arcdps "$src/$n"; then out="$out $n" arc=yes
    elif is_reshade "$src/$n"; then :
    elif [ "$n" = d3d11.dll ]; then out="$out $n" other=yes
    fi
  done
  [ -z "$arc" ] || LEFT="$LEFT arcdps stayed behind. Turn it on in Settings once it is cleared for this engine."
  [ -z "$other" ] || LEFT="$LEFT Another program's d3d11.dll stayed behind."
  if [ -e "$dst" ]; then
    [ -z "$(ls -A "$dst" 2>/dev/null)" ] ||
      die "The game's bottle already has a Guild Wars 2 folder ($dst). Uninstall $APP_NAME first to use your own game files."
    run rmdir "$dst"
  fi
  if [ -n "$DRY" ]; then
    echo "[dry-run] $(same_volume "$src" && echo clone || echo copy) $src ($total bytes) to $dst"
    IMPORT_HOW=cloned ADDONS=""
    return
  fi
  # (checked again under the lock, right before the transfer: the folder I said yes to, at that size,
  # still neither 0.1.x's nor a link; and room for all of it, since a clone may become a copy)
  if import_refused "$src" "$(cd "$src" 2>/dev/null && pwd -P || true)"; then die "$IMPORT_WHY"; fi
  [ "$src" = "$IMPORT_YES_PATH" ] && [ "$(folder_bytes "$src")" = "$IMPORT_YES_BYTES" ] ||
    die "$src isn't the folder you said yes to, or it changed since. Choose it again, and confirm the copy."
  total=$IMPORT_YES_BYTES n=$(free_kb)
  [ "$(( ${n:-0} * 1024 ))" -ge "$((total + 1000000000))" ] ||
    die "Not enough free disk space to copy the game's files: they may take up to $(( (total + 999999999) / 1000000000 )) GB (and 1 GB to spare), $(( ${n:-0} / 1000000 )) GB are free."
  run mkdir -p "$(dirname "$dst")"
  IMPORT_DST=$dst
  clone_tree "$src" "$dst" "the game's files" "Guild Wars 2" "$total"
  IMPORT_HOW=$CLONE_HOW
  # (the copy checked again: a link made on the chain path meanwhile keeps that file)
  for n in $out; do
    [ "$n" != "$ARC_CHAIN" ] || chain_ok "$dst" || continue
    run rm -f "$dst/$n"
  done
  run rm -f "$dst/gw2-ui-scale.ini" "$dst/gw2-ui-scale.log"
  for n in d3d11.dll dxgi.dll ReShade.ini; do
    if { [ "$n" = ReShade.ini ] && [ -f "$dst/$n" ]; } || is_reshade "$dst/$n"; then
      run rm -f "$dst/$n"
      RESHADE_LEFT=${RESHADE_LEFT:+$RESHADE_LEFT, }$n
    fi
  done
  [ -z "$RESHADE_LEFT" ] || say "ReShade stayed behind in $src ($RESHADE_LEFT): $APP_NAME puts in its own when you turn ReShade on in Settings › Interface"
  chmod -R u+w "$dst"
  ADDONS=$( (cd "$dst" && ls -d ./*.dll addons bin64/d3d9.dll 2>/dev/null || true) | sed 's|^\./||' | tr '\n' ',' | sed 's/,$//; s/,/, /g')
  [ -z "$ADDONS" ] || say "Addons that came along with the game's files: $ADDONS ($APP_NAME leaves them as they are)"
  log "game files $IMPORT_HOW: $src -> $dst ($total bytes)${out:+; left out:$out}"
}

# The bottle's Windows user: the name of its own folder in users/, else (a new bottle) crossover,
# the name 0.1.x's CrossOver engine gives every user. Mach9's Wine names the user after USER
# (dlls/ntdll/unix/loader.c), which wine_do and game_env pass, so a bottle keeps the name it was made
# with: crossover from this version on, the Mac's login in a bottle an earlier one made. The name
# is the profile folder's, and the key of what a program protected with CryptProtectData
# (dlls/crypt32/protectdata.c): a bottle moved from 0.1.x reads its own data only as crossover.
bottle_user() {
  local u
  if [ -d "$BOTTLE/drive_c/users/$WIN_USER" ]; then echo "$WIN_USER"; return; fi
  for u in "$BOTTLE/drive_c/users"/*; do
    [ -d "$u" ] || continue
    system_profile "${u##*/}" && continue
    printf '%s\n' "${u##*/}"; return
  done
  echo "$WIN_USER"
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
  backup="$to/$APP_FOLDER backup $(date '+%Y-%m-%d %H%M%S')"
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
  how="cloned from $label"
  [ "$IMPORT_HOW" != copied ] || how="copied from $label"
  if [ "$GAME" = yes ] || [ -n "$DRY" ]; then
    if [ "$route" = steam ]; then phase 5; else phase 4; fi
    step "Finishing touches"
    finish_touches
    IMPORT_DST="" IMPORT_ACF=""
    log "install import complete"
    echo "@done Guild Wars 2 is ready: its files were $how$([ "$SETTINGS_IMPORTED" = yes ] && echo ", with your game settings").$([ -z "$ADDONS" ] || echo " Addons that came along: $ADDONS; $APP_NAME leaves them as they are.")$LEFT$([ -z "$RESHADE_LEFT" ] || echo " ReShade stayed behind: turn it on in Settings › Interface.")$([ "$route" = steam ] && echo " Steam may check the files at the first Play.") Press Play."
  else
    step "Steam opens: sign in, and it brings Guild Wars 2 up to date"
    own_rules
    launch "$STEAM_EXE" "steam://install/$GW2_APPID"
    set_state stage waiting_game
    IMPORT_DST="" IMPORT_ACF=""
    log "install import: Steam's record of the game is not complete; waiting for Steam"
    echo "@done Your game files were $how.$LEFT Steam is starting: sign in, and it brings the game up to date; this window follows it."
  fi
}

# --- install move: GW2 on Mac 0.1.x's install into a new bottle of this app (docs/adr/0019, 0020)
#
# At its first start the window runs it by itself when status says move=yes: this app has no
# install of its own (no manifest, no bottle), 0.1.x has one (old_install), and neither a move nor
# Start fresh happened here before (MOVE_RECORD). It waits while anything of 0.1.x runs (old_busy).
# The bottle is new, made by this engine, with 0.1.x's Windows user (crossover). 0.1.x's Steam
# folder (Steam's login, config, userdata and the library with the game) takes the place of the
# one Valve's installer just made, or on ArenaNet's route its game folder comes over: renamed on
# the same disk, which is instant and takes no space, and never copied (move_rename). Another disk
# is refused before anything is written. The small things are cloned: the profile's Steam files,
# the game's settings, the ReShade folder. The addons come as they were, in the game folder, and
# the finishing touches put them in order as at every Play; the addon files 0.1.x had there are
# kept (MOVE_ADDONS) for a failure and for Rollback. A failure at any step renames the folder back
# with those files, then removes what the move made (CREATED, on_install_exit).

# The game folder's files that the app or an addon keeps there: arcdps and ReShade at either name,
# arcdps at ReShade's chain path, ReShade's ini and compiler, the larger interface's files. A move
# brings them along, and a failure or Rollback puts back the ones 0.1.x had (addons_save,
# addons_restore). ADDON_DIRS: the folders of the chain path, deepest first.
ADDON_FILES="d3d11.dll dxgi.dll d3dcompiler_47.dll ReShade.ini version.dll gw2-ui-scale.ini gw2-ui-scale.log addons/arcdps/chain/d3d11.dll"
ADDON_DIRS="addons/arcdps/chain addons/arcdps addons"

# addon_dir <file>: the folder of an ADDON_FILES name, "." for one at the top
addon_dir() { case "$1" in */*) echo "${1%/*}" ;; *) echo . ;; esac; }
# addon_real <game dir> <file>: no folder on the way to <file> inside the game folder is a link
addon_real() {
  local d=${2%/*}
  [ "$d" != "$2" ] || return 0
  while [ -n "$d" ] && [ "$d" != . ]; do
    [ ! -L "$1/$d" ] || return 1
    case "$d" in */*) d=${d%/*} ;; *) d="" ;; esac
  done
}

# addons_save <game dir> <folder>: ADDON_FILES as the game folder has them, copied file by file into
# <folder> (made anew), and in <folder>/list what was there: "file", "link" (left as it is, as is a
# file behind a linked folder) or "dir" for ADDON_DIRS
addons_save() {
  local g=$1 d=$2 f
  if [ -n "$DRY" ]; then echo "[dry-run] keep the addon files of $g in $d"; return 0; fi
  safe_rm --quiet "$d"
  mkdir -p "$d/files"
  for f in $ADDON_FILES; do
    if [ -L "$g/$f" ] || ! addon_real "$g" "$f"; then
      { [ ! -e "$g/$f" ] && [ ! -L "$g/$f" ]; } || echo "link $f"
    elif [ -f "$g/$f" ]; then
      mkdir -p "$d/files/$(addon_dir "$f")"
      cp -p "$g/$f" "$d/files/$f"
      echo "file $f"
    fi
  done >"$d/list"
  for f in $ADDON_DIRS; do [ ! -d "$g/$f" ] || [ -L "$g/$f" ] || echo "dir $f"; done >>"$d/list"
}

# addons_links <game dir>: no ADDON_FILES name in the game folder is a link or behind a linked
# folder. Rollback and a failed move put back the files 0.1.x had at those names, and a link's file
# (which the move may rewrite, ReShade.ini) would not come back with them.
addons_links() {
  local f
  [ -z "$DRY" ] || return 0
  for f in $ADDON_FILES; do
    if [ -L "$1/$f" ] || ! addon_real "$1" "$f"; then
      { [ -e "$1/$f" ] || [ -L "$1/$f" ]; } || continue
      die "$1/$f is a link, so $APP_NAME couldn't put $OLD_LABEL's addon files back exactly, and doesn't move this install. Start fresh in Settings › Troubleshooting installs anew."
    fi
  done
}

# move_game_real <game dir>: the game folder 0.1.x's install names has no link on the way from the
# home folder (no_link): what the move writes into it, and what an undo puts back, stays inside the
# folder that is renamed. Checked before the rename.
move_game_real() {
  [ -n "$DRY" ] || no_link "$1" ||
    die "$1 is a link or reached through one, so $APP_NAME doesn't move this install: what it writes there would reach files outside the folder it moves. Start fresh in Settings › Troubleshooting installs anew."
}

# addons_restore <game dir> <folder> <root>: ADDON_FILES as addons_save found them: each file put
# back (cp -p: its content, mode and time), one that wasn't there removed, a link left as it is;
# then the folders of ADDON_DIRS that weren't there, if empty. Only inside <root>, the renamed
# folder, once links are resolved: a game folder that isn't there, or leads out of it, is a failure.
# (The move and Move in refuse a game folder reached through a link before they rename anything,
# move_game_real.)
addons_restore() {
  local g=$1 d=$2 r f
  if [ -n "$DRY" ]; then echo "[dry-run] put back the addon files of $g from $d"; return 0; fi
  [ -f "$d/list" ] || return 1
  r=$(cd "$3" 2>/dev/null && pwd -P) || return 1
  case "$(cd "$g" 2>/dev/null && pwd -P)/" in "$r/"*) ;; *) log "$g isn't there, or leads out of $3: its addon files stay as they are"; return 1 ;; esac
  for f in $ADDON_FILES; do
    if grep -qxF "file $f" "$d/list"; then
      addon_real "$g" "$f" || continue
      # (a copy beside it, then a rename over it: the file is never missing)
      mkdir -p "$g/$(addon_dir "$f")" && cp -p "$d/files/$f" "$g/$f.gw2om-new.$$" && mv -f "$g/$f.gw2om-new.$$" "$g/$f" ||
        { rm -f "$g/$f.gw2om-new.$$"; return 1; }
    elif grep -qxF "link $f" "$d/list"; then
      :
    elif addon_real "$g" "$f" && { [ -f "$g/$f" ] || [ -L "$g/$f" ]; }; then
      rm -f "$g/$f" || return 1
    fi
  done
  for f in $ADDON_DIRS; do
    grep -qxF "dir $f" "$d/list" || [ -L "$g/$f" ] || ! addon_real "$g" "$f/x" || rmdir "$g/$f" 2>/dev/null || true
  done
  log "the addon files of $g as $OLD_LABEL had them ($d)"
}

# record_key <key>: old, new, game or inode from MOVE_RECORD; undo_key <key>: a line of MOVE_UNDO
record_key() { sed -n "s/^$1=//p" "$MOVE_RECORD" 2>/dev/null | tail -1; }
undo_key() { sed -n "s/^$1=//p" "$MOVE_UNDO" 2>/dev/null | tail -1; }
# move_pair <path> <path> [<game>]: one is a folder in 0.1.x's bottle's drive_c, the other in this
# app's, no ".." in either nor in the game folder's path inside: the only two places a rename read
# from MOVE_RECORD or MOVE_UNDO may join
in_drive_c() { path_under "$1" "$2/drive_c" && case "/$1/" in */../*|*/./*) return 1 ;; esac; }
move_pair() {
  case "/${3:-}/" in */../*|*/./*) return 1 ;; esac
  { in_drive_c "$1" "$OLD_BOTTLE" && in_drive_c "$2" "$BOTTLE"; } || { in_drive_c "$1" "$BOTTLE" && in_drive_c "$2" "$OLD_BOTTLE"; }
}

# no_link <folder>: a folder under the home folder with no link anywhere on the way from the home
# folder to it: its resolved path is its own path
no_link() {
  local h
  path_under "$1" "$H" && [ -d "$1" ] || return 1
  h=$(cd "$H" && pwd -P) || return 1
  [ "$(cd "$1" 2>/dev/null && pwd -P)" = "$h${1#"$H"}" ]
}

# same_disk <folder> <folder>: both on one volume, so a rename moves between them (not in the
# sandbox's other-disk test, GW2_ON_MAC_IMPORT_COPY)
same_disk() { [ -z "$IMPORT_COPY" ] && [ "$(stat -L -f %d "$1")" = "$(stat -L -f %d "$2")" ]; }

# rename_dir <from> <to>: rename(2) itself, through macOS's perl. Unlike mv it never copies (another
# volume fails with EXDEV) and never moves a folder into one that is there (rename fails, or
# replaces an empty folder). Its command line says gw2om-rename (backend_alive). Logged as "+ rename".
rename_dir() {
  { printf '+ rename'; printf ' %q' "$1" "$2"; printf '\n'; } >>"$LOGFILE"
  /usr/bin/perl -e 'rename($ARGV[1], $ARGV[2]) or die "rename: $!\n"' gw2om-rename "$1" "$2" 2>>"$LOGFILE"
}

# move_check <from> <to> <game>: the rename may go ahead, checked before anything changes: between
# the two bottles (move_pair), <from> a folder and <to>'s folder a folder with no link on the way
# from the home folder (no_link), <to> not there, both on one volume
move_check() {
  [ -z "$DRY" ] || return 0
  move_ok "$@" || die "$MOVE_WHY"
}
# move_ok <from> <to> <game>: move_check's checks without dying (recovery's renames take them too):
# 1, and MOVE_WHY says why
move_ok() {
  MOVE_WHY=""
  if ! move_pair "$1" "$2" "$3"; then MOVE_WHY="$APP_NAME moves the game only between $OLD_LABEL's bottle and its own, not $1 to $2."
  elif ! no_link "$1"; then MOVE_WHY="$1 isn't a folder, or is reached through a link, so $APP_NAME doesn't move it. Nothing changed."
  elif [ -e "$2" ] || [ -L "$2" ]; then MOVE_WHY="$2 is there already, so $APP_NAME doesn't move the game there. Nothing changed."
  elif ! no_link "${2%/*}"; then MOVE_WHY="${2%/*} isn't a folder, or is reached through a link, so $APP_NAME doesn't move the game there. Nothing changed."
  elif ! same_disk "$1" "${2%/*}"; then MOVE_WHY="$1 is on another disk than ${2%/*}. $APP_NAME moves the game only by renaming it, never by copying it, so nothing changed."
  fi
  [ -z "$MOVE_WHY" ]
}

# move_journal <kind> <from> <to> <game> <snapshot>: MOVE_UNDO, the transaction (kind install, rollback
# or move-in) before its first change: the folder's two places and its inode, the game folder's
# path in it, the addon files to put back if it is undone (a folder addons_save made), and what an
# install move makes (MOVE_MADE), removed when it is undone
move_journal() {
  [ -z "$DRY" ] || return 0
  printf 'kind=%s\nfrom=%s\nto=%s\ninode=%s\ngame=%s\nsnapshot=%s\ncreated=%s\n' "$1" "$2" "$3" "$(stat -f %i "$2")" "$4" "$5" "${MOVE_MADE:-}" |
    put "$MOVE_UNDO" 644
}

# move_rename <from> <to>: the folder renamed (rename_dir: instant, no space, the same inode), after
# move_check; the journal is written already
move_rename() {
  if [ -n "$DRY" ]; then echo "[dry-run] rename $1 to $2"; return 0; fi
  move_check "$1" "$2" "$(undo_key game)"
  say "Moving $1 to $2: a rename on the same disk, so it takes no extra space"
  rename_dir "$1" "$2" || die "$APP_NAME couldn't rename $1 to $2, so nothing changed (details in $LOGS/install.log)."
  [ "$(stat -f %i "$2")" = "$(undo_key inode)" ] || die "$2 isn't the folder $APP_NAME renamed (details in $LOGS/install.log)."
}

# move_where: where MOVE_UNDO's folder is, by its path and its inode: to, from, or empty (neither)
move_where() {
  local f t i
  f=$(undo_key from) t=$(undo_key to) i=$(undo_key inode)
  [ -n "$i" ] && move_pair "$f" "$t" "$(undo_key game)" || return 0
  if [ -d "$t" ] && [ ! -L "$t" ] && [ "$(stat -f %i "$t")" = "$i" ]; then echo to
  elif [ -d "$f" ] && [ ! -L "$f" ] && [ "$(stat -f %i "$f")" = "$i" ]; then echo from
  fi
}

# move_committed: MOVE_UNDO's transaction is done. An install move is, once MOVE_RECORD names its
# rename (the record is written after the rename and the addon steps); Rollback and Move in are
# done when MOVE_UNDO goes. The exit handlers and move_recover read it alike.
move_committed() {
  [ "$(undo_key kind)" = install ] && [ "$(head -1 "$MOVE_RECORD" 2>/dev/null || true)" = moved ] &&
    [ "$(record_key new)" = "$(undo_key to)" ] && [ "$(record_key inode)" = "$(undo_key inode)" ]
}

# move_undo: MOVE_UNDO's transaction undone (not committed): the folder found by its inode, the addon
# files of its snapshot put back into it (Rollback's wherever it is, since it changes them before
# the rename; the others' only once renamed), then renamed back if it was. 1 if it is at neither
# place, or can't be renamed back: then everything stays.
move_undo() {
  local f t g snap kind w
  [ -f "$MOVE_UNDO" ] || return 0
  f=$(undo_key from) t=$(undo_key to) g=$(undo_key game) snap=$(undo_key snapshot) kind=$(undo_key kind)
  w=$(move_where)
  case "$w" in
    to)
      # (the way back checked as the way there was, before anything changes)
      move_ok "$t" "$f" "$g" || { log "$t can't be renamed back to $f: $MOVE_WHY Everything stays."; return 1; }
      if [ "$kind" = rollback ]; then
        # (Rollback: back into this app's bottle first, then this app's addon files from its
        # snapshot; if they can't all come back, the snapshot and MOVE_UNDO stay)
        rename_dir "$t" "$f" || { log "$t couldn't be renamed back to $f; everything stays"; return 1; }
        log "renamed $t back to $f"
        [ -z "$snap" ] || addons_restore "$f${g:+/$g}" "$snap" "$f" || { log "the addon files of $f${g:+/$g} couldn't all be put back; $MOVE_UNDO stays"; return 1; }
      else
        # (a move or Move in: 0.1.x's addon files back while the folder is still in this app's
        # bottle, then the rename; if they can't all come back, everything stays for a retry)
        [ -z "$snap" ] || addons_restore "$t${g:+/$g}" "$snap" "$t" || { log "the addon files of $t${g:+/$g} couldn't all be put back; $MOVE_UNDO stays"; return 1; }
        rename_dir "$t" "$f" || { log "$t couldn't be renamed back to $f; everything stays"; return 1; }
        log "renamed $t back to $f"
      fi ;;
    from)
      if [ "$kind" = rollback ] && [ -n "$snap" ]; then
        # (no link on the way to it, checked again before every retry)
        no_link "$f" || { log "$f is reached through a link now; $MOVE_UNDO stays"; return 1; }
        addons_restore "$f${g:+/$g}" "$snap" "$f" || { log "the addon files of $f${g:+/$g} couldn't all be put back; $MOVE_UNDO stays"; return 1; }
      fi
      log "$f was not renamed" ;;
    *) log "the folder of $MOVE_UNDO is at neither $f nor $t with inode $(undo_key inode); everything stays"; return 1 ;;
  esac
}

# safe_rm [--with-game] [--quiet] <path>...: every recursive removal in this file goes through it. A
# folder with a game in it (a file named Gw2.dat or Gw2-64.exe anywhere inside, on its volume) stays,
# the log says why, and safe_rm returns 1 once it has done the rest; so does one find can't look
# through, and one with another volume mounted inside (rm -x doesn't cross into it, and find -xdev
# doesn't look there). A leftover folder can be removed later; a game moved from 0.1.x can't be had
# back. rm's own failure returns 1 too. --with-game removes a folder with a game anyway, only for an
# install that was never moved (never_moved), and only by its three callers: Uninstall
# (uninstall_files), the cleanup of a failed install of its own (on_install_exit), and an import's
# clone that failed, before the copy takes its place (clone_tree): the app's own copy, never the
# source. --quiet: no log line, and done in a dry run too (scratch folders).
safe_rm() {
  local with="" quiet="" p hit dev devs st=0
  while :; do
    case "${1:-}" in --with-game) with=yes; shift ;; --quiet) quiet=yes; shift ;; *) break ;; esac
  done
  for p in "$@"; do
    { [ -e "$p" ] || [ -L "$p" ]; } || continue
    if [ -d "$p" ] && [ ! -L "$p" ]; then
      # (every folder's device read to the end, a failure to read refused, then compared)
      dev=$(stat -f %d "$p")
      devs=$(find "$p" -xdev -type d -exec stat -f %d {} + 2>/dev/null) ||
        { log "$p stays: find couldn't look through all of it"; st=1; continue; }
      if printf '%s\n' "$devs" | awk -v d="$dev" '$0 != d { f = 1 } END { exit !f }'; then
        log "$p stays: another volume is mounted inside it"; st=1; continue
      fi
      if [ -z "$with" ]; then
        hit=$(find "$p" -xdev -type f \( -iname Gw2.dat -o -iname Gw2-64.exe \) -print -quit 2>/dev/null) ||
          { log "$p stays: find couldn't look through all of it for a game"; st=1; continue; }
        [ -z "$hit" ] || { log "$p stays: a game is in it ($hit)"; st=1; continue; }
      fi
    fi
    if [ -n "$quiet" ]; then rm -rfx "$p" || st=1; else run rm -rfx "$p" || st=1; fi
  done
  return $st
}

# never_moved: this install never came from a move of 0.1.x's: state origin not move or moved, no
# MOVE_UNDO, and no MOVE_RECORD in any form (a link, even a dangling one, counts) unless it is a
# file of exactly one line, Start fresh's "skipped". Only then may a removal take a game with it
# (safe_rm --with-game).
never_moved() {
  case "$(state origin)" in move|moved) return 1 ;; esac
  { [ ! -e "$MOVE_UNDO" ] && [ ! -L "$MOVE_UNDO" ]; } || return 1
  { [ ! -e "$MOVE_RECORD" ] && [ ! -L "$MOVE_RECORD" ]; } && return 0
  # (byte for byte: a shell's $(cat) would drop a NUL)
  [ -f "$MOVE_RECORD" ] && [ ! -L "$MOVE_RECORD" ] && printf 'skipped\n' | cmp -s - "$MOVE_RECORD"
}
# with_game: "--with-game" for never_moved, else nothing (safe_rm's first word)
with_game() { if never_moved; then echo --with-game; fi; }

# backend_alive: a rename helper (gw2om-rename) or another run of this backend that changes things
# is still running (pgrep -f): not this process, nor a subshell of it (same command line, its parent
# this process)
backend_alive() {
  local l
  l="$(pgrep -f 'gw2om-rename' 2>/dev/null || true) $(pgrep -f 'gw2om\.sh (install|rollback|move-in|start-fresh|uninstall)( |$)' 2>/dev/null || true)"
  l=$(printf '%s' "$l" | tr -s ' \n' ',,' | sed 's/^,//; s/,$//')
  [ -n "$l" ] || return 1
  ps -o pid=,ppid= -p "$l" 2>/dev/null | awk -v me="$$" '$1 != me && $2 != me { f = 1 } END { exit !f }'
}

# move_session: the session's lock taken (registry_lock, which a Play needs before it starts Wine) and
# held until move_session_end: SESSION_LOCKED=move, so the registry writes on the way don't let it
# go. Under it, nothing of this app's or 0.1.x's Wine runs (checked again).
move_session() {
  [ -z "$DRY" ] || return 0
  move_idle || die "$IDLE_WHY"
  stop_watcher
  registry_lock || die "A session of Guild Wars 2 is starting or ending, so $APP_NAME doesn't move the game now. Quit the game and Steam, then try again."
  SESSION_LOCKED=move
  move_idle || die "$IDLE_WHY"
}
# move_idle: nothing of this app's or 0.1.x's Wine runs (this app's leftovers are ended); else 1, and
# IDLE_WHY says what runs
move_idle() {
  local l b
  end_leftovers
  l=$(proc_list)
  b=$(busy_of "$l")
  case "$b" in game|steam|installer|blishhud|session) IDLE_WHY=$(busy_message "$b" "$l"); return 1 ;; esac
  old_busy
  [ "$OLD_BUSY" = none ] || { IDLE_WHY="Something of $OLD_LABEL is running ($OLD_BUSY), so $APP_NAME doesn't move the game now. Quit it, then try again."; return 1; }
}
move_session_end() { [ "${SESSION_LOCKED:-}" != move ] || { SESSION_LOCKED=""; registry_unlock; }; }

# move_recover (lock, with the install lock held): a MOVE_UNDO here belongs to a run that was killed,
# since a running one would hold the lock. Nothing happens while its rename helper or another
# backend run is alive, or Wine runs, here or in 0.1.x (the next start tries again); else under the
# session's lock too: a committed transaction keeps its result; any other is undone (move_undo),
# and what that install made goes, but nothing that holds the game (safe_rm). MOVE_UNDO goes last,
# so a kill in the middle of this runs it again.
MOVE_MADE_NAMES="state install-manifest.json moved-from-0.1 settings.conf dxmt.conf compatdb.rules ReShade reshade-compiler engine bottle dev-switches.conf 0.1-addons"
move_recover() {
  local c created
  [ -z "$DRY" ] && [ -f "$MOVE_UNDO" ] || return 0
  log "a run that was stopped left $MOVE_UNDO"
  if backend_alive; then unlock; die "$APP_NAME is still finishing a move of the game. Try again in a few seconds."; fi
  move_idle || { unlock; die "$IDLE_WHY"; }
  registry_lock || { unlock; die "A session of Guild Wars 2 is starting or ending, so $APP_NAME finishes the stopped move of the game later."; }
  SESSION_LOCKED=move
  move_idle || { move_session_end; unlock; die "$IDLE_WHY"; }
  if move_committed; then
    log "its move was done; it stays"
  else
    move_undo || { move_session_end; unlock; die "A move of Guild Wars 2 didn't finish, and its folder isn't where it left it. $APP_NAME changes nothing until it is: details in $LOGS/install.log."; }
    created=$(undo_key created)
    set -f
    for c in $created; do
      in_list "$c" "$MOVE_MADE_NAMES" || continue
      safe_rm "$APPDIR/$c" && log "removed $c (the stopped install)" || true
    done
    set +f
    identity_orphan
  fi
  rm -f "$MOVE_UNDO"
  safe_rm --quiet "$MOVE_SNAP"
  move_session_end
}

# move_game: where the folder a move renamed is now: here (this app's bottle), 01 (back in 0.1.x's
# folder: Rollback) or empty (no such move, or the game is gone)
move_game() {
  local o n i
  first_line_into o "$MOVE_RECORD"
  [ "$o" = moved ] || return 0
  o=$(record_key old) n=$(record_key new) i=$(record_key inode)
  [ -n "$i" ] && move_pair "$o" "$n" "$(record_key game)" || return 0
  # (the recorded inode at the place: another folder there isn't the moved game)
  if [ -d "$n" ] && [ ! -L "$n" ] && [ "$(stat -f %i "$n")" = "$i" ]; then echo here
  elif [ -d "$o" ] && [ ! -L "$o" ] && [ "$(stat -f %i "$o")" = "$i" ]; then echo 01
  fi
}

# old_place: the folder the move renames (Steam's on Steam's route, else the game's), after old_install
old_place() { if [ "$OLD_ROUTE" = steam ]; then echo "$OLD_STEAM"; else echo "$OLD_GAME"; fi; }
# move_target (after old_install): MOVE_SRC, the folder the move renames; MOVE_DST, its place in this
# app's bottle; MOVE_GAME, the game folder's path inside it (empty: the folder is the game's)
move_target() {
  MOVE_SRC=$(old_place) MOVE_GAME=""
  if [ "$OLD_ROUTE" = steam ]; then MOVE_DST=$STEAM_DIR MOVE_GAME=${OLD_GAME#"$OLD_STEAM/"}
  else MOVE_DST="$BOTTLE/drive_c/${OLD_GAME#"$OLD_BOTTLE/drive_c/"}"
  fi
}

# old_install: 0.1.x's install, if it has one to move: its manifest, its bottle, and a complete
# Guild Wars 2 (game_ok) where its state says: in its Steam folder's own library, or on ArenaNet's
# route at its game_dir. OLD_ROUTE, OLD_GAME. (A few stats: status runs it.)
old_install() {
  local route m dir
  OLD_ROUTE="" OLD_GAME=""
  [ -f "$OLD_APPDIR/install-manifest.json" ] && [ -f "$OLD_BOTTLE/system.reg" ] || return 1
  route=$(sed -n 's/^route=//p' "$OLD_APPDIR/state" 2>/dev/null | tail -1)
  case "$route" in
    steam)
      m="$OLD_STEAM/steamapps/appmanifest_$GW2_APPID.acf"
      [ -f "$m" ] || return 1
      dir="$OLD_STEAM/steamapps/common/$(acf "$m" installdir)" ;;
    arenanet)
      dir=$(sed -n 's/^game_dir=//p' "$OLD_APPDIR/state" 2>/dev/null | tail -1)
      case "$dir" in */../*|*/..) dir="" ;; "$OLD_BOTTLE/drive_c/"?*) ;; *) dir="" ;; esac
      [ -n "$dir" ] || dir="$OLD_BOTTLE/drive_c/Program Files/Guild Wars 2" ;;
    *) return 1 ;;
  esac
  case "$dir" in */) return 1 ;; esac
  game_ok "$dir" || return 1
  OLD_ROUTE=$route OLD_GAME=$dir
}

# move_lines (status, settings): old_install, move (yes: the window starts the move), the record,
# 0.1.x's route, and while move=yes what of 0.1.x runs and the sentence the window shows for it
move_lines() {
  local m=no v
  if old_install; then
    echo "old_install=yes"
    [ -f "$MANIFEST" ] || [ -d "$BOTTLE" ] || [ -f "$MOVE_RECORD" ] || m=yes
  else
    echo "old_install=no"
  fi
  echo "move=$m"
  first_line_into v "$MOVE_RECORD"
  echo "move_record=$v"
  echo "move_route=$OLD_ROUTE"
  OLD_BUSY=none OLD_WAIT=""
  [ "$m" != yes ] || old_busy
  echo "move_busy=$OLD_BUSY"
  echo "move_wait=$OLD_WAIT"
  echo "move_game=$(move_game)"
  # (the room a move or Move in needs: the engine and the bottle, as preflight checks; the game
  # moves by a rename)
  echo "move_disk_needed=3000000000"
  echo "rollback_version=$LAST_01"
  echo "rollback_dmg=$LAST_01_DMG"
}

# move_check_old: nothing of 0.1.x runs (before the rename and each tree the move clones, and after
# the last)
move_check_old() {
  old_busy
  [ "$OLD_BUSY" = none ] || die "$OLD_LABEL started while the move ran, so it stopped and undid what it had done. $OLD_WAIT"
}

# move_fail <point>: the sandbox's failure at that step of the move (GW2_ON_MAC_MOVE_FAIL)
move_fail() {
  [ -n "$ROOT" ] && [ "${GW2_ON_MAC_MOVE_FAIL:-}" = "$1" ] || return 0
  die "The move failed at $1 (GW2_ON_MAC_MOVE_FAIL, a test)."
}

# move_inside <dir> <base>: <dir> is a folder inside <base> once links are resolved. A rename and
# cp -R keep a link as a link, so a linked folder in 0.1.x's tree would lead the writes after the
# move (the addons, ReShade's ini) into 0.1.x's files or elsewhere.
move_inside() {
  local d b
  [ -z "$DRY" ] && [ -e "$1" ] || return 0
  d=$(cd "$1" 2>/dev/null && pwd -P) || d=""
  b=$(cd "$2" && pwd -P)
  case "$d/" in "$b/"?*) return 0 ;; esac
  die "$1 leads outside $2 (a link in $OLD_LABEL's folder?), so $APP_NAME doesn't move this install. Start fresh in Settings › Troubleshooting installs anew."
}

# path_under <path> <folder>: <path> is inside <folder> (a case of its own: bash 3.2 can't parse a
# case pattern's parenthesis inside a $(...))
path_under() { case "$1" in "$2/"?*) return 0 ;; esac; return 1; }

# move_links <folder>...: every link in what the move renamed, cloned or kept leads to a file
# inside this app's folder, its whole chain resolved (realpath). A rename and cp -R keep a link as a
# link, and what writes after the move (ReShade's ini, arcdps's renames, the addons, then Steam, the game and ReShade
# themselves) would write through it: into 0.1.x's folders, or into a folder elsewhere that 0.1.x
# links to as well, such as a ReShade folder on another disk. A link to a folder counts as leading
# out wherever it leads (what is in that folder isn't looked through), and so does one that leads
# nowhere.
move_links() {
  local d l p ap bad
  [ -z "$DRY" ] || return 0
  ap=$(cd "$APPDIR" && pwd -P)
  bad=$(for d in "$@"; do
      { [ -e "$d" ] || [ -L "$d" ]; } || continue
      find "$d" -type l 2>/dev/null | while IFS= read -r l; do
        p=$(realpath "$l" 2>/dev/null) || p=""
        [ -n "$p" ] && [ -f "$p" ] && path_under "$p" "$ap" || echo "$l"
      done
    done | head -1) || true
  [ -z "$bad" ] ||
    die "$bad is a link to a folder or out of the files the move brought, so $APP_NAME doesn't move this install: what it writes there would reach $OLD_LABEL's files. Start fresh in Settings › Troubleshooting installs anew."
}

# move_paths <ini>: 0.1.x's folders in it (or in the file it links to), as ReShade's ini spells them (Z:\...\GW2 on Mac, a
# comma doubled), now this app's: its BasePath, IntermediateCachePath (0.1.x's cache folder) and any
# path a player set by hand. A name is replaced where it ends: at a backslash, a quote, a comma,
# a semicolon or the line's end.
move_paths() {
  local f=$1 tmp
  [ -f "$f" ] || return 0
  # (a link: the file it leads to, which move_links has kept inside this app's folder; checked
  # again here, since this is the one write the move makes in a file it didn't create)
  if [ -L "$f" ]; then
    f=$(realpath "$f") || return 1
    path_under "$f" "$(cd "$APPDIR" && pwd -P)" || return 1
  fi
  if [ -n "$DRY" ]; then echo "[dry-run] $OLD_LABEL's folders in $f renamed to this app's"; return 0; fi
  tmp="$f.gw2om-new.$$"
  OA="$(winpath "$OLD_APPDIR")" NA="$(winpath "$APPDIR")" OC="$(winpath "$OLD_CACHE")" NC="$(winpath "$CACHE")" LC_ALL=C awk '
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
  log "$f: $OLD_LABEL's folders renamed to this app's"
}

# move_reshade: 0.1.x's ReShade folder (its ini, presets, shaders, textures, screenshots) cloned
# into this app's, with the record of the compiler 0.1.x put next to Gw2-64.exe. A ReShade folder
# this app has already (an earlier install's, which Uninstall left) stays as it is, and 0.1.x's
# stays where it is. Then ReShade's two inis name this app's folders (move_paths): else ReShade
# would write into 0.1.x's cache. MOVE_RS: moved, kept or empty.
move_reshade() {
  MOVE_RS=""
  if [ -d "$OLD_APPDIR/ReShade" ]; then
    if [ -e "$RS" ] || [ -L "$RS" ]; then
      say "$APP_NAME's ReShade folder is there already ($RS): it stays, and $OLD_LABEL's stays in $OLD_APPDIR/ReShade"
      MOVE_RS=kept
    else
      clone_tree "$OLD_APPDIR/ReShade" "$RS" "ReShade's folder" ReShade
      MOVE_RS=moved
    fi
  fi
  move_links "$RS"
  if [ -f "$OLD_APPDIR/reshade-compiler" ] && [ ! -e "$RS_COMPILER_RECORD" ]; then
    run cp -p "$OLD_APPDIR/reshade-compiler" "$RS_COMPILER_RECORD"
  fi
  move_paths "$RS/ReShade.ini" || die "$APP_NAME couldn't change ReShade's settings ($RS/ReShade.ini). Try again (details in $LOGS/install.log)."
  move_paths "$GAME_DIR/ReShade.ini" || die "$APP_NAME couldn't change $GAME_DIR/ReShade.ini. Try again (details in $LOGS/install.log)."
}

# install_moved <route>: install move after the engine, the settings (move_settings) and the
# bottle. Steam's route runs Valve's installer first, as for an install (its registry), then 0.1.x's
# Steam folder takes the new one's place.
install_moved() {
  local route=$1 u ou d dst what="" lost files steamline src
  ou="$OLD_BOTTLE/drive_c/users/$WIN_USER"
  [ -n "$DRY" ] || [ "$(bottle_user)" = "$WIN_USER" ] ||
    die "Wine made the new bottle's user $(bottle_user), not $WIN_USER, so $APP_NAME can't move $OLD_LABEL's install into it."
  u="$BOTTLE/drive_c/users/$WIN_USER"
  phase 3
  if [ "$route" = steam ]; then
    install_steam
    move_fail steam
    phase 4
  fi
  step "Your install, from $OLD_LABEL"
  src=$MOVE_SRC dst=$MOVE_DST
  # (from here to the record, the session's lock too: no Play, and no Wine of either app)
  move_session
  if [ "$route" = steam ]; then
    safe_rm "$STEAM_DIR" || die "$APP_NAME couldn't remove the Steam folder Valve's installer made (details in $LOGS/install.log)."
  else
    run mkdir -p "${dst%/*}"
  fi
  move_check "$src" "$dst" "$MOVE_GAME"
  # (the profile's folders are replaced below: the game must not be under them)
  ! path_under "$dst" "$u/AppData" || die "$OLD_LABEL's game folder is inside its profile ($OLD_GAME), so $APP_NAME doesn't move this install. Start fresh in Settings › Troubleshooting installs anew."
  # (the addon files 0.1.x has in the game folder, for a failure and for Rollback)
  move_game_real "$OLD_GAME"
  addons_links "$OLD_GAME"
  CREATED="$CREATED 0.1-addons"
  addons_save "$OLD_GAME" "$MOVE_ADDONS"
  test_pause move-before-rename
  move_rename "$src" "$dst"
  test_pause move-renamed
  move_fail files
  # (the profile: Steam's files in AppData/Local on Steam's route, the game's settings folder)
  for d in "AppData/Local/Steam" "AppData/Roaming/Guild Wars 2"; do
    [ -d "$ou/$d" ] || continue
    [ "$route" = steam ] || [ "$d" != AppData/Local/Steam ] || continue
    move_check_old
    safe_rm "${u:?}/$d" || die "$APP_NAME kept $u/$d: a game is in it (details in $LOGS/install.log)."
    run mkdir -p "$(dirname "$u/$d")"
    clone_tree "$ou/$d" "$u/$d" "$(basename "$d")'s folder in AppData" "$(basename "$d")"
  done
  move_fail profile
  move_check_old
  move_links "$dst" "$u/AppData/Local/Steam" "$u/AppData/Roaming/Guild Wars 2"
  if [ -z "$DRY" ]; then
    set_state route "$route"
    set_state origin move
    [ "$route" = steam ] || set_state game_dir "$dst"
  fi
  game_state
  [ -n "$DRY" ] || [ -n "$GAME_DIR" ] || die "The game's folder isn't where $OLD_LABEL's Steam says it is. Start fresh in Settings › Troubleshooting installs anew."
  move_inside "$GAME_DIR" "$BOTTLE"
  move_reshade
  move_blishhud "$ou" "$u"
  move_check_old
  move_fail reshade
  write_manifest
  if [ "$GAME" = yes ] || [ -n "$DRY" ]; then
    if [ "$route" = steam ]; then phase 5; else phase 4; fi
    step "Finishing touches"
    finish_touches
    move_fail finish
  else
    set_state stage waiting_game
  fi
  # (the commit: the record names both places of the renamed folder and its inode. Once it is
  # written the move is done, for the exit handler and move_recover alike (move_committed))
  printf 'moved\nold=%s\nnew=%s\ngame=%s\ninode=%s\n' "$src" "$dst" "$MOVE_GAME" "$( [ -n "$DRY" ] || undo_key inode)" |
    put "$MOVE_RECORD" 644
  test_pause move-done
  # (nothing of this install goes on a failure from here: the commit is written)
  CREATED="" IMPORT_DST=""
  [ -n "$DRY" ] || rm -f "$MOVE_UNDO"
  test_pause move-retired
  move_session_end
  log "install move complete ($src renamed to $dst)"
  # (what 0.1.x's folders lack of a Blish HUD that is on, Wine Mono above all. The move is done, so
  # nothing here fails it: a download that doesn't come is a warning, and Repair tries again)
  ( die() { warn "Blish HUD isn't ready yet. $* Click Repair to set it up again."; exit 1; }
    trap 'safe_rm --quiet "$BLISHHUD_DOWNLOADS" "$BLISHHUD_NEW" || true' EXIT
    sync_blishhud ) || true
  if [ "$GAME" != yes ] && [ -z "$DRY" ]; then
    step "Steam opens: it brings Guild Wars 2 up to date"
    launch "$STEAM_EXE" "steam://install/$GW2_APPID"
  fi
  # (what came along: the addons as the game folder has them now)
  arcdps_state
  reshade_state
  [ "$ARC" != on ] || what="arcdps"
  [ "$RSH" != on ] || what="${what:+$what, }ReShade$([ "$MOVE_RS" != moved ] || echo " with your presets")"
  [ "$(uiscale_state)" != on ] || what="${what:+$what, }the larger interface"
  blishhud_state
  [ "$BH" != on ] || what="${what:+$what, }Blish HUD"
  lost="" files="Guild Wars 2" steamline=""
  move_changes
  [ -z "$MOVE_LOST" ] || lost=" $MOVE_LOST"
  if [ "$route" = steam ]; then files="Steam with Guild Wars 2 in its library" steamline=" Steam may ask you to sign in once."; fi
  if [ "$GAME" = yes ] || [ -n "$DRY" ]; then
    echo "@done Your install moved from $OLD_LABEL: $files (moved on this disk, no extra space), your game settings${what:+, your addons as they were ($what)} and your settings.$lost$steamline To play on $OLD_LABEL again, choose Rollback to $LAST_01 in Settings › Troubleshooting. Press Play."
  else
    echo "@done Your install moved from $OLD_LABEL.$lost Steam is starting: it brings the game up to date, and may ask you to sign in once; this window follows it."
  fi
}

# rollback_game (with the install lock held): the folder the move renamed goes back where 0.1.x had
# it, a rename again. Under the session's lock (move_session) and only once the rename is checked
# (move_check: 0.1.x's place free, no link, one volume), this app's addon files in the game folder
# are kept (MOVE_SNAP, for an undo), 0.1.x's put back (MOVE_ADDONS), and the folder renamed, so
# 0.1.x finds its install as on the day of the move, with the game as this app left it. Done when
# MOVE_UNDO goes; a failure or a cancel before that undoes it (on_move_exit).
rollback_game() {
  local o n g
  o=$(record_key old) n=$(record_key new) g=$(record_key game)
  [ -f "$OLD_BOTTLE/system.reg" ] || die "$OLD_LABEL's bottle isn't there any more ($OLD_BOTTLE), so the game stays in $APP_NAME."
  move_session
  move_check "$n" "$o" "$g"
  # (0.1.x's addon files, kept at the move, must be there to go back: without their list, that is a
  # failed restore, and nothing changes)
  [ -n "$DRY" ] || [ -f "$MOVE_ADDONS/list" ] ||
    die "$APP_NAME didn't find $OLD_LABEL's addon files it kept ($MOVE_ADDONS/list), so the game stays here."
  # (the game itself must be in the folder that goes back, its resolved tree on its volume: Steam
  # may have moved it to another library in this app's bottle, and then that holds the only copy)
  [ -n "$DRY" ] || [ -n "$(find "$n" -xdev -type f -iname Gw2.dat -print -quit 2>/dev/null)" ] ||
    die "Guild Wars 2 isn't in the folder that came from $OLD_LABEL any more ($n), so $APP_NAME doesn't give that folder back. Move the game back into $n${g:+/$g} in Steam (Properties › Installed Files › Move install folder), then try again."
  # (the game folder the move recorded, there and with no link on the way: 0.1.x's addon files go
  # back into it. This app's addon files are kept for an undo: none may be a link)
  [ -n "$DRY" ] || no_link "$n${g:+/$g}" ||
    die "The game's folder isn't where the move put it ($n${g:+/$g}), or is reached through a link, so $APP_NAME can't put $OLD_LABEL's addon files back. Move the game back there in Steam (Properties › Installed Files › Move install folder), then try again."
  addons_links "$n${g:+/$g}"
  MOVE_MADE=""
  addons_save "$n${g:+/$g}" "$MOVE_SNAP"
  move_journal rollback "$n" "$o" "$g" "$MOVE_SNAP"
  # (if they can't all go back, nothing goes: the undo puts this app's back from its snapshot)
  addons_restore "$n${g:+/$g}" "$MOVE_ADDONS" "$n" || die "$APP_NAME couldn't put back $OLD_LABEL's addon files, so the game stays here (details in $LOGS/install.log)."
  move_rename "$n" "$o"
  test_pause rollback-renamed
  [ -n "$DRY" ] || rm -f "$MOVE_UNDO"
  safe_rm --quiet "$MOVE_SNAP"
  move_session_end
  log "rollback: $n renamed back to $o"
}

# on_move_exit: Rollback's, Move in's and Start fresh's EXIT trap: after a failure or a cancel a
# transaction that isn't done is undone (MOVE_UNDO goes once it is), then the locks go
on_move_exit() {
  local st=$?
  if [ $st -ne 0 ] && [ -z "$DRY" ] && [ -f "$MOVE_UNDO" ]; then
    if move_undo; then rm -f "$MOVE_UNDO"; safe_rm --quiet "$MOVE_SNAP" || true; else log "the renamed folder isn't where it was left; $MOVE_UNDO stays for the next start"; fi
  fi
  move_session_end
  unlock
}

# rollback (Settings › Troubleshooting, Rollback to 0.1.x): rollback_game. This app's install stays
# without the game (status: move_game=01), and the window shows how to go back to 0.1.x and how to
# move the game in again (move-in). Refused while Steam or the game runs here.
cmd_rollback() {
  open_log
  log "---- rollback $VERSION root=${ROOT:-/} dry=${DRY:-0}"
  CREATED=""
  check_not_running
  lock
  trap on_move_exit EXIT
  trap 'exit 143' TERM INT HUP
  [ "$(move_game)" = here ] || die "There is no game moved from $OLD_LABEL in $APP_NAME's bottle, so Rollback changed nothing."
  rollback_game
  echo "@done Guild Wars 2 is back in $OLD_LABEL's folder. To play on it, download GW2 on Mac $LAST_01, quit $APP_NAME, and drag GW2 on Mac $LAST_01 to Applications over it."
}

# move-in (the main window after a rollback): the folder renamed into this app's bottle again, as
# the move did it, under the session's lock to the end: the rename checked, 0.1.x's addon files kept
# (MOVE_ADDONS), the rename, the links checked, ReShade's ini in the game folder naming this app's
# folders, the finishing touches; or on Steam's route with a game Steam hasn't finished, the stage
# set to wait for Steam, which starts once the move-in is done. A failure or a cancel before the
# end renames it back (on_move_exit).
cmd_move_in() {
  local o n g
  open_log
  log "---- move-in $VERSION root=${ROOT:-/} dry=${DRY:-0}"
  CREATED="" MOVE_MADE=""
  check_not_running
  lock
  trap on_move_exit EXIT
  trap 'exit 143' TERM INT HUP
  [ -f "$MANIFEST" ] || die "$APP_NAME is not installed."
  [ "$(move_game)" = 01 ] || die "The game isn't waiting in $OLD_LABEL's folder, so Move in changed nothing."
  o=$(record_key old) n=$(record_key new) g=$(record_key game)
  move_session
  move_check "$o" "$n" "$g"
  move_game_real "$o${g:+/$g}"
  addons_links "$o${g:+/$g}"
  addons_save "$o${g:+/$g}" "$MOVE_ADDONS"
  move_journal move-in "$o" "$n" "$g" "$MOVE_ADDONS"
  move_rename "$o" "$n"
  move_links "$n"
  game_state
  [ -n "$DRY" ] || [ -n "$GAME_DIR" ] || die "The game's folder isn't where $APP_NAME's Steam says it is, so it goes back to $OLD_LABEL."
  [ -n "$DRY" ] || [ "$GAME" = yes ] || [ "$(state route)" = steam ] || die "The game in $OLD_LABEL's folder isn't complete, so it goes back there. Let $OLD_LABEL's launcher finish it first."
  move_inside "$GAME_DIR" "$BOTTLE"
  move_paths "$GAME_DIR/ReShade.ini" || die "$APP_NAME couldn't change $GAME_DIR/ReShade.ini. Try again (details in $LOGS/install.log)."
  if [ "$GAME" = yes ] || [ -n "$DRY" ]; then finish_touches; else set_state stage waiting_game; fi
  [ -n "$DRY" ] || rm -f "$MOVE_UNDO"
  move_session_end
  log "move-in: $o renamed to $n"
  if [ "$GAME" = yes ] || [ -n "$DRY" ]; then
    echo "@done Guild Wars 2 moved in from $OLD_LABEL again (on this disk, no extra space). Press Play."
  else
    # (Steam's record says the game isn't complete: Steam brings it up to date, the window follows)
    step "Steam opens: it brings Guild Wars 2 up to date"
    launch "$STEAM_EXE" "steam://install/$GW2_APPID"
    echo "@done Guild Wars 2 moved in from $OLD_LABEL again. Steam is starting: it brings the game up to date; this window follows it."
  fi
}

# --- check-setup: ArenaNet's Gw2Setup-64.exe, checked without new tools (macOS's own openssl):
# a PE x86_64 executable with an Authenticode signature that is valid (the signer's signature over
# its signed attributes; their message digest over the SpcIndirectData content), covers this very
# file (its PE hash, recomputed here) and was made with a certificate issued to ArenaNet. The
# certificate chain ends in Windows' roots, which macOS doesn't have: it is not checked.

le32() { od -An -tu4 -j "$2" -N4 "$1" | tr -d ' '; }   # <file> <offset>
le16() { od -An -tu2 -j "$2" -N2 "$1" | tr -d ' '; }
bytes() { dd if="$1" bs=1 skip="$2" count="$3" 2>/dev/null; }   # <file> <offset> <count>
setup_bad() { echo "@error $*"; exit 1; }
cmd_check_setup() {
  local f=${1:-} pe opt cs dd certoff certlen size t line o hl l alg want got md attrs sigline ok="" cert subject
  # (its pipes stop reading early on purpose: grep -m1, head -c)
  set +o pipefail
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
  [ "$certoff" -gt 0 ] && [ "$certlen" -gt 8 ] && [ $((certoff + certlen)) -le "$size" ] ||
    setup_bad "This program is not signed. Download Gw2Setup-64.exe again from ArenaNet's site."
  t=$(mktemp -d "${TMPDIR:-/tmp}/gw2om-check.XXXXXX"); CHECK_TMP=$t
  trap 'safe_rm --quiet "$CHECK_TMP" || true' EXIT
  # WIN_CERTIFICATE: dwLength, wRevision, wCertificateType, then the PKCS#7 SignedData (DER)
  bytes "$f" $((certoff + 8)) $((certlen - 8)) >"$t/sig.der"
  /usr/bin/openssl asn1parse -inform DER -in "$t/sig.der" >"$t/asn1.txt" 2>/dev/null ||
    setup_bad "The signature of this file can't be read. Download Gw2Setup-64.exe again from ArenaNet's site."
  # "<offset> <header length> <length>" of an asn1parse line
  pos() { echo "$1" | sed -n 's/^ *\([0-9]*\):d=[0-9]* *hl=\([0-9]*\) *l= *\([0-9]*\).*/\1 \2 \3/p'; }
  # the SpcIndirectDataContent: its digest algorithm and the PE hash it carries
  line=$(grep -n ':1.3.6.1.4.1.311.2.1.4$' "$t/asn1.txt" | head -1 | cut -d: -f1)
  [ -n "$line" ] || setup_bad "This is not an Authenticode signature."
  # shellcheck disable=SC2046 # (pos prints three numbers, split on purpose)
  set -- $(pos "$(sed -n "$((line + 2))p" "$t/asn1.txt")"); o=$1 hl=$2 l=$3
  bytes "$t/sig.der" $((o + hl)) "$l" >"$t/spc.bin"
  alg=$(sed -n "$((line + 2)),\$p" "$t/asn1.txt" | grep -m1 -oE ':(sha1|sha256|sha384|sha512)$' | tr -d :)
  want=$(sed -n "$((line + 2)),\$p" "$t/asn1.txt" | grep -m1 'OCTET STRING' | sed 's/.*\[HEX DUMP\]://' | tr 'A-F' 'a-f')
  [ -n "$alg" ] && [ -n "$want" ] || setup_bad "This is not an Authenticode signature."
  # this file's PE hash: all of it but the checksum, the certificate table entry and the table
  got=$( { head -c "$cs" "$f"; bytes "$f" $((cs + 4)) $((dd - cs - 4))
           tail -c +$((dd + 8 + 1)) "$f" | head -c $((certoff - dd - 8)); } | shasum -a "${alg#sha}" | cut -d' ' -f1)
  [ "$want" = "$got" ] || setup_bad "This file was changed after it was signed. Download Gw2Setup-64.exe again from ArenaNet's site."
  # the signer's signed attributes (the first SignerInfo's [0], the one around the first
  # messageDigest): their messageDigest must be the digest of the SpcIndirectData content, and the
  # signature is over them (as a SET)
  attrs=$(awk '{ d = $1; sub(/^.*d=/, "", d); d += 0 }
    /cont \[ 0 \]/ { c[d] = $0 }
    /:messageDigest$/ { print c[d - 2]; exit }' "$t/asn1.txt")
  [ -n "$attrs" ] || setup_bad "The signature has no signed attributes."
  # shellcheck disable=SC2046
  set -- $(pos "$attrs"); o=$1 hl=$2 l=$3
  { printf '\061'; bytes "$t/sig.der" $((o + 1)) $((hl + l - 1)); } >"$t/attrs.der"
  md=$(grep -A2 ':messageDigest$' "$t/asn1.txt" | grep -m1 'OCTET STRING' | sed 's/.*\[HEX DUMP\]://' | tr 'A-F' 'a-f')
  [ "$md" = "$(shasum -a "${alg#sha}" "$t/spc.bin" | cut -d' ' -f1)" ] || setup_bad "The signature of this file is not valid."
  # the signature: the OCTET STRING after the signed attributes' end
  sigline=$(awk -v end=$((o + hl + l)) '{ split($1, a, ":"); if (a[1] + 0 >= end && /OCTET STRING/) { print; exit } }' "$t/asn1.txt")
  # shellcheck disable=SC2046
  set -- $(pos "$sigline"); bytes "$t/sig.der" $(($1 + $2)) "$3" >"$t/sig.bin"
  # the certificate whose key made it, and its organisation
  /usr/bin/openssl pkcs7 -inform DER -in "$t/sig.der" -print_certs >"$t/certs.pem" 2>/dev/null || true
  awk -v d="$t" '/-----BEGIN CERTIFICATE-----/ { n++ } n { print > (d "/cert" n ".pem") }' "$t/certs.pem"
  for cert in "$t"/cert*.pem; do
    [ -f "$cert" ] || continue
    /usr/bin/openssl x509 -in "$cert" -pubkey -noout >"$t/key.pem" 2>/dev/null || continue
    if /usr/bin/openssl dgst -"$alg" -verify "$t/key.pem" -signature "$t/sig.bin" "$t/attrs.der" >/dev/null 2>&1; then
      ok=$cert; break
    fi
  done
  [ -n "$ok" ] || setup_bad "The signature of this file is not valid. Download Gw2Setup-64.exe again from ArenaNet's site."
  subject=$(/usr/bin/openssl x509 -in "$ok" -noout -subject 2>/dev/null | sed -n 's/.*O *= *\([^,/]*\).*/\1/p' | sed 's/ *$//')
  case "$subject" in
    *"$SIGNER"*) echo "@done $(basename "$f") · signed by $subject" ;;
    *) setup_bad "This file is signed by ${subject:-someone else}, not by $SIGNER. Use Gw2Setup-64.exe from ArenaNet's official site." ;;
  esac
}

# --- Status

recover_pending() {
  local rc attempt limit=10
  [ -z "$DRY" ] || return 0
  if there "$SWAP" || { [ "$1" = status ] && [ -f "$MOVE_UNDO" ]; }; then
    limit=0
  else
    loader_unsettled || return 0
  fi
  macos_ok || return 0
  for attempt in 1 2 3; do
    rc=0
    /usr/bin/perl -e 'alarm $ARGV[1]; exec "/bin/bash", $ARGV[0], "recover" or die $!' "$0" "$limit" </dev/null >&2 || rc=$?
    case "$rc" in
      0) return 0 ;;
      75) [ "$attempt" = 3 ] || sleep 0.1 ;;
      142) echo "$APP_NAME recovery timed out" >&2; break ;;
      *) echo "$APP_NAME recovery failed (status $rc)" >&2; break ;;
    esac
  done
}

status() {
  # (a rename that a killed install, Rollback or Move in left open is undone under the install lock,
  # in a process of its own (the lock's owner is its pid), before anything is reported:
  # move_recover. A run that holds the lock is still at work.)
  recover_pending status
  read_settings
  preload_rules
  cat <(status_build) <(status_graphics) <(status_libs) <(status_windows) \
    <(status_switches) <(status_game) <(status_busy) <(status_addons)
}
status_build() {
  local f installed=no ok=no
  MACOS=$(macos_version)
  echo "version=$VERSION"
  echo "engine=$ENGINE_NAME"
  echo "engine_title=$ENGINE_TITLE"
  echo "engine_wine=$ENGINE_WINE"
  echo "engine_fex=$ENGINE_FEX"
  echo "engine_dxmt=$ENGINE_DXMT"
  echo "root=${ROOT:-/}"
  echo "app_dir=$APPDIR"
  echo "arch=$(uname -m)"
  echo "macos=$MACOS"
  echo "macos_min=$MACOS_MIN"
  ! macos_ok || ok=yes
  echo "macos_ok=$ok"
  f=$(macos_fallback)
  echo "fallback_version=$f"
  if [ -n "$f" ]; then echo "fallback_dmg=$(release_dmg "$f")"; else echo "fallback_dmg="; fi
  # (an engine of another release counts: Repair replaces it, engine_installed=old; pre-0.8.0
  # engines kept wine.app under lib/wine/aarch64-unix/ rather than at $ENG/wine.app)
  local loader_ok=no
  if { [ -x "$LOADER_APP/Contents/MacOS/wine" ] && real_dir "$LOADER_APP/Contents/SharedSupport"; } ||
    { engine_old && [ -x "$ENG/lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine" ]; }; then
    loader_ok=yes
  fi
  [ -f "$MANIFEST" ] && [ -x "$ENG/bin/wine" ] && [ "$loader_ok" = yes ] && [ -f "$BOTTLE/system.reg" ] && installed=yes
  echo "installed=$installed"
  echo "installed_version=$(json_get "$MANIFEST" version)"
  if [ "$loader_ok" != yes ]; then ok=no; elif engine_ok; then ok=yes; elif engine_known_old; then ok=old; elif engine_old; then ok=other; else ok=no; fi
  echo "engine_installed=$ok"
}
status_graphics() {
  local b
  echo "graphics=$(graphics_state)"
  # (the DXMT Settings asks for, the one in the engine's tree now, and my fork's build)
  setting_into b dxmt
  echo "dxmt=$b"
  dxmt_tree_into b "$DXGI/dxmt"
  echo "dxmt_tree=$b"
  echo "dxmt_version=$DXMT_VERSION"
  echo "dxmt_release=$DXMT_RELEASE"
  echo "dxmt_commit=$DXMT_COMMIT"
  ! mullion_bundled || echo "mullion_version=$MULLION_VERSION"
  # (the Metal my fork draws with at the next start: 3 or 4, the Metal row)
  setting_into b metal
  echo "metal=$b"
  # (my fork's present on Metal 4, metal_present: the game's rule's entry, or the entry and why it
  # stays out)
  b=$(metal_present)
  case "$b" in
    "in "*) echo "metal_present=${b#in }"; echo "metal_present_out=" ;;
    *) echo "metal_present="; echo "metal_present_out=${b#out }" ;;
  esac
}
status_libs() {
  local f k v
  # (each of my unix libraries: the setting, the set Settings asks for (lib_state), the one in the
  # engine now (mine, engine, other, mix, none) with its commit and, if mine, its Wine release, and
  # my build's commit in this app)
  for k in $UNIX_LIBS; do
    lib_file_into f "$k"
    setting_into v "$k"
    echo "$k=$v"
    echo "${k}_ready=$(lib_state "$k")"
    echo "${k}_file=$f"
    lib_commit_into v "$k"
    case "$f" in mine) echo "${k}_commit=$v" ;; engine) echo "${k}_commit=$ENGINE_WINE" ;; *) echo "${k}_commit=" ;; esac
    lib_release_of_into f "$k" "$f"
    echo "${k}_release=$f"
    echo "${k}_build=$v"
  done
  unix_lib macdrv
  lib_one_into v win32u.so "$UNIX_DIR/win32u.so"
  echo "win32u_file=$v"
}
status_windows() {
  local f b kk v
  # (my Wine build's mmdevapi.dll: whether this app carries it, its state, the one in the engine
  # now (mine, engine, other, none) with its commit, and my build's commit in this app; switched by
  # the wine setting)
  f=$(mmdevapi_file "$MMDEVAPI_PATH")
  if mmdevapi_bundled; then echo "mmdevapi_bundled=yes"; else echo "mmdevapi_bundled=no"; fi
  echo "mmdevapi_ready=$(mmdevapi_state "$f")"
  echo "mmdevapi_file=$f"
  version_line_into v "$MMDEVAPI_COMP" "commit: "
  b=""
  if [ "$f" = mine ]; then b=$v; elif [ "$f" = engine ]; then b=$ENGINE_WINE; fi
  echo "mmdevapi_commit=$b"
  echo "mmdevapi_build=$v"
  # (FEX the same way: the setting, its state, the FEX in the engine now (mine, engine, mix, other)
  # with its commit, and my build's commit in this app)
  fex_in_use_into f
  setting_into v fex
  echo "fex=$v"
  echo "fex_ready=$(fex_state)"
  echo "fex_file=$f"
  version_line_into v "$FEX_COMP" "commit: "
  b=""
  if [ "$f" = mine ]; then b=$v; elif [ "$f" = engine ]; then b=$ENGINE_FEX; fi
  echo "fex_commit=$b"
  echo "fex_build=$v"
  # (KosmicKrisp: its state, the one in the engine now (mine, engine, other) with its commit, and my
  # build's commit in this app; no setting)
  kk=$(kk_file "$KK_PATH")
  f=$(kk_in_use "$kk")
  echo "kosmickrisp_ready=$(kk_state "$kk")"
  echo "kosmickrisp_file=$f"
  version_line_into v "$KK_COMP" "commit: "
  b=""
  if [ "$f" = mine ]; then b=$v; elif [ "$f" = engine ]; then b=$ENGINE_MESA; fi
  echo "kosmickrisp_commit=$b"
  echo "kosmickrisp_build=$v"
}
status_switches() {
  local b l in="" out=""
  # (a development build's switches from dev-switches.conf: those the game's rule has now, and
  # those it leaves out, each with why; both empty in a release build)
  b=$(dev_lines)
  while IFS= read -r l; do
    case "$l" in "in "*) in="$in${l#in } " ;; "out "*) out="$out${l#out };" ;; esac
  done <<<"$b"
  echo "dev_switches=${in% }"
  echo "dev_switches_out=${out%;}"
}
status_game() {
  local free v
  # (the game build's call-site list for FEX_INLINECALLS: callsite_state)
  echo "callsites=$(callsite_state)"
  # (the engine's loader is a Game Mode app: nothing for the app to set up or switch)
  echo "gamemode=engine"
  state_into v route
  echo "route=$v"
  state_into v origin
  echo "origin=$v"
  if [ -f "$STEAM_DIR/steam.exe" ]; then echo "steam=yes"; else echo "steam=no"; fi
  game_state
  echo "game=$GAME"
  echo "game_dir=$GAME_DIR"
  echo "game_bytes=$GAME_BYTES"
  echo "game_total=$GAME_TOTAL"
  state_into v stage
  echo "stage=$v"
  free=$(free_kb)
  echo "disk_free=$(( ${free:-0} * 1024 ))"
  echo "disk_needed=$DISK_NEEDED"
}
status_busy() {
  local l b kind pid game_pid=""
  l=$(proc_list)
  b=$(busy_of "$l")
  echo "busy=$b"
  case "$b" in none) echo "busy_detail=" ;; *) echo "busy_detail=$(proc_names "$l" "$b")" ;; esac
  # (every Wine process runs as the engine's loader, Steam's too: the window finds the game by pid)
  while read -r kind pid _; do
    if [ "$kind" = game ]; then game_pid=$pid; break; fi
  done <<<"$l"
  echo "game_pid=$game_pid"
}
status_addons() {
  local v
  setting_into v uiscale
  echo "uiscale=$v"
  arcdps_state
  if [ "$ARC" = on ]; then echo "arcdps=on"; else echo "arcdps=off"; fi
  echo "arcdps_state=$ARC"
  echo "arcdps_foreign=$ARC_FOREIGN"
  echo "arcdps_dll=$ARC_DLL"
  setting_into v reshade
  echo "reshade=$v"
  reshade_lines
  setting_into v blishhud
  echo "blishhud=$v"
  blishhud_lines
  echo "session=$(session_live)"
  # (GW2 on Mac 0.1.x's install, which the window moves into this app at its first start: move=yes,
  # and while something of 0.1.x runs, move_busy and move_wait say what)
  move_lines
}

settings() {
  local k v
  if [ -f "$MANIFEST" ]; then echo "installed=yes"; else echo "installed=no"; fi
  if session_running; then echo "running=yes"; else echo "running=no"; fi
  state_into v route
  echo "route=$v"
  # (reshade_state and blishhud_state are the addons', as for arcdps: reshade_lines, blishhud_lines)
  for k in $SETTING_KEYS; do
    setting_into v "$k"
    echo "$k=$v"
    case "$k" in reshade|blishhud) continue ;; esac
    setting_state_into v "$k"
    echo "${k}_state=$v"
  done
  echo "uiscale_addon=$(uiscale_state)"
  arcdps_state
  if [ "$ARC" = on ]; then echo "arcdps=on"; else echo "arcdps=off"; fi
  echo "arcdps_state=$ARC"
  echo "arcdps_foreign=$ARC_FOREIGN"
  echo "arcdps_dll=$ARC_DLL"
  reshade_lines
  blishhud_lines
  echo "cpus=$CPU_MAX"
  if steam_remembers_login; then echo "steam_login=yes"; else echo "steam_login=no"; fi
  # (Troubleshooting's Start fresh: shown over the moved install, origin move or moved, or before
  # the move while 0.1.x has an install)
  if old_install; then echo "old_install=yes"; else echo "old_install=no"; fi
  state_into v origin
  echo "origin=$v"
  first_line_into v "$MOVE_RECORD"
  echo "move_record=$v"
  # (Troubleshooting's Rollback: shown while the game a move renamed is in this app's bottle)
  echo "move_game=$(move_game)"
  echo "rollback_version=$LAST_01"
  echo "rollback_dmg=$LAST_01_DMG"
}

cmd_set() {
  local key="${1:-}" value="${2:-}"
  # (arcdps: not kept in settings.conf; the game folder says whether it is on, arcdps_state.
  # reshade: the player's wish is kept there, set_reshade writes it)
  if [ "$key=$value" = dxmt=mullion ] && ! mullion_bundled; then echo "@error This build of the app carries no Mullion."; exit 1; fi
  { [ "$key" = arcdps ] && { [ "$value" = on ] || [ "$value" = off ]; }; } || setting_valid "$key" "$value" ||
    { echo "@error Unknown setting: $key=$value"; exit 2; }
  case "$(setting_state "$key")" in off:*) echo "@error $(setting_state "$key" | cut -c5-)"; exit 1 ;; esac
  [ -f "$MANIFEST" ] || die "$APP_NAME is not installed."
  open_log
  log "---- set $key=$value"
  lock
  trap 'unlock' EXIT
  if [ "$key" = arcdps ]; then set_arcdps "$value"; return; fi
  if [ "$key" = reshade ]; then set_reshade "$value"; return; fi
  if [ "$key" = nativefs ]; then set_nativefs "$value"; return; fi
  if [ "$key" = blishhud ]; then set_blishhud "$value"; return; fi
  write_settings "$key" "$value"
  case "$key" in
    fpscap) write_dxmt_conf ;;
    # (and the rules at once: a game started from an open Steam reads them, and their
    # GW2_UI_SCALE_IMPORTS would win over the ini's imports=0)
    # (launcher and retina too: they decide whether the addon is there for the launcher alone, and
    # so whether the game's rule puts version.dll first)
    uiscale|uiscale_size|uiscale_sans|uiscale_cinema|imports|launcher) sync_uiscale; [ ! -f "$RULES" ] || write_rules ;;
    # (and the ini's launcher=, which is 0 with Retina off)
    retina) apply_registry; sync_uiscale; [ ! -f "$RULES" ] || write_rules ;;
    dxmt) write_mullion_conf; apply_engine_files; [ "$(graphics_state)" != other ] || warn "The engine's DXMT is neither its own nor mine. Click Repair." ;;
  esac
  if in_list "$key" "$UNIX_LIBS"; then
    apply_engine_files
    [ "$(lib_state "$key")" != other ] || warn "$(lib_neither "$key")"
    [ "$key" != wine ] || [ "$(mmdevapi_state)" != other ] || warn "The engine's mmdevapi.dll is neither its own nor mine. Click Repair."
  fi
  if [ "$key" = fex ]; then
    apply_engine_files
    [ "$(fex_state)" != other ] || warn "The engine's FEX is neither its own nor mine. Click Repair."
  fi
  # (each process reads the rules and dxmt.conf when it starts; the environment, the registry, the
  # DXMT tree, the unix libraries and FEX are the session's, fixed while Steam runs)
  if session_running && in_list "$key" "ncpu debug retina dxmt $UNIX_LIBS fex"; then
    echo "@done $key=$value. It takes effect the next time the game starts after Steam has quit."
  else
    echo "@done $key=$value. It takes effect the next time the game starts."
  fi
}

# set_nativefs <on|off>: settings.conf's nativefs and its two registry values (write_nativefs), no
# others, under the session's lock (registry_lock) and only while no session runs. Wine reads the
# registry when its session starts and Steam passes the game's WINEDEBUG on, so a change while the
# game or Steam runs, or while a Play is starting them, would only take effect after that session:
# refused instead, as it is without the lock's helper.
set_nativefs() {
  local busy="Quit Guild Wars 2 and Steam first: Native fullscreen changes only while they are closed."
  registry_lock || die "$busy"
  if session_running; then registry_unlock; die "$busy"; fi
  write_settings nativefs "$1"
  [ ! -f "$BOTTLE/user.reg" ] || write_nativefs "$1"
  registry_unlock
  echo "@done nativefs=$1. It takes effect the next time the game starts."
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
claim() {   # <seconds>: the claim on fd 6, waiting up to that long
  local i=0 n=$(( $1 * 10 ))
  exec 6>>"$LOCK_CLAIM"
  until "$LOCKER" take 6 2>/dev/null; do
    i=$((i + 1))
    [ "$i" -lt "$n" ] || { exec 6>&-; return 1; }
    sleep 0.1
  done
}
unclaim() { exec 6>&-; }
RECOVERING=""
recovery_busy() {
  if [ -n "$RECOVERING" ]; then
    echo "$APP_NAME recovery busy ($1)" >&2
    exit 75
  fi
  case "$1" in
    "session or launch lock"|"engine in use") die "I can finish the engine change once the game and Steam are closed. Try again in a moment." ;;
    *) die "Another $APP_NAME install, repair or uninstall is running." ;;
  esac
}

# lock: the install lock taken (lock_take), then a rename a killed run left open undone (move_recover)
# and a loader switch or cache move it left finished (loader_settle)
lock() {
  lock_take
  if [ -n "$RECOVERING" ] && [ ! -x "$LOCKER" ]; then unlock; die "The session helper is missing."; fi
  if [ -z "$DRY" ] && there "$SWAP"; then
    registry_lock || { unlock; recovery_busy "session or launch lock"; }
    if [ "$(busy_of "$(proc_list)")" != none ]; then registry_unlock; unlock; recovery_busy "engine in use"; fi
    settle_engine 7>&- 8>&- || { registry_unlock; unlock; die "The engine change could not be finished. Check $LOGS/install.log."; }
    registry_unlock
  fi
  move_recover
  loader_settle
  read_settings
}
lock_take() {
  local p age
  [ -n "$DRY" ] && return
  mkdir -p "$APPDIR" "$LOGS"
  if [ ! -x "$LOCKER" ]; then
    # (without the helper: no claim, so no takeover either)
    mkdir "$APPDIR/.lock" 2>/dev/null || recovery_busy "install lock"
    echo $$ >"$APPDIR/.lock/pid"
    return 0
  fi
  claim "$LOCK_WAIT" || recovery_busy "install claim"
  if mkdir "$APPDIR/.lock" 2>/dev/null; then
    echo $$ >"$APPDIR/.lock/pid"
    unclaim
    test_pause locked
    return 0
  fi
  p=$(cat "$APPDIR/.lock/pid" 2>/dev/null || true)
  test_pause lock-owner-read
  age=$(( $(date +%s) - $(stat -f %m "$APPDIR/.lock" 2>/dev/null || date +%s) ))
  # (gone: its pid no longer runs, which it can't while it holds .lock (unlock needs the claim);
  # or no pid after a minute: its owner killed right after mkdir)
  if [ -d "$APPDIR/.lock" ] && { { [ -n "$p" ] && ! kill -0 "$p" 2>/dev/null; } || { [ -z "$p" ] && [ "$age" -gt 60 ]; }; }; then
    test_pause lock-stale-checked
    log "taking over the install lock left by ${p:-a process} that is gone"
    echo $$ >"$APPDIR/.lock/pid"
    unclaim
    test_pause locked
    return 0
  fi
  unclaim
  recovery_busy "install lock, owner ${p:-unknown}"
}
unlock() {
  [ "$(cat "$APPDIR/.lock/pid" 2>/dev/null || true)" = "$$" ] || return 0
  if [ -x "$LOCKER" ]; then
    # (if the claim can't be had, .lock stays: once this process is gone, it is taken over)
    claim 20 || { log "the install lock's claim stayed busy; .lock is left for a takeover"; return 0; }
  fi
  [ "$(cat "$APPDIR/.lock/pid" 2>/dev/null || true)" != "$$" ] || safe_rm --quiet "$APPDIR/.lock"
  unclaim
}

write_manifest() {
  put "${1:-$MANIFEST}" 644 <<EOF
{
  "app": "$APP_FOLDER",
  "version": "$VERSION",
  "installed": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "route": "$(state route)",
  "engine": "$ENGINE_NAME",
  "engine_sha256": "$ENGINE_SHA256",
  "engine_wine": "$ENGINE_WINE",
  "engine_fex": "$ENGINE_FEX",
  "engine_dxmt": "$ENGINE_DXMT",
  "loader_sha256": "$ENGINE_LOADER_SHA256",
  "winerealloc_sha256": "$ENGINE_WINEREALLOC_SHA256",
  "ntdll_sha256": "$ENGINE_NTDLL_SHA256",
  "winemac_sha256": "$ENGINE_WINEMAC_SHA256",
  "win32u_sha256": "$ENGINE_WIN32U_SHA256",
  "mmdevapi_sha256": "$ENGINE_MMDEVAPI_SHA256",
  "dxmt_d3d11_sha256": "$ENGINE_D3D11_SHA256",
  "winemetal_sha256": "$ENGINE_WINEMETAL_SHA256",
  "fex_dll_sha256": "$ENGINE_FEX_DLL_SHA256",
  "fex_so_sha256": "$ENGINE_FEX_SO_SHA256",
  "dxmt_fork": "$DXMT_VERSION",
  "app_files": ["$(echo $APP_FILES | sed 's/ /", "/g')", "${IDENTITY_APP##*/}"],
  "logs": "$LOGS",
  "caches": ["$CACHE"]
}
EOF
}

# --- Install

on_install_exit() {
  local st=$? c kept="" w
  if [ $st -ne 0 ] && [ -z "$DRY" ]; then
    if [ -n "${FETCH_PID:-}" ]; then kill "$FETCH_PID" 2>/dev/null || true; fi
    if there "$SWAP"; then
      settle_engine || log "The engine change needs recovery ($SWAP)"
    elif [ "${1:-}" != busy ]; then
      stop_wine >/dev/null 2>&1 || true
    fi
    # (the folder the move renamed goes back first, before the bottle it is in goes; if it can't,
    # everything stays, MOVE_UNDO with it, for the next start)
    # (a move: done once its record is written, and then nothing goes; else the folder goes back
    # first, and if it can't, everything stays)
    if [ -f "$MOVE_UNDO" ] && move_committed; then
      rm -f "$MOVE_UNDO"
      log "install move stopped after it was done (status $st); it stays"
      unlock
      return
    fi
    if ! move_undo; then
      log "install failed (status $st); the renamed folder isn't back where the move found it, so everything stays"
      unlock
      return
    fi
    # all or nothing: what this run created goes again (an earlier engine or bottle stays)
    # (never a folder with a game in it, unless this install was never moved and the game is the
    # one it downloaded or copied itself: safe_rm, never_moved)
    w=""
    [ -n "$MOVING" ] || w=$(with_game)
    for c in $CREATED; do
      if [ -e "$APPDIR/$c" ] || [ -L "$APPDIR/$c" ]; then safe_rm ${w:+"$w"} "${APPDIR:?}/$c" && log "removed $c (install failed)" || kept=yes; fi
    done
    # the game's files this run cloned or copied (and Steam's record of them), if the bottle stays
    if [ -n "${FETCH_PID:-}" ]; then wait "$FETCH_PID" 2>/dev/null || true; fi
    if [ -n "${IMPORT_DST:-}" ] && [ -e "$IMPORT_DST" ]; then safe_rm ${w:+"$w"} "$IMPORT_DST" && log "removed $IMPORT_DST (install failed)" || true; fi
    if [ -n "${IMPORT_ACF:-}" ] && [ -e "$IMPORT_ACF" ]; then rm -f "$IMPORT_ACF"; fi
    rm -f "$APPDIR"/*.new.$$ 2>/dev/null || true
    identity_orphan
    [ -n "$kept" ] || rm -f "$MOVE_UNDO"
    log "install failed (status $st)"
  fi
  unlock
}

# macos_gate: below MACOS_MIN, stop (every command that writes, at the dispatcher, before it opens a
# log; and preflight)
macos_gate() {
  if ! macos_ok; then
    local fb
    fb=$(macos_fallback)
    die "$APP_NAME needs macOS $MACOS_MIN or later for its Wine engine. This Mac has macOS $(macos_version). Update macOS in System Settings › General › Software Update, then try again.${fb:+ Or use $APP_NAME $fb on this macOS.}"
  fi
}

# preflight [import]: (an import checks the space its copy needs itself)
preflight() {
  [ "$(uname -m)" = arm64 ] || die "$APP_NAME needs a Mac with Apple silicon."
  macos_gate
  [ "${1:-}" = repair ] || check_not_running
  local avail
  avail=$(free_kb)
  [ "${avail:-0}" -gt 3000000 ] || die "Not enough free disk space (the engine and Steam need about 3 GB, the game about 75 GB)."
  [ "${1:-}" = import ] || [ "$((${avail:-0} * 1024))" -ge "$DISK_NEEDED" ] || warn "Only $(( ${avail:-0} / 1000000 )) GB free: Guild Wars 2 needs about 75 GB."
}

# The bottle: created once (wineboot), then its settings (registry, dxmt.conf)
install_bottle() {
  # (a folder or a link where dxmt.conf goes isn't mine: the write would go into it or replace it)
  if [ -d "$DXMT_CONF" ] || [ -L "$DXMT_CONF" ]; then
    die "$DXMT_CONF is a folder or a link, where $APP_NAME writes DXMT's options as a file. Move it away, then try again."
  fi
  if [ ! -f "$BOTTLE/system.reg" ]; then
    say "Creating the game's bottle (wineboot, about a minute)"
    safe_rm "$BOTTLE" || die "The game's bottle has no system.reg, and a game is in it ($BOTTLE), so $APP_NAME doesn't make it anew. Move the game out of it first (details in $LOGS/install.log)."
    run mkdir -p "$BOTTLE"
    CREATED="$CREATED bottle"
    # (no Gecko and no prompt for Mono: the engine's built-in rules leave Gecko out for every process
    # and Mono out for rundll32.exe)
    wine_do wineboot --init || { stop_wine; die "Wine could not create the bottle (details in $LOGS/install.log)."; }
    stop_wine
    [ -n "$DRY" ] || [ -f "$BOTTLE/user.reg" ] || die "Wine did not create the bottle (details in $LOGS/install.log)."
  else
    say "The game's bottle is there (the game and its settings in it are kept)"
  fi
  [ -f "$SETTINGS" ] || CREATED="$CREATED settings.conf"
  [ -e "$DXMT_CONF" ] || [ -L "$DXMT_CONF" ] || CREATED="$CREATED dxmt.conf"
  [ -z "$DEV_ON" ] || [ -f "$DEV_FILE" ] || CREATED="$CREATED dev-switches.conf"
  dev_update
  write_settings
  write_dxmt_conf
  say "Bottle settings: Retina mode $(setting retina)"
  apply_registry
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

# own_rules: the game's rules count as made by this install (CREATED) if none are there right
# before its launch writes them, so a failure or Cancel after it takes them back
own_rules() {
  trap 'on_install_exit busy' EXIT
  registry_lock || die "A game session is starting or ending. Quit Guild Wars 2 and Steam, then try again."
  trap 'on_install_exit 7>&- 8>&-' EXIT
  [ -e "$RULES" ] || [ -L "$RULES" ] || CREATED="$CREATED compatdb.rules"
}

# launch <program> <args...>: a program in the bottle with the game's environment and its compatdb
# rules (written first), detached; the session's environment and rules go to logs/session.env
# (Collect Logs, the session report), with ReShade's keys (reshade_lines), arcdps (on, off) and the
# sha256 of the d3dcompiler_47.dll next to Gw2-64.exe, and each later game start in the session
# (Play with Steam still open, not Show Steam) updates the rules there
launch() {
  local e k f dev hf RULE_INPUTS="$RULE_INPUTS" CALLSITE_RESULT=""
  preload_rules
  preload_callsites
  game_env
  write_rules
  test_pause rules-written
  # (a development build's switches: those that stay out, once in the log; those in, for
  # session.env. compatdb.local replacing the rule's own FEX_HOSTFEATURES, once in the log, unless
  # a line of the file already says so)
  dev=$(dev_lines)
  if printf '%s\n' "$dev" | awk '/^out FEX_HOSTFEATURES=.* \(compatdb\.local/ { f = 1 } END { exit !f }'; then
    hf=""
  else
    hf=$(hf_local_out)
  fi
  if [ -n "$DRY" ]; then
    echo "[dry-run] environment:"; for e in "${E[@]}"; do printf '[dry-run]   %s\n' "$e"; done
    rules_text | sed 's/^/[dry-run] rule /'
    printf '%s\n' "$dev" | sed -n 's/^out /[dry-run] dev-switches.conf leaves out /p'
    [ -z "$hf" ] || echo "[dry-run] $hf"
    echo "[dry-run] wine $*"
    return
  fi
  [ -z "$dev" ] || log "dev-switches.conf: in the game's rule: $(printf '%s\n' "$dev" | sed -n 's/^in //p' | tr '\n' ' ')"
  printf '%s\n' "$dev" | sed -n 's/^out //p' | while IFS= read -r e; do log "dev-switches.conf: left out $e"; done
  [ -z "$hf" ] || log "$hf"
  wine_allowed
  mkdir -p "$LOGS"
  if ! session_running; then
    rotate_logs
    { echo "STARTED=$(date '+%F %T')"; echo "APP=$VERSION"; echo "ROUTE=$(state route)"
      echo "ENGINE=$ENGINE_NAME"; echo "ENGINE_WINE=$ENGINE_WINE"; echo "ENGINE_FEX=$ENGINE_FEX"; echo "ENGINE_DXMT=$ENGINE_DXMT"
      # (the DXMT this session loads: the engine's tree as it is now)
      echo "DXMT_TREE=$(dxmt_tree "$DXGI/dxmt")"; echo "DXMT_FORK=$DXMT_VERSION"
      [ "$(dxmt_in_use)" != mullion ] || echo "MULLION=$MULLION_VERSION"
      # (each unix library the session loads: <file> <mine|engine|other|none> <commit> <sha256>,
      # the sha256 of the file as it is in the engine)
      for k in $UNIX_LIBS; do
        unix_lib "$k"
        f=$(lib_file "$k")
        echo "LIB_$k=$LIB $f $(lib_commit_of "$k" "$f") $(sha256 "$UNIX_DIR/$LIB" 2>/dev/null || true)"
      done
      unix_lib macdrv
      echo "LIB_win32u=win32u.so $(lib_one win32u.so "$UNIX_DIR/win32u.so") $(sha256 "$UNIX_DIR/win32u.so" 2>/dev/null || true)"
      # (my Wine build's mmdevapi.dll: mmdevapi.dll <mine|engine|other|none> <commit> <sha256>)
      f=$(mmdevapi_file "$MMDEVAPI_PATH")
      b=""
      if [ "$f" = mine ]; then b=$(mmdevapi_commit); elif [ "$f" = engine ]; then b=$ENGINE_WINE; fi
      echo "LIB_mmdevapi=mmdevapi.dll $f $b $(sha256 "$MMDEVAPI_PATH" 2>/dev/null || true)"
      # (the FEX it loads: mine <commit> <sha256 of xtajit64.dll in the engine>, or engine; Play
      # starts no session on anything else)
      if [ "$(fex_in_place)" = mine ]; then
        echo "LIB_fex=mine $(fex_commit) $(sha256 "$FEX_DIR/aarch64-windows/xtajit64.dll")"
      else
        echo "LIB_fex=$(fex_in_place)"
      fi
      # (the KosmicKrisp it loads: <mine|engine|other|none> <commit> <sha256 of the file in the engine>)
      f=$(kk_file "$KK_PATH")
      b=""
      if [ "$f" = mine ]; then b=$(kk_commit); elif [ "$f" = engine ]; then b=$ENGINE_MESA; fi
      echo "LIB_kosmickrisp=$f $b $(sha256 "$KK_PATH" 2>/dev/null || true)"
      for k in $SETTING_KEYS; do echo "SETTING_$k=$(setting "$k")"; done
      # (ReShade and arcdps as the session starts with them: the session report's ReShade line)
      reshade_lines; arcdps_state; echo "arcdps=$([ "$ARC" = on ] && echo on || echo off)"; echo "arcdps_dll=$ARC_DLL"

      echo "d3dcompiler_47=$([ -z "$GAME_DIR" ] || [ ! -f "$GAME_DIR/d3dcompiler_47.dll" ] || sha256 "$GAME_DIR/d3dcompiler_47.dll")"
      printf '%s\n' "${E[@]}"
      dev_session_line "$dev"
      bisect_session_line "$(bisect_lines)"
      session_callsites
      sed 's/^/RULE=/' "$RULES"; } >"$LOGS/session.env"
    printf '%s\n' "${E[@]}" | shasum | cut -c1-12 >"$LOGS/session.key"
  elif [ -f "$LOGS/session.env" ] && { [ "$1" = "${GAME_EXE:-}" ] || in_list -applaunch "$*"; }; then
    # (a game start in a running session, with Steam still open: this start's rules and dev
    # switches, the rest as the session started)
    { sed -e '/^RULE=/d' -e '/^DEV_SWITCHES=/d' -e '/^DEV_SWITCHES_OUT=/d' -e '/^BISECT=/d' -e '/^CALLSITES=/d' "$LOGS/session.env"; dev_session_line "$dev"; bisect_session_line "$(bisect_lines)"; session_callsites; sed 's/^/RULE=/' "$RULES"; } >"$LOGS/session.env.new.$$"
    mv -f "$LOGS/session.env.new.$$" "$LOGS/session.env"
  fi
  loader_settled
  if [ "${2:-}" = steam://open/main ]; then
    has_kind steam "$(proc_list)" || die "Steam isn't running."
  fi
  echo "=== $(date '+%F %T') $*" >>"$LOGS/wine.log"
  if [ -n "${LAUNCH_WAIT:-}" ]; then
    # (the caller follows it: LAUNCH_PID is the process that becomes Wine; neither lock goes with it)
    ( cd "$BOTTLE" && exec 7>&- 8>&- 9>&- &&
      exec env -u WINELOADER -u WINESERVER -u WINEDLLPATH -u DYLD_FALLBACK_LIBRARY_PATH "${COMPATDB_UNSET[@]}" "${E[@]}" \
        nohup "$ENG/bin/wine" "$@" </dev/null >>"$LOGS/wine.log" 2>&1 ) &
    LAUNCH_PID=$!
  else
    ( cd "$BOTTLE" && env -u WINELOADER -u WINESERVER -u WINEDLLPATH -u DYLD_FALLBACK_LIBRARY_PATH "${COMPATDB_UNSET[@]}" "${E[@]}" \
        nohup "$ENG/bin/wine" "$@" </dev/null >>"$LOGS/wine.log" 2>&1 7>&- 8>&- 9>&- & )
  fi
  log "started: $*"
}

# --- The session's watcher (watch-session)
#
# Play records the session in $SESSION and starts watch-session detached (nohup: it outlives the
# app's window, which "Quit the app after launching" closes). The watcher follows the session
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
open_lock() { [ ! -d "$WATCH_LOCK" ] || safe_rm --quiet "$WATCH_LOCK"; exec 9>>"$WATCH_LOCK"; }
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
  [ -f "$MANIFEST" ] || { WATCH_RESULT=uninstalled; log "session: $APP_NAME was uninstalled; stopping"; return 1; }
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
  ( cd "$BOTTLE" && env -u WINELOADER -u WINESERVER -u DYLD_FALLBACK_LIBRARY_PATH "${COMPATDB_UNSET[@]}" "${E[@]}" \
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
  local route=${1:-} setup=${2:-} want src="" with_settings=yes moving="" a copy="" cpath="" cbytes="" bytes
  CREATED="" FETCH_PID="" IMPORT_DST="" IMPORT_ACF="" MOVE_MADE="" MOVING=""
  case "$route" in steam|arenanet|import|move) ;; *) echo "@error Usage: gw2om.sh install steam | install arenanet <Gw2Setup-64.exe> | install import <game folder> --copy --confirm-path <path> --confirm-bytes <n> [--no-settings] | install move"; exit 2 ;; esac
  if [ "$route" = move ]; then
    old_install || { echo "@error There is no $OLD_LABEL install to move: $OLD_APPDIR has no bottle with a complete Guild Wars 2 in it."; exit 2; }
    old_busy
    [ "$OLD_BUSY" = none ] || { echo "@error $OLD_WAIT"; exit 1; }
    # (the move renames 0.1.x's Steam or game folder, so it must be a folder on this app's disk:
    # else nothing is written at all)
    src=$(old_place) a="$APPDIR"
    while [ ! -d "$a" ] && [ "$a" != "$H" ] && [ "$a" != / ]; do a=${a%/*}; done
    if ! no_link "$src" || ! no_link "$a" || ! same_disk "$src" "$a"; then
      echo "@error $OLD_LABEL's $([ "$OLD_ROUTE" = steam ] && echo "Steam folder" || echo "game folder") is on another disk than $APP_NAME's folder, or reached through a link ($src). $APP_NAME moves the game only by renaming it on one disk, never by copying it, so nothing changed. Start fresh in Settings › Troubleshooting installs anew."
      exit 1
    fi
    src=""
    moving=yes MOVING=yes route=$OLD_ROUTE
  fi
  if [ "$route" = import ]; then
    set -- "${@:3}"
    while [ $# -gt 0 ]; do
      case "$1" in
        --no-settings) with_settings=no ;;
        --copy) copy=yes ;;
        --confirm-path|--confirm-bytes)
          [ $# -ge 2 ] || { echo "@error $1 needs a value."; exit 2; }
          if [ "$1" = --confirm-path ]; then cpath=$2; else cbytes=$2; fi
          shift ;;
        *) echo "@error Usage: gw2om.sh install import <game folder> --copy --confirm-path <path> --confirm-bytes <n> [--no-settings]"; exit 2 ;;
      esac
      shift
    done
    game_at "$setup" || { echo "@error There is no Guild Wars 2 in ${setup:-that folder} (Gw2-64.exe and a Gw2.dat of more than 1 GB)."; exit 2; }
    src=$GAME_DIR
    case "$src/" in "$BOTTLE/"*) echo "@error That is $APP_NAME's own copy of the game."; exit 2 ;; esac
    if import_refused "$GAME_LEX" "$src"; then echo "@error $IMPORT_WHY Nothing changed."; exit 2; fi
    # (a clone or a copy takes the game's space in the end: only with my yes to this folder at this
    # size, the path and bytes the window showed)
    bytes=$(folder_bytes "$src")
    if [ -z "$copy" ] || [ -z "$cpath" ] || [ -z "$cbytes" ]; then
      echo "@error $APP_NAME copies $src only after you say yes to it: it may take up to $(( (bytes + 999999999) / 1000000000 )) GB on this disk. Nothing changed."
      exit 1
    fi
    if [ "$cpath" != "$src" ] || [ "$cbytes" != "$bytes" ]; then
      echo "@error The folder isn't the one you said yes to, or it changed since ($cpath, $cbytes bytes; now $src, $bytes bytes). Choose it again. Nothing changed."
      exit 1
    fi
    IMPORT_YES_PATH=$cpath IMPORT_YES_BYTES=$cbytes
    route=$(game_route_of "$src")
    if game_runs_anywhere; then echo "@error Guild Wars 2 is running. Quit it first (in every app), so its files don't change while they are copied."; exit 1; fi
  fi
  if [ "$route" = arenanet ] && [ -z "$src" ] && [ -z "$moving" ]; then
    [ -n "$setup" ] || { echo "@error Drop Gw2Setup-64.exe from ArenaNet's site first."; exit 2; }
    want=$(cmd_check_setup "$setup") || true
    want=$(echo "$want" | tail -1)
    case "$want" in "@done "*) ;; *) echo "$want"; exit 1 ;; esac
  fi
  open_log
  log "---- install $route${src:+ import $src}${moving:+ move from $OLD_GAME} $VERSION (engine $ENGINE_NAME) root=${ROOT:-/} dry=${DRY:-0}"
  phase 1
  step "Checking your Mac"
  preflight ${src:+import}${moving:+import}
  lock
  # (a move goes only into a folder without an install, where no move or Start fresh happened
  # before: checked under the lock, before the rollback is armed, which would stop Wine in an
  # install that isn't the move's)
  if [ -n "$moving" ] && { [ -f "$MANIFEST" ] || [ -d "$BOTTLE" ] || [ -f "$MOVE_RECORD" ]; }; then
    unlock
    if [ -f "$MOVE_RECORD" ]; then
      echo "@error $APP_NAME doesn't move $OLD_LABEL's install again: $([ "$(head -1 "$MOVE_RECORD")" = skipped ] && echo "Start fresh was chosen here" || echo "it was moved here before") ($MOVE_RECORD)."
    else
      echo "@error $APP_NAME has an install of its own already, so it doesn't move $OLD_LABEL's."
    fi
    exit 1
  fi
  [ -f "$MANIFEST" ] || CREATED="state install-manifest.json"
  trap on_install_exit EXIT
  trap 'exit 143' TERM INT HUP   # Cancel in the app: roll back through the EXIT trap
  if { there "$ENG" || [ -f "$MANIFEST" ]; } && ! engine_ok; then replacement_session install; fi
  # (what a move creates in the app's folder is all it removes if it fails, a ReShade folder
  # Uninstall left included; the record of the move too, written last)
  if [ -n "$moving" ]; then
    CREATED="state install-manifest.json moved-from-0.1"
    # (not .session.lock: a lock file stays, held or not)
    for c in settings.conf dxmt.conf compatdb.rules ReShade reshade-compiler; do
      [ -e "$APPDIR/$c" ] || [ -L "$APPDIR/$c" ] || CREATED="$CREATED $c"
    done
    # (MOVE_UNDO from the first write on: what this move makes and will make, for the next start
    # if this run is killed before it is done; the rename joins it, move_rename)
    MOVE_MADE=$CREATED
    for c in engine bottle dev-switches.conf 0.1-addons; do
      [ -e "$APPDIR/$c" ] || [ -L "$APPDIR/$c" ] || MOVE_MADE="$MOVE_MADE $c"
    done
    move_target
    [ -n "$DRY" ] || move_journal install "$MOVE_SRC" "$MOVE_DST" "$MOVE_GAME" "$MOVE_ADDONS" 7>&- 8>&-
  fi
  step "The Wine engine"
  install_engine 7>&- 8>&-
  if [ "$SESSION_LOCKED" = install ]; then
    SESSION_LOCKED=""
    registry_unlock
    trap on_install_exit EXIT
  fi
  apply_engine_files
  move_fail engine
  phase 2
  step "The game's own bottle"
  if [ -n "$moving" ]; then
    say "Your settings from $OLD_LABEL ($OLD_APPDIR/settings.conf)"
    move_settings
    move_fail settings
  fi
  install_bottle
  if [ -n "$moving" ]; then
    move_fail bottle
    install_moved "$route"
    return
  fi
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
  own_rules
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
# interface addon, the registry settings, stage=finished
finish_touches() {
  say "The shader cache: $(dxmt_cache) (DXMT fills it while you play)"
  run mkdir -p "$(dxmt_cache)"
  sync_uiscale
  sync_reshade
  sync_arcdps
  apply_registry
  [ -n "$DRY" ] || { set_state stage finished; set_state game_dir "$GAME_DIR"; }
  write_manifest
}

# Phase 5, once the game is there
cmd_finish() {
  open_log
  log "---- finish $VERSION root=${ROOT:-/} dry=${DRY:-0}"
  [ -f "$MANIFEST" ] || die "$APP_NAME is not installed."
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

# Repair: the engine (unpacked again if it isn't the expected one, or its DXMT tree, one of my
# unix libraries or FEX is neither its own nor mine), the DXMT tree and the files Settings asks for, the
# bottle's settings; Steam again if it is gone; the game and settings stay
replacement_lock() {
  [ -n "$DRY" ] || [ -x "$LOCKER" ] || die "$APP_NAME's session helper is missing. Reinstall $APP_NAME."
  lock
  replacement_session repair
}

replacement_session() {
  local l b
  trap 'unlock' EXIT
  trap 'exit 143' TERM INT HUP
  registry_lock || die "A game session is starting or ending. Quit Guild Wars 2 and Steam, then try again."
  SESSION_LOCKED=$1
  l=$(proc_list)
  b=$(busy_of "$l")
  case "$b" in
    none) ;;
    leftovers) die "Wine processes are still running. End them in Troubleshooting and try again." ;;
    *) die "$(busy_message "$b" "$l")" ;;
  esac
  trap 'on_install_exit 7>&- 8>&-' EXIT
}

cmd_repair() {
  CREATED="" FETCH_PID=""
  open_log
  log "---- repair $VERSION root=${ROOT:-/} dry=${DRY:-0}"
  [ -f "$MANIFEST" ] || [ -d "$ENG" ] || there "$SWAP" || die "$APP_NAME is not installed."
  phase 1
  step "Checking your Mac"
  preflight repair
  replacement_lock
  repair_files 7>&- 8>&-
}

repair_files() {
  step "The Wine engine"
  if engine_ok && { [ "$(graphics_state)" = other ] || libs_other || { [ "$ENGINE_CHECKS" = 1 ] && ! engine_matches "$ENG" installed; }; }; then
    warn "The engine's files changed; unpacking the engine again"
    install_engine force
  else
    install_engine
  fi
  apply_engine_files
  phase 2
  step "The game's own bottle"
  install_bottle
  phase 3
  # (not after Rollback: Steam's folder is in 0.1.x's bottle, and Move in brings it back)
  if [ "$(state route)" = steam ] && [ "$(move_game)" != 01 ]; then install_steam; fi
  phase 5
  step "Finishing touches"
  run mkdir -p "$(dxmt_cache)"
  sync_uiscale
  apply_registry
  [ ! -f "$RULES" ] || write_rules
  write_manifest
  # (last: what it can't download fails the repair after the rest is done)
  sync_reshade download
  sync_arcdps
  sync_blishhud
  log "repair complete"
  echo "@done Repaired: the engine and the bottle's settings are set up again. The game draws with $(dxmt_label "$(dxmt_in_use)")$(for k in $UNIX_LIBS; do printf ', with %s' "$(lib_label "$k" "$(lib_in_use "$k")")"; done), and runs on $(fex_label "$(fex_in_use)")."
}
# libs_other: one of my unix libraries, mmdevapi.dll, FEX or KosmicKrisp has lost the engine's own
# file (lib_state, mmdevapi_state, fex_state or kk_state other)
libs_other() {
  local k
  for k in $UNIX_LIBS; do [ "$(lib_state "$k")" != other ] || return 0; done
  [ "$(mmdevapi_state)" != other ] || return 0
  [ "$(fex_state)" != other ] || return 0
  [ "$(kk_state)" = other ]
}

cmd_reinstall_engine() {
  CREATED="" FETCH_PID=""
  open_log
  log "---- reinstall-engine $VERSION"
  [ -d "$ENG" ] || there "$SWAP" || die "$APP_NAME is not installed."
  replacement_lock
  install_engine force 7>&- 8>&-
  apply_engine_files 7>&- 8>&-
  echo "@done The engine was unpacked again."
}

cmd_reset_shaders() {
  open_log
  log "---- reset-shaders"
  case "$(busy_of "$(proc_list)")" in game) die "Quit Guild Wars 2 first." ;; esac
  if [ -d "$DXMT_CACHE_ROOT" ] || [ -d "$FORK_CACHE_BASE" ] || [ -d "$MULLION_CACHE_ROOT" ]; then
    safe_rm "$DXMT_CACHE_ROOT" "$FORK_CACHE_BASE" "$MULLION_CACHE_ROOT"
    run mkdir -p "$(dxmt_cache)"
  fi
  # (ReShade's compiled effects: emptied, the folder kept, since ReShade uses %TEMP% without it)
  if [ -d "$RS_CACHE" ]; then
    safe_rm "$RS_CACHE"
    run mkdir -p "$RS_CACHE"
    echo "@done DXMT's and ReShade's caches for the game are empty. The next sessions build them again."
    return 0
  fi
  echo "@done DXMT's caches for the game are empty. The next sessions build them again."
}

session_launch() (
  local LAUNCH_WAIT=yes LAUNCH_PID="" i=0
  trap '[ -z "$LAUNCH_PID" ] || { kill -KILL "$LAUNCH_PID" 2>/dev/null || true; wait "$LAUNCH_PID" 2>/dev/null || true; }' EXIT
  launch "$@"
  [ -z "$DRY" ] || exit 0
  while [ "$i" -lt "$LAUNCH_POLLS" ]; do
    if ! kill -0 "$LAUNCH_PID" 2>/dev/null; then
      trap - EXIT
      wait "$LAUNCH_PID" || die "Wine didn't start (details in $LOGS/wine.log). Try again."
      exit 0
    fi
    if proc_list | awk -v p="$LAUNCH_PID" '$2 == p { found=1 } END { exit !found }'; then
      trap - EXIT
      exit 0
    fi
    sleep 0.1; i=$((i + 1))
  done
  die "Wine didn't start (details in $LOGS/wine.log). Try again."
)

check_launch_engine() {
  ! there "$SWAP" || die "The engine change is still pending. Try again in a moment."
  [ -n "$DRY" ] || [ -x "$LOCKER" ] || die "$APP_NAME's session helper is missing. Reinstall $APP_NAME."
  ! { [ -f "$MANIFEST" ] && engine_old; } ||
    die "The engine here is $(engine_label "$(cat "$ENG/.gw2om-source" 2>/dev/null || true)"), and this version of $APP_NAME runs on $ENGINE_TITLE. Click Repair to put it in place."
  [ -f "$MANIFEST" ] && engine_ok || [ -n "$DRY" ] || die "$APP_NAME is not installed. Install it first."
}

start_watcher() {
  local route=$1 steam_before=$2 window=$3 quit
  quit=$(steam_decision "$route" "$([ "$steam_before" = no ] && echo yes || echo no)" "$window")
  { echo "route=$route"; echo "started_steam=$([ "$route" = steam ] && [ "$steam_before" = no ] && echo yes || echo no)"
    echo "steam_window=$window"; echo "quit_steam=$quit"; echo "watcher_pid="; echo "stage=waiting_game"
    echo "started=$(date +%s)"; echo "game_started="; echo "game_ended="; echo "replay=0"; echo "requests=0"
    echo "updated=$(date +%s)"; echo "result="; } >"$SESSION.new.$$"
  mv -f "$SESSION.new.$$" "$SESSION"
  : >"$SESSION_REQ"
  [ "$(state origin)" != move ] || set_state origin moved
  test_pause before-watcher
  nohup /bin/bash "$RES/gw2om.sh" watch-session --handoff </dev/null >/dev/null 2>&1 7>&- &
  exec 9>&-
  log "session: watcher started (pid $!), quit_steam=$quit"
}

cmd_play() {
  local key k running
  open_log
  log "---- play $VERSION root=${ROOT:-/} dry=${DRY:-0}"
  # (a loader switch cut short finished first: until it is, bin/wine may lead nowhere)
  recover_pending play
  read_settings
  check_launch_engine
  game_state
  # (an install that waits for Steam's download, a move's too, with no Steam running: Play starts
  # Steam on the game's install page, and the window follows the download)
  # (not in a dry run, which shows what a Play of the finished install would do, as before)
  if [ -z "$DRY" ] && [ "$(state stage)" = waiting_game ] && [ "$(state route)" = steam ] && [ "$GAME" != yes ] && [ "$(move_game)" != 01 ]; then
    # (under the session's lock, as a Rollback takes it: the stage, the route, Steam in this
    # bottle, the game and Wine checked again there. Steam doesn't inherit the lock, which goes once
    # this engine's Wine shows, so a Rollback after it sees Steam running)
    [ -n "$DRY" ] || registry_lock || die "$APP_NAME is moving the game or a session is starting. Try again in a few seconds."
    check_launch_engine
    game_state
    { [ "$(state stage)" = waiting_game ] && [ "$(state route)" = steam ] && [ "$GAME" != yes ] &&
      [ "$(move_game)" != 01 ] && [ -f "$STEAM_DIR/steam.exe" ]; } ||
      { registry_unlock; die "Steam or the game isn't where it was a moment ago (Rollback?). Nothing started."; }
    k=$(busy_of "$(proc_list)")
    case "$k" in
      steam) registry_unlock; echo "@done Steam is running: it is bringing Guild Wars 2 up to date."; return 0 ;;
      game|installer|blishhud|session) registry_unlock; die "$(busy_message "$k" "$(proc_list)")" ;;
    esac
    # (a starter that keeps the session's lock, on its fd 8, until this engine's Steam or wineserver
    # shows, or the process that becomes Wine has ended and is reaped. At LAUNCH_POLLS (2 minutes)
    # that process gets SIGKILL and is reaped. Every way out of the starter, a failure included,
    # runs that same cleanup (its EXIT trap, whose kill and wait may fail), so the lock never goes
    # while a launch is pending, a Play killed meanwhile included. launch runs with set -e, so a
    # failed write before or after the fork ends the starter with an error; only the watching
    # after it runs with set -e off. Wine itself doesn't get the lock: Steam would hold
    # it for its whole run, and the next Play needs it. A start that shows nothing is a failure.)
    if [ -z "$DRY" ]; then
      ( LAUNCH_WAIT=yes LAUNCH_PID="" seen=""
        trap '[ -n "$seen" ] || [ -z "$LAUNCH_PID" ] || { kill -KILL "$LAUNCH_PID" 2>/dev/null || true; wait "$LAUNCH_PID" 2>/dev/null || true; }' EXIT
        launch "$STEAM_EXE" "steam://install/$GW2_APPID"
        set +e
        [ -n "$LAUNCH_PID" ] || exit 1
        k=0
        while [ $k -lt "$LAUNCH_POLLS" ]; do
          case "$(busy_of "$(proc_list)")" in steam|session) seen=yes; exit 0 ;; esac
          # (ended, a zombie until reaped: what it started would show by now)
          case "$(ps -o stat= -p "$LAUNCH_PID" 2>/dev/null)" in
            ""|Z*) case "$(busy_of "$(proc_list)")" in steam|session) seen=yes; exit 0 ;; esac; exit 1 ;;
          esac
          sleep 0.1; k=$((k + 1))
        done
        exit 1 ) </dev/null >/dev/null 2>&1 &
      k=0; wait $! || k=$?
      registry_unlock
      [ "$k" = 0 ] || die "Steam didn't start (details in $LOGS/wine.log). Try Play again."
    else
      launch "$STEAM_EXE" "steam://install/$GW2_APPID"
    fi
    echo "@done Steam is starting: it finishes the game's download, and this window follows it."
    return 0
  fi
  [ "$(state stage)" = finished ] || [ -n "$DRY" ] || die "Guild Wars 2 is not installed yet."
  [ "$GAME" = yes ] || [ -n "$DRY" ] || die "Guild Wars 2 is not in the bottle any more. Install it again (Uninstall, then Install)."
  case "$(busy_of "$(proc_list)")" in
    game)
      if [ -z "$DRY" ] && [ "$(state route)" = steam ]; then
        open_lock
        if lock9; then
          running=$(proc_list)
          if has_kind game "$running" && has_kind steam "$running"; then
            start_watcher steam yes "$(session_get steam_window)"
          fi
        fi
      fi
      echo "@done Guild Wars 2 is already running."
      return ;;
    installer) die "ArenaNet's installer is still running. Let it finish first." ;;
  esac
  # (one account, one login: not while another app's Guild Wars 2 runs, 0.1.x's or a Mach9.app's)
  ! game_runs_anywhere || die "Guild Wars 2 is running in another app. Quit it first."
  # The session (watch-session): a new one (this Play takes the session's lock) unless a watcher
  # still follows the last one. Then this Play joins it (while Steam starts the game, or in the
  # grace after the game quit) and waits until the watcher has it; refused while Steam quits.
  # Whether this Play starts Steam itself is decided here, from the processes before the launch.
  local fresh=no joined=no steam_before=no route silent="" window="" try rc
  route=$(state route)
  [ "$route" = arenanet ] || route=steam
  # (the first Play after a move from 0.1.x shows Steam's window: its login came along, but Steam
  # may ask for it once in the new bottle, and a hidden window would wait for it unseen)
  if [ "$route" = steam ]; then
    if [ "$(setting steambg)" = on ] && steam_remembers_login && [ "$(state origin)" != move ]; then silent=-silent window=hidden; else window=shown; fi
  fi
  if [ -z "$DRY" ]; then
    open_lock
    for try in 1 2 3; do
      steam_before=no
      has_kind steam "$(proc_list)" && steam_before=yes
      if lock9; then fresh=yes; break; fi
      test_pause session-busy
      [ "$(session_get stage)" != closing_steam ] || die "Steam is quitting after your last session. Try again in a few seconds."
      rc=0
      join_session "$steam_before" "$window" "$(steam_decision "$route" yes "$window")" || rc=$?
      case "$rc" in
        0) joined=yes; break ;;
        1) die "Steam is quitting after your last session. Try again in a few seconds." ;;
        3) die "$APP_NAME's last session did not answer. Try again in a few seconds." ;;
      esac
      # (2: the lock is free again: the last watcher has ended, this Play takes the session)
    done
    [ "$fresh" = yes ] || [ "$joined" = yes ] || die "$APP_NAME is still busy with the last session. Try again in a few seconds."
    launch_lock || die "The engine is busy. Try Play again in a moment."
    read_settings
    check_launch_engine
    if [ "$fresh" = yes ]; then end_leftovers; fi
    # (the game checked again under the session's lock: a Rollback holds it while it moves the game)
    game_state
    [ "$GAME" = yes ] || die "Guild Wars 2 is not in the bottle any more. Rollback may have given it back to $OLD_LABEL."
  fi
  if [ "$fresh" = yes ] && [ -z "$DRY" ]; then SESSION_LOCKED=yes; fi
  if { [ "$fresh" = yes ] || [ -n "$DRY" ]; } && ! session_running; then
    [ "$(json_get "$MANIFEST" version)" = "$VERSION" ] || [ -n "$DRY" ] || { sync_uiscale; write_manifest; }
    dev_update
    sync_reshade
    sync_arcdps
    apply_registry
    apply_engine_files
    write_dxmt_conf
    # (no session on a loader switch cut short: the loader and Metal's cache would not match; nor
    # on engine files that wait for my loader)
    [ -n "$DRY" ] || { ! loader_unsettled && { loader_takes_files || engine_files_in; }; } ||
      die "$APP_NAME couldn't finish putting its loader into the engine, so the game doesn't start now (details in $LOGS/install.log). Quit Steam and click Play again, or click Repair."
  else
    # (Steam still open: only the game reads this one, when it starts)
    identity_stage
  fi
  preload_rules
  if [ -z "$DRY" ]; then
    # (whatever the syncs above did or skipped: ReShade never starts looking for a missing arcdps)
    proxy_safe || die "ReShade's settings ($RS/ReShade.ini) point it at arcdps where arcdps isn't, and the game would have no Direct3D 11. Click Repair (with the game and Steam closed)."
    case "$(graphics_state)" in
      yes) ;;
      switch) echo "@notice Steam is still running with $(dxmt_label "$(dxmt_in_use)"); quit Steam to switch to $(dxmt_label "$(setting dxmt)")." ;;
      *) warn "The engine's DXMT is neither its own nor mine. Click Repair." ;;
    esac
    # (winemac.so and win32u.so of two builds never load together: no session on a mix, nor on
    # another build of my Mac driver, whose win32u.so nothing can prove is its pair: an earlier
    # version of the app may have been cut short between the two)
    for k in $UNIX_LIBS; do
      unix_lib "$k"
      case "$(lib_state "$k")/$(lib_file "$k")" in
        other/mix) die "The engine's ${LIB_FILES// / and } are a mix of mine and its own. Click Repair." ;;
        switch/mix) die "The engine's ${LIB_FILES// / and } are a mix of mine and its own, a switch cut short. Quit Steam and click Play again to finish it." ;;
        other/other) [ "$LIB_FILES" = "$LIB" ] || die "The engine's ${LIB_FILES// / and } are neither its own nor mine. Click Repair."
          warn "$(lib_neither "$k")" ;;
        switch/other) [ "$LIB_FILES" = "$LIB" ] || die "The engine's $LIB is another build of mine, and nothing proves its win32u.so is that build's. Quit Steam and click Play again to put this build's in."
          echo "@notice Steam is still running with $(lib_label "$k" "$(lib_in_use "$k")"); quit Steam to switch to $(lib_label "$k" "$(lib_want "$k")")." ;;
        switch/*) echo "@notice Steam is still running with $(lib_label "$k" "$(lib_in_use "$k")"); quit Steam to switch to $(lib_label "$k" "$(lib_want "$k")")." ;;
        other/*) warn "$(lib_neither "$k")" ;;
      esac
    done
    # (mmdevapi.dll: never a session on a missing DLL from a switch cut short; warn when neither
    # the engine's own nor mine; notice when Steam still runs with the other one)
    case "$(mmdevapi_state)/$(mmdevapi_file "$MMDEVAPI_PATH")" in
      switch/none) die "The engine's mmdevapi.dll is missing, a switch cut short. Quit Steam, then click Play again to finish it." ;;
      other/*) warn "The engine's mmdevapi.dll is neither its own nor mine. Click Repair." ;;
      switch/*) echo "@notice Steam is still running with $(mmdevapi_label "$(mmdevapi_file "$MMDEVAPI_PATH")"); quit Steam to switch to $(mmdevapi_label "$(mmdevapi_want)")." ;;
    esac
    # (FEX runs every instruction of the game: never a session on a mix of two builds' files)
    case "$(fex_state)/$(fex_in_place)" in
      */mix) die "The engine's FEX files are a mix of mine and its own. Click Repair." ;;
      */other) die "The engine's FEX is neither its own nor mine. Click Repair." ;;
      switch/*) echo "@notice Steam is still running with $(fex_label "$(fex_in_place)"); quit Steam to switch to $(fex_label "$(fex_want)")." ;;
    esac
    # (KosmicKrisp: never a session on a file that is neither the engine's own nor this app's, and
    # never one on the engine's own while this app carries mine: the engine's own ends the game on
    # macOS 26, #339. Steam started before the update keeps the engine's files until it quits.)
    case "$(kk_state)/$(kk_file "$KK_PATH")" in
      */other|other/*) die "The engine's KosmicKrisp is neither its own nor mine. Click Repair." ;;
      switch/none) die "The engine's KosmicKrisp is missing, a switch cut short. Quit Steam, then click Play again to finish it." ;;
      switch/*)
        [ "$(kk_want)" != mine ] || die "Steam is still running with the engine's own KosmicKrisp, which crashes the game on macOS 26. Quit Steam, then click Play again to put mine in."
        echo "@notice Steam is still running with $(kk_label "$(kk_file "$KK_PATH")"); quit Steam to switch to $(kk_label "$(kk_want)")." ;;
    esac
  fi
  # (a development build's Metal 4 bisect: the last session's outcome, and this one's step)
  [ -n "$DRY" ] || bisect_play
  # A running session keeps the settings it started with: Steam passes its own environment on
  if session_running && [ -f "$LOGS/session.key" ]; then
    game_env
    key=$(printf '%s\n' "${E[@]}" | shasum | cut -c1-12)
    [ "$key" = "$(cat "$LOGS/session.key")" ] ||
      echo "@notice Steam is still running with the settings it started with; quit Steam for the new ones."
  fi
  if [ "$route" = arenanet ]; then
    # shellcheck disable=SC2046
    session_launch "$GAME_EXE" $(setting launchopts)
  else
    # Once Steam remembers a login, it starts without its window (-silent, above): it signs in by
    # itself and starts the game. Before the first sign-in its window shows, as at the install.
    # shellcheck disable=SC2046
    session_launch "$STEAM_EXE" ${silent:+"$silent"} -applaunch "$GW2_APPID" $(setting launchopts)
  fi
  if [ -n "$DRY" ]; then
    echo "[dry-run] watch-session"
  elif [ "$fresh" = yes ]; then
    start_watcher "$route" "$steam_before" "$window"
  elif [ "$joined" = yes ]; then
    log "session: this Play joined the running session (watcher pid $(session_get watcher_pid))"
  fi
  echo "@done Starting Guild Wars 2."
}

# --- The session's stages (session-status, which the window polls every second while the game
# starts and runs)
#
# Stages, in order: starting_steam, updating_steam, signing_in, checking_files (Steam's route),
# starting_game, playing; none when no start is under way (Steam on its own, or nothing).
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
# display's rate (58 instead of 60); Unlimited with vsync keeps a steady 60. That steady 60 is my
# DXMT fork's display sync, so no hint while the Vsync row is off. Sets LIMIT (the Frame Limiter's
# value, or empty) and LIMIT_HINT (yes|no). The game's settings file is only read.
limiter_state() {
  local gfx vsync
  gfx="$BOTTLE/drive_c/users/$(bottle_user)/AppData/Roaming/Guild Wars 2/GFXSettings.Gw2-64.exe.xml"
  LIMIT=$(sed -n 's/.*<OPTION Name="frameLimit"[^>]*Value="\([^"]*\)".*/\1/p' "$gfx" 2>/dev/null | head -1 || true)
  vsync=$(sed -n 's/.*<OPTION Name="verticalSync"[^>]*Value="\([^"]*\)".*/\1/p' "$gfx" 2>/dev/null | head -1 || true)
  LIMIT_HINT=no
  if [ -n "$LIMIT" ] && [ "$LIMIT" != unlimited ] && [ "$vsync" = true ] && [ "$(setting vsync)" = on ]; then LIMIT_HINT=yes; fi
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
    # (DXMT's log of this session: written since its start. The engine's DXMT logs its device
    # and nothing per frame, so the device is as far as it tells.)
    if [ -f "$dx" ] && { [ -z "$t0" ] || [ "$(stat -f %m "$dx")" -ge "$t0" ]; } && grep -q -m1 'Using feature level' "$dx"; then
      stage=playing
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
  echo "game_pid=$gpid"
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
  check_launch_engine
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
      [ $i -lt "$lim" ] || die "$APP_NAME is still handing the session over. Try Show Steam again in a moment."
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
          die "$APP_NAME's session didn't answer. Try Show Steam again in a moment."
        fi
        sleep 0.1
      done
    fi
  fi
  if [ -z "$DRY" ]; then
    launch_lock || die "The engine is busy. Try Show Steam again in a moment."
    check_launch_engine
    [ "$(state route)" = steam ] || die "Guild Wars 2 doesn't start through Steam here."
  fi
  session_launch "$STEAM_EXE" steam://open/main
  echo "@done Steam's window opens."
}

cmd_env() {
  game_env
  printf '%s\n' "${E[@]}"
}

cmd_uninstall() {
  open_log
  log "---- uninstall $VERSION root=${ROOT:-/} dry=${DRY:-0}"
  phase 1
  step "Stopping the game's Wine"
  check_not_running
  lock
  # (the folder itself goes too once empty)
  trap 'unlock; rmdir "$APPDIR" 2>/dev/null || true' EXIT
  [ "$(move_game)" != here ] ||
    die "The game in $APP_NAME's bottle is the one moved from $OLD_LABEL, and its only copy. Choose Rollback to $LAST_01 in Settings › Troubleshooting first; then Uninstall removes the rest."
  # (the game goes with the bottle only in an install that was never moved: never_moved)
  UNINSTALL_WITH=$(with_game)
  uninstall_files
}

# uninstall_files: Uninstall's removal, with the install lock held (cmd_uninstall, Start fresh)
uninstall_files() {
  local c
  stop_watcher
  [ -n "$DRY" ] || stop_wine
  phase 2
  step "Removing the bottle (Steam and the game in it)"
  # (never with the game a move renamed in it: safe_rm)
  if [ -d "$BOTTLE" ]; then
    safe_rm ${UNINSTALL_WITH:+"$UNINSTALL_WITH"} "$BOTTLE" ||
      die "$APP_NAME kept its bottle ($BOTTLE): a game is in it and this install came from $OLD_LABEL's, or another volume is mounted inside it. After a move, choose Rollback to $LAST_01 in Settings › Troubleshooting first, or move the game out by hand (details in $LOGS/install.log)."
  fi
  phase 3
  step "Removing the engine, the settings and caches"
  for c in $APP_FILES; do
    if [ -e "$APPDIR/$c" ]; then safe_rm ${UNINSTALL_WITH:+"$UNINSTALL_WITH"} "${APPDIR:?}/$c" || die "$APP_NAME kept $APPDIR/$c: a game is in it (details in $LOGS/install.log)."; fi
  done
  identity_remove
  # (DXMT's caches are in it: $CACHE/dxmt)
  if [ -d "$CACHE" ]; then safe_rm "$CACHE" && say "Removed the caches, DXMT's with them ($CACHE)" || true; fi
  log "uninstall complete"
  # (the ReShade folder holds the player's presets: it stays)
  if [ -d "$RS" ]; then
    say "The ReShade folder stays: $RS"
    echo "@done $APP_NAME is removed, with the bottle and the game in it. Logs stay in $LOGS, and your ReShade presets and shaders in $RS."
    return 0
  fi
  echo "@done $APP_NAME is removed, with the bottle and the game in it. Logs stay in $LOGS."
}

# start-fresh [--before-move|--moved] (Settings › Troubleshooting): the move from 0.1.x doesn't
# start by itself any more (MOVE_RECORD skipped), and the install it moved goes first, as Uninstall
# removes it; the window then shows the install choices. The intent is what I confirmed:
# --before-move while nothing was installed (if the move has finished since, nothing changes),
# --moved over the moved install (state origin move or moved: never another install), whose game goes
# back to 0.1.x first, as Rollback does it. One install lock covers the check, the rollback,
# Uninstall's removal (uninstall_files) and the record, so nothing installs or moves in between;
# while the game or Steam runs nothing changes. 0.1.x's install stays as it was on the day of the
# move, with its game as this app left it; the install choices still list its game.
cmd_start_fresh() {
  local want=${1:-} have=no back=""
  open_log
  log "---- start-fresh $want $VERSION root=${ROOT:-/} dry=${DRY:-0}"
  CREATED=""
  check_not_running
  lock
  trap on_move_exit EXIT
  trap 'exit 143' TERM INT HUP
  if [ -f "$MANIFEST" ] || [ -d "$BOTTLE" ]; then have=yes; fi
  [ -n "$want" ] || { if [ "$have" = yes ]; then want=--moved; else want=--before-move; fi; }
  if [ "$want" = --before-move ] && [ "$have" = yes ]; then
    die "The move from $OLD_LABEL has finished meanwhile, so Start fresh changed nothing. To remove the moved install, choose Start fresh again."
  fi
  if [ "$have" = yes ]; then
    case "$(state origin)" in move|moved) ;; *) die "This install isn't the one moved from $OLD_LABEL, so Start fresh leaves it. Uninstall removes it." ;; esac
    case "$(move_game)" in
      here)
        rollback_game
        back=" Guild Wars 2 went back to $OLD_LABEL's folder first." ;;
      01) ;;
      *)
        # (no record of where the game is, or one this app can't read: it can't be given back)
        die "$APP_NAME can't give the game back to $OLD_LABEL: $MOVE_RECORD doesn't name the folder it moved. Start fresh changed nothing." ;;
    esac
    uninstall_files
  fi
  [ -n "$DRY" ] || mkdir -p "$APPDIR"
  echo skipped | put "$MOVE_RECORD" 644
  log "start fresh: $OLD_LABEL's install doesn't move by itself any more"
  echo "@done $APP_NAME starts fresh: choose how to install Guild Wars 2 in the main window.$back $OLD_LABEL's game files are under Game files I already have."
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

# vmmap: the game's memory as macOS's vmmap reads it, for FEX's code buffers (rwx/rwx regions of
# 16 MB or more; smaller rwx/rwx regions are 64K suspend scratch buffers) and the footprint.
# Only for this bottle's Gw2-64.exe, proc_list's game. vmmap stops the game while it reads it, so
# it runs only when I ask: this command, or Collect Logs. It writes $LOGS/vmmap-<date>-<time>.txt:
#   Gw2-64.exe pid <pid>, running <s> s, vmmap took <s> s (the game stood still for at most that long)
# then vmmap's header through "Physical footprint (peak)", the region list's column line with its
# rwx/rwx regions only, and the summary from "==== Summary" on; or a line "vmmap failed …". A vmmap
# that hasn't finished after VMMAP_TIMEOUT s gets TERM, and KILL 5 s later, so Collect Logs always
# ends; I don't know whether macOS lets the game go on at once when vmmap dies while it holds it
# stopped. In a sandbox the vmmap is $ROOT/bin/vmmap (a test's), and without one nothing runs.
VMMAP=/usr/bin/vmmap
VMMAP_TIMEOUT=60
VMMAP_GRACE=5
if [ -n "$ROOT" ]; then VMMAP="$ROOT/bin/vmmap" VMMAP_TIMEOUT="${GW2_ON_MAC_VMMAP_TIMEOUT:-$VMMAP_TIMEOUT}"; fi
cmd_vmmap() {
  local pid secs f t took vp wd st=0
  pid=$(proc_list | awk '$1 == "game" { print $2; exit }')
  [ -n "$pid" ] || { echo "@done Guild Wars 2 isn't running, so there is no vmmap to take."; return 0; }
  [ -x "$VMMAP" ] || die "No $VMMAP to run."
  # (ps's elapsed time: [[dd-]hh:]mm:ss)
  secs=$(ps -o etime= -p "$pid" 2>/dev/null | awk '{ n = split($1, a, /[-:]/); s = a[n] + 60 * a[n - 1]
    if (n > 2) s += 3600 * a[n - 2]; if (n > 3) s += 86400 * a[n - 3]; print s }')
  mkdir -p "$LOGS"
  f="$LOGS/vmmap-$(date +%Y%m%d-%H%M%S).txt"
  t=$(mktemp -d)
  "$VMMAP" "$pid" >"$t/out" 2>"$t/err" </dev/null &
  vp=$!
  # (the deadline, as collect-logs.sh's gpu_errors has it: the mark says it ran out of time, and goes
  # again if the TERM finds no vmmap to end)
  ( sleep "$VMMAP_TIMEOUT" && : >"$t/timeout" && { kill "$vp" || { rm -f "$t/timeout"; exit 0; }; } &&
    sleep "$VMMAP_GRACE" && kill -KILL "$vp" ) </dev/null >/dev/null 2>&1 &
  wd=$!
  TIMEFORMAT=%R
  { time wait "$vp"; } 2>"$t/time" || st=$?
  # vmmap has ended: end the watchdog wherever it is, so it never signals that pid again
  kill -STOP "$wd" 2>/dev/null || true
  pkill -KILL -P "$wd" 2>/dev/null || true
  kill -KILL "$wd" 2>/dev/null || true
  wait "$wd" 2>/dev/null || true
  took=$(tail -1 "$t/time")
  { echo "Gw2-64.exe pid $pid, running ${secs:-?} s, vmmap took $took s (the game stood still for at most that long)"
    if [ -e "$t/timeout" ]; then
      echo "vmmap failed: it hadn't finished after $VMMAP_TIMEOUT s, so it was ended"
    elif [ "$st" != 0 ]; then
      echo "vmmap failed with status $st: $(head -3 "$t/err" | tr '\n' ' ')"
    else
      # (a header without the peak line ends at 40 lines: never the whole region list)
      LC_ALL=C awk '
        !head { print; if (/^Physical footprint \(peak\):/ || NR >= 40) head = 1; next }
        /^==== Summary/ { summary = 1; print "" }
        summary { print; next }
        /^REGION TYPE/ { print ""; print; next }
        / rwx\/rwx / { print }' "$t/out"
    fi
  } >"$f"
  [ ! -e "$t/timeout" ] || { safe_rm --quiet "$t" || true; die "vmmap hadn't finished after $VMMAP_TIMEOUT s, so it was ended (see $f)."; }
  safe_rm --quiet "$t" || true
  [ "$st" = 0 ] || die "vmmap failed with status $st (see $f)."
  echo "@done $f"
}

# check-engine <dir> [installed]: engine_matches, with what codesign says on stderr
cmd_check_engine() {
  [ -d "${1:-}" ] || die "check-engine needs the folder of an unpacked engine."
  case "${2:-}" in ""|installed) ;; *) die "check-engine takes installed or nothing after the folder." ;; esac
  LOGFILE=/dev/stderr
  engine_matches "$1" "${2:-fresh}" || die "The engine in $1 does not match the expected build."
  echo "@done $1 is $ENGINE_TITLE"
}

cmd_fetch_engine() {
  open_log
  log "---- fetch-engine $ENGINE_URL"
  trap '[ -z "${FETCH_PID:-}" ] || kill "$FETCH_PID" 2>/dev/null || true' EXIT
  fetch "$ENGINE_URL" "$ENGINE_SHA256" "$ENGINE_SIZE" "Wine engine" "$ENGINE_API_URL"
  echo "@done $FETCHED"
}

# The app opens on macOS 26.0 so it can say why it can't run there (docs/adr/0021). Below MACOS_MIN
# only the commands that just read run: nothing of this app's folders or of 0.1.x's is written, not
# even a log, and status's recover is refused too.
case "${1:-}" in
  status|session-status|settings|scan|check-game|check-engine|env|rules|bottle-user) ;;
  *) macos_gate ;;
esac

[ "${1:-}" = status ] || read_settings
case "${1:-}" in
  status) status ;;
  bottle-user) bottle_user ;;
  install) shift; cmd_install "$@" ;;
  finish) cmd_finish ;;
  stop-waiting) cmd_stop_waiting ;;
  repair) cmd_repair ;;
  uninstall) cmd_uninstall ;;
  start-fresh) shift; cmd_start_fresh "$@" ;;
  rollback) cmd_rollback ;;
  recover) RECOVERING=yes; open_log; lock; unlock ;;
  move-in) cmd_move_in ;;
  play) cmd_play ;;
  watch-session) shift; cmd_watch_session "$@" ;;
  session-status) shift; cmd_session_status "$@" ;;
  show-steam) cmd_show_steam ;;
  settings) settings ;;
  set) shift; cmd_set "$@" ;;
  check-setup) shift; cmd_check_setup "$@" ;;
  scan) cmd_scan ;;
  check-game) shift; cmd_check_game "$@" ;;
  check-engine) shift; cmd_check_engine "$@" ;;
  reset-shaders) cmd_reset_shaders ;;
  reinstall-engine) cmd_reinstall_engine ;;
  end-leftovers) cmd_end_leftovers ;;
  fetch-engine) cmd_fetch_engine ;;
  env) cmd_env ;;
  reshade) shift; cmd_reshade "$@" ;;
  rules) rules_text; [ ! -f "$RULES_LOCAL" ] || cat "$RULES_LOCAL" ;;
  vmmap) cmd_vmmap ;;
  *) sed -n '2,/^# Environment/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 2 ;;
esac
