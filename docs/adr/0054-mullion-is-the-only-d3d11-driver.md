# Mullion is the only D3D11 driver

Decided 2026-12-24. Status: accepted. `arm64` only. Issue #632. Amended by ADR 0061,
which adds `MULLION_USE_DEFAULT_METAL_CACHE=1` to the game's rule. Supersedes ADR 0010, ADR 0034 and
ADR 0036, and the DXMT parts of ADR 0005, ADR 0028, ADR 0031 and ADR 0039.

Until 0.3 the app carried my DXMT fork, let two hidden settings switch between it, the engine's own
DXMT, Metal 3 and Metal 4, and put a dozen `DXMT_*` switches into the game's rule. Mullion
(jdrly/mullion, which grew out of DXMT) has run Guild Wars 2 in my own sessions without any switch
set. Two drivers in one app double the package, the tests and the settings, and players who want the
old one have 0.1.x and 0.2.x.

## Decision

- **Every build carries Mullion and no DXMT of mine.** `prebuilt.lock` pins jdrly/mullion's asset
  `mullion-gw2-<commit>.tar.xz` by URL and sha256. Staging and `build.sh` refuse a build without it,
  with a file missing, added or changed, of another commit than its name says, for another engine, or
  with an unsigned `winemetal.so`. There is no stand-in for it.
- **It goes into the engine's own slot**, `lib/wine/dxgi/dxmt`. Mach9's compatdb knows no other name
  for it. The engine's tree waits next to it as `dxmt.engine`, unchanged, and Mullion's tree is made
  from it.
- **No session starts on anything else.** The app makes Mullion's tree beside the one in use, compares
  every file, and only then renames it into place. If that was cut short, the next Play finishes it.
  A tree with a file the app doesn't know, or with a changed one, stops Play and asks for Repair,
  which unpacks the engine again. The app never falls back to the engine's DXMT or to an old fork.
- **The app sets options, not switches.** `mullion.conf` has `d3d11.preferredMaxFrameRate` with a
  frame cap and `d3d11.metalSpatialUpscale = True` with MetalFX, and nothing else. The environment
  has `MULLION_CONFIG_FILE`, `MULLION_LOG_PATH`, `MULLION_DIAG_PATH`, `MULLION_LOG_LEVEL` and
  `MULLION_SHADER_CACHE_PATH`. What makes the game faster belongs in Mullion's defaults. A line of
  mine in `dev-switches.conf` or `compatdb.local` can still set a switch for a test.
- **Each process has a shader cache of its own** under the app's `mullion` cache folder: the game,
  `CefHost.exe`, Blish HUD and Steam. The game's options never reach the other three.
- **`dxmt`, `metal`, `warm` and `vsync` are no settings any more.** A file from 0.1.x or 0.2.x that has
  them is read without them, and the next change drops their lines. `set` refuses them by name.
- **Frame caps are 30, 45, 60, 90 and 120.** An old 40 reads as 45.

## Consequences

- The Metal 4 bisect, the in-game limiter's hint, the Metal, Vsync and Shader warming rows and every
  `DXMT_*` entry of the rule are gone. `dev-switches.conf` drops its last three DXMT lines at version
  34. A DXMT line I changed or commented out stays in the file and does nothing.
- The session report has no frame rate, frame times, hitches or compile waits: Mullion doesn't log
  them. It says so instead of printing zeros.
- An update from 0.2.x with Steam open can't change the driver under it, so Play asks to quit Steam.
- The caches of both old DXMTs go with *Reset shader caches* and Uninstall. The first session on
  Mullion compiles its shaders anew.
- The components archive the lock pins still has a `dxmt/` folder. Staging drops it and uses only the
  addon, until the next archive is packed without it.
- jdrly/mullion keeps its last 30 builds. A pinned one has to stay downloadable for as long as the
  commit that pins it should build, so I keep those out of the cleanup.

## Alternatives I rejected

- **Mullion as a choice next to my DXMT fork** (#589). Every rule, cache and test would exist twice.
- **The engine's own DXMT when Mullion can't go in.** The player would get another driver without
  knowing, and its shader cache and bugs with it.
- **A new slot name in the compatdb.** It takes a patched Wine for a folder's name.
