# The launcher kit's window is the only one

Decided 2026-12-25. Status: accepted. `arm64` only. Issue #639. Amends ADR 0040 and ADR 0046, and the
Settings places named in ADRs 0019, 0020, 0032, 0035 and 0051. Amended 2027-01-02 by ADR 0062: the
window is my own over the kit's types (`GW2App`, `GW2Window`), not the kit's shell, and Settings has a
fifth tab, Launcher. Only one window, where the app installs from and why not `launcherWindow()` stay.

0.3.0 takes the look my game launchers share, from the launcher kit `onmac-kit.lock` pins. Until this
issue the kit's shell was compiled in and drawn only by `scripts/ui-render.sh`, next to the window and
the Settings window of 0.2.

## Decision

- **The app has one window, the kit's shell** (`LauncherHostGW2`). Settings, Community, Legal and
  Release notes are its drawers, and every question before a change is drawn in it. The old window,
  the Settings window, their pieces, Lucide's icons and three typefaces are gone, with no setting that
  brings them back. The window is dark only, as the kit is.
- **Settings has four tabs**: Game, Display, Addons and Help. Texts name a place there as
  "Settings › Help". A row has no text of its own, only why it can't change or why a change failed.
- **I don't use the kit's `launcherWindow()`.** It puts its content under the title bar by the
  hosting view's safe area, and SwiftUI handling the safe area and the size of an `NSWindow` is what
  looped on macOS 26 (#310, #429). `makeAppWindow` keeps the fix from there, an `NSHostingView` with
  no `sizingOptions` and no `safeAreaRegions` in a plain view, and takes the kit's sizes: 1100x700,
  at most the screen's visible part, and at least 760x540. The window can be resized.
- **The app installs only from a place it can stay in.** Opened from its disk image or a temporary
  folder (`AppPlace`), it runs no `status`, since that can start the move from 0.1 or an engine
  update, and only asks to be moved.
- **An action of Settings holds quitting and updates**, as the installer's operations do. With one
  window, closing it quits the app, and a rollback or an addon's download could be cut off.

## Consequences

- `renders` draws the kit's window alone, dark only, and no longer compares with the exports of the
  old design.
- The fallback below the engine's macOS (ADR 0040) is the window's stage, not a sheet over it.
- The *This Mac* checks are gone. `gw2om.sh status` still names the engine's files in place.
