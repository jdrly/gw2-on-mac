# The interface addon sets the launcher's scale, and launcher frames are always on

Decided 2026-12-03. Status: accepted. `arm64` only. Issue #446. Amends ADR 0030's "at `enabled=0`
the eight import slots are the only memory of the game the addon writes".

With Retina on, Wine draws everything at two Wine pixels a point. GW2's launcher is a 1120×976
window, so on my Mac it shows at 560×488 points, half its Windows size (#440). GW2 already knows
how to draw it larger. Its own function `0x1413d4b60` (the 2026-11-26 build) returns the monitor's
DPI / 96, and the launcher sizes its window, its bitmap, the page's `scale` and its mouse mapping
from that one number. It only does so while the game's own *DPI Scaling* option is on, though, and
that same option stretches and blurs the game's interface at any DPI above 96. The research, read
from GW2's code and Wine's source, is `docs/research/launcher-retina-2026-12-03.md` in my research
repo.

On my Mac (2026-12-03), with the bottle at 192 and 144 DPI and DPI Scaling on, the launcher filled
its window at 2× and 1.5×, sharp, and clicks and drags landed. 2× was too large for me, and with
*Launcher frames* off it flashed (the old race of the layered window). 1.5× was right, and with
*Launcher frames* on it didn't flash. In game the same DPI stretched the interface, so the bottle
has to stay at 96.

## Decision

- **The addon makes that function return a set scale.** A new ini key `launcher=` in
  `[ui-scale]`: `0` (or no line) leaves the function as it is, `1.5`, `1.75` or `2` ask for that
  scale. At load, from `DllMain`, the addon checks the function and replaces its first 12 bytes with
  `mov rax, imm64; jmp rax` to its own `launcher_scale`, which returns the scale and never goes back
  into the original. Before writing, the pattern `SIG_LAUNCHER_DPI` matches once in `.text`, the
  call at +0x16 goes to an 8-byte getter (`lea rax,[rip+x]; ret`), and +0x4b calls through
  `MonitorFromWindow`'s import slot. On any miss the log says why and nothing is written.
- **The scale fits the screen.** `launcher_scale` reads the work area at its first call, in the
  launcher's thread, and returns the scale asked for, at most 95% of the work area's height / 976 and
  width / 1120, and never below 1. It logs `launcher: scale <s> (asked <n>, the work area allows
  <f>) at +<rva>` once. 2× fits my 4K display, and a 13" MacBook Air gets about 1.8.
- **The bottle stays at 96 DPI, and DPI Scaling is left as the player has it.** Nothing else in
  the process reads the patched function, so the game's interface, the in-game browser and Steam's
  window stay as they are.
- **It acts at `enabled=0` too.** The addon is in every player's game folder since 0.2.2
  (ADR 0030), so at `enabled=0` it now writes the eight import slots and this function, nothing
  else. With *Larger interface* and `imports` both off it goes in for the launcher alone, and only
  as an addon that says so with `gw2-on-mac ui-scale launcher-size`.
- **Settings › Interface has *Launcher size*** (`launcher`): Off, 1.5×, 1.75× or 2×, Off by
  default, in every build. It is greyed while *Retina* is off, because the launcher already shows
  at 1120×976 points then. The ini gets the row's value while both are on and `launcher=0`
  otherwise. It is written with the other addon keys, at `set`, Install, Repair and the first Play
  after an update, and takes effect at the next game start. `set retina` writes it too, and both
  write `compatdb.rules` again, which puts `version.dll` first while the addon is in for the
  launcher alone. The row is also greyed when the app's addon lacks `launcher-size`.
- **Three sizes.** 1.5× is the size I liked, 2× is the launcher's Windows size, and 1.75× sits
  between them. The work area caps each one.
- **Launcher frames are always on, and their row is gone.** A larger layered window makes the flash
  far easier to catch without them, and they only touch windows Wine draws through GDI's window
  surface, such as the launcher. The game draws through Metal, so its frames don't change, and
  every dev build has run with them on. So `WINE_MACDRV_SURFACE=copy,skip` goes into the game's rule
  in every build whenever my Mac driver is in place and its `VERSION` names the switch, whatever
  the launcher's size. The `launcherframes` setting left `SETTING_KEYS`, Settings and the dev rows.
  A `settings.conf` with the key reads without error, and its next write drops the line.

## Consequences

- The addon now patches two pieces of GW2's code: the cinema dialogue (`cinema=1`, with *Larger
  interface* on) and the launcher's DPI function (`launcher=`). Both are cosmetic and client-side,
  and the README's "at your own risk" covers both.
- A game update that changes the function makes the addon leave it alone and say why in
  `gw2-ui-scale.log`. The launcher then shows at 560×488 points again until the pattern is updated.
- The components archive in `prebuilt.lock` predates the key, so the shipped ini names `launcher=`
  in a comment only (`build.sh` refuses an ini key its `version.dll` lacks), and the app writes the
  line itself. An app built from that archive greys the row and never puts the addon in for the
  launcher alone. `release.sh` refuses a release from 0.2.3 on whose addon lacks the mark, as it
  does for `imports-only` from 0.2.2.
- At 2× each `UpdateLayeredWindow` frame has four times the pixels. The launcher-fix benchmark's
  0.45 ms at 1120×976 suggests about 1.8 ms a frame. I'll measure the launcher's idle CPU against
  Off in the acceptance session.
- 0.1.x has no such setting, so a move from 0.1.x starts it at Off, as for *Vsync*. It has no row
  in `SETTINGS_FROM_01`, which lists 0.1.x's keys.
- *Launcher frames* can't be turned off from Settings any more. If it ever needs to be,
  `WINE_MACDRV_SURFACE=` in `compatdb.local` unsets it for the game.

## Alternatives I rejected

- **The bottle at 192 DPI with DPI Scaling off** (the research's option 1). The launcher's
  function returns 1 whenever DPI Scaling is off, so the launcher stays at 560×488 points.
- **The bottle at 192 DPI with DPI Scaling on.** The launcher is right and the game's interface is
  stretched and blurry, which is what I saw on 2026-10-28 and again on 2026-12-03.
- **A DPI for the launcher's processes only** (option 2). The launcher's window, its size and its
  DPI read are `Gw2-64.exe`'s, the same process and the same DPI call as the game. `CefHost.exe`
  only renders the page. Wine also has no per-app `LogPixels`, and the engine forces System Aware
  on every process.
- **My Mac driver drawing the layered window at one Wine pixel a point** (option 3). It would be a
  2× upscale of a 1× bitmap, so soft, and a per-window exception to the driver's Retina transform,
  input mapping included.
- **One fixed 2×.** Too large on my own display, and a 13" screen can't fit it.
