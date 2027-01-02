# The launcher is rebuilt behind its own gates

Decided 2027-01-02. Status: accepted. `arm64` only. Issue #729. Amends ADR 0055 (the window, the tabs)
and ADR 0013 (what the pictures draw).

The window of the first 0.3 builds was the launcher kit's shell in a SwiftUI app, patched whenever
something showed. My launchers have shipped faults that no compiler and no picture shows: a quit that
hung because the app answered it later on the main actor, a quit that was refused without a word, a
drawer that jumped because a transaction took its animation away, a helper counted as the game because
the game's path was among its arguments, settings no test could touch without writing mine, and an icon
whose rim melted into a dark Dock. So I rebuilt the launcher from the start, and each of those has a
gate that stops the next one.

## Decision

- **The app is AppKit's, the window's content SwiftUI's.** `GW2App` has the process, the menus, the one
  window and quitting. The views get one model and nothing else. From the kit they take its types,
  colours, sizes and some drawer pieces, not its shell. Nothing of the old launcher is left.
- **The traffic lights are AppKit's own**, 19 pt in from the top and the left, which an empty unified
  toolbar does. The window has no full screen and no state restoration. Its frame is saved, and one
  that was on a display that is gone comes back onto a screen.
- **A quit is answered at once.** While something runs, the app calls the quit off, shows its window,
  also when it was hidden, and says what runs. *Cancel & Quit* stops it, waits for the script to put
  things back, and quits. Nothing answers AppKit later, and no quit is called off without a word.
- **A process is the game when what it runs is `Gw2-64.exe` in this app's bottle.** I read that from the
  kernel (`KERN_PROCARGS2`): the program Wine was given, its first argument, and its `WINEPREFIX`. The
  game's path anywhere else doesn't count, nor does the bundle macOS names for it, since my Mac driver
  can give the game another one than its loader's (ADR 0045). *Show Game* brings that process to the front
  and never starts one.
- **`gw2om.sh status` says in `engine_sync` what the engine needs**: nothing, what the next Play does by
  itself, or a Repair. The window asks for a Repair only for the last. What it can't read in
  `settings.conf` never stops Play, Repair, *Clear shader cache* or Uninstall.
- **Settings has five tabs**: Game, Display, Addons, Help and Launcher. All five are there from the
  start and slide as one strip, with a scroll thumb of my own.
- **The preferences are given to the model.** `UserDefaults.standard` is named once, where the app
  starts, so a test has its own.
- **The four icons are Icon Composer documents, and actool alone draws them**, the app's own and the
  Dock's choices. Nothing of mine draws, pads or scales one.

## The gates

| | What it stops | Where |
|---|---|---|
| G1 | a late answer to a quit, a stripped animation, SwiftUI's `Link`, a wide shadow, the system's blue ring, Inter without its optical size, tabs made late, `UserDefaults.standard`, a dark or doubled rim on an icon | `scripts/check-launcher.py`, in Checks' free `lint` and in `scripts/verify.sh` |
| G2 | what Swift 6 refuses, with strict concurrency and warnings as errors, as it ships and with the tests | `scripts/verify.sh --scope swift` on Linux, to SIL |
| G3 | traffic lights more than 1.5 pt off, missing menus, a drawer or a tab that jumps, a quit that takes over 3 s during a job of 10 s or leaves the app hidden | `./build.sh --test-model`, in a real window of which at most 2 pt are on screen |
| G4 | a helper, another bottle's game or a cut-off answer of the kernel counted as the game | the same, on made-up arguments and real processes |
| G5 | a check that writes my preferences | the same, and G6: a test has its own, the signed app may write none, and both runs end by looking at mine |
| G6 | a broken signature, test code in a release, components that aren't the pinned ones, an app that doesn't open its window or doesn't quit | `scripts/eval-built-app.sh` on the signed app |
| G7 | an update over an older install that loses settings or asks for a needless Repair, and an engine that doesn't start | `scripts/sandbox/repair.sh`, and `eval-built-app.sh --from <the older app>` with the real engine in a folder of its own |

## Consequences

- A change to `src/native` runs `lint`, `swift` and `renders`. No paid job starts for it (ADR 0060).
- G2 needs a Swift toolchain and Apple's SDK, which I can't put on a public runner, so it runs on my
  server. Checks runs G1 alone on a pull request.
- The pictures show the layout. Motion, the real window, quitting and which process counts need a Mac,
  so a change there has a check of it on a real Mac before it merges.
- The names of the rows stay what the move's summary calls them (`SETTINGS_FROM_01`).

## Alternatives I rejected

- **Going on with the old files.** Each fix there worked around the fault before it.
- **SwiftUI's own app and window scene.** They decide the title bar, the restoration and the menus
  themselves, and the frame, the quit and the traffic lights are what went wrong.
- **Counting as the game whatever has `Gw2-64.exe` in its arguments.** Preparing the shaders passes that
  path to a helper.
