# A development build runs the Metal 4 bisect by itself

Decided 2026-12-02. Status: accepted. `arm64` only.

A tester's M2 Max freezes on Metal 4 within seconds to minutes. With `DXMT_MTL4_SERIALIZE=1` the
same build ran for hours at 75 Hz without a GPU error, so one Metal 4 pass starts before a pass it
depends on has finished (jdrly/dxmt#353). jdrly/dxmt#384 split that switch into its parts, and
v0.2.3-dev.3's release page gave a plan of seven steps: before each session the tester replaces
`compatdb.local` with the step's line, and the outcome picks the next step. A player shouldn't
edit config files between sessions, and one wrong line wastes a session. The app knows the step,
writes the game's rule and can read DXMT's log, so it runs the plan itself.

## Decision

- **The plan is a table in `gw2om.sh`** (`BISECT_PLAN`), dev.3's seven steps as they are, with
  step 6's freeze as an eighth: `DXMT_MTL4_SERIALIZE=1` once more, then the end.
- **At each Play at Metal 4** in a development build, the step's entry goes into the game's rule,
  after the lines of `dev-switches.conf`, while my DXMT fork in the engine has the variable.
- **The next Play judges that session** from `Gw2-64_d3d11.log`, if the game wrote it after the
  Play that put the step in. A `Device error` line means it froze. Without one, 300 STATS lines
  mean clean: my fork writes one for each 2 s of frames, so that is 10 minutes. Fewer is short, and
  the step runs again. A log without Metal 4's startup line is a session that drew with Metal 3,
  and it doesn't count.
- **At the end** the rule keeps `DXMT_MTL4_SERIALIZE=1` at Metal 4, stable at a lower frame rate,
  and nothing is judged any more.
- **The state is `bisect.conf`** next to `settings.conf`: the step, the time of the Play that put
  it in, and each outcome with its date.
- **The session report** prints the step and its value, or where the plan ended, with the
  outcomes so far, from `session.env`'s `BISECT=` line.
- **Not touched.** A line of `compatdb.local` or `dev-switches.conf` for the same variable wins,
  the plan stands aside, `install.log` says so, and that session doesn't count. Neither does a
  session at Metal 3. A release build never reads or writes `bisect.conf`.

## Consequences

- The outcome shows one zip late. The zip after a session names the step that ran, and the next
  one has its outcome. I read the DXMT log in each zip myself anyway.
- Clean counts frames, not time. Loading screens and a game in the background at 30 fps count,
  and a stall without frames doesn't. With `DXMT_STATS=0` no session is ever clean.
- A freeze after 10 minutes is still a freeze.
- CefHost.exe's rule unsets every entry of the game's, so at step 1 the launcher and the Trading
  Post lose the session's `DXMT_DEPENDENCY_COMPRESSION=1` too and run at my fork's default, off.
- A dev.3 tester's `compatdb.local` makes the plan stand aside, so the release notes ask for it to
  be deleted once.
- Uninstall removes `bisect.conf`. A build without the plan ignores the file, and the rule loses
  `DXMT_MTL4_SERIALIZE=1` with it.

## Alternatives I rejected

- **The tester edits `compatdb.local` before each session.** dev.3's way, and the reason for this.
- **Lines in `dev-switches.conf`.** The same edit in another file.
- **Judging when the game quits, in the session's watcher.** A freeze can end with the Mac
  restarted, and the watcher with it. Every next session starts with a Play.
- **Session length from the log file's age.** DXMT's lines have no times, and the file's age
  counts Steam, the launcher and a frozen screen.

## Evidence

- #441. jdrly/dxmt#353, #384 and #385 (`da71546`, the parts). v0.2.3-dev.3's release page.
- The tester's logs of 2026-12-02, each judged by `bisect_outcome`. 13:16 with
  `DXMT_MTL4_SERIALIZE=1`: 3,458 STATS lines and no `Device error`, clean. 15:23, 15:28 and 15:32
  without it: a `Device error` after 41, 72 and 26 STATS lines, froze. 21:03 with
  `DXMT_MTL4_RESIDENCY_AUDIT=1`: froze after 37. An earlier session in 21:03's zip ran with
  `DXMT_METAL4=0` and reads as Metal 3.
