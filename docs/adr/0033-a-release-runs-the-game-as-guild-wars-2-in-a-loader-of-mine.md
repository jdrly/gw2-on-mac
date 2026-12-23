# A release runs the game as "Guild Wars 2" in a loader of mine

Decided 2026-11-30, amended 2026-12-23 by ADR 0044 (#560): the bundle has the app's icon, and by ADR
0045 (#565): the Dock takes the game's name from another bundle. Status: accepted. `arm64` only.

Every process Wine starts in the bottle runs as the engine's loader, `wine.app`. Mach9's bundle
names it "Mach9" with the bundle id `app.mach9.loader`. Since 0.2.2.1's native fullscreen gives the
game its own Space, Mission Control labels that Space "Mach9", Activity Monitor says "Mach9", and the
Dock's tooltip says "wine". I want all three to say "Guild Wars 2".

The loader needs `com.apple.developer.cross-architecture-support`, which macOS honours only through
a provisioning profile embedded in the bundle and a signature by the profile's team. My App ID
`cz.jandrly.gw2onmac.game` has that capability, and its Developer ID profile is on my Mac, valid to
2044-11-06 (jdrly/gw2-on-mac#33).

## Decision

- **No rebuild.** My loader is athei's binary from the pinned engine archive, checked against
  `ENGINE_LOADER_SHA256`, in a bundle of mine: `src/loader/Info.plist` (Mach9's keys with the name
  "Guild Wars 2" and the bundle id `cz.jandrly.gw2onmac.game`), my profile as
  `embedded.provisionprofile`, and Mach9's entitlements for my App ID and team
  (`src/entitlements/loader.plist`), signed with my Developer ID and the hardened runtime.
- **`scripts/release.sh` makes it**, in every mode that signs with my Developer ID, as
  `Contents/Resources/components/loader/wine.app`, and the DMG notarizes with it inside. It stops
  unless the profile grants the entitlement for `3JT82CY6ZK.cz.jandrly.gw2onmac.game`, lists the
  certificate it signs with, and runs at least 30 more days. The profile stays on my Mac, outside
  the repository and every workflow, so `--ci` and `--ci-dry-run` stop. `--adhoc` carries no loader
  of mine, and neither does any development build from GitHub's runners.
- **The app puts it in** as `wine.app` whenever it carries it, with no setting, and keeps the
  engine's own next to it as `wine.app.engine`. That happens only while nothing of the engine runs,
  leftovers included, since every one of them runs as the loader. An app without my loader leaves
  the loader in place as it is, so a development build after a release keeps mine.
- **Metal's shader cache moves with it, by rename.** Metal keeps a process's cache in
  `$(getconf DARWIN_USER_CACHE_DIR)<bundle id>/`. On my Mac on 2026-11-30 it had
  `com.apple.metal/` (397 MB, written daily), `com.apple.metalfe/` (5 MB) and
  `com.apple.gpuarchiver/` (3.5 GB). The cache's records are keyed by 32-byte hashes of what Metal
  compiles: no bundle id, team or path is in them, and the same keys turn up under different
  bundle ids. So a renamed folder is still hit. The switch from the engine's loader to mine renames
  `com.apple.metal` and `com.apple.metalfe` from `app.mach9.loader/` into
  `cz.jandrly.gw2onmac.game/`. The per-user cache folder is on the data volume, so the rename takes
  no space.
- **The gpuarchiver stays where it is.** Metal hasn't read any of its 260,838 files since
  2026-11-17. It began on 2026-11-13, the day Metal 4 became the default (ADR 0010). The app
  neither moves it nor deletes it, and `app.mach9.loader/` keeps it.
- **0.1.x's folder goes aside.** 0.1.x's Game Mode bundle had the id `cz.jandrly.gw2onmac.game`
  too, on by default, so a player from 0.1.x may have a cache under that name. It holds another DXMT
  build's pipelines, which mostly miss on 0.2, while every 0.2 player has a warm `app.mach9.loader`
  cache. The move renames that folder to `cz.jandrly.gw2onmac.game.0.1` first and keeps it, only
  while nothing of 0.1.x runs. If `.0.1` is there too, nothing of the cache moves, my loader uses
  the folder as it is, and `install.log` says so.
- **The cache follows the loader.** The loader switch comes first, then the cache moves, both
  while nothing of the engine runs. Nothing starts Wine on my loader before its cache has followed:
  `wine_do` and `launch` refuse, so no session ever runs my loader on the old folder. The cache
  moves only to my loader in place, so none runs Mach9's loader on the moved folder either, except
  after Repair in a development build, below.
- **The disk is the journal.** Each rename leaves a state the next step can tell apart: my copy is
  `wine.app.copy` until it is whole and `wine.app.new` after, the loader it replaces goes aside
  before mine takes its place, and `metal-cache-moved` says `mine` once the folder is this app's
  (written before the folder is made, so a move cut short never renames my own folder aside)
  and `moved` once the cache is in. A step cut short is finished from there by the next status,
  Play, install lock or engine change. The record stays, through Uninstall too. A later switch,
  after Repair unpacked the engine again, then moves nothing, and a part that another Mach9 app
  made under `app.mach9.loader` meanwhile stays there.

## Consequences

- Mission Control and Activity Monitor read Launch Services' display name: `CFBundleDisplayName`,
  then `CFBundleName`. Both say "Guild Wars 2". The Dock's tooltip reads the bundle's name as
  Finder shows it, which is the folder's name, `wine` for `wine.app`, the way Visual Studio
  Code.app's tooltip says "Visual Studio Code" while its menu says "Code". The folder can't be
  renamed: Wine's `ntdll.so`, athei's and mine, starts every process through the fixed path
  `<ntdll.so's folder>/wine.app/Contents/MacOS/wine`, and a process started any other way gets no
  bundle, so no Game Mode and no cache under my id. So the bundle keeps `wine.app` and gets a
  localized name, `LSHasLocalizedDisplayName` and `en.lproj/InfoPlist.strings` with
  "Guild Wars 2".
- `steam.exe` itself, which the app starts through `bin/wine`, has no bundle and stays "wine" to
  macOS. Its children run as my loader.
- Another Mach9-based app on the same Mac shares `app.mach9.loader`. The move takes the cache away
  from it, and it starts cold.
- Rollback to 0.1.x doesn't rename `cz.jandrly.gw2onmac.game.0.1` back. 0.1.x then compiles into
  the folder my loader uses, and its old folder keeps its disk space until I delete it by hand.
  On my Mac there was none.
- Uninstall leaves `cz.jandrly.gw2onmac.game/`, `.0.1` and `app.mach9.loader/`, as it always left
  Metal's caches.
- Repair unpacks the engine again only when its files changed, and then puts my loader back. Repair
  in a development build after a release, if it unpacks, leaves the engine's loader; the cache then
  stays under my id until a release switches again.
- The profile names the certificate my apps are signed with, which expires on 2027-02-01. A renewed
  certificate needs a new profile for this App ID, and `release.sh` refuses to sign until it has one.
- A loader of an earlier release is replaced by the new one; the cache doesn't move again.

## Alternatives I rejected

- **Building the loader from source.** It would change nothing the player sees, and athei's binary
  is the one the engine was tested with.
- **Copying the cache.** It takes another 400 MB, 4 GB with the gpuarchiver, for a folder nothing
  reads again.
- **Undoing a step cut short instead of finishing it.** The app that carries my loader would redo it
  right away, and a finished step leaves fewer states behind.
- **A journal of the step, as `move-undo` is for the move.** The first version wrote one, and every
  review round found another way for it to disagree with the disk: a record cut short, a staged
  loader removed with the engine, a replay against an uninstalled app. The disk can't disagree with
  itself.
- **Removing the cache folders on Uninstall.** Uninstall never touched Metal's caches, and Mach9's
  folder may belong to another app.

## Addendum (2026-12-21): Mach9 0.8.1 bundle layout

From Mach9 0.8.0 on, the unpacked engine puts `wine.app` at the root (`$ENG/wine.app`) with the
Wine runtime inside `wine.app/Contents/SharedSupport/wine` and relative `bin/`, `lib/`, and
`share/` links pointing into it, and ships `Contents/Frameworks/winerealloc.dylib` next to
`Contents/MacOS/wine`. Wine's `ntdll.so` (`init_paths`) finds the loader by taking
`realpath_dirname(ntdll.so)` and stripping `/Contents/SharedSupport/wine/lib/wine`, so
`Contents/SharedSupport` must stay a real directory inside the active `wine.app`, never a symlink
to `wine.app.engine`.

- **`scripts/release.sh`** extracts both `wine.app/Contents/MacOS/wine` (`ENGINE_LOADER_SHA256`)
  and `wine.app/Contents/Frameworks/winerealloc.dylib` (`ENGINE_WINEREALLOC_SHA256`) from the
  pinned engine archive, signs `winerealloc.dylib` inside `Contents/Frameworks/` before signing
  `wine.app`, and verifies the bundle with `codesign --verify --strict --deep`.
- **The disk journal now carries `Contents/SharedSupport` across the switch:** `loader_switch`
  copies my bundle to `wine.app.copy`, renames it to `wine.app.new`, confirms the backup slot
  (`wine.app.engine` or `wine.app.old`) is free before touching `SharedSupport`, moves
  `wine.app/Contents/SharedSupport` into `wine.app.new/Contents/SharedSupport`, renames `wine.app`
  aside, renames `wine.app.new` into `wine.app`, and removes `wine.app.old`.
- **`loader_mend`** never deletes any bundle that holds `Contents/SharedSupport`. If a switch stops
  right after moving `SharedSupport` into `wine.app.new` (leaving `wine.app` without
  `SharedSupport` and `wine.app.new` holding it), `loader_mend` finishes forward by renaming
  `wine.app` aside and moving `wine.app.new` into `wine.app`, preserving `SharedSupport` intact.
- **My loader goes in before my other files** (#541). My DXMT, `ntdll.so`, `winemac.so`,
  `mmdevapi.dll`, FEX and KosmicKrisp now live inside `Contents/SharedSupport`, and the first order
  wrote them while that was still part of Mach9's notarized bundle. `apply_engine_files` runs
  `loader_switch` first. While my loader can't go in, because a leftover process runs or a rename
  fails, my files wait with it, and Play starts nothing unless they're all there already. An app
  without my loader puts them into the bundle in place, as before.
- **`scripts/release.sh`** takes the extended attributes off `embedded.provisionprofile` before it
  signs, so the download's quarantine and address don't ship.

## Addendum (2026-12-23): the bundle has an icon, and the Dock's name comes from elsewhere

My loader also carries the app's icon ([ADR 0044](0044-my-loader-carries-the-apps-icon.md)).
`en.lproj/InfoPlist.strings` doesn't do what I put it there for: on macOS 27.2 the Dock still says
"wine" for `wine.app`, with "Guild Wars 2" as `CFBundleDisplayName` and with `wine`. So the key stays
"Guild Wars 2", which Mission Control and Activity Monitor read, and the game gets its name in the
Dock from `Guild Wars 2.app`, a bundle of its own that my Mac driver names to LaunchServices
([ADR 0045](0045-the-game-has-a-bundle-of-its-own-for-macos.md)). My loader keeps its bundle id, so
its profile and Metal's cache stay as they are.
