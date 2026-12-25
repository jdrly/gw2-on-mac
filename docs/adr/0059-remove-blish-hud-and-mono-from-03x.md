# 0.3.x has no Blish HUD, no Wine Mono and no mmdevapi.dll of mine

Decided 2026-12-25. Status: accepted. `arm64` only. Issue #678. It supersedes
[ADR 0051](0051-blish-hud-overlay-addon.md).

ADR 0051 made Blish HUD an addon of the app. It is a .NET program, so it brought Wine Mono with it,
and it needed an `mmdevapi.dll` of my own, because on the engine's it died within seconds (#388).
That is a download, a program the watcher starts and ends, and a Wine file, all for one overlay
that still covers the game (#592). Whether this line gets an overlay at all, and whether it is Blish
HUD or TaimiHUD, is open: the players' vote isn't over. I don't want 0.3.0 to ship one before that.

## Decision

- **The app doesn't download, start, update or remove Blish HUD, and it doesn't install Wine Mono.**
  Its switch, its row in Settings, its rule, its logs in Collect Logs and its tests are gone.
- **The app carries no `mmdevapi.dll`.** `prebuilt.lock`, staging, the build and the Dev build
  workflow don't know it. jdrly/wine still builds it, and nothing here takes it.
- **The engine's own `mmdevapi.dll` goes back once.** 0.3.0-dev.12 to dev.15 put mine in and kept the
  engine's next to it as `mmdevapi.dll.engine`. Install, Repair and Play move that file back when its
  sha256 is the engine's, and remove it when the engine's own is in place already. A file that is
  neither stays, with a warning that asks for Repair.
- **An old `blishhud=` line in `settings.conf` is ignored**, and the next write of the file leaves it
  out. No setting has that name any more.
- **The move from 0.1.x doesn't bring Blish HUD.** 0.1.x still has it, so when it was on there, the
  move's summary says that it isn't a setting on this engine. *Fullscreen in its own Space* comes
  over as it was.

## Consequences

- What dev.12 to dev.15 put into a bottle stays: `C:\Blish HUD`, Wine Mono, and
  `WindowsFloatWhenInactive` for `Blish HUD.exe` in the registry. Nothing starts or reads them, and
  Uninstall removes them with the bottle. The app doesn't delete the folder, because a player may
  have put it there and it can hold their settings.
- Blish HUD's settings and modules in `Documents/Guild Wars 2/addons/blishhud` are the player's and
  stay, after Uninstall too.
- Collect Logs still turns a GW2 API key into `TOKEN` in every file.
- If the vote is for Blish HUD, ADR 0051 and its pull requests have what it took.

## Alternatives I rejected

- **Leaving it in, off by default.** I would support a download and an engine file for an overlay I
  may drop.
- **Removing Blish HUD and Wine Mono from the bottle.** That deletes files for a bit of space in
  a few development installs, and Mono may be in use by something the player added.
- **Leaving my `mmdevapi.dll` in the engine.** The game would run on a file that no build ships and nothing checks.

## Evidence

- `scripts/sandbox/repair.sh`: an engine and a `settings.conf` as dev.15 left them, through Play,
  Repair and a settings change, and a kept file that isn't the engine's.
- `scripts/sandbox/move.sh`: a 0.1.x install with Blish HUD on.
