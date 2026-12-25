# Blish HUD is an addon of the app, in the bottle and never in the game folder

Decided 2026-12-24. Status: superseded by
[ADR 0059](0059-remove-blish-hud-and-mono-from-03x.md) on 2026-12-25. `arm64` only. Issue #593.

[Blish HUD](https://blishhud.com) is a separate Windows program that draws maps, timers and other
modules over the game. It is a .NET program, so it needs Wine Mono, and it follows the game's window
from outside: no DLL in the game folder, no hook in the game. In my tests on 2026-11-27 and
2026-12-24 it started on Wine Mono under this line's FEX and got a Direct3D 11 device from my DXMT
fork. What was left is the app's side: getting it, starting and ending it with the game, and keeping
its files private.

## Decision

- **`set blishhud on` downloads Blish HUD 1.3.2 and Wine Mono 11.3.0**, both pinned by size and
  sha256, from GitHub and winehq.org. Mono's version is the one the engine's Wine asks for
  (`MONO_VERSION` in its `dlls/appwiz.cpl/addons.c`), and it goes in through `msiexec` only when the
  bottle has no Mono. Mono stays when Blish HUD goes.
- **Its place is `C:\Blish HUD`, never the game folder.** A `d3d11.dll` next to its exe, such as
  arcdps's or ReShade's, would load into Blish HUD instead of DXMT.
- **A file of the app's in that folder, `.gw2om-blishhud`, says the app placed it.** Blish HUD
  updates itself, so the hashes of its files can't say whose it is, and it leaves a file it doesn't
  know alone. A folder without that file is the player's own (`foreign`): the app never starts,
  replaces or removes it.
- **Off removes that folder only.** Blish HUD's settings, modules and logs are in
  `Documents/Guild Wars 2/addons/blishhud` and stay. If its folder holds a `Settings` folder, which is
  Blish HUD's portable mode, off refuses, because those would be the player's settings.
- **Blish HUD and *Native fullscreen* exclude each other.** A fullscreen Space belongs to one app's
  windows, so the overlay can't show there. Turning Blish HUD on turns `nativefs` off and says so, and
  `nativefs` can't be turned on while Blish HUD is on. `setting_state` gives that reason, so the CLI
  and the greyed row in Settings say the same.
- **The session's watcher starts it, once `Gw2-64.exe` runs, and ends it when the game quits, before
  it asks Steam to quit.** It asks Blish HUD's window to close and ends what is still there after
  5 seconds. It looks at every step of the grace after the game, because Blish HUD can be set to
  restart itself into the tray when the game quits, and a Wine program left in the tray would keep
  the bottle's session open.
- **It gets an environment of its own, not the game's**: `WINEPREFIX`, `USER`, `WINEDEBUG`,
  `WINEMSYNC`, `DXMT_LOG_PATH`, `DXMT_CACHE_DIR`, `DXMT_LAYER_ALPHA=1`, `DXMT_BG_FPS=0` and
  `WINE_COMPATDB` with one rule, `dxgi=dxmt` and the same two switches for `Blish HUD.exe`. The
  game's FEX, Wine and DXMT switches are measured for the game, and some are tied to its build.
- **DXMT's focus throttle is off for Blish HUD** (`DXMT_BG_FPS=0`, #611). DXMT holds a program to
  30 fps while another process has the foreground window, and for the overlay that is the game, all
  the time it is in use. My 0.3.0-dev.12 log had it at 15.6 fps with frames of 120 to 134 ms. Blish
  HUD has a frame limiter of its own (60 fps by default). `DXMT_BG_FPS_MINIMIZED` stays at DXMT's
  default of 10, and the game keeps its own background throttle.
- **`WindowsFloatWhenInactive=all` for `Blish HUD.exe` in the registry** keeps the overlay above the
  game's window while the game is the active one. It is written with the other registry settings,
  whether Blish HUD is on or not, because it does nothing without that program.
- **Collect Logs takes files by name, never the folder.** While Blish HUD is on or in the bottle: its
  3 newest `logs/blishhud.*.log`, the names of the files in `modules`, and `Blish HUD_d3d11.log`.
  `settings.json` holds the player's GW2 API keys and nothing in the script names it. The logs need
  redaction too: at debug level Blish HUD logs the key it switches to, and at info level a key's name
  and the account's characters. A GW2 API key becomes `TOKEN` in every file of the zip, what follows
  "API key" or "API token" in a game log is cut, and the leak check leaves out any file that still has
  a key's first groups.
- **The move from 0.1.x brings `nativefs`, Blish HUD's folder, its data and its setting.** The data is
  cloned only when the new bottle's Documents is another folder than 0.1's. Wine links both to the
  Mac's Documents when that exists, and then there is nothing to move. A folder with a link in it isn't
  cloned, since writes through it would reach 0.1's files. With both settings on, `nativefs` goes off.
  Wine Mono is installed after the move is done, so a failed download leaves a warning and not a
  failed move, and Repair tries again.

## Consequences

- `MACOS_FALLBACKS` stays as ADR 0040 has it. 0.1.5 becomes the version for every macOS 26, but
  `scripts/release.sh` refuses to publish while a fallback's DMG isn't a published release asset. The
  change to `26.0:0.1.5` comes with 0.1.5's release coordination, once `v0.1.5` is live. `v0.1.4`'s
  DMG stays published after that too, because Rollback downloads it, 0.2.4's included.
- The overlay is opaque and takes the clicks until my Mac driver has the click-through and the clear
  Metal view of #592 and `prebuilt.lock` pins that build. `DXMT_LAYER_ALPHA=1` is ready for it.
- macOS may ask once whether GW2 on Mac may use the Documents folder: when Blish HUD writes there, and
  when Collect Logs reads its logs. Collect Logs doesn't look there while Blish HUD is off.
- Blish HUD updates itself inside its folder. The app doesn't put 1.3.2 back over a newer one, and
  Repair only brings back what is missing.
- Downloading happens at On, at Repair and after a move, never at Play. If the folder or Mono is
  missing at Play, the game starts without the overlay and `install.log` says why.

## Alternatives I rejected

- **Blish HUD in the game folder**, next to arcdps and ReShade. Its start would break on their
  `d3d11.dll`, and *Rollback* would have to sort its files out of the game's.
- **Starting it with Steam, before the game.** It would keep the session alive when the game never
  starts, and it would inherit the game's environment through Steam.
- **Refusing Blish HUD while *Native fullscreen* is on.** The player would have to find the other
  setting in another pane first. Turning it off and saying so gets to the same state in one step.
- **Collecting the `blishhud` folder without `settings.json`.** A list of what to leave out fails open
  when a module or a later version keeps a key in another file.
- **Hosting Blish HUD or bundling Wine Mono.** Neither is mine to host, and Mono alone is 83 MB that
  most players don't need.

## Evidence

- Blish HUD's source: `Gw2InstanceIntegration` restarts into the tray, `DirectoryUtil` picks the
  settings folder, `ManagedConnection.SetApiKey` logs a key and `Gw2WebApiService` a key's name and
  the characters.
- `scripts/sandbox/blishhud.sh`, `logs.sh` and `move.sh`, with stand-in downloads, a stand-in Wine and
  a dummy API key in `settings.json` and in the logs. The dummy key found a pattern of mine that left
  the first four characters of a key in the log.
- `scripts/ui-render.swift`: the Interface pane with Blish HUD on, downloading, foreign and with the
  game running, and the window's size in each.
