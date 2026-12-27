# The game runs against Steam for Mac, and the bottle's Windows Steam never starts again

Decided 2026-12-25. Status: accepted. `arm64` only. Issue #659.

0.2.x installed Valve's Windows Steam in the bottle and let it download, start and sign in the game.
That Steam and its web helper ran under FEX next to the game the whole session. They cost memory, CPU
time and heat, and their 32-bit and CEF parts were the most fragile thing in the bottle. Most players
with a Steam account have Steam for Mac anyway.

The parts for doing without it exist. My Wine fork builds `gw2steamclient`, a Steam client library
whose Windows half the game loads and whose Unix half talks to Steam for Mac (jdrly/wine#96). My Mac
driver can load Steam's overlay into the game (jdrly/wine#97). On an M5 Max, Steam for Mac gave a
real login ticket for Guild Wars 2 in 294 ms, and its overlay drew over Metal. `Gw2-64.exe` is the
same file, byte for byte, from Steam and from ArenaNet.

## Decision

- **0.3.x cuts over directly.** Nothing in `gw2om.sh` downloads `SteamSetup.exe` or starts a Windows
  `steam.exe` any more. There is no switch back and no second path.
- **A Steam account's files come from ArenaNet.** `install steam` asks Steam for Mac first, then
  downloads the game with ArenaNet's own client over https and `-image`
  ([ADR 0056](0056-arenanets-own-client-downloads-the-whole-game.md)). An install from 0.2.x keeps its
  game in `steamapps/common/Guild Wars 2` and plays from there, with nothing downloaded again.
- **How the files came and how Play signs in are two things.** `route` in `state` stays the first.
  `account` in `settings.conf`, `steam` or `arenanet`, is the second, and it follows `route` until it
  is set.
- **Play asks before it starts.** With a Steam account it runs `gw2-steam-probe --preflight` and says
  what's missing: no Steam, not running, not signed in, no Guild Wars 2 on the account, or a Steam that
  isn't as Valve signed it. The probe never asks for a ticket, and no Steam ID reaches a log.
- **The game starts directly.** Play runs `Gw2-64.exe -provider Steam` with `SteamAppId` and
  `SteamGameId` at 1284210. The registry's `SteamClientDll64` names `gw2steamclient.dll` for the
  session only, and what was there before goes back when the session has ended, or at the next command
  if its watcher was killed. I don't write a `pid` or an `ActiveUser` for a Steam that isn't there, and
  the adapter needs no `WINEDLLOVERRIDES`.
- **`-provider Portal` in the launch options wins.** Then, and with an ArenaNet account, Play starts
  the game without the probe, the app ids, the registry value or the overlay.
- **The overlay is for buying gems, one session at a time.** `play --buy-gems` puts
  `WINE_MAC_STEAM_OVERLAY=1` in the rule of `Gw2-64.exe`, never in `CefHost.exe`'s. It isn't a setting,
  and the next Play is without it.
- **Steam for Mac is the player's.** The app never waits for it to quit or quits it. It starts it in
  one case only (amended for #682, below).
  `steambg`, `quitsteam` and `show-steam` went once the window had lost their rows (#702).
- **I debug the rest live, on `0.3.x-dev` builds.** The login in the game, the guild roster, the
  Trading Post and a real gem purchase aren't proven yet. They have to work before 0.3.0 ships.

## Rejected

- **Both Steams, behind a development switch.** Two ways to install, start and end a session, and two
  sets of checks, for a Steam I'm about to remove.
- **Waiting for a real gem purchase before the cutover.** The dev builds are where I can make one.
- **Making the overlay the default.** It is Valve's code inside the game's process, and only the
  Gem Store needs it.

## Consequences

- A player with a Steam account needs Steam for Mac in the Applications folder, signed in.
- Steam no longer updates the game in the bottle. The game's own launcher does, as on ArenaNet's route.
- A bottle from 0.2.x keeps its Windows Steam folder, since the game is in it. Nothing there runs.
- A build of the app without `gw2steamclient` can't play with a Steam account, and says so.
- If something in the live tests fails, 0.2.4 and 0.1.x still play through the Windows Steam.

## Amendment: Play starts Steam (2026-12-25, #682)

Play used to stop with "Open Steam" when Steam was closed. Now it starts it hidden, with
`open -g -j -a /Applications/Steam.app --args -silent`, and asks the probe again every second for up
to 45 seconds. `install steam` asks the same way.

- **Only after the probe's exit 13.** The app and its libraries have then passed Valve's signature
  checks and only the running Steam is missing. A Steam that is missing, isn't as Valve signed it, or
  hasn't finished setting itself up (`not_setup`, which was `not_running` before) is never started.
- **Once.** Exit 13 with a Steam that runs and doesn't take connections yet is waited for, not opened
  again.
- **A Steam that Play started gets 10 seconds to sign in.** Its saved login may take a moment to
  connect, and the probe says `not_signed_in` until then. With a Steam that already ran, that answer
  ends Play at once, as every other one does in both cases.
- **The window keeps Play on `not_running`.** Every other problem still takes its place.

## Amendment: only Play asks during a session (2026-12-27, #713)

`status` ran the probe each time the window came to the front. The probe signs up with Steam under
1284210 too, and as it ended Steam logged "Game 1284210 going away" and stopped following the running
game. A Buy Gems attempt 30 seconds later failed with error 100104. I haven't confirmed that one
causes the other.

`status` and `steam-status` now say `ok` without asking while a session runs. A lock of its own
(`.steam-lock`) keeps their check and a game's start apart. I don't use `.launch-lock` for it: Play and
the watcher take that one without waiting, so a status at the wrong moment would make Play fail.
