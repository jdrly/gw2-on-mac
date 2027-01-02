# GW2 on Mac

GW2 on Mac is a small macOS app I wrote to play [Guild Wars 2](https://www.guildwars2.com) on
Apple silicon. It installs the game into a Wine engine and bottle of its own and starts it. The
engine is athei's [Mach9](https://github.com/athei/mach9) 0.8.1, an arm64 Wine 12.0-rc2 that runs the
game's x86_64 code with FEX, used as it ships but for three parts: the game's Direct3D 11 goes to
Metal through [Mullion](https://github.com/jdrly/mullion), my fork of DXMT, built for this engine
and in every build of the app ([ADR 0054](docs/adr/0054-mullion-is-the-only-d3d11-driver.md)),
and every Wine process loads my builds of Wine's `ntdll.so` and of its Mac driver, `winemac.so`,
which have switches for the game. The engine's own `ntdll.so` and `winemac.so` stay next to
them, and a setting switches back to each. A build can also carry my build of FEX, which goes in
too unless I switch back from Terminal (a release from 0.2.2 on always carries it), and my build of KosmicKrisp, the engine's Vulkan driver, which
goes in whenever the build carries it: the engine's own crashes the game on macOS 26. It changes
nothing you already have installed.

From 0.2 on, GW2 on Mac runs without Rosetta. 0.1.x ran CrossOver 26.3's Wine under Rosetta, and 0.1.x
installs update to 0.2, which keeps its own folders, named *GW2 on Mac arm64*, and moves 0.1.x's
install into them at its first start ([Moving from GW2 on Mac 0.1](#moving-from-gw2-on-mac-01),
ADR 0018).

Website: [gw2onmac.com](https://gw2onmac.com). Download: the
[latest release](https://github.com/jdrly/gw2-on-mac/releases/latest).

> **GW2 on Mac is an unofficial fan project.** ArenaNet and NCSOFT don't make, endorse or support
> it. ArenaNet doesn't support third-party tools or compatibility layers, so you use it at your
> own risk.
>
> **It doesn't host or change the game.** The game comes from ArenaNet's servers or from files
> you already have, and Steam for Mac from Valve. The app only provides the layer the game runs on,
> which is Wine plus Mullion for Direct3D 11 on Metal. CrossOver and Proton are the same kind of
> software. My interface addon is the exception. It is in the game folder for every player and
> points eight of the game's imports of kernel32 at its own code, so those calls stay in the translated code (`gw2om.sh set imports off`
> takes it out). *Larger interface* also lets it change the game's memory for a sharper interface
> at 4K. That part is off by default and asks before it goes on. *Game launcher size*, also off by
> default, has it patch one function of the launcher so the launcher shows larger with Retina on. The *arcdps* switch downloads deltaconnected's arcdps from
> deltaconnected.com. It is also off by default and asks first, and I don't host or change arcdps.
> The *ReShade* switch works the same way with crosire's ReShade from reshade.me.
>
> **I do all the support for GW2 on Mac.** I'm Pharaphobia on
> [Discord](https://discord.gg/AnV3fZWz2b), or you can open a
> [GitHub issue](https://github.com/jdrly/gw2-on-mac/issues). Please don't send logs or bug reports
> about GW2 on Mac to ArenaNet's support.
>
> Guild Wars 2 is a trademark of NCSOFT Corporation. Steam is a trademark of Valve Corporation.
> Mac is a trademark of Apple Inc.

The README has three parts. [For players](#for-players) covers installing, playing and getting
help. [How it works](#how-it-works) explains the engine, Play and updates. [Development](#development)
is for building, testing and releasing the app.

# For players

## What you need

- A Mac with Apple silicon and macOS 27.0 or later. On macOS 26.5 to 26.x,
  use [GW2 on Mac 0.2.4](https://github.com/jdrly/gw2-on-mac/releases/tag/v0.2.4).
  On macOS 26.0 to 26.4, use [GW2 on Mac 0.1.4](https://github.com/jdrly/gw2-on-mac/releases/tag/v0.1.4).
  If you open 0.3.0 on macOS 26, it offers the matching download and leaves your installation alone.
- No Rosetta. Wine, its Mac driver and Mullion run as arm64 code, and FEX runs the game's x86_64 code
  inside Wine.
- About 75 GB of free space for the game, plus about 3 GB for the engine. The install
  refuses to start under 3 GB and warns under 75 GB.
- Guild Wars 2 on Steam, with Steam for Mac installed in the Applications folder and signed in, or an
  ArenaNet account.

The app comes as a signed and notarized DMG on the
[releases page](https://github.com/jdrly/gw2-on-mac/releases/latest). Drag it to Applications and
open it.

## Installing the game

The window opens on the launcher: a dark stage with one main button, and drawers for Settings,
Social, Legal info and Patch Notes. Offline, the last patch notes that loaded stay. *Install from*
offers three ways in, with this Mac's free space under them. If you open the app from its disk image
or a temporary folder, it only asks you to move it to Applications first.

**Steam.** The app plays with Steam for Mac, the one in your Applications folder. Open it and sign
in first. The app checks that Steam runs, that you're signed in and that your account has Guild Wars
2, and says what's missing if something is. Then it downloads the engine, creates the bottle and
gets the game from ArenaNet's own servers, which have the same files as Steam. No Windows Steam goes
into the bottle, and your login stays in Steam for Mac ([ADR
0057](docs/adr/0057-native-macos-steam-direct-cutover.md)).

**ArenaNet.** *Download from ArenaNet* fetches ArenaNet's installer from its own address and downloads
the whole game with it, so the first Play starts a complete game. ArenaNet's own window may show while
it downloads, so leave it open. *Pause* keeps what is there, and so does quitting the app or losing
the connection. *Resume* goes on from it. If the installer can't be downloaded, nothing on your Mac
has changed yet, and the other ways in are still there.

You can also download `Gw2Setup-64.exe` from ArenaNet's site yourself and drop it into the window. Its
own installer then runs. It leaves no record of when it's done, so the app treats the game as
installed once `Gw2.dat` is larger than 1 GB and neither the installer nor `Gw2-64.exe` is running.
Either way, before it runs anything the app checks that the file is ArenaNet's, with a valid signature
over this exact file.

**My files.** If you already play in CrossOver, Whisky or an app wrapper, the
app can copy that game instead of downloading 75 GB again. It looks in these places:

- CrossOver's bottles in `~/Library/Application Support/CrossOver/Bottles`
- Whisky's bottles in `~/Library/Containers/com.isaacmarovitz.Whisky/Bottles` and
  `…/Data/Bottles`, named from each bottle's `Metadata.plist`
- app wrappers in `~/Applications` and `/Applications`, such as Sikarugir, Kegworks, Wineskin or
  Porting Kit
- Heroic's prefixes in `~/Games/Heroic/Prefixes`, and `~/.wine`
- GameHub's folders in `~/Library/Application Support` and `~/Library/Containers`, a few levels
  deep, because GameHub doesn't document where it keeps its bottles

Inside each bottle it checks Steam's library and ArenaNet's default folder. A folder counts when it
has `Gw2-64.exe` and a `Gw2.dat` larger than 1 GB. The list shows the source app, the path and the
size. The copy signs in through Steam if Steam's `appmanifest_1284210.acf` sits next to the game, and
with ArenaNet's launcher otherwise. If your copy is somewhere else, use *Choose folder…* or drop the folder on the list. A
game folder works, and so does a bottle or wrapper app with the game in it.

GW2 on Mac 0.1's game isn't listed, and *Choose folder…* refuses it and anything else in 0.1's
folders, by its own path or through a link: the first start moves it into this app by a rename
(see [Moving from GW2 on Mac 0.1](#moving-from-gw2-on-mac-01)), and after a Rollback *Move it
back* does. After *Start fresh*, install the game with your Steam or ArenaNet account. A folder
that is a link, sits behind one, or has any link in it is refused too: the copy would keep the
link, which can lead back to the original's files.

Whichever way it goes, the game ends up taking its space twice, so *Install* first asks. The question
names the folder and says "This may take up to N GB on this disk", with the disk's free space,
and copies only on a yes. That yes holds for that folder at that size: if the folder changed since
the window measured it, even during the install's first steps, the install refuses and you choose
it again. On the same disk the app clones the files with APFS, which grows apart from the original
at the game's first patch, and macOS copies outright where it can't clone. From another disk it
copies them. Either way it first checks there's room for the whole size plus 1 GB, and it only
reads your original. My own addon files are left behind. So is
arcdps, as `d3d11.dll` or `dxgi.dll`, because addons aren't cleared for this engine yet, and any
other program's `d3d11.dll`, and a ReShade and the `ReShade.ini` next to `Gw2-64.exe`: turn ReShade
on in Settings instead. The summary says what stayed behind. Any other addon, such as an
`addons` folder, comes along as it is, and the summary names it. The other app's shader caches stay behind too:
they live in the other app's cache folder, never in the game's. *Bring game settings* is on by default and brings `GFXSettings.Gw2-64.exe.xml`
and `Local.dat`, which holds your options and remembered login. If the new bottle already had
those files, the old ones move to a `GW2 on Mac backup <date>` folder next to them. The import
refuses to run while Guild Wars 2 runs anywhere on the Mac, since its files could change during the
copy. If a game update is missing from the copied files, the game's launcher downloads it at the
first Play.

If the first install fails or you cancel it, it removes the engine, the bottle, the settings,
Mullion's options, the game's rules and the install state it created, and any game files it copied.
Other files it made on the way can stay, such as cached downloads and logs. Once the app is
downloading the game, everything stays instead, for *Resume*. You can quit the app while an
installer you dropped downloads the game. The window picks the download up again when you open it,
and *Stop waiting* stops following it but keeps the engine and the bottle.

## Moving from GW2 on Mac 0.1

When the app finds GW2 on Mac 0.1's install and has no install of its own, it moves that install
at its first start, by itself. The window shows the move's steps in place of the install choices.
The game itself moves: 0.1's Steam folder, or on ArenaNet's route its game folder, is renamed into
this app's bottle. A rename on the same disk is instant and takes no space, so the update never needs
room for a second copy of the game, not even for a moment. Of 0.1's folders it renames that one
folder and writes nothing else. 0.1 keeps its engine, its bottle without the game, its settings and
its ReShade folder.

- The move makes a new bottle with this engine. Its Windows user is `crossover`, as in 0.1's
  bottle: CrossOver's Wine names every user so, and Mach9's Wine takes the name from `USER`, which
  the app passes. With the same name the profile stays `C:\users\crossover`, and Wine's
  `CryptProtectData` derives the same key, so what a program protected in 0.1's bottle can be read
  in the new one. Every new bottle of this app gets that name. A bottle an earlier build made
  keeps the name it has.
- On Steam's route it renames 0.1's whole Steam folder into place, with the library and the game in
  it. The Windows Steam in there comes along and never starts again: the game signs in through Steam
  for Mac. On ArenaNet's route it renames the game's folder.
- The game's settings folder, `AppData\Roaming\Guild Wars 2`, is cloned whole, so 0.1 keeps its
  copy.
- The addons come as they were in the game folder: arcdps as `d3d11.dll`, or at ReShade's chain
  path, with its settings; ReShade's `d3d11.dll`, `ReShade.ini` and compiler. Before the rename the
  app keeps a copy of these few files as 0.1 had them in `0.1-addons`, for a failed move and for
  *Go back*. The ReShade folder with your presets and shaders is cloned into this app's folder,
  with the record of the compiler 0.1 placed. Both `ReShade.ini` files then name this app's folders instead of 0.1's: `BasePath`,
  the compiled effects' cache and any path you set by hand. The interface addon's files are
  written again from your settings, and the finishing touches put the addons in order, as at every
  Play.
- Your settings come over as the *From 0.1* column under [Settings](#settings) says.

A rename and a clone keep a link as a link, so every link in what the move brings must lead to a
file inside this app's folder. A link to a folder, into 0.1's folders or to a folder elsewhere that
0.1 uses too, such as a ReShade folder on an external drive, stops the move before anything writes
through it, and the folder is renamed back. *Start fresh* then installs anew.

The move never copies the game. If 0.1's Steam or game folder is on another disk than this app's
folder, or a link sits anywhere on the way to it or to this app's folder, as with a bottle you
linked to an external drive, the move refuses before it writes anything and says why. 0.1's shader caches and ReShade's compiled effects
don't come along. The game builds them again while you play.

The move waits while anything of 0.1 runs: its Steam, the game, ArenaNet's installer or 0.1's Wine.
The window says what it waits for, and the move starts once that has quit. A move that 0.1
interrupts, that fails or that you cancel puts back the addon files 0.1 had, renames the folder
back, then removes everything it created, and the app is not installed again. Once the move has
written its record it is done, and a cancel after that keeps it. *Try again* runs it once more, and
so does the next start of the app. From its first write the move keeps `move-undo`: the folder's
two places and its inode, and what the move makes. If the app is killed mid-move, the next start
finds the folder by its inode at either place and, unless the record says the move was done,
renames it back before anything else runs. It waits while Wine or the killed run's rename still
runs. Nothing the app removes, there or anywhere else, may hold a game: every recursive removal goes
through one function, which leaves a folder with a `Gw2.dat` or `Gw2-64.exe` in it, one with another
volume mounted inside, or one it can't look through, and logs why. Only an install that never came
from a move may remove its own game: at Uninstall, when its own install fails, and an import's own
clone that failed before the copy takes its place. The rename itself is the kernel's `rename`,
through macOS's `perl`, which fails rather than copy to another volume or move into a folder that is there, as `mv` would. The whole move
holds the install lock, and from the rename's checks to the record the session's lock too, so no
Play starts in between.

On Steam's route, Play then needs Steam for Mac, open and signed in to the account that has the game.

*Start fresh* in Settings › Help installs anew instead. While the move waits or after it
failed, it stops the move. After a move it first gives the game back to 0.1, as *Go back* does,
then removes the moved install as Uninstall does, and never another install. If the move's record
is missing, so it can't give the game back, it changes nothing. Either
way the move no longer starts by itself, and *My files* doesn't take 0.1's game. The app keeps that in `moved-from-0.1` in its folder (`moved` or `skipped`), which
Uninstall leaves, so uninstalling a moved install doesn't move 0.1's again.

The app moves an install when 0.1's folder has its manifest, a bottle and a complete game where
0.1's state says: in Steam's own library, or in the folder ArenaNet's route used. A game in
another Steam library isn't moved, and *My files* doesn't take it from 0.1's
folder either.

## Going back to 0.1.x

The game lives in this app's bottle after the move, so 0.1.x has none until it gets it back.
*Go back to 0.1.4* in Settings › Help does that. It refuses while the game or Steam
runs. It renames the Steam or game folder back to where 0.1.x had it, again with no copy, and puts
back the addon files 0.1.x had in the game folder: its `version.dll`, its `ReShade.ini` naming its
own ReShade folder, arcdps where it had it. Then the app offers 0.1.4's DMG, which the browser
downloads from the release. Quit this app, open the DMG and drag its GW2 on Mac to Applications over
this one. 0.1.4 finds its engine, bottle, settings and ReShade folder as they were on the day of the
move, with the game as 0.2 left it. The version and the link come from one line in `gw2om.sh`
(`LAST_01`), the last 0.1.x release.

This app keeps its engine and bottle without the game. Its main window says the game is in 0.1's
folder, and *Move it back* renames it back in, as the move did. If you update from 0.1.4 to
this version again, that is the button to press.

- What you changed in the game's settings on 0.2 stays on 0.2: graphics settings, key binds, new
  ReShade presets. The game folder goes back as it is, so arcdps's settings in `addons\arcdps` go
  with it. Your characters and everything else on ArenaNet's servers are the same on both. The
  app's own preferences, such as *Quit GW2 on Mac after launch*, are shared by both, since both
  are the same app to macOS.
- The game goes back with every patch 0.2 got, so 0.1.x has nothing to download.
- On Steam's route, 0.1.x's Windows Steam comes back with the game's folder, as the move found it. It
  may ask you to sign in again.
- 0.1.4's automatic update checks offer 0.2.0 again. *Skip This Version* ends that. *Check for
  Updates…* still shows it.
- 0.2's folders, *GW2 on Mac arm64*, stay, without the game. Delete them by hand with the commands
  under [Uninstall](#uninstall) if you don't come back.

Uninstall in this app removes the bottle with the game in it, except after a move: the game there is
the only copy, so Uninstall refuses until *Go back* has given it back.

0.1.x's folders are `GW2 on Mac` in `~/Library/Application Support`, `~/Library/Caches` and
`~/Library/Logs`, without "arm64". They stay until you delete them, and then the way back is gone:

```sh
rm -rf ~/Library/"Application Support/GW2 on Mac" ~/Library/Caches/"GW2 on Mac" ~/Library/Logs/"GW2 on Mac"
```

After a move the game isn't in them, so deleting them frees 0.1.x's engine, its bottle's own files
and its caches.

## Playing

Once the game is installed, the window shows *Play*. *Repair* and *Uninstall…* are in Settings › Help.

With a Steam account, sign in to Steam for Mac once before you press Play. If Steam isn't running,
Play starts it hidden in the background and waits up to 45 seconds for it. Play asks Steam whether
you're signed in and whether the account has Guild Wars 2, and says what's missing if something is.
It never starts a Steam that isn't as Valve signed it or hasn't finished setting itself up. Then it
starts the game, which signs in through Steam. With an ArenaNet account, or with `-provider Portal`
in *Launch options*, Play leaves Steam alone and the game's launcher asks for your login.

While the game starts, the window says *Starting*. Once the game is up, it says *Running*, with how
long you've played and a *Show Game* button. If you open the app while the game starts or runs, it
picks the session up. If a start fails, the window keeps the reason until the next one. The app never
quits Steam for Mac.

To buy gems with your Steam account, the game needs Steam's overlay. *Buy gems…* in Settings › Game or in
the *Game* menu starts the game with it for that one session, as `gw2om.sh play --buy-gems` does.
It is there while Play is ready and the game isn't running.

Some details:

- Return presses Play while the window says *Ready* and nothing is open over it.
- *Show Game* brings the running game to the front. It never starts one.
- Quitting while the app is at work asks first. What can be stopped has *Cancel & Quit*, which puts
  things back, or keeps a download for later, and then quits. The game runs on without the app.
- Settings take effect the next time the game starts.

**Repair** puts the engine and the bottle's settings back in place. It unpacks the engine
again when its files aren't the expected ones. It keeps the game and your settings. Use it when the
window says so.

## Settings

Open Settings with ⌘, or from the window's top bar. It is a drawer with five tabs: Game, Display,
Addons, Help and Launcher. A row is a name and one control. Under some is a line about what it does,
and any row says there why it can't change now or why its last change failed. The defaults are the
mix I play with. The settings with a key in the table also exist as `gw2om.sh set <key> <value>` for
scripting.

On this line some settings need pieces of mine that come in later steps. Settings dims them and
says why under each, `gw2om.sh set` refuses them with the same reason, and `settings.conf` keeps
their values, which do nothing here. `gw2om.sh settings` prints `<key>_state=ok` or
`<key>_state=off:<reason>` for every key.

A switch of my `ntdll.so` or my `winemac.so` is also greyed when the file in this app doesn't
have it, which the file's `VERSION` says with a line `switches: <variable> …`. A `VERSION` without
that line greys nothing.

`settings.conf` has a line `settings_version=`. Install and Repair write every key with its value,
so the file holds the defaults it was written with. When a default changes for the files that
exist, `SETTINGS_RESETS` in `gw2om.sh` names the key and a new version, and a file older than
that reads the key as its new default until the next write keeps it. Version 1 resets
`fastlocks` to `off`. Before it, the arm64 line wrote `on` into every file while its row was
greyed, so no file held a choice of mine. Version 2 resets `wine` and `macdrv` to
`mine`, because their rows left Settings with it, and a bottle on the engine's own
files would have had no row to show it. Version 3 resets `fastlocks` to its new default, `on`
([ADR 0027](docs/adr/0027-faster-locks-is-on-by-default.md)). 0.2.0 and 0.2.1 wrote `off` into every
file, so an `off` chosen there reads `on` too, once. An `off` set after that stays. Version 4
resets `fex` to `mine`, as releases start on my FEX from 0.2.2: until then every file said
`engine`, the default then. A key `settings.conf` still has but the app no longer
knows, such as `coolworkers` or `gamemode` (whose row left in #269), is read by nothing and gone
at the next write.

A development build starts with every switch on, since I debug from everything on backwards. Once,
by a line `dev_version=` in `settings.conf` (`DEV_ROWS` in `gw2om.sh`, read the way
`SETTINGS_RESETS` is), it turns on *Job wakes*, *Event pool*, *Faster locks*,
*Sharpen Subsample mode* and *Direct mouse input*. Row 1 had `fex=mine` too until
`mine` became the default, so a release now keeps a `fex=engine` I set in a development build. Version 2 turns on *Debug logging*, also over a `settings.conf` that
says off; a release from before that row, such as 0.2.0, keeps it on. A row I turn off afterwards
stays off. The switches without a row are in
`dev-switches.conf` ([The game's environment](#the-games-environment)), which a release never reads.
A dev build and the release share the folders, so a release that finds the `dev_version=` line
reads those rows at their defaults, and its next write drops the line. A dev build after it turns them on
again.

Four keys have no row. `wine` and `macdrv` pick my `ntdll.so` and my `winemac.so` (`mine`, the
default) or the engine's own (`engine`), and `fex` picks my FEX
(`mine`, the default) or the engine's own (`engine`). They are for my comparisons from Terminal,
with `gw2om.sh set`. The fourth, `imports` (on by default), is for a player with a problem:
`gw2om.sh set imports off` takes out the interface addon's import bodies ([Larger
interface](#larger-interface)). The rows that need one of my files are greyed while the engine's own
is chosen. `gw2om.sh status` names the files in place.

| Tab | Setting | Key | Default | From 0.1 | What it does |
|---|---|---|---|---|---|
| Game | Sign-in method | `account` | as installed | new | how Play signs in: *Steam* through Steam for Mac, *ArenaNet* with the launcher's own login |
| | Launch options | `launchopts` | none | kept | arguments for `Gw2-64.exe`, using letters, digits and `-_.:=,/+` |
| | Direct mouse input | `rawmouse` | on | kept | on, the game's raw input is the mouse's own counts from GameController; off, it is the pointer's movement, see below |
| | Camera speed | `mousespeed` | 1× | kept | a factor on the mouse's own counts, from 0.5× to 3×, which my `winemac.so` applies before the game gets them (`WINE_MACDRV_MOUSE_SCALE`). The game's own camera settings apply on top. Greyed while *Direct mouse input* is off, while the engine's own `winemac.so` is chosen, or while my file in this app doesn't have the switch |
| Display | Retina resolution | `retina` | on | kept | draws at your display's full resolution, at some cost in frame rate |
| | Frame limit | `fpscap` | off | kept, a 40 becomes 45 | caps the frame rate at 30, 45, 60, 90 or 120 (`d3d11.preferredMaxFrameRate` in `mullion.conf`) |
| | Sharpen Subsample mode | `metalfx` | off | kept | MetalFX upscales the 3D scene and the interface stays sharp. It works only with the game's Render Sampling set to Subsample, and does nothing at Native. |
| | Fullscreen in its own Space | `nativefs` | off | kept | in fullscreen the game gets its own Space, like native Mac games: Cmd-Tab and swipes slide to it and back. While another app is in front the game isn't drawn, so a recording or stream of it from the same Mac freezes. `NativeFullscreen=y` for `Gw2-64.exe` in the bottle's registry, which my `winemac.so` reads (`n` while off), with `MonitorBelowHousing` the same for the whole bottle, so that on a MacBook with a camera housing the game's monitor starts below it, as the Space does ([ADR 0042](docs/adr/0042-native-fullscreen-starts-the-monitor-below-the-camera-housing.md)), and my driver's `nativefs` channel for `Gw2-64.exe` in the game's `WINEDEBUG`, with or without *Debug logging*: its `NATIVEFS:` lines in `wine.log`, which the session report sums up. Changes only while the game and Steam are closed. The engine's own `winemac.so` ignores the option ([ADR 0032](docs/adr/0032-native-fullscreen-is-off-by-default.md)) |
| | Game launcher size | `launcher` | off | new | Off, 1.5×, 1.75× or 2×: the addon makes the launcher's own DPI function return that scale, at most what fits the screen, so the launcher shows larger and sharp with Retina on. Greyed while *Retina resolution* is off, see [Larger interface](#larger-interface) |
| | Larger interface | `uiscale` | off | kept | my interface addon, see below |
| | Interface size | `uiscale_size` | 1.75 | kept | the addon's scale: 1.5, 1.75, 1.8 or 2.0 |
| | Cronos for small text | `uiscale_sans` | on | kept | chat, the tracker and labels have no larger font, so the addon draws them in Cronos at the larger size |
| | Scale story dialogue | `uiscale_cinema` | off | kept | story cinematics size their dialogue apart from the interface. This draws it at the same size, with a small code patch |
| | CPUs the game sees | `ncpu` | 8 | kept | from 2 up to your Mac's logical CPUs, or all. The game starts one job worker per CPU, minus one |
| | Job wakes | `jobwakes` | on | new | a job the game hands out wakes one sleeping worker, and none when no worker sleeps (`WINE_HEAT_WAKE=one,skip`). Greyed while the engine's own `ntdll.so` is chosen |
| | Event pool | `eventpool` | on | new | closed events are kept and handed out again, without a request to the Wine server (`WINE_HEAT_EVPOOL=1`). Greyed while the engine's own `ntdll.so` is chosen |
| | Faster locks | `fastlocks` | on | reset to on | short spins before the game thread sleeps on a busy lock, a job group or an event (`WINE_HEAT_SPIN=lock=20:game,event=30:game`). On since every session of mine from dev.13 on showed more lock-spin hits than misses on the game thread (#105, [ADR 0027](docs/adr/0027-faster-locks-is-on-by-default.md)). Greyed while the engine's own `ntdll.so` is chosen |
| Addons | arcdps | `arcdps` | off | as it was | downloads or removes arcdps, see below |
| | ReShade | `reshade` | off | kept | downloads or removes ReShade, see below |
| Help | Check automatically | `updates` | on | kept | Sparkle checks for new versions. Off in development builds, which have no update feed |
| | Performance overlay | `hud` | off | kept | Apple's overlay with frame rate and frame times, over the game only and not over its launcher's web pages |
| | Debug logging | `debug` | off | kept | Mullion's log at `debug` and Wine's errors, for a bug report, at some cost in performance. With my `winemac.so`, also its `macsurface` lines for `Gw2-64.exe`. FEX's messages too, and with my `ntdll.so` and a FEX of mine that names the slot fix, FEX's counters. On in development builds |
| Launcher | Launcher Animations | | on | new | the window's waveform, pulse and transitions. Reduce Motion in macOS turns them off too |
| | Quit GW2 on Mac after launch | | off | kept | the app quits once Play has started the game |

Help also has *Repair Guild Wars 2*, *Clear shader cache*, *Reinstall engine*, *Uninstall Guild Wars
2*, *Collect logs*, *Check for updates*, and after a move from 0.1 *Go back to 0.1.4* and *Start
fresh*. Addons has *ReShade folder* and *Presets and shaders*. Launcher has *App Icon*, the Dock's
icon while the app runs. Finder always shows the app's own.

A key or a value in `settings.conf` that this version doesn't know, as another version may leave, is
ignored: the row shows its default, and Play, Repair, *Clear shader cache* and Uninstall work as usual.

*From 0.1* is what a move from GW2 on Mac 0.1 does with each setting (`SETTINGS_FROM_01` in
`gw2om.sh`). 0.1's `settings.conf` has no version line and writes every key, so a value there is
what 0.1 ran with, chosen or not. A kept key means the same here and keeps 0.1's value. A key 0.1's
file lacks, from a release older than the key, reads as 0.1's default: *Scale story dialogue* was on
there and is off here. A value this version doesn't take, such as a CPU count above this Mac's,
reads as this version's default. *Faster locks* starts at this version's default, on. On 0.1 it was
a spin in CrossOver's msync, here it is another port with its own default. 0.1's *Game Mode* has no row here, since the
engine's loader is a Game Mode app, and 0.1's *Cooler job workers* has none on this line
([ADR 0006](docs/adr/0006-0.2-has-no-cooler-job-workers.md)), so both are dropped. *Camera speed* keeps its value, though here it scales the mouse's own
counts and on 0.1 the pointer's speed, so the camera may turn at another speed. Settings that are
new on this line start at their defaults. The move's summary names the ones that changed from
what 0.1 ran with.

### Direct mouse input

On this engine the switch is Mach9's. Its Mac driver reads the mouse from GameController and gives
the game's raw input the mouse's own counts, summed until the game next reads its input, without the
pointer's acceleration and without the Retina factor. The engine does that for every program by a
built-in rule, so with the setting on the game's rule says nothing about the mouse. With it off the
rule gets `gcmouse=false`, and the game's raw input is the pointer's movement, as Wine does it. The
pointer keeps moving under the hidden cursor either way, and the game moves it back. The rule is
written at each game start, and the session report names which mouse the game had. *Camera speed*
multiplies those counts in my `winemac.so`, with 0.1.x's values. On 0.1.x it was a factor on the
pointer's speed, so the same value can turn the camera at another speed here.

### Larger interface

The game's largest Interface Size is still small on a 4K display. This addon makes the "Larger"
size larger, from the game's own sharp fonts, and draws small text in Cronos. It is my own code,
in [`addon/ui-scale`](addon/ui-scale), and goes into the game folder as `version.dll` with
`gw2-ui-scale.ini`. It is off by default and asks first, because it changes the game's memory
and patches one piece of its code for the cinematic dialogue. ArenaNet doesn't support that, and a
game update may break it.

The addon has one more setting with no switch in Settings. Wine gives the game's critical sections,
its usual lock, no spin, so a thread that finds one taken goes to sleep at once. `csspin=5` in the
game folder's `gw2-ui-scale.ini` makes them spin for 5 microseconds first. It's off (`csspin=0`) by
default and works only while *Larger interface* is on. Change it with the game closed. Repair, or a
change to the interface settings, writes the file again with `csspin=0`.

It can also take eight small kernel32 functions off FEX's way out (#404, [ADR
0029](docs/adr/0029-the-addon-writes-eight-of-the-games-import-slots.md)). On 0.2 every call from the
game into a Windows DLL leaves FEX's translated code and comes back, about 16 ns a call, and at the
busy spot the game thread makes 33,000 calls a frame to the thread id, a TLS slot, the critical
sections and the SLists, each a few native instructions. `imports=1` points the game's imports of
those eight at x86 bodies in the addon (`imports.S`), which do to the same memory what Wine's
functions do and hand Wine the waits and wakes. `imports=count` also counts each function's calls,
for all threads and for the game thread, and logs them every 5 s in `gw2-ui-scale.log`. Only the
game's own import table changes, and only slots that point into kernel32 or ntdll. The SList pop
has the fault guard Wine's has: a vectored handler that knows the one load that can fault and
starts the pop again.

Since 0.2.2 the import bodies are on for every player, with or without *Larger interface* (#415,
[ADR 0030](docs/adr/0030-0.2.2-is-the-build-i-played-on-dev.8.md)). With *Larger interface* off the
addon is in the game folder all the same, with `enabled=0` and `imports=1` in its ini. At
`enabled=0` the eight import slots and the launcher's function (*Game launcher size*, below) are the
only memory of the game it writes: no spin count, no font table, no cinema patch. It still writes
`gw2-ui-scale.log`, adds the SList pop's fault guard with the bodies, and starts the counting thread
for `imports=count`. The game's rule also has `GW2_UI_SCALE_IMPORTS=1` (and since 0.2.3
`GW2_UI_SCALE_BARGE_CS=1` and `GW2_UI_SCALE_FAST_QPC=1`, [ADR
0039](docs/adr/0039-0.2.3-is-the-build-i-played-on-dev.8.md)) while the addon in the game folder
names each switch. `gw2om.sh set imports off`, a key with no row in Settings, takes the bodies out:
with *Larger interface* off the addon leaves the game folder, and with it on the ini says
`imports=0`. The app puts the addon in with *Larger interface* off only when its `version.dll` has
the import bodies alone at `enabled=0`, which it says with the string `gw2-on-mac ui-scale
imports-only`. Install, Repair and the first Play after an update of the app put it in, so an update
from 0.2.1 brings it at the next Play that finds no Wine of the bottle running. Every Play looks for
it while the settings need it: if it is gone, or is an earlier build of mine, that Play puts it back.
Another program's `version.dll` stays as it is.

*Game launcher size* (Settings › Display, Off by default, #446, [ADR
0035](docs/adr/0035-the-addon-sets-the-launchers-scale.md)) is the addon's `launcher=`. With Retina
on, Wine draws the launcher's 1120×976 window at 560×488 points, half its Windows size. GW2's own
launcher function returns the display's DPI / 96, and the launcher sizes its window, its page and
its mouse mapping from that one number, but only while the game's *DPI Scaling* option is on, which
also blurs the game's interface above 96 DPI. At 1.5×, 1.75× or 2× the addon replaces that
function's first 12 bytes with a jump to its own, which returns the scale. The bottle stays at 96
DPI and *DPI Scaling* stays as you set it, so the game's interface and the in-game
browser don't change. At its first call the addon caps the scale to 95% of the screen's work area
(2× fits a 4K display, a 13" MacBook Air gets about 1.8×) and logs `launcher: scale` in
`gw2-ui-scale.log`. It checks the function before it writes, and after a game update that changed
it, it leaves the launcher alone and says why in that log. The row is greyed while *Retina resolution* is off:
the launcher already shows at its Windows size then, and the ini says `launcher=0`. It is also
greyed in a build whose addon predates `launcher=` (`release.sh` refuses such an addon from 0.2.3
on). With *Larger interface* and `imports` both off, the addon is in the game folder for this alone,
at `enabled=0`, and changing the row or *Retina resolution* writes the game's rule again.

### arcdps

Settings › Addons has an *arcdps* switch, off by default. arcdps is deltaconnected's
third-party addon, and it reads the game's memory. ArenaNet, NCSOFT and I don't support it, so the
switch asks first, and you use it at your own risk.

- On downloads `d3d11.dll` and its `.md5sum` from deltaconnected.com, checks the file against that
  checksum and checks that it is arcdps. Then it goes next to `Gw2-64.exe` as `d3d11.dll`, or to
  `addons\arcdps\chain\d3d11.dll` while ReShade is on. From then on arcdps updates itself.
- Off removes arcdps from the game folder and keeps its settings in `addons/arcdps` for next time.
- An arcdps you put there yourself, or that came with your game files, shows as on.
- Another addon in the same place, such as the Nexus loader, is left alone, and the switch says
  which file it found.
- The switch only works while the game is closed.

Other addons that load as `d3d11.dll` or `dxgi.dll` next to `Gw2-64.exe` work too. The game loads
them first, and they pass its drawing on to Mullion. [How addons load](#how-addons-load) has the
details.

### ReShade

Settings › Addons has a *ReShade* switch under arcdps, off by default. ReShade is crosire's
post-processing program. It draws effects such as sharpening, colour correction or anti-aliasing
over the finished picture, and it has its own menu in the game. It isn't made or supported by
ArenaNet, NCSOFT or me, so the switch asks first, and you use it at your own risk.

ArenaNet's [third-party programs policy](https://help.guildwars2.com/hc/en-us/articles/360013625034-Policy-Third-Party-Programs)
says: "We do not permit the use of any program that gives one player an unintended, unnatural, or
unfair advantage over another player." It also says that "some utilities help players without
affecting others", that "in general, we will not take action on an account for the use of such a
utility program or modification", that this "is subject to ArenaNet's discretion", and "You use any
third-party program at your own risk." It ends with "ArenaNet does not review, approve, or endorse
any third-party program." The policy doesn't name ReShade.

What the switch does:

- On downloads ReShade 6.8.0's installer from reshade.me and checks it against the size and
  sha256 I pinned. The installer never runs. The app takes `ReShade64.dll` out of it, checks that
  file's sha256 too, and puts it next to `Gw2-64.exe` as `d3d11.dll`.
- ReShade needs Microsoft's shader compiler, `d3dcompiler_47.dll`, because Wine's own can't
  compile its effects. If the game has one with its Chromium in `bin64/cef`, the app copies that one
  next to `Gw2-64.exe`. Otherwise it downloads Microsoft's copy from
  [mozilla/fxc2](https://github.com/mozilla/fxc2), pinned by sha256 as well. A `d3dcompiler_47.dll`
  that is already next to `Gw2-64.exe` stays as it is.
- If you haven't added shaders of your own yet, turning ReShade on for the first time also
  downloads two effect packs from GitHub at fixed commits, the ones ReShade's own installer picks by
  default: crosire's standard effects and CeeJayDK's SweetFX.
- The third file in the game folder is a two-line `ReShade.ini` that points ReShade at its own
  folder.
- Off removes ReShade's `d3d11.dll`, that `ReShade.ini`, and the compiler if the app put it there.
  ReShade's folder stays.
- Play and Install put a missing file back from the app's cache. Repair also downloads what the
  cache lacks.
- A ReShade that GW2 on Mac didn't put there is left alone, and so are another program's
  `d3d11.dll` or `dxgi.dll`, such as the Nexus loader, and a `ReShade.ini` of its own. The switch
  says which file it found.
- The switch only works while the game is closed.

**Your files.** ReShade's settings, log, presets, shaders and screenshots are in one folder outside
the bottle, `~/Library/Application Support/GW2 on Mac arm64/ReShade`. *ReShade folder* › *Open* in
Settings › Addons shows it in Finder.

| In the ReShade folder | What |
|---|---|
| `ReShade.ini` | ReShade's settings. The app writes it once, and from then on it is ReShade's and yours, except two keys under `[PROXY]` while arcdps is on too |
| `ReShade.log` | ReShade's log |
| `Presets/` | your presets. `ReShadePreset.ini` is the one ReShade starts with |
| `Shaders/`, `Textures/` | the effects and the images they read, a folder for each pack |
| `Screenshots/` | ReShade's screenshots |

ReShade's compiled effects go to `~/Library/Caches/GW2 on Mac arm64/reshade`, and *Clear shader
cache* empties that folder too. Turning ReShade off, Repair and Uninstall all leave the ReShade
folder where it is.

**The menu.** ReShade's menu key is Home. A MacBook has no Home key, and fn + Left Arrow sends it.
To use another key, change *Overlay key* in the menu's Settings tab, or, with the
game closed, `KeyOverlay` under `[INPUT]` in the ReShade folder's `ReShade.ini`. Its four numbers
are the key's Windows key code and then Ctrl, Shift and Alt, each 0 or 1. `KeyOverlay=36,0,0,0` is
Home, and `KeyOverlay=50,0,1,0` is Shift + 2.

**What doesn't work.** reshade.me has two builds of ReShade, and the app uses the signed one. When
that build sees high network activity, it turns its add-ons off, and the depth buffer comes from
one of them. Effects that read depth, such as ambient occlusion (MXAO) and depth of field, then get
no depth buffer, and ReShade's menu says "High network activity discovered. All add-ons are
disabled to prevent exploitation." Guild Wars 2 is an online game, and I haven't checked yet how
often that happens in it. The app doesn't offer the other build. Its installer opens with "This
build of ReShade is intended for singleplayer games only and may cause bans in multiplayer games."

**Presets and shaders.** Drop a preset (`.ini`), a zip or a folder on the window while Settings is
open, or pick them with *Presets and shaders* › *Add…* in Settings › Addons. That works with ReShade on or off, and while
the game runs. The files go into the ReShade folder, never into the game folder:

- A preset is an `.ini` with a `Techniques` line, which every ReShade preset has. It goes to
  `Presets`. A dropped `.ini` without one is refused, and one inside a zip or folder stays out.
- From a zip or a folder, the contents of every `Shaders` and `Textures` folder in it, at any
  depth, go to `Shaders/<name>` and `Textures/<name>`, named after the zip or folder. Loose `.fx`
  and `.fxh` files go to `Shaders/<name>`, loose images to `Textures/<name>`, presets to `Presets`.
- Nothing else comes in, so no `.dll`, `.addon64` or `.exe`. A link inside a dropped folder is left
  out. A zip with a link in it, or with a path that leads out of its folder, is refused, and so is a
  zip or folder that unpacks to more than 256 MB or has more than 10,000 files. A refusal adds
  nothing of that drop.
- A preset of the same name that is already in `Presets` stays, unless it came from a zip, folder or
  file of the same name before. The report says which ones stayed.

Afterwards a message says what went where, which effects the new presets use that aren't in
`Shaders`, and which of them look like effects that read the depth buffer (MXAO, depth of field,
RTGI, DisplayDepth), which get none while ReShade sees high network activity. When one preset
came in and the game is closed, the app asks whether ReShade should start with it. While the game
runs, pick it in ReShade's menu.

**arcdps and ReShade together.** Both switches can be on at once. Then ReShade is `d3d11.dll`, and
it loads arcdps itself from `addons\arcdps\chain\d3d11.dll` in the game folder. For that the app
sets two keys under `[PROXY]` in the ReShade folder's `ReShade.ini`, `EnableProxyLibrary=1` and
`ProxyLibrary` with that file's path, and changes nothing else in the file. Turning either addon
off turns `EnableProxyLibrary` off first, and turning ReShade off moves arcdps back to `d3d11.dll`.
Play checks before every start that the keys are on exactly while both files are there, and fixes
them if not. In `ReShade.log` the layout shows as "Registering hooks for
'C:\windows\system32\d3d11.dll' ... > Skipped." followed by "Installing export hooks for" arcdps's
file.

I haven't seen arcdps update itself in this layout yet. If its update replaces the game folder's
`d3d11.dll`, which is ReShade's, the next Play keeps the newer arcdps at the chain path and puts
ReShade back from the app's cache.

## Updates

The app updates itself with Sparkle. *Check for Updates…* is in the app menu, and with *Check
automatically* on it looks on its own. Releases come from this repository's GitHub releases.

Some updates bring new pieces for the engine, such as 0.1.1's Mac driver for raw mouse-look. Those
go in at your next Play, before Wine starts. You don't need Repair. If the app finds an engine file
it doesn't recognise, it leaves the file alone, and the window or Play asks for
Repair.

## Logs and help

**Collect Logs…** is in the menu and in Settings › Help. It puts a zip on your Desktop
with what I need for a bug report:

- my logs: `wine.log` and Mullion's `Gw2-64_d3d11.log`, each with the 4 sessions before, plus the
  newest heat logs, `session.env`, the settings and the state
- a session report
- the game's `ArenaNet.log` and `GFXSettings.Gw2-64.exe.xml`
- the logs of 0.2's Windows Steam (bootstrap, content, gameprocess and shader), if the bottle has one
- arcdps's `arcdps.log` and `arcdps_lastcrash.log`, and the crash dumps (`*.dmp`) of Steam's
  `dumps` folder, the game folder and the game's AppData folder, when they're from the last session
  or the last 24 hours. Dumps go in as they are, at most 10, 5 MB each and 10 MB together; one
  that's left out is named in `system-info.txt`
- the names, sizes and times of `d3d11.dll`, `dxgi.dll` and the files under `addons/arcdps` in
  the game folder
- from the ReShade folder, if there is one: `ReShade.log` (its last 5 MB), `ReShade.ini`, the
  current preset as `preset.ini` (only one inside the folder) and the names of the files under
  `Shaders`
- crash reports from the last 7 days, GPU errors from the last 2 hours, and `system-info.txt`
- while the game runs, `vmmap-<date>-<time>.txt`: how much memory the game uses and how full
  FEX's code buffers are, from macOS's `vmmap`. The game stands still while `vmmap` reads its
  memory, and the file's first line says for how long. Without a running game nothing of this
  happens.

`system-info.txt` and the session report also say whether ReShade and arcdps were in, ReShade's
version and file name, and the sha256 of the `d3dcompiler_47.dll` next to `Gw2-64.exe`.

On the way into the zip it removes account, persona and Mac names, Steam IDs, e-mail addresses,
home folders (also as Wine writes them, `Z:\Users\…`), tokens, GW2 API keys and the crash logs' machine, account
and address fields. `Local.dat`, Steam's
config and Steam's login and connection logs never go in. If a file still holds one of those after
redaction, the zip leaves it out and lists it in `left-out.txt`. arcdps's logs lose GW2 account
names (`Name.1234`) on the way in, but its crash log dumps the game's threads, modules and stack,
and a character name there can't be told from other text. A crash dump can't be redacted at all:
it goes in only when the leak check finds none of those names, no Steam ID and no user folder in
it, also in its UTF-16 text. Look through the zip before you post it anywhere public.

Send the zip with a short description to Pharaphobia on [Discord](https://discord.gg/AnV3fZWz2b),
or attach it to a [GitHub issue](https://github.com/jdrly/gw2-on-mac/issues). The *Discord*
button at the top of the window has the way to the server, and it's also the place for arcdps and
addon questions. Please don't send it
to ArenaNet's support.

## What it puts on your Mac

Everything the app creates is in these places. It adds no launch agents or login items, and puts
nothing in `/Applications` besides itself.

| Path | What | Uninstall |
|---|---|---|
| `~/Library/Application Support/GW2 on Mac arm64/engine/` | the Wine engine as it ships (`wine.app` with `Contents/SharedSupport/wine` and `bin/`, `lib/`, `share/` links into it), about 1 GB, with Mullion in `lib/wine/dxgi/dxmt`, my `ntdll.so` and `winemac.so` in `lib/wine/aarch64-unix`, my FEX's three files unless `fex` is `engine`, and in a release my loader as `wine.app`, the engine's own next to each | removed |
| `…/GW2 on Mac arm64/bottle/` | the game's Wine prefix, with the game's files and the game's settings. About 75 GB, or no extra space for a clone of files on the same disk or a game moved from 0.1 | removed, with the game |
| `…/GW2 on Mac arm64/settings.conf`, `state`, `install-manifest.json`, `mullion.conf`, `compatdb.rules`, `compatdb.local`, `dev-switches.conf`, `session`, `session.req`, `steamclient-was`, `reshade-compiler` | settings, install state, what was installed, Mullion's options, the game's compatdb rules and my own, a development build's switches, the current game session and its lock, the sha256 of the compiler the app put next to `Gw2-64.exe` | removed |
| `…/GW2 on Mac arm64/Guild Wars 2.app` | the game's name, bundle id and icon for macOS, and nothing that runs ([My loader](#my-loader)) | taken out of LaunchServices and removed |
| `…/GW2 on Mac arm64/callsites/` | the call-site list the app found in an installed game build it has no list for, `<sha256>.txt`, and how many sites it found, `<sha256>.found` | removed |
| `…/GW2 on Mac arm64/ReShade/` | ReShade's settings, log, presets, shaders, textures and screenshots | kept |
| `…/GW2 on Mac arm64/.session.lock` | the game session's lock (a `flock`), which Play, Repair, Reinstall the engine, the move and Rollback take | kept: a lock file is never removed while anyone may hold it |
| `…/GW2 on Mac arm64/moved-from-0.1` | `moved` once the move from GW2 on Mac 0.1 has run, with the renamed folder's two places, or `skipped` after *Start fresh*: either way the move doesn't start by itself again | kept |
| `…/GW2 on Mac arm64/0.1-addons/` | the addon files GW2 on Mac 0.1 had in the game folder on the day of the move, which *Go back* puts back | removed |
| `…/GW2 on Mac arm64/move-undo` | only while the move, *Go back* or *Move it back* runs: what it made and renamed, so a run that is killed is undone at the next start | not there |
| `…/GW2 on Mac arm64/metal-cache-moved` | `mine` once `cz.jandrly.gw2onmac.game/` is this app's, never 0.1.x's to rename aside, and `moved` once Metal's cache has moved into it | kept |
| `…/GW2 on Mac arm64/prewarm/` | the Wine prefix that prepares the game's shaders before a session, apart from the bottle, and the index of the archive's shaders (hashes and entry numbers) | removed |
| `~/Library/Caches/GW2 on Mac arm64/downloads/` | the engine archive, a copy of `Gw2Setup-64.exe`, and in `reshade/` the checked `ReShade64.dll` and fxc2's compiler | removed |
| `~/Library/Caches/GW2 on Mac arm64/mullion/` | Mullion's shader caches, a folder for each program it draws for: `Gw2-64.exe/`, `CefHost.exe/` and `steam/`. `Gw2-64.exe/.prewarm-stamp` is what the last whole preparation of shaders was made for | removed. *Clear shader cache* in Settings empties it too |
| `~/Library/Caches/GW2 on Mac arm64/dxmt/`, `~/Library/Caches/GW2 on Mac arm64/fork/` | the shader caches 0.2.x's two DXMTs left. Nothing reads them any more | removed, and by *Clear shader cache* too |
| `~/Library/Caches/GW2 on Mac arm64/reshade/` | ReShade's compiled effects | removed. *Clear shader cache* empties it too |
| `$(getconf DARWIN_USER_CACHE_DIR)cz.jandrly.gw2onmac.game/` | Metal's shader cache for every Wine process with my loader (`com.apple.metal`, `com.apple.metalfe`), renamed there from the engine's loader's `app.mach9.loader/` when my loader goes in. A folder of that name from 0.1.x's Game Mode is renamed aside to `cz.jandrly.gw2onmac.game.0.1` first. `app.mach9.loader/` stays, with Metal's old `com.apple.gpuarchiver` in it | kept, as Metal's caches always were |
| `~/Library/Logs/GW2 on Mac arm64/` | `install.log`, `wine.log`, Mullion's `Gw2-64_d3d11.log`, its GPU flight dumps (`<exe>.flight`) and profiles (`mullion-<pid>.diag`), `session.env`, the heat logs, and `.lock-claim`, `.launch-lock` and `.steam-lock` for the install, launch and Steam check locks | kept |
| `~/Library/Application Support/GW2 on Mac/`, `~/Library/Caches/GW2 on Mac/`, `~/Library/Logs/GW2 on Mac/` | GW2 on Mac 0.1.x's folders, not this app's. The move renames their Steam or game folder into this app's bottle and writes nothing else of them, and *Go back* renames it back. They are the way back ([Going back to 0.1.x](#going-back-to-01x)) | kept |

In the game folder, `version.dll` and `gw2-ui-scale.ini` exist while *Larger interface* is on, or
`imports` is on (the default) for the addon's import bodies alone, or *Game launcher size* isn't Off with
*Retina resolution* on,
arcdps's `d3d11.dll`, or `addons\arcdps\chain\d3d11.dll` next to ReShade, only while *arcdps* is
on, and ReShade's
`d3d11.dll`, `ReShade.ini` and the `d3dcompiler_47.dll` the app put there only while *ReShade* is
on. The app never touches another program's `version.dll`, `d3d11.dll`, `dxgi.dll`,
`d3dcompiler_47.dll` or `ReShade.ini` there, with one exception: *Go back* and a failed move put
back the files GW2 on Mac 0.1 had at those names, and remove the ones it didn't have. The app's own preferences, such as the chosen
route and the last Settings tab, live in the defaults domain `cz.jandrly.gw2onmac`, 0.1.x's. Other Wine
apps' bottles are only ever read. Of GW2 on Mac 0.1's folders the move renames the Steam or game
folder, and nothing else.

## Uninstall

*Uninstall…* in the window asks first and tells you the game's files go with the bottle. Close the
game before you run it. It removes everything in the table above except the logs, the
ReShade folder, the move's record and GW2 on Mac 0.1.x's folders, which it never touches. After a
move the game in the bottle is the only copy, so Uninstall refuses while a game is in the bottle,
until *Go back* has given it back to 0.1.x. Every removal the app makes works the same way: a folder
with a `Gw2.dat` or `Gw2-64.exe` in it stays, and the log says why, unless the install never came
from a move and you asked to uninstall it. To do it by hand, after a move only once *Go back* has
given the game back (check that `~/Library/Application Support/GW2 on Mac arm64/bottle` has no
`Gw2.dat` in it):

```sh
rm -rf ~/Library/"Application Support/GW2 on Mac arm64" ~/Library/Caches/"GW2 on Mac arm64"   # the ReShade folder too
rm -rf ~/Library/Logs/"GW2 on Mac arm64"      # the logs, if you want them gone too
```

Then move the app to the Bin. Steam for Mac stays as it is, and so does a Steam library that 0.2's
Windows Steam had outside the bottle.

## Known limits

- Mullion takes the place of the engine's Direct3D 11 files alone. The engine's `d3d12.dll` stays as
  it ships, and I haven't tested a D3D12 program with it. Guild Wars 2 and its CEF windows
  are D3D11.
- I've installed and played through the app since 2026-11-04, through 0.2's Windows Steam with my
  existing game files imported. Playing through Steam for Mac is new in 0.3: Steam has given my
  adapter a real login ticket and its overlay has drawn over Metal, but the login in the game, the
  Trading Post and a gem purchase haven't been tried yet. The download from ArenaNet and a dropped
  installer haven't had a real install either, so the end of a `-image` download and the installer's
  1 GB rule are still unchecked against a real download.
- Raw mouse-look comes from SWTOR on Mac, where people have used it for a long time. In Guild
  Wars 2 this Mac driver build has had one in-game test so far, on 2026-11-08.
- I've played with arcdps on this engine, and it works. I haven't tested the Nexus loader.
- ReShade came over from 0.1.4. I've played on this engine with ReShade and arcdps on together
  (0.2.0-rc.3, 2026-11-19). Its `ReShade64.dll` is an x86_64 DLL, so it runs through FEX like the
  game. The sandbox tests the app's side with stand-in files: the switch, the ReShade folder, the
  import, arcdps's renaming and Collect Logs. The pins are the sha256 of the files reshade.me and
  mozilla/fxc2 served when I checked them.
- There are no keyboard settings. SWTOR on Mac's game keys by keyboard position are in the Mac driver,
  but nothing turns them on. On QWERTZ layouts they swap Z and Y, and I haven't checked how Guild
  Wars 2 names keys in its bindings.
- Mullion's caches live in the app's own cache folder, so they aren't shared with a DXMT setup
  of the game on the same Mac. Caches an older build left in
  `$(getconf DARWIN_USER_CACHE_DIR)dxmt/Gw2-64.exe/` stay where they are, since another setup may
  use them. Your first sessions build the app's cache from scratch.
- For *My files*, GameHub's location is a guess. *Choose folder…* always works.

# How it works

## The pieces

```mermaid
flowchart LR
    app["GW2 on Mac.app<br/>SwiftUI window"] -->|"runs"| sh["gw2om.sh<br/>install, play, settings"]
    sh -->|"downloads, checks"| engine["Wine engine<br/>Mach9 0.8.1, Wine 12.0-rc2, FEX"]
    sh -->|"creates"| bottle["Bottle<br/>the game"]
    engine -->|"runs"| game["Gw2-64.exe"]
    bottle --- game
    game -->|"gw2steamclient"| steam["Steam for Mac"]
    game -->|"Direct3D 11"| mullion["Mullion"]
    mullion -->|"winemetal"| metal["Metal"]
```

The app is a SwiftUI window around one bash script, `gw2om.sh`, which runs under macOS's own
bash 3.2. The window calls it for everything: `status`, `install`, `play`, `settings`, `set`,
`repair`, `uninstall` and a few more, listed at the top of [`src/gw2om.sh`](src/gw2om.sh). The
script reports back in lines that start with `@`, such as `@phase`, `@progress` and `@error`.

The Wine engine is not in the app. It is athei's
[Mach9 0.8.1](https://github.com/athei/mach9/releases/tag/v0.8.1), the release asset
`wine-v0.8.1-macos-arm64.tar.xz`, built from Wine `athei/wine@ba2c1c0c41e`, which is wine-12.0-rc2-99,
FEX `a51beb137fe`, DXMT `athei/dxmt@1308b66e930` and the other components its release page lists. The script
downloads it at install time, pinned by size and sha256. The download resumes, retries and has a
second address through GitHub's API. `status`, the manifest and Collect Logs name the three
commits.

After unpacking, the script takes the quarantine attribute off the whole tree. An archive downloaded
in a browser and put into the downloads folder by hand carries it, and `tar` copies it onto every
file. The loader is notarized and would pass, the engine's ad hoc signed libraries would not. The
runtime archive already excludes Mach9's SDK (shipped separately as `-dev.tar.xz`), and keeps the
runtime inside `wine.app/Contents/SharedSupport/wine` with relative `bin/`, `lib/` and `share/`
links into it. Before anything changes, the script checks the unpacked build: the sha256 of the
loader `wine.app/Contents/MacOS/wine`, of `wine.app/Contents/Frameworks/winerealloc.dylib`, of
`ntdll.so`, of `winemac.so`, of `win32u.so`, of `mmdevapi.dll`, of `dwrite.dll`, of FEX's three files and of
KosmicKrisp, and `codesign --verify --strict` on `wine.app` with Mach9's team `WLKUUJD25W`
and the identifier `app.mach9.loader`. That reads the signature and starts nothing.

The app writes nothing into the engine afterwards but Mullion, `ntdll.so`, `winemac.so`,
FEX's three files, KosmicKrisp, my `dwrite.dll` if the app has one and, in a release, my loader around `Contents/SharedSupport`.
0.3.0-dev.12 to dev.15 put an `mmdevapi.dll` of mine in too. Install, Repair and Play put the engine's
own back from `mmdevapi.dll.engine` ([ADR 0059](docs/adr/0059-remove-blish-hud-and-mono-from-03x.md)).
The loader is signed with an embedded provisioning profile, and a re-signed or edited loader exits.
The check of the engine's `ntdll.so`, `winemac.so`, `win32u.so`, `mmdevapi.dll`, `dwrite.dll`, FEX files, KosmicKrisp and loader takes each
where it is, in place or next to mine as `<file>.engine`. With my loader in place, the check also
reads its signature (without `Contents/SharedSupport`): valid, by my team `3JT82CY6ZK`, with the identifier `cz.jandrly.gw2onmac.game`.
`gw2om.sh check-engine <folder>` runs that check on an unpacked engine, and with `installed` as
Repair runs it.

### My loader

Every process Wine starts in the bottle runs as the loader in `wine.app`: the game, its launcher's
`CefHost.exe` and the rest. Mach9's bundle calls the loader "Mach9", with the bundle id
`app.mach9.loader`, so Mission Control and Activity Monitor show the game as Mach9, and Metal keeps
the game's compiled shaders under that id. A release carries my own loader ([ADR
0033](docs/adr/0033-a-release-runs-the-game-as-guild-wars-2-in-a-loader-of-mine.md)): the same
binary, byte for byte athei's code, in a bundle named "Guild Wars 2" with the bundle id
`cz.jandrly.gw2onmac.game`, Game Mode's keys, and my provisioning profile for the cross-architecture
entitlement, signed with my Developer ID by `scripts/release.sh`. The profile stays on my Mac. The
development builds from GitHub's runners are signed ad hoc and can't carry it.

My loader also carries the app's icon ([ADR 0044](docs/adr/0044-my-loader-carries-the-apps-icon.md)),
and the app registers it with LaunchServices (`lsregister -f`) each time it puts it in place.

What macOS calls the game, and the icon Game Mode's banner shows, come from another bundle,
`Guild Wars 2.app` in the app's folder
([ADR 0045](docs/adr/0045-the-game-has-a-bundle-of-its-own-for-macos.md)). The Dock names a bundle by
its folder, so with `wine.app` alone it says "wine", and macOS keeps the blank icon of a bundle id it
once met without one, as my loader's was in earlier releases. The bundle has an id of its own,
`cz.jandrly.gw2onmac.gw2`, the name and the app's icon, and nothing in it runs. The app registers it
only once its icon is in it, makes it again at the next Play or Repair when it differs from the app's
files, and takes it out of LaunchServices at Uninstall. My `winemac.so` tells macOS that the game
belongs to it, through the game's rule ([below](#the-games-environment)).

It has no setting. When the app carries it and nothing of the engine runs, not even a leftover
process, the app moves `Contents/SharedSupport` (kept as a real directory, never a symlink, because
Wine's `ntdll.so` locates `Contents/MacOS/wine` from `realpath_dirname(ntdll.so)`) into my bundle
and puts it in as `wine.app`, the engine's own kept next to it as `wine.app.engine`.
My loader goes in first and Mullion, my `ntdll.so` and the other files after it, so an app with my
loader never writes into Mach9's notarized bundle. While my loader can't go in, they wait with it,
and Play says so and starts nothing unless they're all there already.
An app without it leaves the loader in place as it is, so a development build after a release
keeps mine. Repair unpacks the engine again only when its files changed, and then puts mine back.

Metal keys its cache by hashes of what it compiles, not by the bundle id, but keeps it in a folder
named after the bundle id. So once my loader is in place, the app renames `com.apple.metal` and
`com.apple.metalfe` from `app.mach9.loader/` into `cz.jandrly.gw2onmac.game/` in the per-user cache
folder, before any Wine starts, and the game's first session with my loader finds its shaders
compiled. Renamed, never copied: it takes no space. A `cz.jandrly.gw2onmac.game/` there before,
which 0.1.x's Game Mode bundle made, holds an old DXMT build's pipelines; it is renamed aside to
`cz.jandrly.gw2onmac.game.0.1` and kept. If that name is taken too, my loader uses the folder as it
is and the log says so. A link at either folder keeps the cache where it is. `metal-cache-moved`
records the folder as this app's before it makes it, and the move once it's done, so a
later switch, after Repair unpacked the engine again, never renames my own cache aside.

Each rename of the switch leaves a state the next step can tell from the disk: my copy is
`wine.app.copy` until it is whole and `wine.app.new` after, the loader it replaces goes aside before
mine takes its place, and the record says how far the cache got. So a switch that is cut short is
finished by the next status, Play, install lock or engine change, before any Wine starts. Nothing
starts Wine on my loader before its cache has followed, or with no loader in place.

My files are built for one engine, and each `VERSION` in `components/` names it in a line
`engine: Mach9 v0.8.1 (wine-v0.8.1-macos-arm64.tar.xz, sha256 <the tarball's>)` for Wine, FEX and
KosmicKrisp, or `wine-v0.8.1-macos-arm64-dev.tar.xz` (`ENGINE_DEV_SHA256`) for Mullion. A `VERSION`
without that line counts as built for Mach9 0.3.1, the engine before 0.4.0. Different releases
can speak different wineserver protocols. None of my files go into
the engine while it is another one than the app's pin (its `.gw2om-source` names another tarball,
as an engine an earlier version of the app left does), or while a `VERSION` of mine names another
engine. The app then leaves the engine's files as they are and says why in an `@warn` that names
both engines. Repair puts the app's engine in place. `stage-components.sh` refuses such a build of
mine before it gets into the app at all.

An app update that moves the pin finds the engine of an earlier release. A recognized earlier
engine still counts as installed (`installed=yes`, `engine_installed=old`), and the window starts
Repair by itself once per launch with the install's step list and progress, waiting while the
game, ArenaNet's installer, or the bottle's Wine runs. Pressing Play with an old engine runs or
waits for that Repair and starts the game once it succeeds. An unknown, damaged, or newer engine
reports `engine_installed=other` and stays on explicit Repair (the window says *Repair the engine* in
place of Play, which would refuse and name Repair). Repair downloads the pinned engine and replaces
the old one atomically, refusing while the game or the bottle's Wine runs; a failed download leaves
the old engine in place, stops without retrying, and says so
([ADR 0016](docs/adr/0016-an-engine-of-another-release-is-replaced-by-repair.md)).

### Mullion in the engine

The engine's compatdb gives every process `lib/wine/dxgi/dxmt` as its DXGI tree (the built-in
`dxgi=dxmt` rule, and the pin on Steam's web helper), and Wine loads `winemetal.so` from that
tree's `aarch64-unix/`. A rule can't point the game at another tree, because the `dxgi` key knows
only `dxmt` and `wined3d`. So Mullion goes in under that name
([ADR 0054](docs/adr/0054-mullion-is-the-only-d3d11-driver.md)):

- `lib/wine/dxgi/dxmt`: a copy of the engine's tree with the files of `components/mullion` over it,
  which are `d3d11`, `dxgi`, `d3d10core` and `winemetal` for `aarch64-windows` and `i386-windows`,
  plus `winemetal.so`, `VERSION`, `LICENSE` and `NOTICES`, marked with `.gw2om-dxmt`. In the
  engine's tree `aarch64-unix/winemetal.so` is a link to `lib/wine/aarch64-unix/winemetal.so`. My
  copy replaces the link with Mullion's own file and never writes through it. The copy has no
  quarantine attribute: a dev build downloaded in a browser carries it on every file of the app,
  `cp -p` copies it, and the script takes it off before the tree goes into place
- `dxmt.engine`: the engine's own tree, as it ships, moved aside and never changed. Mullion's tree is
  made from it, and nothing runs on it

The launcher's `CefHost.exe` draws with Mullion too. There is no setting for another
driver. The app makes Mullion's tree next to the one in use, compares every file, and puts it in
with two renames, only while no session runs or starts, under the session's lock: at install, Repair
and Play. A switch cut short is finished by the next Play or Repair. What an earlier version left
next to it, such as `dxmt.fork`, goes once Mullion is in, and a folder there with files the app
doesn't know stays.

`status` prints `graphics`: `yes` when this app's Mullion is in, `switch` when the next Play or
Repair puts it in (an earlier version's driver is there), `other` when the tree has files the app
doesn't know or files that changed, and `no` without an engine. No session starts on another driver.
At `switch`, Play puts Mullion in first, and refuses while the last session's Wine still runs. At
`other`, Play refuses and asks for Repair, which unpacks the engine again and puts Mullion in.
`status` also prints `mullion_tree` (`mullion`, `old`, `engine`, `other` or `none`, the tree in
place) and this app's build: `mullion_version` (its `VERSION`'s first line, such as
`v0.5-alpha.3-1139-gddbfa920`), `mullion_release` (`0.5-alpha.3`) and `mullion_commit`. The *This
Mac* panel's Graphics cell shows `Mullion 0.5-alpha.3 · ddbfa92`, or says `at the next Play` or
`needs Repair`.
To tell whether the tree is this app's, the script compares every file of `components/mullion` with
it. Play and `status` do that once and reuse the answer for the rest of the command, until a switch
changes the tree.

### My ntdll.so

Wine has one `ntdll.so` for every process of the bottle, `lib/wine/aarch64-unix/ntdll.so`. My
build of it comes from my Wine fork [jdrly/wine](https://github.com/jdrly/wine), which starts at
the commit the engine was built from, and is in the app as `components/ntdll`. The app puts it in
place and moves the engine's own aside once, as `ntdll.so.engine`, only after its sha256 matched
the pin. Back to the engine's own is one rename. Like Mullion, it switches only while no
session runs or starts, under the session's lock, at install, Repair, `set wine` and Play. Mine is
copied next to it first, so a switch cut short leaves one of the two files in place, or none
between the renames, and the next switch finishes it.

`status` prints `wine` (the setting), `wine_file` (`mine`, `engine`, `other` or `none`, the file
in place), `wine_commit` (its commit), `wine_release` (the Wine release my file is on, `12.0-rc2` from
its `VERSION`'s `wine-12.0-rc2-…`, empty for the others), `wine_build` (my build's commit in this app)
and `wine_ready`: `yes`, `switch` when the next start puts the asked-for file in, and `other` when
the engine's own is neither in place nor next to it. Repair then unpacks the engine again.

The app tells my file from the engine's by comparing it with `components/ntdll/ntdll.so`, not by
the fork's hash, because a release signed with my Developer ID changes the file's bytes. The
engine's loader has library validation off, so it loads the file either way. `Resources/VERSIONS`
names the file's sha256 as built, and `session.env` the sha256 of the file in the engine.

A build of the app without my file has no `components/ntdll`. It leaves the engine's own in place,
and greys the switches that need my file.

The code is written for more than one file: `unix_lib` in `gw2om.sh` has one row per file, with its
setting, its folder in `components/` and the engine's pinned sha256. The second row is my Mac
driver's.

### My winemac.so

Wine's Mac driver, `lib/wine/aarch64-unix/winemac.so`, draws every window of the bottle:
the game's launcher and the game. My build of it comes from the same fork and
commit line as my `ntdll.so` and is in the app as `components/macdrv`. The app installs it the same
way, with its own setting, `macdrv`, so I can take my driver out and keep my `ntdll.so`, or the
other way round. The engine's own goes aside as `winemac.so.engine`, and the pin is its sha256,
`19c5ff04…`. `status` prints `macdrv`, `macdrv_ready`, `macdrv_file`, `macdrv_commit`,
`macdrv_release` and `macdrv_build`.

Its switches are `WINE_MACDRV_*` entries of the game's rule. My driver reads them once in each
process, and the engine's own ignores them. They reach `Gw2-64.exe` only, which is the launcher too,
so every other program runs my file with every switch unset. With `macdrv` at `engine` the app writes
none of them and greys the rows that need them. Today that is *Camera speed*. Launcher frames
(`WINE_MACDRV_SURFACE=copy,skip`: the launcher's window gets a copy of each frame, and a frame equal
to the last is skipped, against a launcher that flashes) have had no row since #446 ([ADR
0035](docs/adr/0035-the-addon-sets-the-launchers-scale.md)). They are in the game's rule whenever my
driver is in place and has the switch. They touch only windows drawn through GDI, such as the
launcher, and the game draws through Metal.

A build of the app without my file has no `components/macdrv`. It leaves the engine's own in place,
and greys *Camera speed*.

Since jdrly/wine#60 I bundle only `winemac.so` for the Mac driver. If an earlier build of mine left
a custom `win32u.so`, the app restores `win32u.so.engine` after checking its pinned SHA-256
(`1ac94b07…`). Play refuses a mixed pair while the last session's Wine still runs and finishes the
switch after it has ended. If the engine's own file is missing, Play asks for Repair, which unpacks
the engine again. I can check the current file with `status` under `win32u_file` (`engine`, `other`
or `none`).

### My FEX

FEX runs every instruction of the game. Its x86_64 half is three files of the engine:
`lib/wine/aarch64-windows/xtajit64.dll`, the name Wine loads for an x86_64 process,
`libarm64ecfex.dll`, the same file under FEX's own name, and `lib/wine/aarch64-unix/libarm64ecfex.so`,
which the DLL loads by name and calls by index, so the two have to come from one build. My build of
them comes from my FEX fork, jdrly/FEX, and is in the app as `components/fex`: the DLL once, which
the app puts in under both names, and the `.so`. The i386 half, `xtajit.dll`, which Steam's
processes use, stays the engine's.

The setting `fex` starts at `mine`, so a build that carries my FEX puts it in at the install,
and `gw2om.sh set fex engine` from Terminal takes it out again
([ADR 0025](docs/adr/0025-releases-start-on-my-fex-from-0.2.2.md)). Settings has no
row for it.
The swap works as for my `ntdll.so`, while no session runs or starts: each of the engine's own
files goes aside as `<file>.engine` once, and only when its sha256 is the pin's, `cd6803d9…` for
both DLL names and `0a3e7ea4…` for the `.so`. Three files in two folders can't change in one step,
so the switch copies all three of mine next to theirs first and then renames them back to back.
Back to the engine's own is three renames. A switch cut short leaves a mix of mine and the
engine's, which the next switch or Play finishes, saying so in the log. Play never starts on a mix:
if one is still there, or a file is neither mine nor the engine's, it refuses and says to Repair.
Repair unpacks the engine again when one of the engine's own FEX files is neither in place nor
next to mine.

`status` prints `fex` (the setting), `fex_file` (`mine` or `engine` when all three files are,
`mix`, or `other` when one is neither), `fex_commit`, `fex_build` (my build's commit in this app)
and `fex_ready` (`yes`, `switch` or `other`, as for `wine_ready`). `session.env` gets `LIB_fex`: `mine <commit>
<sha256 of xtajit64.dll>` or `engine`, and the session report prints which FEX ran.

**KosmicKrisp.** The engine's Vulkan driver, `lib/external/libvulkan_kosmickrisp.dylib`, asks
Metal for `sparseBufferTier`, which throws on macOS 26 and ends the game a few seconds after Play
(#339). My build from jdrly/mesa decides that from how it made the buffer and never asks
([ADR 0023](docs/adr/0023-0.2-ships-kosmickrisp-from-my-mesa-fork.md)). It has no setting: a build
that carries it (`components/kosmickrisp`) puts it into the engine at install, Play and Repair, the
engine's own kept next to it as `libvulkan_kosmickrisp.dylib.engine`, as for `ntdll.so`. The
engine's ICD manifest stays its own, since it names the same path. Play refuses a file that is
neither the engine's own nor this app's and says to Repair. `status` prints `kosmickrisp_file`,
`kosmickrisp_commit`, `kosmickrisp_build` and `kosmickrisp_ready`, `session.env` gets
`LIB_kosmickrisp`, `VERSIONS` its line `kosmickrisp <commit> <sha256>`, and Collect Logs's
`system-info.txt` the file in the engine against the engine's own and the app's.

**dwrite.dll.** Wine's DirectWrite, `lib/wine/aarch64-windows/dwrite.dll`, without its Unix half: the
engine's `dwrite.so` stays (#716). It has no setting. A build that carries mine (`components/dwrite`)
puts it into the engine at install, Play and Repair, the engine's own kept next to it as
`dwrite.dll.engine`, and a build without it puts the engine's own back. Mine goes in only when the
engine's own has the sha256 `ENGINE_DWRITE_SHA256` and neither the file nor its folder is a link out of
the engine. Otherwise the app leaves everything there as it is, Play says to Repair, and Repair unpacks
the engine again. While mine is in place, `session.env` has `LIB_dwrite`. `VERSIONS` has a `dwrite
<commit> <sha256>` line only in a build that carries it.

FEX's options are `FEX_*` variables, and a rule's `env=` sets them for the game. Nineteen
options have no setting: with my FEX in place, the game's rule has each of `FEX_DEFAULTS` whenever
its `VERSION` names it, `FEX_INITIALCODEBUFFERMB=128` (ADR 0028), the eight of 0.2.2 (ADR 0030),
`FEX_HARDWARETSOSYSCALLS=keep`, `FEX_HOSTFEATURES=disableavx` (joined with `enableapflg` when my
FEX names `FEX_HOSTFEATURES=enableapflg` and `WINE_HEAT_APFLG=1` is active in the rule) and
`FEX_RETURNLOOKUPOUTOFLINE=1` ([ADR 0031](docs/adr/0031-0.2.2-has-every-line-of-dev.8.md)), and
the six of 0.2.3 ([ADR 0039](docs/adr/0039-0.2.3-is-the-build-i-played-on-dev.8.md)):
`FEX_MEMCPYTAIL=1`, `FEX_BITTESTFOLD=1`, `FEX_COPYPROP=1`, `FEX_INLINERETELIDE=1`,
`FEX_INDIRECTCALLCACHE=1` and `FEX_SUSPENDWITHOUTPOLL=1`. `FEX_DYNAMICL1CACHE=0`, FEX's own
option, goes in with my FEX in place, whatever its `VERSION` names. A `compatdb.local` rule for `Gw2-64.exe` that sets
`FEX_HOSTFEATURES` replaces the rule's, and the log says what to write there for both.

Wine 12 sets the prefix's shared CPU features before it reads the game's rules. When my FEX
hides AVX for `Gw2-64.exe` and my `ntdll.so` lists `WINE_HEAT_NO_AVX` in `VERSION`, I pass
`WINE_HEAT_NO_AVX=1` to Wine from the first `wineboot` and record it in `session.env`. I leave it
unset if `dev-switches.conf` or `compatdb.local` replaces `disableavx`, or with the engine's own
FEX or `ntdll.so`.

A build of the app without my FEX has no `components/fex`. `set fex mine` is refused with "This
build carries no FEX of mine", and the engine's files are never touched.

## Installing, step by step

`gw2om.sh install <route>` runs five phases. A failed or cancelled first install removes what that
run tracked as created: the engine, the bottle, `settings.conf`, `mullion.conf`, `compatdb.rules`,
`state`, `install-manifest.json`, and an import's copied game folder. Other
files it made can stay, such as cached downloads and logs.

1. **The engine.** Check macOS, download, unpack, take the quarantine off, remove the SDK, check
   the build, then put Mullion, my `ntdll.so` and `winemac.so` in
   place, as above.
2. **The bottle.** `wineboot`, then `settings.conf`, `mullion.conf` and five values in `user.reg`:
   `RetinaMode` and `MonitorBelowHousing` under `Software\Wine\Mac Driver`, `NativeFullscreen` under
   `Software\Wine\AppDefaults\Gw2-64.exe\Mac Driver`, `EmulateModeset=N` under
   `Software\Wine\X11 Driver` and `ShowCrashDialog=dword:0` under `Software\Wine\WineDbg`.
   Mach9's own launcher writes `EmulateModeset=Y`. 0.1.x never writes it, and I write `N`, so a
   bottle with `Y` from an earlier 0.2 build gets `N` at its next start without a running session
   ([#90](https://github.com/jdrly/gw2-on-mac/issues/90)). With `Y`, moving the cursor made the
   frame interval saw between 16.7 and 33 ms, where 0.1.x stays at 16.7. Wine fakes the game's
   mode set and drops its gamma ramp, so macOS flips the game's frames straight to the display,
   and each cursor update holds a frame back by a refresh. The game's Gamma slider did nothing
   either. A value I set under `AppDefaults` for `Gw2-64.exe` stays as it is. On Mach9 0.8.1 the
   rule `exe=*;emulate_modeset=false` decides instead of both
   ([ADR 0008](docs/adr/0008-the-app-writes-emulatemodeset-off.md)).
3. **The game's own client.** On both routes the game comes from ArenaNet. `install steam` first
   asks Steam for Mac, as [Play](#what-play-does) does, and downloads nothing until it answers.
   ArenaNet's installer goes through `gw2om.sh check-setup` first, which uses only macOS's
   `/usr/bin/openssl`. The file must be a PE x86_64 executable. Its Authenticode signature must be
   valid, with the message digest covering the SpcIndirectData content. The signed PE hash must
   match the file, recomputed, with nothing after the signature. The signer's certificate must be
   ArenaNet's and issued by one of the two authorities ArenaNet has used, which I pin
   (`SIGNER_CAS`). The chain up to Windows' root certificates isn't checked, because macOS doesn't
   have them. `install steam` and `install arenanet --download` fetch the installer before the
   engine, over https at every redirect and at most 200 MB, into a folder of its own, and it gets
   its name in the cache only once it has passed ([ADR
   0056](docs/adr/0056-arenanets-own-client-downloads-the-whole-game.md)).
4. **The game's download.** The checked installer runs as `Gw2-64.exe -image` in the game's folder,
   `Program Files/Guild Wars 2`, until a run finds nothing left to download, and the same command goes
   on to the finishing touches. A stop keeps everything (`stage=image`), and running it again resumes.
   A download 0.2's Windows Steam left unfinished is finished where it is, in
   `steamapps/common/Guild Wars 2`. An installer you dropped starts with its own window instead. Then
   the command ends with `stage=waiting_game`, and the window follows the download and waits for the
   1 GB `Gw2.dat` rule.
5. **Finishing touches.** `gw2om.sh finish` creates Mullion's cache folders, puts the interface addon
   in if it's on, writes the registry settings, records `stage=finished`, and the window shows
   Ready.

An import, `gw2om.sh install import <folder> [--no-settings]`, runs the engine and bottle phases,
then places the folder in the bottle's `steamapps/common/Guild Wars 2` for a Steam install, or in
`Program Files/Guild Wars 2` for ArenaNet. Play finds the game in either. `gw2om.sh scan` finds the
installs and `gw2om.sh check-game <dir>` checks one folder. Both only read.

A move, `gw2om.sh install move`, runs the same phases from 0.1's install
([Moving from GW2 on Mac 0.1](#moving-from-gw2-on-mac-01)). Before the bottle it writes
`settings.conf` from 0.1's, and on Steam's route 0.1's Steam folder is renamed into the
bottle. It refuses while 0.1's Wine runs, and checks again before the rename,
before each folder it clones and after the last. A failed or cancelled move also removes the ReShade folder and
`reshade-compiler` it brought and `mullion.conf`, so the app's folder is as empty as before, but for
`.session.lock`, which no removal takes while anyone may hold it. `gw2om.sh status` prints `old_install`, `move` (yes when the window should start it),
`move_record`, `move_route`, `move_busy` and `move_wait`. `gw2om.sh start-fresh` is
Settings › Help's *Start fresh*.

## The game's environment

The install's own Wine calls, `wineboot` and ArenaNet's client, get `USER`, `WINEPREFIX`,
`WINEDEBUG=-all`, `WINEMSYNC=1` and `WINEDLLOVERRIDES=winemenubuilder.exe=d`. I also set
`WINE_HEAT_NO_AVX=1` when [my FEX](#my-fex) hides AVX with my matching Wine build. `USER` is the
bottle's Windows user, the name of its folder in `drive_c/users`, or `crossover` for a new bottle:
Mach9's Wine names the user after it ([ADR
0019](docs/adr/0019-0.1.x-moves-into-a-new-bottle-at-the-first-start.md)). If the app inherited
`WINE_COMPATDB`, `WINE_COMPATDB_FILE`, `WINE_LARGE_ADDRESS_AWARE` or `WINE_PROF_SERVICE`, they are
removed from every Wine start, because each changes what the engine does for every process. The
engine's built-in rules already give each process the tree Mullion is in, leave Gecko out, keep
`rundll32.exe` from offering to install Mono, and set the Windows Steam's web helper up, which
nothing starts here.

`settings.conf` holds the settings. Every start turns them into three things: the environment of
the session's first process, `mullion.conf`, and the game's compatdb rules. `gw2om.sh env` and
`gw2om.sh rules` print what Play would use.

The environment holds `USER`, `WINEPREFIX`, `WINEDEBUG=-all`,
`WINEDLLOVERRIDES=winemenubuilder.exe=d`, `WINEMSYNC=1`, `MULLION_LOG_PATH` and `MULLION_DIAG_PATH`
(the logs folder), `MULLION_LOG_LEVEL=info`, `MULLION_SHADER_CACHE_PATH` for the bottle's other
processes, `WINE_COMPATDB_FILE`, and `WINENCPU` unless the game sees every CPU. The AVX switch
follows the same rule as at install. With a Steam account it also has `SteamAppId=1284210` and
`SteamGameId=1284210`. Debug logging sets `MULLION_LOG_LEVEL=debug` and
`WINEDEBUG=err+all,fixme-all`, with `,Gw2-64.exe:+macsurface` while my `winemac.so` is in place: my
driver's channel, in the launcher and the game only. *Fullscreen in its own Space* adds
`,Gw2-64.exe:warn+nativefs`, with or without Debug logging: my driver's `NATIVEFS:` lines in
`wine.log`.

The app sets no other `MULLION_*` variable there. `mullion.conf` in the app's folder has
Mullion's options for the game, at most two lines: `d3d11.preferredMaxFrameRate = <cap>` with a frame
cap and `d3d11.metalSpatialUpscale = True` with *Sharpen Subsample mode* on. The app writes the file
again when either setting changes, at Repair and at Play. It refuses while a folder or a link is in
that place. A `dxmt.conf` an earlier version wrote is removed, and one I edited or a link stays.

`compatdb.rules` in the app's folder is the file `WINE_COMPATDB_FILE` names. Every Wine process
reads it when it starts, so a change reaches the next game start. Play writes it before it starts
anything, to a temporary file that it then renames. The rules are in the text Mach9's compatdb
reads. With everything on and raw mouse-look off they are:

```text
exe=Gw2-64.exe;gcmouse=false;metal_hud=true;dll_overrides=d3d11,dxgi=n,b;dll_overrides=version=n,b;env=MULLION_CONFIG_FILE=<app folder>/mullion.conf;env=MULLION_SHADER_CACHE_PATH=<caches>/mullion/Gw2-64.exe;env=MULLION_USE_DEFAULT_METAL_CACHE=1
exe=CefHost.exe;metal_hud=false;env=MULLION_CONFIG_FILE=;env=MULLION_SHADER_CACHE_PATH=<caches>/mullion/CefHost.exe;env=MULLION_USE_DEFAULT_METAL_CACHE=
exe=*;emulate_modeset=false
exe=rundll32.exe;dll_overrides=d3d11,dxgi=n,b
```

- `gcmouse=false` is there while raw mouse-look is off. It takes the game back from the engine's
  built-in rule, which reads the mouse from GameController in every process.
- `metal_hud` is there while the Metal HUD is on. The engine turns it into the `MTL_HUD_` variables
  in the game only. `CefHost.exe`, which the game starts for its launcher and the Trading Post,
  would inherit them, so its rule takes them away.
- `d3d11,dxgi=n,b` is there while a `d3d11.dll` or `dxgi.dll` is in the game folder, such as arcdps
  or Nexus. `version=n,b` is there while the larger interface is on, or the interface addon is there
  for its import bodies alone. Another program's `version.dll` gets it only with the larger
  interface on, as before. With no such file Wine loads its own. Changing any *Larger interface* row
  refreshes an existing `compatdb.rules` immediately. My `compatdb.local` lines still come last.
- `emulate_modeset=false` is always there. Mach9 0.8.1's built-in rules turn it on for every
  process, and Wine takes a rule's value over the registry's `EmulateModeset=N`, so without this
  line the game's Gamma slider does nothing again. It names every process because the session's
  display modes are the ones its desktop, `explorer.exe`, lists.
- `MULLION_CONFIG_FILE` names `mullion.conf`, so its options reach the game alone. `CefHost.exe`
  gets it removed.
- `MULLION_SHADER_CACHE_PATH` keeps Mullion's shader cache in the app's cache folder, never in the
  per-user one another setup may use. The game, `CefHost.exe` and the bottle's other
  processes (`steam/`) each have a folder of their own under `mullion/`.
- `MULLION_USE_DEFAULT_METAL_CACHE=1` leaves Metal's own cache for the game in the folder of its
  loader's bundle, where the preparation of shaders before a session fills it (`docs/adr/0061`). `CefHost.exe` gets it
  removed.
- `env=WINE_MAC_STEAM_OVERLAY=1` is in the game's rule for a `play --buy-gems` session and gone at
  the next Play. My `winemac.so` then loads Steam's overlay into the game. `CefHost.exe` never gets it.
- The `WINE_HEAT_*` entries are my `ntdll.so`'s switches, which it acts on in `Gw2-64.exe` only.
  They follow the caches, one `env=` field each, and only while my file is in place. The table
  `HEAT_SWITCHES` in `gw2om.sh` has one row per setting, `<key> <entry>`: *Job wakes* writes
  `WINE_HEAT_WAKE=one,skip`, *Event pool* `WINE_HEAT_EVPOOL=1` and *Faster locks*
  `WINE_HEAT_SPIN=lock=20:game,event=30:game`. My file unregisters a wait that found its object
  signaled without a switch (#104), so the rule has no `WINE_HEAT_MSYNC_UNREG`. An older file of
  mine that still reads it runs with the unregister off, as the engine's own does.
  `WINE_HEAT_PROF_FEX=<build id>:<age>:<SizeOfImage>` tells my file's sampler which FEX it may read: it goes in while my FEX is in place too, with the
  values its `VERSION` gives for `libarm64ecfex.dll`, since a build id can't say that a FEX is mine
  and the app, which installed it, can. It needs my file's `switches:` line to name it; a file
  without the line doesn't get it. `WINE_HEAT_APFLG=1` (#463,
  [ADR 0039](docs/adr/0039-0.2.3-is-the-build-i-played-on-dev.8.md)) has no row and goes in
  whenever my `ntdll.so` is in place and its `switches:` line explicitly names it (keeping Apple
  hardware AF, NZCV bit 27, across signals, exceptions, APCs and thread context switches). Any
  other entry whose variable the file's `VERSION`
  doesn't list on its `switches:` line stays out. Debug logging adds `WINE_HEAT_COUNT=1` and
  `WINE_HEAT_LOG` with the logs folder, where my file writes `heat-<pid>.log` every 5 seconds,
  and, while my FEX is in place, `FEX_PROFILESTATS=1`, which makes FEX keep its counters per
  thread for my file to read. That needs my FEX's `VERSION` to name `profilestats-slots` on its
  `fixes:` line. The engine's own FEX has slots for 35 threads on macOS, and its 37th thread
  faults with the variable set (#344, ADR 0024).
  They cost FEX a timer read at the start and end of each compile and each locked lookup, which
  is why they ride on Debug logging. Debug logging also adds `FEX_SILENTLOG=0` with either
  `ntdll.so`, so FEX's own messages go to `wine.log`. That is more than the line about hardware
  TSO the report looks for. FEX's debug messages are compiled into the engine's build, so FEX then
  writes a line for every exception it handles, and one for each piece of self-modifying code and
  each unaligned atomic it handles. It writes each line the moment it happens, on the thread
  that hit it. A session with many of them gets a longer `wine.log` and may run slower. Nobody has
  measured that in the game yet. The session report prints FEX's line count and lines a second,
  so one session with Debug logging shows it.
  `CefHost.exe`'s rule unsets each of them again with an empty value.
- `WINE_MAC_APP_ICON` comes right after the cache path and tells my `winemac.so` which icon the game
  has in Cmd+Tab and the Dock ([ADR 0044](docs/adr/0044-my-loader-carries-the-apps-icon.md)):
  `bundle` keeps the icon of [my loader](#my-loader) while it is in place and has one, else it is
  the path of the app's `AppIcon.icns`. Without it, or with a driver that doesn't know it, the game
  shows its Windows icon, which has no margin and looks too large. Other programs of the bottle keep
  their own icon, and `CefHost.exe`'s rule unsets it.
- `WINE_MAC_APP_NAME=Guild Wars 2` comes after it, always, and while `Guild Wars 2.app` is in the
  app's folder with an icon, `WINE_MAC_APP_BUNDLE`, its path, and `WINE_MAC_APP_BUNDLE_ID`
  ([ADR 0045](docs/adr/0045-the-game-has-a-bundle-of-its-own-for-macos.md)). With them my `winemac.so`
  gives the game its name in the Dock, Cmd+Tab and the menu bar. A driver that doesn't know them
  ignores them, and `CefHost.exe`'s rule unsets them.
- The `WINE_MACDRV_*` entries are my `winemac.so`'s, rows of the same table. Each goes in only
  while my driver is in place, whatever `wine` says, and `CefHost.exe`'s rule unsets it. Launcher
  frames, `WINE_MACDRV_SURFACE=copy,skip`, have no row and are always in, after the `WINE_HEAT_*`
  switches and before the counters. The comma needs no escape. *Camera speed* writes `WINE_MACDRV_MOUSE_SCALE` with
  its value after that, and nothing at 1 or while *Direct mouse input* is off. An entry whose variable
  the driver's `VERSION` doesn't list on its `switches:` line stays out, as for my `ntdll.so`.
- The `FEX_*` entries ([My FEX](#my-fex)) come after all of the above, and `CefHost.exe`'s rule
  unsets each. While my FEX is in place and its `VERSION` names it,
  `FEX_INITIALCODEBUFFERMB=128` goes in (#112, ADR 0028): FEX's first code buffer is
  128 MB instead of 16. At 16 MB GW2 throws its translations away twice in the first minutes of
  every session. At 128 MB the buffer never moved in 20 session reports, and held 57.8 MB at most.
  It has no setting, and the engine's own FEX gets nothing. `CefHost.exe`'s rule unsets it.
  The eight switches of 0.2.2 follow it the same way (#415, [ADR
  0030](docs/adr/0030-0.2.2-is-the-build-i-played-on-dev.8.md)), the lines of `dev-switches.conf`
  I played on 0.2.2-dev.8: `FEX_GUESTADDRESSLITERALS=1`, `FEX_EXITFPCRCHECK=afp`,
  `FEX_FOLDBRANCHPASTMARKERS=1`, `FEX_SKIPRETURNSITESUSPENDCHECK=1`, `FEX_ABIFLAGS=both`,
  `FEX_LOOKUPCACHEUNMARKFIRST=1`, `FEX_EXITDOORBELLFROMFRAME=1` and `FEX_INLINECALLS=256`, each
  described with its version of the table below. `FEX_INLINECALLS` goes in only while the app has
  a call-site list for the installed `Gw2-64.exe`, with `FEX_INLINECALLSITES=Z:\…\callsites\<sha256>.txt`
  right after it. The six switches of 0.2.3 follow after it (#479,
  [ADR 0039](docs/adr/0039-0.2.3-is-the-build-i-played-on-dev.8.md)): `FEX_MEMCPYTAIL=1`,
  `FEX_BITTESTFOLD=1`, `FEX_COPYPROP=1`, `FEX_INLINERETELIDE=1`, `FEX_INDIRECTCALLCACHE=1` and
  `FEX_SUSPENDWITHOUTPOLL=1`, and `FEX_HOSTFEATURES=disableavx` gains `enableapflg`
  (`FEX_HOSTFEATURES=disableavx,enableapflg`) only while my FEX names
  `FEX_HOSTFEATURES=enableapflg` and `WINE_HEAT_APFLG=1` is active in the rule too. If a player's
  game hangs in `SuspendThread`, `exe=Gw2-64.exe;env=FEX_SUSPENDWITHOUTPOLL=0` and
  `FEX_SKIPRETURNSITESUSPENDCHECK=0` in `compatdb.local` are the first things to try. After a game
  update it's `FEX_ABIFLAGS=off`.
- `GW2_UI_SCALE_IMPORTS=1`, `GW2_UI_SCALE_BARGE_CS=1` and `GW2_UI_SCALE_FAST_QPC=1` come next while
  `imports` is on and the addon's `version.dll` in the game folder names each switch ([Larger
  interface](#larger-interface)), and `CefHost.exe`'s rule unsets each.
- In a development build, the lines of `dev-switches.conf` in the app's folder come next, one
  `env=` field each, and `CefHost.exe`'s rule unsets each. The file has one `NAME=value` a line,
  with a comment above it: the piece that reads it, its issue, and `played` or `unplayed` (whether
  a session of the game has run with it). A line I comment out or delete is off, and a line I add
  goes in as it is. Install, Repair and Play write the file from the table `DEV_SWITCHES` in
  `gw2om.sh` when its version is newer than the file's `version=` line: a switch the file doesn't
  name yet, not even commented out, is added at the end, on, and nothing else changes. The table
  has every switch of my forks that is off by default, at the value that turns its new behaviour
  on, apart from diagnostics, anything that can cap the frame rate below 60, values only I can choose
  and the rows' own variables.
  Versions 4 to 33 also carried `DXMT_*` lines for my DXMT fork, some of which moved into the game's
  rule. Version 34 takes out the last three, and nothing reads any of them since Mullion draws the
  game ([ADR 0054](docs/adr/0054-mullion-is-the-only-d3d11-driver.md)). A `DXMT_*` line as the table
  wrote it goes with its comment. One I changed or commented out stays in the file as it is, and no
  `DXMT_*` line goes into the rule. A `MULLION_*` line I add goes in like any other line of mine.
  Version 11 takes `FEX_DISPATCHERL1LOOKUP=1` (#161) and `FEX_ENTRYHEADERLOOKUP=1` (#162) out,
  which version 5 added, because my FEX has both on by default now (#266). A line as the table
  wrote it goes with its comment. One I commented out becomes `NAME=0` under a comment, so it
  stays off.
  Version 12 adds `FEX_RETURNLOOKUPOUTOFLINE=1` (#343), which moves the L1 lookup of a guest return after the unit's code,
  so a return site is 4 instructions instead of 12, and a return the call-return stack predicted
  no longer branches over the lookup. It goes in only
  while my FEX is in place and its `VERSION` names it.
  Version 13 gives `WINE_HEAT_SPIN` a new value (#368), `lock=20:game+halfworkers,event=30:game`:
  every other job worker spins before a lock sleep as well, so one session compares the two
  halves, and the `sem` spin goes. The old line as the table wrote it goes with its comment, and
  the new one comes at the end under its own. One I changed or commented out stays as it is, one I
  deleted stays deleted, and no new line comes for them. The row keeps its version 1, so a file
  without the line gets the new value only when the update takes the old line out.
  Version 14 takes the job workers back out (#370, ADR 0026): the line is
  `lock=20:game,event=30:game` again, the *Faster locks* row's own spins on the game thread. With
  every worker spinning, the workers' CPU a job was the same as without the spin, and the game
  thread slept 2.5 times as long on the locks they share. Version 13's line goes the way version
  12's went at version 13, and a file still at version 12 loses version 12's line the same way:
  each old value has its own row in the list of lines taken out. My Wine fork keeps the `halfworkers` scope, which
  does nothing while no line names it.
  Version 15 takes out the lines of the topics my forks drop on 2026-11-27 (#373): my Mac driver's
  `WINE_MACDRV_VIEW`, `WINE_MACDRV_CLIP`, `WINE_MACDRV_CALL` and `WINE_MACDRV_DRAIN`
  (`macdrv-calls`), my `win32u.so`'s `WINE_WIN32U_SETCURSOR` and `WINE_WIN32U_PEEK_YIELD`
  (`win32u`, jdrly/wine#60), my FEX's `FEX_ENTRYCOMPILELOCK` (`entry-compile-lock`),
  `FEX_LEA32BITADDS` and `FEX_SIGNEXTENDINGLOADS` (`codegen-cuts`). GW2 gave them almost nothing to
  do: no cursor request in 20.5 s of profile, 0.6 ms a second of the game thread for the Mac
  driver's calls, and no effect found for the FEX topics. A line as the table wrote it goes
  with its comment. One I changed or commented out stays as it is, and does nothing once my fork
  no longer has the switch. No line of the table is my Mac driver's or my `win32u.so`'s now.
  Version 16 takes out `FEX_INITIALCODEBUFFERMB=128` (#379, ADR 0028), because the game's rule has it
  in every build now, before the file's lines. A line as the table wrote it goes with its comment.
  One I changed, such as `FEX_INITIALCODEBUFFERMB=64`, stays and still wins. One I commented out
  becomes `FEX_INITIALCODEBUFFERMB=16` (FEX's own size) under a comment, so it stays off. One I
  deleted leaves nothing to keep, so the rule's entry goes in.
  Version 19 adds four lines of my FEX from the hot-code study of 2026-11-27, each going in only while
  my FEX is in place and its `VERSION` names it. `FEX_GUESTADDRESSLITERALS=1` (#391): a guest
  address above 4 GB is one `ldr` of a literal after the unit's code instead of three moves.
  `FEX_EXITFPCRCHECK=afp` (#392): an exit into native code reads FPCR only while AFP is in use;
  `always`, FEX's default, reads it at every exit. `FEX_FOLDBRANCHPASTMARKERS=1` (#395): a compare
  with zero folds into its `jz` or `jnz` across the guest-opcode marker.
  `FEX_SKIPRETURNSITESUSPENDCHECK=1` (#389): a block that a call returns to doesn't poll the
  suspend doorbell, since the callee's entry did. That one carries an accepted risk (jdrly/FEX's
  ADR 0016): if the game hangs in `SuspendThread`, it's the first line to take out.
  Version 20 adds `FEX_ABIFLAGS=both` (#390), going in only while my FEX is in place and its
  `VERSION` names it: a call or a return in `Gw2-64.exe`'s own `.text` leaves the arithmetic flags
  dead, as the Windows x64 ABI allows, so FEX drops the flag work only that exit would have read.
  In the game's busy code that's 27,350 of 1,088,837 host instructions, three in every epilogue
  of the form `add rsp, N; pop; ret`. `ret` or `call` does only one of the two. It carries an accepted risk (jdrly/FEX's ADR 0017): a
  routine that hands a flag across a call or a return would branch wrong. The scan of the game
  build of 2026-11-24 found none and has to run again on each new one, so after a game update it's
  the first line to take out.
  Version 21 adds `GW2_UI_SCALE_IMPORTS=1` (#404), the interface addon's, going in only while the
  addon's `version.dll` is in the game folder (*Larger interface* on) and names it: the game's
  calls of eight small kernel32 functions run in the addon's x86 code instead of leaving FEX for
  each one ([ADR 0029](docs/adr/0029-the-addon-writes-eight-of-the-games-import-slots.md)).
  `GW2_UI_SCALE_IMPORTS=count` also counts the calls and logs them every 5 s.
  Version 22 adds three lines of my FEX, each going in only while my FEX is in place and its
  `VERSION` names it. `FEX_LOOKUPCACHEUNMARKFIRST=1` (#406): a thread's lookup cache leaves FEX's
  emulated overcommit before it frees its range, so a thread that starts meanwhile and gets the
  same addresses keeps its mark. In FEX's order that can deadlock the process
  (aurora-silicon/fex pull request 58), which nothing of mine has shown.
  `FEX_EXITDOORBELLFROMFRAME=1` (#407): an exit into native code reads the suspend doorbell in one
  load from the CPU state frame instead of three. `FEX_INLINECALLS=256` (#408, jdrly/FEX's ADR
  0019): a direct call at a hot call site to a callee of at most 256 instructions that leaves only
  by its `ret` compiles into the caller's unit, 7 host instructions of call and return instead of
  12. The hot sites are a list per game build: the app carries them in `Resources/callsites/`,
  each named by its `Gw2-64.exe`'s sha256, one hex offset of a call's return address from the
  image base a line. The list of the build of 2026-11-24 has the 1,232 sites of #175's session.
  While the installed `Gw2-64.exe` has a list, the rule has `FEX_INLINECALLS` with
  `FEX_INLINECALLSITES=Z:\…\callsites\<sha256>.txt` right after it, so status and `session.env`'s
  `DEV_SWITCHES` name the list used. For any other build both stay out, and status and
  `DEV_SWITCHES_OUT` say "no call-site list for this game build" (until version 23, which made the
  pair the rule's own: now the rule shows it, in `session.env`'s `RULE`, and `callsites=` and
  `CALLSITES=` say which list, below): without a list FEX would inline
  every call that qualifies, 48 to 115% more code. A list FEX can't use (unreadable, a line that
  isn't an offset in the image, or no sites) turns inlining off, and FEX logs why.
  A game patch moves code but mostly leaves functions' bytes alone, so the app also carries
  `callsites/<sha256>.patterns`, made from that list (#416): for each site, whole instructions
  around its direct call, as few as make it unique in its exe, and the callee's first
  instructions, with every rel32 and RIP-relative operand masked. For a build without a list,
  `helpers/callsites` scans its `Gw2-64.exe` once (about 0.2 s) and keeps each site whose pattern
  matches exactly once, at an instruction its function's start (`.pdata`) decodes to, with the
  call still going to a matching callee. The list it finds goes to the app's folder as
  `callsites/<sha256>.txt`, with `<sha256>.found` recording the count, and the rule names it the
  same way. If it finds fewer than half the sites, there's no list and the pair stays out. In
  every build, status's `callsites=` and `session.env`'s `CALLSITES=` say which list the rule
  names: `shipped`, `resolved, 1,189 of 1,232 sites found`, `none, only <n> of <m> sites found`, or
  `none`.
  The patterns file of the 2026-11-24 list is 79,533 bytes: per site the call's offset in the
  pattern, the anchor's, and in hex 14,373 bytes of call sites and 13,796 of callees' first
  instructions, every rel32 and RIP-relative operand masked. A callee that is a thunk (`jmp`
  first) matches any thunk, 46 of the sites. It holds 1,189 of the list's 1,232 sites: the other
  43 sit in functions the exe has several byte-identical copies of once the operands are masked,
  so no pattern tells them apart. That build keeps its shipped list of all 1,232. To make patterns from
  a new list: `cc -O2 -o callsites src/helpers/callsites.c && ./callsites make Gw2-64.exe
  src/callsites/<sha256>.txt >src/callsites/<sha256>.patterns`. It names each site it refuses,
  and the app uses the last patterns file by name.
  Version 23 takes out the nine lines of versions 19 to 22 (#415, [ADR
  0030](docs/adr/0030-0.2.2-is-the-build-i-played-on-dev.8.md)), because I played them on
  0.2.2-dev.8 and the game's rule has them in every build now, before the file's lines. A line as
  the table wrote it goes with its comment. One I changed stays and still wins, and a changed
  `FEX_INLINECALLS` goes in as it is, list or not. One I commented out becomes FEX's own default
  under a comment, so it stays off: `FEX_EXITFPCRCHECK=always`, `FEX_ABIFLAGS=off`, `NAME=0` for the
  other FEX lines, and `GW2_UI_SCALE_IMPORTS=0`. One I deleted leaves nothing to keep, so the rule's
  entry goes in. The inline pair is the rule's own now, so status and `DEV_SWITCHES_OUT` no longer
  say when it stays out.
  Version 24 takes out four more lines I played on 0.2.2-dev.8 (#418, [ADR
  0031](docs/adr/0031-0.2.2-has-every-line-of-dev.8.md)): `FEX_HARDWARETSOSYSCALLS=keep`,
  `FEX_DYNAMICL1CACHE=0`, `FEX_HOSTFEATURES=disableavx` and `FEX_RETURNLOOKUPOUTOFLINE=1`, which the
  game's rule has in every build now, the same way. One I commented out
  becomes `FEX_HARDWARETSOSYSCALLS=switch`, `FEX_DYNAMICL1CACHE=1`,
  `FEX_HOSTFEATURES=enableavx` (AVX on, FEX's own on an Apple CPU) or `FEX_RETURNLOOKUPOUTOFLINE=0`.
  Version 25 adds the nine switches of 0.2.3-dev.6 (#458), each going in only while its piece is in
  place and names it: my `ntdll.so`'s `WINE_HEAT_GAME_PRIO=1` (#453: keeps the game thread's Mach
  precedence at importance 9, above `ABOVE_NORMAL` job workers); my FEX's `FEX_MEMCPYTAIL=1` (#393:
  `rep movsb` finishes its 1 to 31 trailing bytes with a 16/8/4/2/1 `tbz` ladder when `dst` and
  `src` are at least 32 bytes apart; closer copies keep the byte loop), `FEX_BITTESTFOLD=1`
  (#454: folds single-bit tests and constant-bit `bt`/`btc` branches into `tbz`/`tbnz`),
  `FEX_COPYPROP=1` (#455: intra-block copy propagation and one-source `shufps` collapse),
  `FEX_INLINERETELIDE=1` (#456: single-site safe read-only inlined leaves skip the return-address
  pop and check), `FEX_INDIRECTCALLCACHE=1` (#394: armed-once monomorphic indirect call and jump
  cache), and `FEX_SUSPENDWITHOUTPOLL=1` (#410: omits per-block suspend doorbell polls and steps
  interrupted threads out of line on `SIGUSR1`); and the interface addon's
  `GW2_UI_SCALE_BARGE_CS=1` (#451, #464: barging futex critical section import bodies with exact
  sleeper tracking on `LockCount`) and
  `GW2_UI_SCALE_FAST_QPC=1` (#452: user-space `QueryPerformanceCounter` from `rdtsc` in
  `imports.S`). The addon's lines go in whenever the addon's `version.dll` is in the game folder
  (whether for *Larger interface*, import bodies alone or *Game launcher size*) and names the variable.
  Version 26 adds the two switches of 0.2.3-dev.7 (#466): my `ntdll.so`'s `WINE_HEAT_APFLG=1`
  (#463: keeps Apple hardware AF, NZCV bit 27, in saved and restored ARM64 flags across signals,
  exceptions, APCs and thread context switches) and my FEX's `FEX_HOSTFEATURES=enableapflg` (#397:
  keeps x86 PF and AF in Apple hardware NZCV bits 26 and 27 when `thread_set_x86_64_compat(1)`
  succeeds and Wine preserves PF and AF, reclaiming `REG_PF` and `REG_AF` for ARM64EC register
  allocation, joined after the game rule's `disableavx` into
  `FEX_HOSTFEATURES=disableavx,enableapflg`).
  Version 27 drops `WINE_HEAT_GAME_PRIO=1` (#473). Live 0.2.3-dev.7 logs showed GW2 already sets
  its game thread to `THREAD_PRIORITY_HIGHEST` (Mach importance 9), so the watcher skipped it and
  promoted a minor background thread instead. A line as version 25 wrote it goes with its comment,
  and a changed or commented-out line stays as it is.
  Version 29 takes out ten unpromoted switches of 0.2.3-dev.8 (#479,
  [ADR 0039](docs/adr/0039-0.2.3-is-the-build-i-played-on-dev.8.md)): my FEX's six
  (`FEX_MEMCPYTAIL=1`, `FEX_BITTESTFOLD=1`, `FEX_COPYPROP=1`, `FEX_INLINERETELIDE=1`,
  `FEX_INDIRECTCALLCACHE=1`, `FEX_SUSPENDWITHOUTPOLL=1`), the addon's two
  (`GW2_UI_SCALE_BARGE_CS=1`, `GW2_UI_SCALE_FAST_QPC=1`), my `ntdll.so`'s `WINE_HEAT_APFLG=1` and my
  FEX's `FEX_HOSTFEATURES=enableapflg` (now joined onto `FEX_HOSTFEATURES` whenever
  `WINE_HEAT_APFLG=1` is active too). The game's
  rule has all ten in every build now. A line as
  version 28 wrote it goes with its comment, a changed line stays and wins, and one I commented out
  becomes `FEX_HOSTFEATURES=disableapflg` or `NAME=0` under a comment, so it stays off.
  Versions 30 and 31 add six lines, each going in only while its file is in place and names it:
  `WINE_HEAT_ALERT_PARK=1` (#517), `WINE_HEAT_SEM_ONE_SPIN=20` (#519) and `WINE_HEAT_SPIN_ISB=1`
  (#527) of my `ntdll.so`, and `FEX_INLINECALLS_FALLTHROUGH=1` (#518), `FEX_TIGHT_CAS=1` (#522) and
  `FEX_INLINECALLS_SMALL=16` (#528) of my FEX. The comment above each line in the file says what it does.
  Version 32 adds `GW2_UI_SCALE_QUEUE_PROBE=1` (#551,
  [ADR 0041](docs/adr/0041-the-addon-counts-a-busy-queue-before-i-replace-its-lock.md)), a
  measurement: the interface addon counts the entries the job workers append to one busy queue
  between two drains, and whether an append ever overlaps a drain, and writes both into
  `gw2-ui-scale.log`. It goes in on the addon's terms above, and a release never has it.
  Version 33 takes the probe out again and adds `GW2_UI_SCALE_QUEUE_LOCKFREE=1` (#555,
  [ADR 0043](docs/adr/0043-the-addon-gives-the-busy-queue-a-lock-free-pool.md)): the interface addon
  gives each entry of that queue a slot of a fixed pool with one atomic increment instead of the
  queue's lock, and logs its counts to the same file. It goes in on the same terms, and a release never
  has it. The probe's line as version 32 wrote it goes with its comment, and a changed or commented-out
  line stays as it is. The two patch the same functions, so with both on the probe stays out.
  A row whose variable a line of the file sets, *Faster locks* with the file's
  `WINE_HEAT_SPIN`, is greyed while that line is there, since the file's entry wins. A line of the table goes in only while the file of mine that
  reads it is in place and has the switch: the `switches:` line of my `ntdll.so`'s,
  `winemac.so`'s or FEX's `VERSION` (a `VERSION` without that line names none), or the variable's
  name as a string in the interface addon's `version.dll` in the game folder.
  `FEX_DYNAMICL1CACHE` is FEX's own and went in with either FEX until version 24. While the rule can start my
  `ntdll.so`'s sampler (`WINE_HEAT_PROF=on` or `=1`, or `WINE_HEAT_CONTROL`, whose file can say
  `prof=on` in a session, in a line of the file or of any rule of `compatdb.local`) and my
  FEX, whose `VERSION` names `FEX_ENTRYHEADERLOOKUP`, is in the engine, the game's rule ends with
  `FEX_ENTRYHEADERLOOKUP=0`, in a release too. A `compatdb.local` rule for `Gw2-64.exe` that sets
  it comes after the app's rule and wins; one for `exe=*` comes before it and doesn't. With that switch
  on, which my FEX's default is since #266, FEX no longer stores the block a thread entered last,
  which the sampler reads. A `FEX_ENTRYHEADERLOOKUP` line of the file stays out then. Version 6 adds
  `FEX_LEA32BITADDS=1`, `FEX_SIGNEXTENDINGLOADS=1` (#164), `FEX_ENTRYCOMPILELOCK=1` (#165)
  and `FEX_HOSTFEATURES=disableavx` (#118). My FEX's
  `VERSION` names fork-added `FEX_HOSTFEATURES` values on its `switches:` line
  (`FEX_HOSTFEATURES=disableavx` and, from #397 on, `FEX_HOSTFEATURES=enableapflg`): each
  fork-gated feature requires its own word there (so an older FEX build without `enableapflg`
  leaves `enableapflg` and `disableapflg` out while still accepting `disableavx`, `enableavx` and
  upstream items such as `enableafp`).
  FEX reads `FEX_HOSTFEATURES` as a comma list, but in the rules a later entry for a variable
  replaces the earlier one. So the file's `FEX_HOSTFEATURES` lines go in as one entry, their items
  joined in order (`disableavx,enableafp`); of `enableavx` and `disableavx` the later one stays,
  since FEX refuses a value with both. Since version 24 the rule's own value (`disableavx`, or
  `disableavx,enableapflg` since version 29 when `WINE_HEAT_APFLG=1` is active too) comes first in
  that join, and the entry replaces the rule's. A rule of `compatdb.local` for `Gw2-64.exe` that
  sets it comes after the app's and replaces that entry, and the app doesn't write that file. The
  file's `FEX_HOSTFEATURES` lines then stay out, and the reason names the value to write in
  `compatdb.local` for both.
  The log says at each
  start what stays out and why, and `status` prints `dev_switches=` and `dev_switches_out=`.
- A `compatdb.local` that I put in the app's folder is appended, for trying FEX switches
  such as `exe=Gw2-64.exe;env=FEX_HOSTFEATURES=disableavx`. Nothing in the app writes it, and
  Collect Logs includes it. It comes last, so a line of it wins over the app's. Only its `env=DXMT_*`
  entries stay out of the rules, since nothing reads them, and the log says so at the start.

The engine's built-in rules already give every process the tree Mullion is in, DPI awareness, raw mouse input from
GameController, faked display mode changes, which the app's rules turn off, and FEX's reduced x87
precision. The `compatdb` check on GitHub's runners reads each
text the sandbox suite pins (`scripts/compatdb-check/rules`) with Mach9 0.8.1's `compatdb-core` and
checks that it writes back byte for byte. Only `app-icon.rules` has `WINE_MAC_APP_ICON` and the game's bundle: the
suite moves the app's icon files and that bundle away for the others.

A setting change that only changes the rules or `mullion.conf` takes effect at the next game start.
One that changes the environment, the registry or the engine's files (`ncpu`, `debug`, `retina`,
`wine`, `macdrv`, `fex`) waits until the session's Wine has ended.

The other settings:

| Key | Sets |
|---|---|
| `account` | how Play signs in: `steam` through Steam for Mac, `arenanet` with the launcher's own login. Without a line it follows the way the game was installed (`route` in `state`), so an update from 0.2 keeps working |
| `retina` | `RetinaMode` in the bottle's `user.reg` |
| `fpscap` | `d3d11.preferredMaxFrameRate` in `mullion.conf` |
| `ncpu` | `WINENCPU`, bounded by `sysctl hw.logicalcpu` |
| `uiscale` | the addon files in the game folder, and its ini's `enabled=1`, or `enabled=0` while the addon is there for its import bodies or the launcher's size alone |
| `uiscale_size`, `uiscale_sans`, `uiscale_cinema` | the addon's ini: `scale`, `sans=cronos` or `keep`, `cinema=1` |
| `imports` | on (the default): the addon's ini says `imports=1`, and the addon is in the game folder with *Larger interface* off too. Off: `imports=0`, and with *Larger interface* off no addon. No row in Settings ([Larger interface](#larger-interface)) |
| `launcher` | the addon's ini: `launcher=1.5`, `1.75` or `2` while *Retina resolution* is on, else `launcher=0`, and the addon in the game folder for it alone with *Larger interface* and `imports` off. `set retina` writes it too |
| `reshade` | ReShade's files in the game folder; the game's compatdb rule gives `d3dcompiler_47` as `n,b` while a ReShade is there |

The script writes registry settings straight into the bottle's `user.reg`, as SWTOR on Mac does.
It only does that while no Wine session of the bottle runs or starts. The write takes the session's
lock, so if a game session holds it, the change waits for the next Play that finds the bottle idle.

## What Play does

```mermaid
sequenceDiagram
    participant W as Window
    participant P as gw2om.sh play
    participant S as Steam for Mac
    participant G as Gw2-64.exe
    participant X as Session watcher
    W->>P: Play
    P->>S: gw2-steam-probe --preflight, with a Steam account
    P->>S: open it hidden, if it only isn't running, and ask again
    S-->>P: running, signed in, has the game
    P->>P: take the session lock
    P->>P: write registry, Mullion's options and compatdb rules
    P->>G: Gw2-64.exe -provider Steam
    P->>X: start the watcher, hand it the lock
    G->>S: sign in, through gw2steamclient
    X->>X: wait up to 15 minutes for the game
    G-->>X: the game quits
    X->>X: wait 30 seconds in case it restarts
    X->>X: wait for the bottle's Wine to end, put the registry value back
```

`gw2om.sh play` runs `Gw2-64.exe -provider Steam <launch options>` for a Steam account, and
`Gw2-64.exe <launch options>` for an ArenaNet one or with `-provider Portal` in the launch options.
No Windows `steam.exe` ever starts. It also writes `session.env` and rotates the logs when no session
runs. `session.env` records the engine and its Wine and FEX commits, Mullion's version and commit, the
`ntdll.so` and `winemac.so` the session loads (`LIB_wine`, `LIB_macdrv`: mine or the engine's,
its commit and sha256), the FEX it loads (`LIB_fex`: `mine <commit> <sha256>` or `engine`), my
`gw2steamclient` (`LIB_gw2steamclient`), how the game signs in (`SIGN_IN`) and whether the session has
the overlay (`BUY_GEMS`), the settings, the environment and the rules.

### Steam for Mac

`gw2om.sh steam-status` runs the app's helper, `gw2-steam-probe --preflight`, and prints
`steam_status` and `steam_reason`. The helper checks that `/Applications/Steam.app` is as Valve signed
it, asks the Steam that runs whether someone is signed in and has the game, and never asks for a
ticket. `status` prints `steam_status` too, and gives the helper 3 seconds.

While a session runs, both say `ok` and start no helper: it signs up with Steam under the game's app
id, and when it ends Steam stops following the game. `.steam-lock` in the logs folder keeps a check
and a game's start apart. Play waits for a check that is under way, then holds the lock until its
watcher follows the session.

| `steam_status` | Means |
|---|---|
| `ok` | Steam can serve the game |
| `not_installed` | no Steam in the Applications folder |
| `not_setup` | Steam hasn't finished its first update |
| `not_running` | Steam is as Valve signed it, but isn't open or doesn't take connections yet |
| `not_signed_in` | nobody is signed in |
| `not_subscribed` | the account doesn't have Guild Wars 2 |
| `untrusted` | the app there isn't as Valve signed it |
| `error` | anything else, such as a Steam that doesn't answer |

`play` and `install steam` need `ok`. On `not_running` they start Steam once, with
`open -g -j -a /Applications/Steam.app --args -silent`, and ask again every second for up to 45
seconds. A Steam they started may answer `not_signed_in` for 10 seconds, while its saved login
connects. Every other answer ends the command at once with `steam_reason`.

The game loads Steam's client library from the path in
`HKCU\Software\Valve\Steam\ActiveProcess\SteamClientDll64`. For a Steam session Play puts my
`gw2steamclient` there, `C:\windows\system32\gw2steamclient.dll`, whose Unix half,
`lib/wine/aarch64-unix/gw2steamclient.so`, talks to Steam for Mac. Wine finds that half only with a
copy of the DLL in the engine's `lib/wine/aarch64-windows` too. Play writes what was there before
to `steamclient-was` in the app's folder, and the watcher puts that back once the session's Wine has
ended. If the watcher was killed, the next `play`, `repair` or install does it. Install, Repair and
Play put all three files in place. A build of the app without `gw2steamclient` refuses to play with a
Steam account and says so. Why it works this way is in [ADR
0057](docs/adr/0057-native-macos-steam-direct-cutover.md).

### The session

Play refuses while a `Gw2-64.exe` of another app runs, such as 0.1.x's or a Mach9.app's: one
account, one login. While this bottle's game runs, Play brings it to the front instead. Every Wine
process here runs as the engine's loader, `app.mach9.loader`, or as mine,
`cz.jandrly.gw2onmac.game`, so the window finds the game by the pid that `status` and
`session-status` print as `game_pid`.

One session runs at a time. The session's lock is a kernel `flock` on `.session.lock`, taken by the
app's helper `helpers/sessionlock`. Play takes it before it writes registry settings, and passes it to the
watcher, `gw2om.sh watch-session`, which it starts detached so the window can quit. The lock ends
with the watcher, so nothing stale is left behind. After Play writes the first version of the
`session` file, the watcher is its only writer. A second Play appends a `join` request to
`session.req`, and the watcher applies requests in order.

The watcher follows the engine's own processes. It waits up to 15 minutes for `Gw2-64.exe`. When the
game quits it waits 30 seconds, since the patcher or a restart may start the game again. After a Steam
session it then gives the bottle's Wine 20 seconds to end and puts the registry value back. It starts
nothing, and it never quits Steam for Mac.

A second Play during a session joins it. That happens while the game starts, or in the grace after it
quit. The second Play waits until the watcher has the request, and the watcher waits for the game
again. Once the session is ending, Play waits for it and starts one of its own. If the watcher doesn't
answer, Play starts nothing and asks you to try again in a few seconds.

The `session` file's `stage` is one of `waiting_game`, `playing`, `grace`, `ending` or `done`, with a
`result`. The watcher logs to `install.log` under `---- session`, and Uninstall stops it.

### The start's stages

Before a session `play` prepares the game's shaders, when Mullion's build has `mullion-prewarm.exe`
and there is a list of them: the recipes Mullion recorded in earlier sessions, or a seed the app pins
(`SHADER_SEED_SHA256`, none yet). The window shows *Preparing shaders* with a count, and *Skip*
(`gw2om.sh skip-prewarm`) goes on to the game at once. It runs again only when something in
`.prewarm-stamp` has changed: macOS, the Mac, Mullion, the loader, the seed or the game's files. A
failure is a line in `install.log`, with the helper's messages in `prewarm.log`, and the game starts
(`docs/adr/0061`).

The window polls `gw2om.sh session-status` once a second while a session runs. It prints `stage`,
`elapsed`, `game_elapsed`, `route`, `game`, `game_pid` and `watching`. The stages
come from these signals:

| Stage | Detected by |
|---|---|
| Starting Guild Wars 2 | a start is under way, or `Gw2-64.exe` runs |
| Playing | Mullion's log for this session has the device (`Using feature level`) |

`status` prints `session=live` while the watcher waits for the game, follows it or sits in the grace,
which is how the window picks a session up when it opens. A Play that joins a session restarts the
stages with `session-status --since <time>`.

## Game Mode

macOS turns Game Mode on only for a process whose executable sits in a bundle with
`LSSupportsGameMode`. On this engine every Wine process runs as the loader in `wine.app`, whose
`Info.plist` carries `LSSupportsGameMode`, `GCSupportsGameMode` and the games category, so the app
has nothing to switch. The banner's icon comes from `Guild Wars 2.app` ([My loader](#my-loader)). `status` prints `gamemode=engine`. Settings has no row for it since #269. Whether the game gets Game Mode
when the script starts it, rather than Launch Services, is still to be seen in play.

## Raw mouse-look in the driver

Raw mouse-look is SWTOR on Mac's port of SWGL on Mac's two mouse patches. The stock driver moves
the real pointer for each of the game's re-centring `SetCursorPos` calls, and those moves reach the
game once per screen refresh. With `RawMouseWhenCursorHidden=y`, an input thread in the driver
reads GameController's `GCMouse` and sends the moves to the Wine server as relative motion while the
macOS pointer stays still. `GCMouse` reports the mouse's own counts, so the driver measures their
ratio to the pointer's moves while you turn, and sends them at that ratio times
`RawMouseGameControllerScale`. Until the first measurement, and for devices `GCMouse` doesn't
report, it sends the pointer's moves. The driver hides the pointer with a blank cursor image. Turning
the cursor off would drop the game out of direct presentation. The SWG-specific
`IgnoreStaleCursorWarps` stays off.

The same driver build carries SWTOR on Mac's game keys by keyboard position,
with the `PhysicalKeyboard` value. It does nothing unless the
registry turns it on, and this app never does.

## How addons load

```mermaid
flowchart LR
    game["Gw2-64.exe"] -->|"native first"| addon["d3d11.dll in the game folder<br/>arcdps or another addon"]
    addon -->|"loads"| sys["system32\d3d11.dll<br/>Wine's built-in"]
    sys -->|"compatdb rule"| mullion["Mullion d3d11.dll"]
    mullion --> wm["winemetal"] --> metal["Metal"]
    game -.->|"no addon"| sys
```

While a `d3d11.dll` or `dxgi.dll` is next to `Gw2-64.exe`, the game's compatdb rule gives it `d3d11`
and `dxgi` as `n,b`, so that addon loads first. The addon then loads `system32\d3d11.dll`, Wine's built-in,
which the compatdb points at the tree Mullion is in. I checked the chain on 2026-11-08, still with DXMT, with arcdps
1.2026.1023.2303. arcdps loaded system32's `d3d11.dll`, that loaded `winemetal.dll`, and a device
came up.
Without an addon the game gets the built-in directly. The launcher keeps Wine's default
order.

`rundll32.exe` gets the same `d3d11` and `dxgi` as `n,b` while an addon's `d3d11.dll` or
`dxgi.dll` is in the game folder (arcdps, also at `addons/arcdps/chain/d3d11.dll`, a ReShade,
Nexus), and its rule goes when the last one does. arcdps does part of its work in `rundll32` with
its own DLL: its crash window (`c_exceptionerrormsg`) and very likely its update
(`c_closeandupdate`). In Wine's default order `rundll32` would load Wine's own `d3d11` in place of
that file, because arcdps's version information names no company (Wine's `version_heuristics`).
The entry point would then be missing, and after a crash the game would close without a word
(#155, #209).

arcdps updates itself, so the app can't recognise it by hash. A `d3d11.dll` or `dxgi.dll` next to
`Gw2-64.exe`, or `addons/arcdps/chain/d3d11.dll`, counts as
arcdps when it's a PE whose export directory lists `addextension2`, arcdps's extension API, and the
file names arcdps. Other addons may mention arcdps and look up its exports, but they don't export
them. `gw2om.sh set arcdps on|off` does the switching. It takes the session's lock like the registry
writes, so it refuses while a session runs. `status` and `settings` print `arcdps_state`, which is
`on`, `off`, `foreign` with the file in `arcdps_foreign`, or `nogame`, and `arcdps_dll`, where
arcdps is. `GW2_ON_MAC_ARCDPS_URL` points the download elsewhere for tests.

ReShade is the app's when the file is the pinned `ReShade64.dll`, by sha256. Any other DLL that
exports `ReShadeRegisterAddon` is a ReShade the app didn't place, and it stays as it is.
`gw2om.sh set reshade on|off` takes the same lock. `status` and `settings` print `reshade_state`
(`on`, `off`, `foreign`, `blocked` or `nogame`), `reshade_version`, `reshade_dll`,
`reshade_blocker`, `reshade_folder` and `addons_layout`. ReShade finds its folder through the
`ReShade.ini` next to `Gw2-64.exe`, whose `[INSTALL] BasePath` ReShade reads before anything else,
and loads `d3dcompiler_47.dll` by name, so `d3dcompiler_47` as `n,b` in the game's compatdb rule
makes it take the compiler next to the game. With both addons in, `addon_dll` gives ReShade `d3d11.dll` and arcdps
`addons/arcdps/chain/d3d11.dll`, and `proxy_sync` keeps ReShade's `[PROXY]` keys on exactly while
both files are in place. Next to ReShade, arcdps as `dxgi.dll` in the game folder didn't load in
my sessions, because `system32\dxgi.dll` was already loaded when ReShade started.

`GW2_ON_MAC_ADDONS_LAYOUT=exclusive` makes each switch refuse while the other addon is in.
`gw2om.sh reshade import <path>...` does the import, and `gw2om.sh reshade use
<preset>` makes a preset the one ReShade starts with. The `GW2_ON_MAC_RESHADE_*`,
`GW2_ON_MAC_COMPILER_*` and `GW2_ON_MAC_SWEETFX_URL` variables point the downloads elsewhere for
tests.

## Engine updates

An app update with another build of Mullion finds the earlier one in the engine's tree, or 0.2.x's
DXMT (`graphics=switch`, `mullion_tree=old`), and the next Play or
Repair puts the new one in, made again from the engine's own tree ([Mullion in the
engine](#mullion-in-the-engine)). A new engine comes with new
pins in `gw2om.sh`, and Repair or *Reinstall the engine* unpacks it.

`gw2om.sh status` says in `engine_sync` what the engine needs, so the window never asks for a Repair
the next Play makes needless:

| `engine_sync` | Means | The window |
|---|---|---|
| `ok` | everything of the engine is as this app puts it | *Ready* |
| `needs_sync` | pieces of this app's wait for the next Play, as after an update of the app, or the engine is an earlier one of mine | *Ready*; an earlier engine is replaced by itself at once |
| `needs_repair` | the engine, or a file Play needs, is missing, damaged or unknown | *Repair the engine* |

Without an install it is empty.

### The install lock

`.lock` holds its owner's pid and keeps installs, repairs, uninstalls and settings changes apart. Creating it, taking over one whose process is gone, and removing it all happen under
`.lock-claim`, a kernel lock taken through the same `sessionlock` helper. Only the owner removes
the lock. `.lock-claim` lives in the logs folder, which Uninstall keeps, so it's always the same
file. Each contender holds the claim only for those steps and releases it before anything else runs,
so Wine never inherits it. A contender waits up to 5 seconds for the claim, which
`GW2_ON_MAC_LOCK_WAIT` changes.

Repair and *Reinstall the engine* take the install lock first, then the session lock without
waiting. They check for Wine processes and read the engine's version under both locks and keep
them through cleanup on failure. Without the session helper, both commands and Play
refuse to start.

A second Play can launch while the watcher holds the session lock. To cover the
instant the watcher quits, every engine change takes `.launch-lock` in the logs folder
after the session lock. Play takes it before checking the engine again and keeps it
until the new process appears in the engine or exits. Neither lock goes to Wine.

## Logs in depth

Collect Logs is SWTOR on Mac's `collect-logs.sh` adapted to this app's files, with the same
redaction, crash reports, unified-log GPU errors and leak check.

The session report, `Resources/session-report.sh [--keep] [--from S] [--to S] [log]`, sums up the
last session from its record, `session.env`, and the logs:

- when arcdps caught a crash that ended the session (its `arcdps_lastcrash.log` in the game
  folder is from after Play), one line with what it caught: the game's assertion, as `intercepted
  gw2 assertion "frameId", file "...\FrApi.cpp", line 2289`, or an exception with its code
- which Mullion ran, its version and commit, its options from `mullion.conf`, and what its log says:
  the Direct3D feature level, how many warnings and errors, and the last error. Mullion logs no frame
  rate, frame times, hitches or compile waits, and the report says they aren't measured
- the files Mullion left since the session started: `<exe>.flight`, what the GPU had last when it
  failed, and `mullion-<pid>.diag`, a profile for Mullion's own `tools/mullion-diag`
- ReShade and arcdps as the session started, from `session.env`
- which `ntdll.so` ran and its switches, and with Debug logging the game thread's row of the
  session's heat log, a second. The game thread is the thread with the most semaphore releases: it
  hands the job workers their jobs, about 49,000 a second, and the workers make a few thousand
- the same thread's server requests from `heat-requests-<pid>.log`, which my `ntdll.so` writes
  next to the heat log: its twelve busiest requests by count with their time, and the
  `set_cursor`, `get_message`, `message` and `set_queue_mask` splits, as totals and a second. My
  dumper appends the game thread's block every 5 seconds and at exit, and the report sums the game thread's blocks that
  lie wholly inside the heat log's run, or inside `--from <s> --to <s>` (seconds since the game
  started). It says how many blocks it counted and the seconds they cover, so a block across an
  edge shows as missing time
- from a heat log whose rows end in the thread's start address and name (jdrly/gw2-on-mac#99):
  the game thread's counters a second and a frame, its timers (`lock_ms`, `wait_ms`, `wake_ms`,
  `alert_ms`, `server_ms`) as milliseconds a frame, and its lock and wait sleeps by length. For
  the whole run they come from the heat log's totals, which include loading, and
  with `--from` or `--to` from the game thread's blocks in the interval. The
  frames are its `select` requests, since GW2 polls its socket once a frame. Also the job workers
  summed in one line, and the request tables of the two other threads the log follows, under their
  names and start addresses
- FEX's counters, from the `fex` lines my `ntdll.so` puts into the same blocks, for each thread
  that has them, the game thread first: the time spent compiling and the blocks compiled, lookup
  cache misses and the time on the cache's lock, writes to code pages (SMC) and signal time, in
  all; compile time and misses a second, as the median of the blocks and the highest one; and the
  compile bursts, each run of blocks where compiling took over 10% of the time, with its start,
  length and blocks compiled. A block without counters ends a burst. The first burst is the
  game's start. A later one of similar size is FEX throwing its code away, or a new map. Counters
  the report has no words for are summed under their own names. A thread FEX had no slot for says
  so, with how many slots are in use. A line my `ntdll.so` wrote instead of counters is printed
  whole
- with Debug logging, whether FEX said in `wine.log` that it uses hardware TSO, the Mac's own x86
  memory ordering, and how many lines FEX wrote there, how many a second from Play to the log's
  last line, and how many were errors
- which `winemac.so` ran and its switches, and with Debug logging the last `macsurface` line of
  the launcher's window from `wine.log`. The launcher's is the window with the most flushes, about
  40 a second, since the game draws with Metal
- with *Fullscreen in its own Space* on, or `NATIVEFS:` lines in `wine.log`, whether my driver read the
  option (`NATIVEFS: on`), its entries into and exits from the game's own Space by reason, its
  failures and the longest transition, as SWTOR on Mac's report has them, with a warning for an
  enter that never finished, a window stuck in the Space, a fight over the window's size, or the
  setting on without the driver's `on`
- "FEX that ran": my FEX with its commit or the engine's own, and the `FEX_*` entries of the game's
  rule
- in a development build, the lines of `dev-switches.conf` the game's rule had (`DEV_SWITCHES` in
  `session.env`), and those it left out, each with why (`DEV_SWITCHES_OUT`)
- for each `vmmap` file taken since the session started: the minutes in, the footprint, FEX's
  code buffers (`rwx/rwx` regions of 16 MB or more) by size, any smaller `rwx/rwx` regions (64K
  suspend scratch buffers), and how often FEX threw its code away, as "16M full, 32M full, 64M
  25.4M resident; FEX has thrown its code away 2 times"

`gw2om.sh vmmap` takes such a file from Terminal, and Collect Logs takes one too while the game
runs. It runs `/usr/bin/vmmap` only on the `Gw2-64.exe` of this app's engine, the one `status`
names as `game_pid`, and keeps of its output the header through `Physical footprint (peak)`, the
regions that are `rwx/rwx` and the summary. FEX's code buffers are `rwx/rwx` regions of 16 MB or
more; smaller `rwx/rwx` regions are 64K suspend scratch buffers (with `FEX_SUSPENDWITHOUTPOLL=1`)
and are reported separately. How often FEX threw its code away comes from `code_buffer_moves` in
the process's request log when present, and otherwise from the code buffer count less one (FEX
starts a new buffer twice the size, up to 128 MB, each time it discards its code). The full region
list of an 8 GB game is about 50,000 lines, and nothing reads it. `vmmap` stops the game while it
reads it, so nothing takes one on a timer. The file's first line has the game's pid, its seconds
since start and how long `vmmap` took, which is the longest the game can have stood still.

# Development

## Building

You need Xcode 27, for the macOS 27 SDK. The app targets macOS 26.0, as 0.1.x does, so that it
opens below the engine's 27.0 and says why it can't run there (ADR 0021). The engine's minimum is
`MACOS_MIN` in `src/gw2om.sh`, and the code reads it from there.

```sh
scripts/stage-components.sh    # copy Mullion, my ntdll.so, winemac.so and FEX and the addon into prebuilt/
./build.sh                     # build dist/GW2 on Mac.app, ad-hoc signed
./build.sh --fast              # the same, with what hasn't changed reused
./build.sh --sign              # --fast, then a copy signed with my Developer ID in dist/signed/
./build.sh --test-model        # --fast, then the launcher's own checks (see Testing)
```

On this branch the app bundles Mullion and the interface addon, and, when there is one of each, my
`ntdll.so`, `winemac.so`, `gw2steamclient`, FEX and KosmicKrisp, all built
for the arm64 engine. 0.1.x's Wine pieces stay on
`main`; `build.sh` doesn't need them and `stage-components.sh` doesn't stage them.

Every build of this branch, a dev build and a release candidate too, is `GW2 on Mac.app` with the
bundle id `cz.jandrly.gw2onmac`, as 0.1.x is, and replaces whatever `GW2 on Mac.app` is in
`/Applications`. Keep 0.1.4's DMG at hand. The app's name and file name are `APP_NAME` at the top
of `src/gw2om.sh` and `collect-logs.sh` and `appName` in `src/native/launcher/GW2Profile.swift`. The
folders' name, *GW2 on Mac arm64*, is `APP_FOLDER` in those two scripts and `session-report.sh`, and
`appFolder` in `GW2Profile.swift`. A text that names one of the folders gives the folder's real name.

**Where Mullion comes from.** [jdrly/mullion](https://github.com/jdrly/mullion)'s CI builds it for
this engine, against Mach9's `-dev` archive, and publishes it as the asset
`mullion-gw2-<commit>.tar.xz` of the pre-release `gw2-builds`: `aarch64-windows/` and
`i386-windows/` with `d3d11`, `dxgi`, `d3d10core` and `winemetal.dll`, `aarch64-unix/winemetal.so`,
and `VERSION`, `LICENSE` and `NOTICES`. `VERSION`'s first line is the version, as `git describe`
writes it, and the lines `commit:` and `engine:` name the commit and the engine.
`stage-components.sh` copies that build, unpacked, from `work/mullion-arm64/install` in the
workspace (`MULLION_BUILD` overrides it) and writes the record `prebuilt/mullion/SHA256SUMS`, every
file's sha256. It refuses a build for another engine than `ENGINE_DEV_SHA256`, with a file missing
or one too many (`aarch64-windows/mullion-prewarm.exe` may be there or not), with a link in it, or whose `winemetal.so` has no valid signature, and with
`MULLION_COMMIT` set, a build of another commit. `build.sh` refuses a `prebuilt/mullion` with a file
that doesn't match the record, or one the record doesn't name. No build goes without Mullion, and
there is no stand-in for it.

**Where my ntdll.so comes from.** My Wine fork's `GW2` workflow builds it for this engine (#40)
and publishes each commit's build as the asset `ntdll-arm64-<commit>.tar.xz` of jdrly/wine's
pre-release `arm64-builds`: `ntdll.so`, `VERSION`, `COPYING.LIB` and `LICENSE`. `VERSION` has the
lines `commit: <full sha>`, `engine: … sha256 <the engine tarball's>` and `ntdll.so: sha256 <the
file's>`. `stage-components.sh` copies it, unpacked, from `work/ntdll-arm64/install` in the
workspace (`NTDLL_BUILD` overrides it) and writes `prebuilt/ntdll/SHA256SUMS`. It refuses a build
for another engine than `ENGINE_SHA256` (a `VERSION` without an `engine:` line counts as built for
Mach9 0.3.1, and the refusal names the engine the record names) or on another base than `ENGINE_WINE` (`VERSION`'s `base:`
line), an `ntdll.so` that isn't the file its `VERSION` names or
has no valid signature, and with `WINE_COMMIT` set, a build of another commit or none. Without a
build and without `WINE_COMMIT` it stages no `ntdll/`, and the app leaves the engine's own in
place. `build.sh` refuses a `prebuilt/ntdll` that doesn't match its record.

**Where my winemac.so comes from.** The same workflow builds it from the same commit and publishes
it next to the `ntdll` archive as `macdrv-arm64-<commit>.tar.xz` (#57): `winemac.so`, `VERSION`,
`COPYING.LIB` and `LICENSE`, with `winemac.so: sha256 <the file's>` in `VERSION`. Staging takes
them from `work/macdrv-arm64/install` (`MACDRV_BUILD`) into `prebuilt/macdrv` and refuses any
archive that carries or declares a `win32u.so` from before jdrly/wine#60. `MACDRV_COMMIT` asks for
a commit as `WINE_COMMIT` does. `build.sh` refuses a `prebuilt/macdrv`
that doesn't match its record.

**Where my gw2steamclient comes from.** The same workflow builds my Steam adapter and publishes it
as `gw2steamclient-arm64-<commit>.tar.xz` (#652): `gw2steamclient.dll` (ARM64X PE),
`gw2steamclient.so`, `VERSION`, `COPYING.LIB` and `LICENSE`. `VERSION` has `commit:`, `engine:` and
a `<sha256>  <file>` line for each file, and no `base:` line. Staging takes them from
`work/gw2steamclient-arm64/install` (`GW2STEAMCLIENT_BUILD`) into `prebuilt/gw2steamclient` and
refuses another engine, a file that isn't the one its `VERSION` names or a `.so` without a valid
signature. `WINE_COMMIT` checks its commit when it's there, and `GW2STEAMCLIENT_COMMIT` requires it.
The app carries it in `components/gw2steamclient`, and Play uses it for a Steam account
([Steam for Mac](#steam-for-mac)).

**Where my dwrite.dll comes from.** `prebuilt.lock` pins none yet. With `dwrite_url=` and
`dwrite_sha256=` there, staging fetches jdrly/wine's asset `dwrite-arm64-<commit>.tar.xz`: `dwrite.dll`
(ARM64X PE), `VERSION` (with `commit:`, `base:`, `engine:` and `dwrite.dll: sha256`), `COPYING.LIB` and
`LICENSE`. From the workspace it takes them from `work/dwrite-arm64/install` (`DWRITE_BUILD`). The checks
are `ntdll.so`'s, without a signature, which a PE file doesn't have. `WINE_COMMIT` checks its commit when
it's there, and `DWRITE_COMMIT` requires it. It gets no stand-in, and without it the app is the same as
before. The Dev build workflow doesn't fetch it.

**Where my FEX comes from.** My FEX fork's `GW2` workflow builds it for this engine (#109) and
publishes each push to its `gw2-on-mac` as the asset `fex-arm64-<commit>.tar.xz` of jdrly/FEX's
pre-release `arm64-builds`: `aarch64-windows/` with `libarm64ecfex.dll` and `libwow64fex.dll`,
`aarch64-unix/` with their `.so` halves, `VERSION`, `LICENSE` (MIT) and `NOTICES`, the licences of
what FEX links. `VERSION` has the lines `commit: <full sha>`, `switches: <FEX_* options>`, `base:
<the engine's FEX commit>`, `engine: … sha256 <the engine tarball's>` and `<file>: sha256 <the
file's>` for each file. `stage-components.sh` copies the x86_64 half, `VERSION`, `LICENSE` and
`NOTICES` from `work/fex-arm64/install` (`FEX_BUILD`) into `prebuilt/fex`. It refuses a build for
another engine than `ENGINE_SHA256` or on another base than `ENGINE_FEX`, a file that isn't the one
its `VERSION` names, a `libarm64ecfex.so` without a valid signature, and with `FEX_COMMIT` set, a
build of another commit or none. `build.sh` refuses a `prebuilt/fex` that doesn't match its record.

**Where my KosmicKrisp comes from.** My Mesa fork's `GW2` workflow builds it for this engine and
publishes each push to its `gw2-on-mac` as the asset `kosmickrisp-arm64-<commit>.tar.xz` of
jdrly/mesa's pre-release `arm64-builds`: the dylib, its ICD manifest, `LICENSE.rst` and `VERSION`,
with `commit:`, `base: <the engine's Mesa commit>`, `engine: … sha256 <the engine tarball's>` and
`libvulkan_kosmickrisp.dylib: sha256 <the file's>`. `stage-components.sh` copies the dylib,
`VERSION` and `LICENSE.rst` from `work/kosmickrisp-arm64/install` (`KK_BUILD`) into
`prebuilt/kosmickrisp`, or fetches the asset `prebuilt.lock` pins with `kosmickrisp_url=` and
`kosmickrisp_sha256=`. It refuses another engine, another base than `ENGINE_MESA`, a dylib that
isn't the one its `VERSION` names or has no valid signature, and with `KK_COMMIT` set, a build of
another commit or none.

**Where the addon comes from.** `stage-components.sh` copies `version.dll` and
`gw2-ui-scale.ini` from `GW2_ON_MAC_WORKSPACE`, by default `../gw2-on-mac` next to this checkout,
at `work/ui-scale/build`. `UISCALE_BUILD` overrides that. The DLL must carry the addon's marker
string. The script changes nothing in the workspace. Git ignores `prebuilt/`.

**Without the workspace.** A checkout without my workspace, like a GitHub runner, can't copy
anything, so `stage-components.sh` downloads the components archive instead and keeps its
`ui-scale/`. It does that when `GW2_ON_MAC_WORKSPACE` doesn't exist, or with `--fetch`. An archive
from before Mullion has a `dxmt/` too, which is dropped. The archive
is a pre-release of this repository, tagged `components-<date>`. [`prebuilt.lock`](prebuilt.lock)
pins its tag, file name and sha256, and the script refuses a download or cached copy with another
sha256 before it unpacks anything. Mullion is a download of its own that the lock has to
pin, with `mullion_url=` and `mullion_sha256=`, and the commit in its name is the one its `VERSION`
has to name. My `ntdll.so` is another: with `ntdll_url=` and
`ntdll_sha256=` in `prebuilt.lock`, the script fetches jdrly/wine's asset, checks its sha256 the
same way and stages it as from the workspace. My `winemac.so` is the same with `macdrv_url=` and
`macdrv_sha256=`, my `gw2steamclient`
with `gw2steamclient_url=` and `gw2steamclient_sha256=`, my `dwrite.dll` with `dwrite_url=` and
`dwrite_sha256=`, my FEX with
`fex_url=` and `fex_sha256=`, and my KosmicKrisp with `kosmickrisp_url=` and `kosmickrisp_sha256=`.
`prebuilt.lock` pins the other seven today:
`components-2026-12-23-v081e` (`ui-scale` `version.dll`
`db34d4783f51` with `imports-only`, `launcher-size`, `barge_cs`, `fast_qpc`, `queue_probe` and
`queue_lockfree`, #555), Mullion at jdrly/mullion `ddbfa920212`, my `ntdll.so`,
`winemac.so` and `gw2steamclient` at jdrly/wine `50dc5aec5ca`, my FEX at
jdrly/FEX `24838156f30`, and my KosmicKrisp at jdrly/mesa `cde48b051b6`. `build.sh` checks `prebuilt/` like any other build.

Before I sign a stable release, `scripts/release.sh` runs `scripts/stage-components.sh --verify-release`
on the app's copy of `components/`. It unpacks the seven pinned archives separately, checks their
SHA-256 hashes, component records and engine compatibility, and compares every bundled file byte
for byte with the pinned copy, including Mullion and the interface addon. Signing changes Mach-O
bytes, so I check the signatures afterwards. Dev builds and release candidates keep their own
component choices.

`--pack <tag>` makes such an archive from `prebuilt/`, with `ui-scale/` alone, and writes
`prebuilt.lock` for it, keeping its `mullion_`, `ntdll_`, `macdrv_`, `gw2steamclient_`, `dwrite_`, `fex_` and
`kosmickrisp_` lines; README.md on
`main` says how I publish one.

**In a dev build.** The Dev build workflow ([Releasing](#releasing)) takes neither my workspace nor
the archive. It fetches Mullion's build of the commit I name, or of the one `prebuilt.lock` pins, into
`work/mullion-arm64/install`, builds the addon with `scripts/build-addon.sh` into
`work/ui-scale/build`, and stages both with the checkout as `GW2_ON_MAC_WORKSPACE` and
`MULLION_COMMIT` set, so staging refuses another commit's build. `STAGED_FROM` puts Mullion's commit and where
its files came from into the first line of `prebuilt/STAGED`. With a Wine commit it fetches my
fork's `ntdll.so` asset into `work/ntdll-arm64/install` and stages it with `WINE_COMMIT` set;
without one a dev build has none. A Mac driver commit does the same for `winemac.so`, into
`work/macdrv-arm64/install` with `MACDRV_COMMIT`, and a FEX commit for my FEX, from jdrly/FEX's
`arm64-builds` into `work/fex-arm64/install` with `FEX_COMMIT`. A dev build with my FEX starts on
it.

**The engine's source** is athei's: [athei/mach9](https://github.com/athei/mach9) and the
repositories its release page lists, each under its own licence. The app doesn't bundle any of it,
and changes only its Direct3D 11 driver and which `ntdll.so`, `winemac.so` and FEX are active
([Mullion in the engine](#mullion-in-the-engine), [My ntdll.so](#my-ntdllso), [My winemac.so](#my-winemacso), [My
FEX](#my-fex)). See [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).

**The interface addon** is this repository's own code in [`addon/ui-scale`](addon/ui-scale).
`scripts/build-addon.sh` builds `version.dll` with Homebrew's mingw-w64 (`brew install mingw-w64`)
into `work/ui-scale/build` and runs its native test. Staging takes the workspace's build of the
same source, which differs only in link timestamps, or this repository's with
`UISCALE_BUILD="$PWD/work/ui-scale/build"`. `build.sh` refuses an addon older than its source:
each setting in `addon/ui-scale/gw2-ui-scale.ini` has to be a `key=` line in the bundled ini and a
string in the bundled `version.dll`. `imports`, `barge_cs`, `fast_qpc`, `queue_lockfree`,
`queue_probe` and `launcher` stay commented in the shipped ini (gw2om.sh writes `launcher=` and
`imports=` into the game folder's ini and sets the switch env vars in the game's rule).
`components-2026-12-23-v081e` ships `version.dll` `db34d4783f51` with `imports-only`,
`launcher-size`, `barge_cs`, `fast_qpc`, `queue_probe` and `queue_lockfree`, and
`release.sh` refuses a release from 0.2.2 on without `imports-only` or from 0.2.3 on without
`launcher-size`. The script also builds `imports-stress.exe`, the stress test of the import bodies
and of the queue's probe and pool (`addon/ui-scale/test/stress.c`), which Checks runs under the
arm64 engine in the modes `addon/ui-scale/test/run-stress.sh` lists.

**What build.sh does.** It checks `prebuilt/` again, compiles `src/native/launcher/*.swift`, the
`procpaths`, `sessionlock` and `gw2-shader-extract` helpers and the Steam probe for arm64, and bundles Mullion, my Wine builds if
staged, the addon, the window's art and licences. It
downloads Sparkle at a pinned version and sha256, compiles in the launcher kit's sources from
[jdrly/onmac-io](https://github.com/jdrly/onmac-io) (`scripts/onmac-kit.sh` fetches the release
[`onmac-kit.lock`](onmac-kit.lock) pins and checks its every file on each build) with its font, and
compiles the four icons with actool.

- `GW2_ON_MAC_VERSION` sets the version, 0.3.0 by default. `X.Y.Z-dev.N` makes a development build,
  as in SWTOR on Mac, and `X.Y.Z-rc.N` a release candidate, N below 1000 in both. A release
  candidate is a development build in everything but its name: About and the release's title say
  "(release candidate)" after the version. Its `CFBundleVersion` sorts above
  every development build of the version and below the release (0.2.0-dev.23 is 0.1.9999.1023,
  0.2.0-rc.1 is 0.1.9999.2001). A plain `X.Y.Z` is a release. Any other form stops the build, and
  so do leading zeros, an X, Y or Z of 10000 or more, and a dev build or release candidate of 0.0.0.
- `GW2_ON_MAC_FEED_URL` and `GW2_ON_MAC_ED_PUBLIC_KEY` turn updates on. Without them Sparkle stays
  off, which is normal for local builds.

**The icons.** `src/AppIcon.icon` is the app's own, in `Assets.car` and a fallback `AppIcon.icns`, and
`src/art/DockIcons/` has the other three the player can choose for the Dock. All four are Icon Composer
documents that actool alone turns into icons. What each has to keep is in
[`src/art/ART.md`](src/art/ART.md).

## Testing

Tests never touch a real install, and never run while Wine, Steam or the game is open on my screen.

**On GitHub.** The Checks workflow ([`.github/workflows/checks.yml`](.github/workflows/checks.yml))
runs `lint`, `compatdb` and `changes` on every pull request and every push to `main` and `arm64`, on
GitHub's free Linux runners. Its macOS jobs run on NoMac's paid `nomac` (macOS 26.6, Xcode 27.2), and
only when I start them for a public release or a release candidate: `gh workflow run checks.yml --ref
arm64` runs all of them. `addon` starts Mach9's real Wine and needs macOS 27, so it is a workflow of its
own on Depot CI's paid `depot-macos-27` ([`.depot/workflows/addon.yml`](.depot/workflows/addon.yml)),
and starts by hand too: `depot ci dispatch --repo jdrly/gw2-on-mac --workflow addon.yml --ref arm64`.
Day to day I run what a change reaches on my Mac with `scripts/verify.sh`
([ADR 0060](docs/adr/0060-paid-mac-ci-is-for-releases-and-starts-by-hand.md)). Checks has read-only
access and no secrets, and its actions are pinned by commit. A new push to a pull request cancels the
run before.

- `lint`: `shellcheck -S warning` on the bash scripts, `actionlint` on the workflows, and
  `scripts/check-safe-rm.sh`: `gw2om.sh` has no recursive `rm` outside its `safe_rm`, and
  `scripts/classify-changes.py --self-test`, the tests of what picks a change's checks,
  `scripts/pin-bleed-report.py --self-test`, `scripts/check-launcher.py`, what the launcher's sources
  and the icons must keep, and the Steam probe's tests under ASan and UBSan
- `compatdb`: `scripts/compatdb-check`, a small Rust program, reads each rules text the sandbox
  suite pins with Mach9 0.8.1's `compatdb-core` (`Table::parse_strict`) and checks that it writes
  back byte for byte. It needs `cargo`, so it runs only there, never in the app's build.
- `changes`: writes what a pull request's files reach into the run's summary
- `build`: `bash -n` (macOS's 3.2) on the scripts, `stage-components.sh --fetch`, `./build.sh`,
  then the build's `VERSIONS` and component hashes in the run's summary. `build.sh` writes
  `dist/<name>.files`, every file's sha256.
  `stage-components.sh --standin` adds a stand-in for any component `prebuilt.lock` does not pin (a
  no-op while `prebuilt.lock` pins all five).
- `packaging-checks`: checks that `build.sh` refuses a Mullion file, an `ntdll.so` or
  a `winemac.so` that doesn't match its record, a file the record doesn't name, a changed
  `version.dll` and an addon older than its source, and `stage-components.sh` a changed archive. It stages an `ntdll.so` and a
  `winemac.so` from pinned downloads in their assets' layout (signed dylibs
  built on the runner, as `file://` URLs), refuses each under another sha256, refuses a lock
  without a Mullion pin and a Mullion archive of another sha256, commit or engine or with a file
  missing or one too many, and refuses a Mac
  driver archive that carries or declares a `win32u.so`. It also tests `build.sh --fast`,
  that the app's Steam probe has no ticket mode, and what
  `release.sh` refuses, that `build.sh` refuses a changed launcher kit and builds again for
  another pin, and that a stopped script removes its cache lock once (`scripts/test-cache-lock.sh`).
  It builds the app itself.
- `sandbox (settings)`, `sandbox (sessions)`, `sandbox (addons)`, `sandbox (rest)` and
  `sandbox (move)`: `test-sandbox.sh` on that build, its five groups (below) as five jobs
  side by side. Without my workspace, the checks of ArenaNet's real client and the real arcdps are skipped, and each
  skip shows as a notice on the run. `settings` also runs `gw2om.sh check-engine` on Mach9's
  pinned release, with and without a file of mine in it and inside my signed loader from my 0.2.4
  release, and it has to refuse a changed `Info.plist`. It starts nothing of either.
- `renders`: `ui-render.sh`, next to `build` and without its app, with the PNGs as the run's
  `renders` artifact
- `addon`, on Depot CI: `scripts/build-addon.sh` with Homebrew's mingw-w64, so the addon compiles and its native
  test runs, then the import bodies' stress test under Mach9's release with my FEX from
  `prebuilt.lock`: eight threads on four critical sections and two SLists for 10 million rounds,
  half through the bodies and half through kernel32, with a ninth thread unmapping entries of one
  list while the others pop. The same program then tests the barging lock, the user-space clock and
  the queue's probe, and the queue's lock-free pool with 17 workers, 10 s in each of three processes.
  Last, `scripts/test-unixlib.sh` puts my `gw2steamclient` where the app puts it and loads it there,
  which fails when Wine doesn't find its Unix half.
  The app's build takes `version.dll` from the components archive instead.

The Dev build workflow runs none of these. It stages the Mullion I name and an addon built on the
runner, and builds and packages the app from them ([Releasing](#releasing)).

What still needs my Mac is signing with my Developer ID, notarizing and publishing a release
(`scripts/release.sh`, which has Sparkle's key and my Developer ID), the checks of ArenaNet's real
client and the real arcdps, and playing.

`scripts/test-sandbox.sh` tests the backend of a built app end to end in `work/app-sandbox/test`. It
uses a stand-in engine archive whose `bin/wine` only pretends, plays ArenaNet's downloads itself,
has a stand-in for the Steam probe (`GW2_ON_MAC_STEAM_PROBE`), and uses a clone of the game's own
ArenaNet-signed `Gw2-64.exe` as the installer to check. That's `SIGNED_PE`, by default the copy in
my development workspace's bottle. Without one, those checks are skipped. The download from ArenaNet
has stand-ins of its own, a program signed by a certificate the run makes and an https server on
localhost (`scripts/sandbox/arenanet-fixture.py`). It covers:

- dry runs, both routes, finish, every setting and its effect, and the addon
- Mullion in the engine's tree with the engine's own next to it as it ships, its link left alone.
  0.2.x's trees and an earlier build of Mullion replaced at Play or Repair, a changed, missing,
  linked or unknown file refused at Play and put right by Repair, a switch killed before and between
  its renames and finished by the next Play, a switch refused while the bottle's Wine runs, and an
  app without Mullion's files starting nothing. `mullion.conf` at every cap, with and without
  MetalFX, the retired settings refused by `set` and dropped from 0.2.x's `settings.conf`, the
  generated `dxmt.conf` removed and an edited one kept, and a shader cache folder for each program
- my `ntdll.so` in the engine with the engine's own next to it, the switch to the engine's own and
  back, a switch waiting while a session runs, a switch cut short, an earlier build of mine, a
  foreign file left for Repair, the `WINE_HEAT_*` entries in the rules, the session's record and
  the session report. With a build that has no `ntdll.so` of mine, the checks that the engine's
  own stays and the settings are greyed run instead, and the rest say "skip"
- my `winemac.so` the same way, switched apart from `ntdll.so`, with the `WINE_MACDRV_*` entry in
  the rules and none while the engine's own is chosen, `macsurface` in `WINEDEBUG`, and the
  report's `macsurface` line from a stand-in `wine.log`
- *Fullscreen in its own Space*: off by default with `NativeFullscreen=n` for `Gw2-64.exe` and
  `MonitorBelowHousing=n` for the bottle in a dev build and a release, `set nativefs on` and `off`
  changing those two values and nothing else, a bottle without `MonitorBelowHousing` getting it with
  the other registry settings, the `nativefs` channel in `WINEDEBUG` with and without Debug logging,
  `set` refused while the game or the session runs, and the report's block from a stand-in
  `wine.log`
- my `winemac.so` with the engine's own `win32u.so` restored over an earlier build's copy, Play
  refusing a mix while the bottle's Wine runs and finishing the switch after it has ended, and
  Repair recovering a missing original
- raw mouse-look's registry values, which go to `Gw2-64.exe` only and never set `PhysicalKeyboard`,
  and registry writes waiting while a session holds the lock
- arcdps on and off from a stand-in deltaconnected.com, set by `GW2_ON_MAC_ARCDPS_URL` to a
  `file://` folder. It uses stand-in PEs with and without arcdps's exports, and the real arcdps as
  `ARCDPS_REAL`, read only. It tests the md5 check, a web page instead of the checksum, no server, a
  self-updated arcdps, `dxgi.dll`, another addon left alone, and refusals while a session runs or a
  Play holds its lock.
- ReShade on and off from stand-in downloads: an installer with a zip appended, a compiler and two
  effect packs, from `file://` folders. It tests the pinned hashes, an installer without
  `ReShade64.dll`, the game's own compiler, fxc2's and one you put there, a ReShade the app didn't
  place, another addon in the way, files put back at Play and Repair, Uninstall keeping the ReShade
  folder, and refusals while a session runs. With arcdps it tests every order of turning both on
  and off with ReShade's `[PROXY]` keys after each step, the keys put right at Play, the two-key
  edit byte for byte on a CRLF file, arcdps's update over ReShade's file, a development build's
  arcdps as `dxgi.dll`, a Nexus stand-in at each place, failed steps undone, and a kill halfway
  through.

- ReShade's import and `reshade use`: a preset, a zip with its `reshade-shaders` folder and a folder
  of loose effects, the report and its missing and depth effects, refusals of anything executable,
  of a bad source, of zips that climb out, hold links or pass the size and file limits
  (`GW2_ON_MAC_PACK_LIMIT`, `GW2_ON_MAC_PACK_MAX_FILES`), of links in the ReShade folder, presets of
  the same name, odd file names, and `PresetPath` written while the rest of `ReShade.ini` stays
  byte for byte.
- the move from GW2 on Mac 0.1, from a stand-in 0.1.4 install on both routes, with arcdps alone and
  with ReShade (its ini once as a link): each file in its place, both inis free of 0.1's folders,
  `USER=crossover` on every Wine start, the settings key by key as `SETTINGS_FROM_01` says and the
  summary's changes, Start fresh before, after and over another install, and Uninstall keeping the
  record. 0.1's folders are checksummed and listed before and after a finished move, a cancel, a
  failure at each step (`GW2_ON_MAC_MOVE_FAIL`), each kind of 0.1 process, a kill after the
  rename, before and after it and after the record (TERM and KILL each, a kill followed by status
  or by Uninstall), and links out of what the move brings. The renamed folder keeps its inode, and `install.log` has no `cp` or
  `mv` of it. Another volume is refused through the test switch and through a disk image mounted in
  0.1's bottle, and a linked folder on the way, with nothing written. Rollback is refused while
  Wine runs and while 0.1's place is taken, killed half-way, done (0.1 as it was, file by file),
  done twice, and followed by *Move it back*, on both routes. Uninstall refuses while the moved
  game is in the bottle, and Start fresh without the move's record.
- play, the busy checks, repair, reset-shaders, reinstall-engine and the lock
- shaders prepared before a session, with a stand-in for Mullion's helper: the stamp and each thing
  that outdates it, the count, Skip, each failure (the game always starts), and a Play ended or killed
  meanwhile
- Collect Logs' redaction, arcdps's logs and the crash dumps (recent ones in, older ones, one
  too large, one with the user's folder in UTF-16 and `.dmp` files elsewhere out), ReShade's files
  with their `Z:\` paths, a dummy GW2 API key in the game's
  log, which must be nowhere in the zip, the session report's crash line, a release build's Collect Logs,
  uninstall, and a failed install's rollback
- each DLL of mine with a Unix half: both files in the engine where Wine looks for the pair
- Steam for Mac: each answer of the probe and what the app makes of it, when Play starts Steam, my
  `gw2steamclient` put in and repaired, the registry value written, kept and put back, also after a
  killed watcher, the direct start with both app ids, `--buy-gems` for one session, `-provider
  Portal`, an install with a Steam account and 0.2.x's install played where it is
- the session's watcher, with stand-in game processes and shorter times (`GW2_ON_MAC_WATCH_TIMEOUT`,
  `GW2_ON_MAC_WATCH_GRACE`, `GW2_ON_MAC_WATCH_QUITWAIT`, `GW2_ON_MAC_WATCH_POLL`): the game
  quitting, a restart within the grace, the timeout, Play in the grace and while the session ends,
  one watcher per session including two Plays at once, a stale lock file and a held lock that
  doesn't answer, and Uninstall stopping the watcher
- existing game files: stand-in GW2 on Mac 0.1, CrossOver, Whisky and wrapper bottles with a
  sparse `Gw2.dat`, the scan, arcdps and another `d3d11.dll` left behind, a checksum of 0.1's
  folders before and after, 0.1's game refused by the scan, check-game and the import (by its path
  and through a link either way), a folder that is a link, sits behind one or has one in it refused, the folder changed under the
  install lock after the yes, the
  import refused without a yes or with a yes to another path or size, check-game, the clone on both routes, the settings and their backup,
  a real copy from an attached disk image when `hdiutil` can attach one, a forced copy
  (`GW2_ON_MAC_IMPORT_COPY`), the free-space refusal (`GW2_ON_MAC_FREE_KB`), the refusal while the
  game runs, and that the sources never change
- a development build's switches, last. The checks above run with them off
  (`GW2_ON_MAC_DEV_SWITCHES=off`). These run two copies of the app's `Resources`, one with
  `channel=dev` and one without a channel, in roots of their own: a development build's fresh
  install with every switch of the table in `dev-switches.conf` after a line of mine and the rows on, `build.sh`'s
  versions (0.2.0-rc.1 between 0.2.0's dev builds and 0.2.0, a malformed version refused) and a
  release candidate's install, whose status shows its version, the rule with
  each line whose file has the switch and none whose file hasn't, status, `session.env`, the log
  and the session report, `FEX_ENTRYHEADERLOOKUP=0` in the rule with each of the sampler's lines,
  in `dev-switches.conf` or `compatdb.local` (a line of mine turning it on left out, none with the
  engine's own FEX, and in a release too), the rule's own `FEX_HOSTFEATURES=disableavx` in and out,
  a `FEX_HOSTFEATURES` line of mine joined after it, `enableavx` after `disableavx`, and out under a
  `compatdb.local` rule for the game but not one for another program, the dry run's line that
  says what such a rule replaces when no line of mine does, a `DXMT_*` line of mine out of the rule
  and a `MULLION_*` one in it, `FEX_INITIALCODEBUFFERMB=128` as the rule's own with my
  FEX, a file at version 0 updated (its line added), a file at version 12 or 13
  updated (`WINE_HEAT_SPIN`'s line as that build wrote it replaced by version 14's at the end, a
  changed, commented-out or deleted one kept so and no new line), a file at version 14 updated
  (the ten lines of the dropped topics gone, a changed, commented-out or deleted one kept so),
  the ten FEX switches of #415 and #418 as
  the rule's own after `FEX_INITIALCODEBUFFERMB=128` with my FEX whose record names them, and
  `FEX_DYNAMICL1CACHE=0` with my FEX whatever its record names (none with a record that doesn't or
  with the engine's own FEX, and `FEX_INLINECALLS` with `FEX_INLINECALLSITES` only for a game build
  with a list), the
  call-site scan on two stand-in game builds (`helpers/callsites make` refusing a site in a
  copied function and an offset with no call before it, no rel32 or disp32 in a pattern, the list
  back from its own build, and in the second, with its code moved by 0x30 and one caller changed,
  the moved sites found and the changed one dropped, and in a third a call no `.pdata` function
  holds dropped), status's `callsites=` shipped (in a release too), resolved (the list in the
  app's folder, read again without a scan, and nothing scanned or written in a dry run), too few
  and none, `GW2_UI_SCALE_IMPORTS=1` as the rule's own while the game
  folder's addon names it (none without a game, with an addon from before #404, with `imports` off
  or with the addon gone), a file at version 22 updated (the nine lines gone, a changed one kept and
  in the rule as it is, a commented-out one kept off with FEX's default or `=0`, a deleted one
  staying deleted), a file at version 23 updated (the twelve lines gone the same way, a
  commented-out one kept off with FEX's default), a file at version 26 updated
  (version 27 dropping `WINE_HEAT_GAME_PRIO=1` while keeping a changed or commented-out line), a
  file at version 28 updated (version 29 dropping the promoted 0.2.3-dev.8 switches, keeping
  edited lines and rewriting commented-out lines to `disableapflg` or `=0`), a file at version 33
  updated (DXMT's last three lines gone), the promoted switches as the rule's
  own in both development and release builds (including the `WINE_HEAT_APFLG` + `enableapflg`
  coupling guard and all three addon import switches), the log
  line for `compatdb.local`'s `FEX_HOSTFEATURES` there, and the pinned FEX, `ntdll.so`
  and real addon naming every promoted switch, a
  line commented out or added, a second start
  that changes nothing, an update that adds a newer switch and keeps the rest, a row turned off
  that stays off, a release that writes no file and reads none, and a release's install updated
  by a development build

The checks are in `scripts/sandbox/`, one file per area, with what all of them need in `lib.sh`.
`scripts/test-sandbox.sh --areas` lists the areas, and there are three ways to run them:

- `scripts/test-sandbox.sh` runs all of them in file order, each going on from the install the one
  before it left.
- `scripts/test-sandbox.sh --group <group>` runs one of the five groups Checks has a macOS job for (`GROUP`
  in the environment does the same). `settings` is one Steam install's life from the dry runs to
  Collect Logs, then My loader and Metal's cache and the game's own bundle. `sessions` is the busy
  checks to Repair and Settings › Help, and `addons` ReShade to Uninstall, then the ArenaNet route,
  a failed install, Stop waiting and the download from ArenaNet. Those two make an install of their own first (`fixture_install`).
  `rest` is the `CALL_LIMIT` self-test, existing game files and a development build's switches. `move`
  is the move of GW2 on Mac 0.1's install, which also starts from nothing.
- `scripts/test-sandbox.sh --slice <area>[,<area>...]` runs an area alone, on an install its fixture
  makes. `core-smoke` is one more slice: a dry run, an install with a Steam account and a Play, in
  well under a minute. A slice that passes is not a pass of its group ([ADR
  0047](docs/adr/0047-a-narrow-change-runs-its-own-slices-of-the-sandbox.md)).

On one Mac, run them one at a time: each ends every watch-session of this app. At its end the suite
prints the seconds each section took, and on a runner it adds them to the job's summary.

`scripts/classify-changes.py` says which of them a change needs, and `scripts/verify.sh` runs those. A
change whose every line reaches one or two areas I know runs `core-smoke` and those areas, and any
other the whole suite. Docs, the addon and `prebuilt.lock` alone skip the sandbox
([ADR 0013](docs/adr/0013-checks-skip-renders-and-addon-by-change.md)).
`scripts/classify-changes.py --base origin/arm64` prints the gates of my working tree, with the reason,
and `--self-test` runs its unit tests.

**The launcher** ([ADR 0062](docs/adr/0062-the-launcher-is-rebuilt-behind-its-own-gates.md)) has four gates:

- `scripts/check-launcher.py` reads the sources and the icons for faults no compiler reports.
- On Linux, `scripts/verify.sh --scope swift` compiles the launcher to SIL for macOS 26.0 as it ships
  and with its tests, with strict concurrency and warnings as errors. It needs a Swift 6 toolchain and
  the macOS SDK; `GW2_ON_MAC_SWIFT_TOOLCHAIN` and `GW2_ON_MAC_MACOS_SDK` say where.
- On a Mac, `./build.sh --test-model` builds the launcher with `src/native/tests` as an app of its own
  and checks it: the traffic lights' place and the menus of a real window off screen, ⌘Q during a job
  and in a hidden app, which process counts as the game, the window's frame after a display is gone,
  the focus rings, the icons, what each button and row does, and the drawer and its tabs as they slide,
  with a made-up `gw2om.sh` and preferences of its own. It needs the display on. The app never
  activates, and no more than 2 pt of a window shows.
- `scripts/eval-built-app.sh` checks a signed app itself: its signature, that it has no test code, its
  components against `prebuilt.lock`, that its window opens and quits, and its own `gw2om.sh` with the
  real engine and a new bottle. `--from <an older app>` has that one make the install, and the new one
  take it over and start its Wine there. All of it happens in a folder of its own, my preferences stay
  as they are, and neither the game nor Steam starts. The launcher's window is there for about a second.

`scripts/ui-render.sh` runs the launcher's checks and then draws every state of the window into
`work/app-renders/`, at 1100x700 and 760x540. It needs no built app.

To try things by hand, `GW2_ON_MAC_ROOT=/abs/dir` puts every path `gw2om.sh` and `collect-logs.sh`
use under that folder, and `GW2_ON_MAC_DRY_RUN=1` prints what would change without changing it:

```sh
R="dist/GW2 on Mac.app/Contents/Resources"
GW2_ON_MAC_ROOT=$PWD/work/app-sandbox/try GW2_ON_MAC_DRY_RUN=1 "$R/gw2om.sh" install steam
```

The app passes both variables on, so the window can run against a sandbox too. In a sandbox,
`gw2om.sh` refuses to run the real engine's Wine. `GW2_ON_MAC_ALLOW_WINE=1` overrides that, for a
deliberate test only. The full list of test variables is at the top of
[`src/gw2om.sh`](src/gw2om.sh).

## Releasing

`scripts/release.sh` comes from SWTOR on Mac. It signs with Developer ID from the inside out: the
bundled Mach-O components, the helpers (the Steam probe with
`src/entitlements/steam-probe.plist`, since it loads Steam's own library), Sparkle, then the app
with `src/entitlements/app.plist`. It builds and notarizes the DMG, then builds the Sparkle feed with
delta updates and checks it with `scripts/check-appcast.swift`.

- Every mode that creates or changes a GitHub release stops unless `GW2_ON_MAC_PUBLISH=1`. The
  default mode creates a draft release, and publishing the draft makes the update live. Installed
  apps read `https://github.com/jdrly/gw2-on-mac/releases/latest/download/appcast.xml`.
- The draft's tag goes on the commit the app was built from, and not on `main`, which is 0.1.x.
  `build.sh` writes that commit to `dist/<name>.commit`, marked "with changes" when the checkout
  had a changed or untracked file before or after the build. Before signing, the script stops
  unless that record is `HEAD` as is, on `origin/arm64` (`RELEASE_BRANCH`), and the tag is free.
- The feed needs an app built with `GW2_ON_MAC_FEED_URL` and `GW2_ON_MAC_ED_PUBLIC_KEY`.
- `--sign-only` and `--no-notarize` run locally without touching GitHub.
- The appcast's item names the macOS the engine needs, `src/gw2om.sh`'s `MACOS_MIN` (27.0), as
  `sparkle:minimumSystemVersion`, or the script stops. Sparkle on an older macOS then offers
  nothing. `generate_appcast` writes the app's `LSMinimumSystemVersion` there, the macOS the app
  opens on, and the script replaces it. `--feed-min <appcast.xml>` does only that step, on that
  file, and the Checks workflow runs it on fixture feeds.
- `COMPANION=0.1.Z` adds that published 0.1.x release to the feed as a second item, for macOS 26
  ([ADR 0052](docs/adr/0052-combined-two-item-sparkle-appcast.md)). Without it the feed has one
  item. Every release while 0.1.x is alive needs it, or macOS 26 drops out of the feed. The script
  stops before it writes to GitHub if the macOS ranges overlap, a version is out of order, a URL
  names another tag or a signature is missing. `scripts/test-appcast.sh` tests that in Checks.

The first time, the order is 0.3.0 with one item, then 0.1.5, then the feed with both:

```sh
GW2_ON_MAC_PUBLISH=1 scripts/release.sh                                # on arm64: the draft v0.3.0
gh release edit v0.3.0 -R jdrly/gw2-on-mac --draft=false --latest
GW2_ON_MAC_PUBLISH=1 scripts/release.sh                                # on main: the draft v0.1.5
gh release edit v0.1.5 -R jdrly/gw2-on-mac --draft=false --latest=false
GW2_ON_MAC_PUBLISH=1 COMPANION=0.1.5 scripts/release.sh --feed 0.3.0   # on arm64: live at once
```

A later 0.1.x takes the last two steps again, with its own version. A later 0.3.x is
`GW2_ON_MAC_PUBLISH=1 COMPANION=0.1.5 scripts/release.sh`, and its draft has both items.

- `--dev` makes `GW2-on-Mac-<version>.dmg` with `GW2 on Mac.app` in it and publishes
  it as a GitHub pre-release with no feed, so `releases/latest` stays on 0.1.x. A release
  candidate goes out the same way, titled "(release candidate)" where a development build's says
  "(development build)".
- `--adhoc` does the same without my Developer ID, for the Dev build workflow, whose `publish` job
  makes the pre-release from its files. It keeps
  `build.sh`'s ad hoc signatures and only verifies them, makes an unsigned DMG, and doesn't
  notarize. It refuses a version below `build.sh`'s `DEV_VERSION`, a tag that exists and an app without Mullion or with a stand-in
  `ntdll.so` or `winemac.so`. It
  mounts the DMG and checks that its app matches `dist/<name>.files` file for file, with a valid
  signature, this app's bundle id, the dev channel and no feed. The pre-release gets the DMG and
  the record `GW2-on-Mac-<version>.build.txt`, and the notes get a section on installing a
  build that isn't notarized.

**The update from 0.1.x, a test still to run on my Mac.** `release.sh` builds a feed only for a
plain version, never for `X.Y.Z-dev.N` or `X.Y.Z-rc.N`, so the test build is 0.2.0 itself, with the
feed and key 0.1.x has, its feed served from `127.0.0.1` and never uploaded. With 0.1.4's DMG in
`release/updates/`, the feed gets a delta from it, or the script says it made none:

```sh
key="$(plutil -extract SUPublicEDKey raw "/Applications/GW2 on Mac.app/Contents/Info.plist")"
GW2_ON_MAC_VERSION=0.2.0 GW2_ON_MAC_ED_PUBLIC_KEY="$key" \
  GW2_ON_MAC_FEED_URL=https://github.com/jdrly/gw2-on-mac/releases/latest/download/appcast.xml ./build.sh
gh release download v0.1.4 -R jdrly/gw2-on-mac -p 'GW2-on-Mac-0.1.4.dmg' -D release/updates
DOWNLOAD_URL_PREFIX=http://127.0.0.1:8000/ RELEASE_NOTES=work/0.2.0-test.md scripts/release.sh --no-release
(cd release/0.2.0 && python3 -m http.server 8000 --bind 127.0.0.1)   # in a second window, left running
defaults write cz.jandrly.gw2onmac GW2UpdateFeedURL http://127.0.0.1:8000/appcast.xml
```

`work/0.2.0-test.md` is the notes the update window shows. Then I quit 0.1.4, open it again so it
reads the test feed, and click *Check for Updates…*. Afterwards `defaults delete cz.jandrly.gw2onmac
GW2UpdateFeedURL`, because 0.2 reads the same domain.

**Dev builds come from GitHub Actions.** The Dev build workflow
([`.github/workflows/devbuild.yml`](.github/workflows/devbuild.yml)) builds one from `arm64` and
publishes it as the pre-release `v<version>`. A release candidate (`-f version=0.2.0-rc.1`) takes
the same way ([ADR 0017](docs/adr/0017-a-release-candidate-is-a-dev-build-by-another-name.md)):

```sh
gh workflow run devbuild.yml --ref arm64 -f version=0.2.0-rc.3   # the Mullion prebuilt.lock pins
gh workflow run devbuild.yml --ref arm64 -f mullion_commit=<sha> -f wine_commit=<sha> -f macdrv_commit=<sha> -f fex_commit=<sha> -f version=0.2.0-rc.4
gh workflow run devbuild.yml --ref arm64 -f publish=false   # a dry run: the DMG as an artifact, 7 days
gh release download v0.2.0-dev.5 -R jdrly/gw2-on-mac -p '*.dmg' -D ~/Downloads
```

- Without `version` the run takes `DEV_VERSION` from `build.sh`, and never `APP_VERSION`, which is
  0.3.0 while I prepare that release. A version below `DEV_VERSION` is refused, so a number isn't
  published twice. `DEV_VERSION` is still 0.2.0-dev.5, so a run without `version` stops at its tag.
- Mullion is jdrly/mullion's build of a commit on its `gw2-on-mac`: the release asset
  `mullion-gw2-<commit>.tar.xz` of its `gw2-builds`, checked against GitHub's digest. A commit that
  isn't on the branch or has no asset is refused. Without `mullion_commit` the run takes the commit
  `prebuilt.lock` pins, which a release bundles, and a notice on the run names it.
- My `ntdll.so` comes only with `wine_commit`, a commit on my Wine fork's `gw2-on-mac`: the
  release asset `ntdll-arm64-<commit>.tar.xz` of jdrly/wine's `arm64-builds`, checked against
  GitHub's digest. A commit that isn't on the branch or has no asset is refused. When
  `arm64-builds` also has `gw2steamclient-arm64-<commit>.tar.xz` for that commit, the run fetches
  and stages it too, so the adapter always matches `ntdll.so`.
  Without `wine_commit` the app has no `ntdll.so` of mine and leaves the engine's own in place.
- My `winemac.so` comes only with `macdrv_commit`, the same way: the asset
  `macdrv-arm64-<commit>.tar.xz`. The two commits are
  separate inputs, so a build can carry my `ntdll.so` or my Mac driver without the other.
- My FEX comes only with `fex_commit`, a commit on my FEX fork's `gw2-on-mac`: the release asset
  `fex-arm64-<commit>.tar.xz` of jdrly/FEX's `arm64-builds`, checked against GitHub's digest.
  Without it the app has no FEX of mine. With it the app starts on my FEX.
- My KosmicKrisp comes with `kosmickrisp_commit`, a commit on my Mesa fork's `gw2-on-mac`, or
  without it the one `prebuilt.lock` pins: the release asset `kosmickrisp-arm64-<commit>.tar.xz`
  of jdrly/mesa's `arm64-builds`, checked against GitHub's digest and refused on copies as my FEX
  is. A build with it puts it into the engine; one without it leaves the engine's own.
- The addon is built on the runner from the commit, with Homebrew's mingw-w64.
- One `nomac` job, `package`, stages those files, builds the app once with `build.sh` and packages it
  with `release.sh --adhoc`, and the `publish` job makes the pre-release from its files. Only `publish`
  may write to the repository, and it runs on GitHub's own runner.
- It runs no sandbox group, no `renders` and no `packaging-checks`. I run `scripts/verify.sh` on my Mac
  before I start it, and Checks by hand before a public release
  ([ADR 0060](docs/adr/0060-paid-mac-ci-is-for-releases-and-starts-by-hand.md)).
- The notes are `release-notes/<version>.md` when the commit has one. Otherwise the run writes
  them: the app's, Mullion's and the forks' commits, and a link to Mullion's changes since the previous
  dev build's Mullion. The record names each commit.
- The run proves its refusals on copies: an app without Mullion or with a stand-in one, the stand-in `ntdll.so`, `winemac.so` and FEX, a
  `VERSION` with another commit or another engine, a version below `build.sh`'s `DEV_VERSION` and a tag that
  exists. With `wine_commit`, `macdrv_commit` or `fex_commit`, also a build whose `VERSION` names
  another commit, base or engine, a file that isn't the one its `VERSION` names and a `.so` without
  a valid signature. `release.sh` checks that the DMG's app has that commit's file with the sha256
  its `VERSION` names.
- No pull request, push or schedule starts it.

A dev build is signed ad hoc and not notarized. `gh release download` sets no quarantine
attribute, so macOS opens it. After a download in a browser, `xattr -dr com.apple.quarantine
"/Applications/GW2 on Mac.app"` comes before the first start. Signing it with my Developer
ID on the runner is a later step.
- I haven't tested `wineserver` under the hardened runtime yet.

Release notes live in [`release-notes/`](release-notes), one file per version, in SWTOR on Mac's
format. Releases are `X.Y.Z`, development builds `X.Y.Z-dev.N` and release candidates
`X.Y.Z-rc.N`, with SWTOR on Mac's bundle-version scheme. Git ignores the `release/` output.

## Layout

```
build.sh                   the app bundle (see Building)
src/native/launcher/       the window, SwiftUI in AppKit. GW2App is the app, its menus, its window and
                           quitting; GW2LauncherModel what is known and under way, with
                           GW2BackendClient for gw2om.sh, GW2SessionMonitor for the game's process and
                           GW2Updater for Sparkle; GW2Screens what the stage says; GW2Settings the
                           Settings rows; the other files draw it
src/native/tests/          its checks, compiled in only by scripts/ui-render.sh
src/gw2om.sh               the backend, bash 3.2
src/collect-logs.sh        Collect Logs…
src/helpers/procpaths.c    every process's real executable, for gw2om.sh's busy checks
src/helpers/sessionlock.c  the kernel lock (flock) for the game session and the install lock's claim
src/helpers/gw2-shader-extract.c  finds shaders by their SHA-1 in the player's own game files and
                           hands them on through a pipe, to be compiled before a session
                           (docs/adr/0061). Its tests: make -C src/helpers/test test
src/helpers/steam-probe/   gw2-steam-probe, whether the Steam for Mac that is running can serve the
                           game: --inspect and --preflight alone. Play and `install steam` ask it. Its Linux
                           tests: make -C src/helpers/steam-probe test-asan
src/fonts/, src/art/, src/AppIcon.icon, src/Info.plist
addon/ui-scale/            the interface addon's source (version.dll) and its native test
onmac-kit.lock             the pinned launcher kit (see Building)
scripts/                   stage-components, onmac-kit, shared-cache, build-addon, test-sandbox,
                           classify-changes, pin-bleed-report, check-launcher, ui-render, verify,
                           eval-built-app, restage-mac, session-report, release, app-files,
                           check-appcast, test-appcast, test-cache-lock
scripts/sandbox/           the sandbox suite's checks, one file per area
release-notes/             the notes of each release
prebuilt/, dist/, release/, work/, .cache/   build and test output, ignored by git
```
