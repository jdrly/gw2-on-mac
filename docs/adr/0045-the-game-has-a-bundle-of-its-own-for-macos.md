# The game has a bundle of its own for macOS

Decided 2026-12-23. Status: accepted. `arm64` only. Issue #565. Amends ADR 0033 and ADR 0044.

ADR 0044 gave my loader's `wine.app` the app's icon and set its `CFBundleDisplayName` to `wine`, so
that the Dock would take "Guild Wars 2" from `en.lproj/InfoPlist.strings`. On my Mac with macOS 27.2
neither did what it was for:

- **The Game Mode banner.** IconServices keeps the blank icon of a bundle id it once drew without
  one. A Mac that ran an earlier release may have drawn `cz.jandrly.gw2onmac.game` that way. The icon
  files, a new `CFBundleVersion`, `lsregister -u` and `lsregister -f` all left the blank one there. A
  bundle id that had its icon before its first `lsregister -f` showed it at once.
- **The Dock.** It names a tile after the folder of the bundle the process belongs to, `wine` for
  `wine.app`, and `InfoPlist.strings` doesn't change that. A process can name another bundle:
  `LSBundlePath` in LaunchServices, set before it comes to the foreground
  (`setActivationPolicy:`). With a folder named `Guild Wars 2.app` there, the Dock said "Guild Wars
  2". Set after that moment, or not at all, it said `wine`.

## Decision

- **The app makes `Guild Wars 2.app` in its own folder**, next to the engine: an `Info.plist` with a
  new bundle id, `cz.jandrly.gw2onmac.gw2`, the name "Guild Wars 2", Game Mode's keys, and copies of
  the app's `Assets.car` and `AppIcon.icns`. Nothing in it runs, so it needs no signature.
- **That id never exists without an icon.** The bundle is made whole as `Guild Wars 2.app.new`,
  renamed into place and only then registered (`lsregister -f`). An app with neither icon file makes
  none, and one with a single file makes a bundle that names only that file.
- **It follows the app.** Each change of the engine's files (the install, Repair, a setting that
  swaps one) and each Play compares the three files byte for byte, and makes and registers the bundle
  again when one is missing or differs. The one before stays aside as `Guild Wars 2.app.old`, an
  empty folder the first time, until the new one is registered, so a run killed in between is done
  again by the next.
- **The game's compatdb rule tells my Mac driver** (#564): `WINE_MAC_APP_NAME=Guild Wars 2`
  always, and `WINE_MAC_APP_BUNDLE` (the bundle's path) and `WINE_MAC_APP_BUNDLE_ID` while the bundle
  is there with an icon. As with `WINE_MAC_APP_ICON`, they are in the rule and not in the
  environment, so Steam doesn't get them, and `CefHost.exe`'s rule unsets them.
- **My loader's `CFBundleDisplayName` is "Guild Wars 2" again.** `wine` gained nothing, and Mission
  Control and Activity Monitor read that key (ADR 0033). The loader keeps its bundle id, for its
  profile and Metal's cache, and its icon and registration from ADR 0044.
- **Uninstall unregisters the bundle and removes it**, and so does an install that failed. Neither a
  dry run nor a sandbox ever reaches macOS's own `lsregister`: a sandbox only gets the stand-in
  `GW2_ON_MAC_LSREGISTER` names.

## Consequences

- A development build has the bundle too, though it carries no loader of mine.
- A `winemac.so` without the three variables ignores them. The name and the banner change once
  `prebuilt.lock` pins one that has them.
- The sandbox checks the files, the calls and the rule, not what macOS shows. Still to check on my
  Mac, with a `winemac.so` that has #564 pinned in `prebuilt.lock`:
  - The Dock's tile says "Guild Wars 2", read through System Events. `lsappinfo` and
    `NSRunningApplication` say it even when the Dock doesn't.
  - `ISIcon` for `cz.jandrly.gw2onmac.gw2` gives the app's icon and not the blank one.
  - The Game Mode banner shows it.
  - The menu bar says "Guild Wars 2", with its Hide and Quit items.
  - Cmd+Tab shows the name, and the icon at the size of the other apps.

## Alternatives I rejected

- **A new bundle id for my loader.** Its provisioning profile and Metal's shader cache belong to
  `cz.jandrly.gw2onmac.game`, so every player would need a new profile and a cold cache.
- **Renaming `wine.app`.** Wine starts every process through that path (ADR 0033).
- **The bundle inside the app**, in `GW2 on Mac.app`. The path in LaunchServices would change with
  wherever the player keeps the app, and Uninstall couldn't remove it.
