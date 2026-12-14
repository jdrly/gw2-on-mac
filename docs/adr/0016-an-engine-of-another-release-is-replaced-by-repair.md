# An engine of another release is replaced by Repair

Decided 2026-11-17, amended 2026-12-14 (#263). Status: accepted. `arm64` only.

The engine pin moves with an app update: 0.2's first dev build pinned Mach9 0.3.1, and #261 moves
it to 0.4.0. It is the first move on a Mac that already has the app installed. The engine there is
then one of another release. Its `.gw2om-source` names the old tarball, and its wineserver speaks
another protocol (972 against 0.4.0's 973), so neither the app's files of mine nor the game may run
on it.

Before this decision the app took that engine for none at all: `status` said `installed=no`, the
window showed the install chooser over a bottle with the game in it, Play said "not installed",
and Repair could not be reached from the window.

Now an engine of another release still counts as installed:

- `status` prints `installed=yes` and `engine_installed=old` for a recognized earlier release
  (Mach9 0.3.1 or 0.4.0), or `engine_installed=other` for an unknown, damaged, or newer engine.
- When `status` reports `engine_installed=old` and no operation runs, the window starts Repair by
  itself once per launch with the install's step list and progress, then transitions to *Ready*.
  An unknown, damaged, or newer engine (`engine_installed=other`) stays on explicit Repair.
- While Steam, the game, ArenaNet's installer, or the bottle's Wine runs (`busy`), the window shows
  a waiting state explaining the engine updates once they quit, polls `status` every few seconds, and
  starts Repair as soon as nothing runs. If the app quits first, the next start does it.
- Pressing Play with a recognized older engine (`engine_installed=old`) starts Repair (or attaches
  to one already running or waiting) and starts the game once it succeeds. If the update fails or is
  cancelled, Play does not start, the pending launch is cleared, and the window shows why.
- From the command line or for `engine_installed=other`, Play refuses and names both engines and
  Repair, and the *Ready* panel's chip and the *This Mac* panel's Engine cell say "Repair to
  update". `set` keeps my files out of the old engine and says why (the guard of #261).
- Repair downloads the pinned engine and replaces the old one atomically under the session lock
  (#506, #510), which `install_engine` already did for any engine whose `.gw2om-source` isn't the
  pin. It refuses while Steam, the game or the bottle's Wine runs, as it always has. A failed
  download, verification, or unpack leaves the old engine in place, stops without retrying, and
  shows `gw2om.sh`'s error naming Repair.
- My DXMT tree, `ntdll.so`, Mac driver, `mmdevapi.dll`, FEX, KosmicKrisp, loader, and refreshed
  `compatdb.rules` go into place before the first Wine launch after the upgrade.

## Consequences

- An engine move costs me no manual Repair click after an app update: the app replaces a recognized
  earlier engine by itself, or waits calmly until Steam or the game has quit.
- The bottle stays. Wine updates the prefix at its first start on the new engine.
- The next engine move needs nothing new in the app: the pin and the files' hashes move, and the
  previous release's sha256 joins `engine_known_old` and `engine_label`.
- A failure during the automatic replacement never loops: it leaves the old engine intact and waits
  for an explicit Repair click, Play, or the next launch of the app.
- Amended 2026-12-14 (#263): replaced the manual-Repair first step with automatic replacement on
  app update, because an engine move always comes with an app update and a manual step only delays
  the player. Unknown, damaged, or newer engines (`engine_installed=other`) stay on explicit Repair.

## Alternatives I rejected

- **Play downloading the engine directly.** Play would wait on a 130 MB download with no progress
  shown; routing Play through Repair reuses the install step list, progress bar, and lock recovery.
- **Auto-replacing unrecognized engines.** A damaged `.gw2om-source`, custom build, or newer engine
  from a downgrade shouldn't be overwritten silently; `engine_installed=other` keeps it on explicit
  Repair.

## Evidence

- #261 and its pull request: the sandbox checks for an old engine (status, Play's refusal, Repair
  refused while the old engine's Wine runs, a failed download that keeps the old engine, and the
  replacement).
- #263 and its pull request: automatic replacement on launch, busy waiting state and polling,
  Play-after-update handoff, `engine_installed=old` vs `other`, renders (`main-engine-waiting`,
  `main-engine-updating`, `main-engine-failed`), and sandbox checks for stand-in Steam and ArenaNet.
- `git log -G'^ENGINE_(SHA256|URL|NAME)=' -- src/gw2om.sh` on both branches: no earlier move of an
  installed engine.
