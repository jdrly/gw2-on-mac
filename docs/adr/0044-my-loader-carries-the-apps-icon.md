# My loader carries the app's icon

Decided 2026-12-23. Status: accepted. `arm64` only. Issue #560. Amends ADR 0033.

With my loader in place, the Game Mode banner showed a blank white square for the game. In Cmd+Tab
and the Dock the game's icon looked too large next to every other app. macOS draws these in two ways:

- **The Game Mode banner** asks IconServices for the icon of the bundle id
  `cz.jandrly.gw2onmac.game`. LaunchServices leads it to my `wine.app`, which had no icon. On macOS
  27.2.1 `ISIcon(bundleIdentifier:)` gave the generic white one for it, and the real one for the app.
- **Cmd+Tab and the Dock** show what the process sets as its own icon. Wine's Mac driver sets the
  Windows icon of `Gw2-64.exe`, which fills the whole square, without the margin a Mac icon has.

ADR 0033 also set `CFBundleDisplayName` to "Guild Wars 2". The Dock and Finder use a bundle's
localized name only while `CFBundleDisplayName` is the name of its folder, here `wine`. So they
passed over `en.lproj/InfoPlist.strings` and said "wine".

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
- **`CFBundleDisplayName` is `wine`.** With it, `LSHasLocalizedDisplayName` and
  `InfoPlist.strings` give the bundle the name "Guild Wars 2". `CFBundleName` stays "Guild Wars 2".

## Consequences

- An install with an earlier loader of mine gets the new one at the next start with nothing of the
  engine running. The app already compares the two bundles file for file outside `SharedSupport`.
- A `winemac.so` without the variable ignores it. Cmd+Tab and the Dock change once `prebuilt.lock`
  pins one that has it. The banner needs only the loader.
- A development build signed ad hoc carries no loader of mine, so on a fresh engine its banner still
  shows Mach9's loader.
- The sandbox checks the files, the keys, the registration's calls and the rule, not what macOS
  draws. Still to check on my Mac with a signed build on macOS 27:
  - `ISIcon(bundleIdentifier: "cz.jandrly.gw2onmac.game")` and the banner show the icon.
  - Cmd+Tab and the Dock show it at the size of the other apps, with a `winemac.so` that has the
    variable.
  - The Dock, Finder, Mission Control and Activity Monitor all say "Guild Wars 2", and none of them
    "wine".

## Alternatives I rejected

- **The variable in the session's environment.** Steam and its web helper would take the game's icon.
- **Only the path, never `bundle`.** An `.icns` is one fixed picture. The bundle's `Assets.car` is
  the Liquid Glass icon, which follows the system's appearance.
- **Renaming `wine.app`.** Wine starts every process through that path (ADR 0033).
