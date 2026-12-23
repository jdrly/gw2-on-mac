# My loader carries the app's icon

Decided 2026-12-23, amended the same day by ADR 0045 (#565): `CFBundleDisplayName` is "Guild Wars 2"
again, and the Game Mode banner and the Dock take the game's icon and name from a bundle of its own.
Status: accepted. `arm64` only. Issue #560. Amends ADR 0033.

With my loader in place, the Game Mode banner showed a blank white square for the game. In Cmd+Tab
and the Dock the game's icon looked too large next to every other app. macOS draws these in two ways:

- **The Game Mode banner** asks IconServices for the icon of the bundle id
  `cz.jandrly.gw2onmac.game`. LaunchServices leads it to my `wine.app`, which had no icon. On macOS
  27.2.1 `ISIcon(bundleIdentifier:)` gave the generic white one for it, and the real one for the app.
- **Cmd+Tab and the Dock** show what the process sets as its own icon. Wine's Mac driver sets the
  Windows icon of `Gw2-64.exe`, which fills the whole square, without the margin a Mac icon has.

ADR 0033 also set `CFBundleDisplayName` to "Guild Wars 2", and the Dock said "wine". I took it that
the Dock uses a bundle's localized name (`en.lproj/InfoPlist.strings`) only while
`CFBundleDisplayName` is the name of its folder. On macOS 27.2 the Dock doesn't use it then either.

## Decision

- **The app's own icon goes into my loader.** `src/loader/Info.plist` names it by `CFBundleIconName`
  (`AppIcon`, in `Assets.car`) and `CFBundleIconFile` (`AppIcon.icns`). `scripts/release.sh` copies
  both files from the app it signs, before it signs the loader, and stops if either is missing.
- **The app registers the loader.** After a switch puts my loader in place, or `loader_mend`
  finishes one that was cut short, the app runs `lsregister -f` on it. Otherwise LaunchServices may
  keep the record of the loader that was there before, with no icon. A failure stops nothing. It
  never runs in a dry run, and a sandbox only ever gets a stand-in (`GW2_ON_MAC_LSREGISTER`).
- **`WINE_MAC_APP_ICON` tells my Mac driver which icon to use** (#559). It is
  `bundle` while the loader in place is mine and has an icon: the driver then leaves the bundle's
  alone. Otherwise it is the path of the app's `AppIcon.icns`, as in a development build on Mach9's
  loader. With neither it stays unset.
- **It is an `env=` entry of the game's compatdb rule**, not of the session's environment. Steam
  starts the game and passes its environment on, so there Steam would get the game's icon too.
  `CefHost.exe`'s rule unsets it, like every other entry.
- **`CFBundleDisplayName` was to be `wine`**, for `InfoPlist.strings` to give the bundle its name. It
  didn't, so ADR 0045 sets it back to "Guild Wars 2".

## Consequences

- An install with an earlier loader of mine gets the new one at the next start with nothing of the
  engine running. The app already compares the two bundles file for file outside `SharedSupport`.
- A `winemac.so` without the variable ignores it. Cmd+Tab and the Dock change once `prebuilt.lock`
  pins one that has it. A Mac that never met my loader without an icon needs only the loader for the
  banner. Any other keeps the blank one for that bundle id, and needs ADR 0045's bundle.
- A development build signed ad hoc carries no loader of mine, so on a fresh engine its banner still
  shows Mach9's loader.
- The sandbox checks the files, the keys, the registration's calls and the rule, not what macOS
  draws. ADR 0045 lists what is still to check on my Mac.

## Alternatives I rejected

- **The variable in the session's environment.** Steam and its web helper would take the game's icon.
- **Only the path, never `bundle`.** An `.icns` is one fixed picture. The bundle's `Assets.car` is
  the Liquid Glass icon, which follows the system's appearance.
- **Renaming `wine.app`.** Wine starts every process through that path (ADR 0033).
