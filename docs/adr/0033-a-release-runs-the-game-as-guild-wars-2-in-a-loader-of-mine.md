# A release runs the game as "Guild Wars 2" in a loader of mine

Decided 2026-11-30. Status: accepted. `arm64` only.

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
  cache. The switch renames that folder to `cz.jandrly.gw2onmac.game.0.1` first and keeps it. If
  `.0.1` is there too, nothing of the cache moves, the loader goes in anyway, and `install.log` says
  so.
- **One step, journaled.** My bundle is copied in as `wine.app.new` first. Then
  `move-undo.loader`, next to the move's `move-undo`, records what the step does before its first
  change: what was in place, whether the cache moves, whether 0.1.x's folder goes aside. Then come
  the renames: 0.1.x's folder, the two cache folders, the old loader aside, mine into place. A step
  cut short is finished from the journal before any Wine runs: by the next status, Play, install
  lock or engine change, each part only if it isn't done yet. Nothing starts Wine while the journal
  is left. It is a file of its own because the move from 0.1.x holds `move-undo` while it installs
  the engine.
- **The moved cache is marked as mine.** `metal-cache-moved` records the move and stays, through
  Uninstall too. A later switch, after Repair unpacked the engine again, then never renames my own
  cache aside as 0.1.x's. A part that is in both folders by then stays in both, and my loader uses
  its own. A link at either folder keeps the cache where it is.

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
- **Removing the cache folders on Uninstall.** Uninstall never touched Metal's caches, and Mach9's
  folder may belong to another app.
