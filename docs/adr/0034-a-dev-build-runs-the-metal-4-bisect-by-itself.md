# A development build runs the Metal 4 bisect by itself

Decided 2026-12-02. Amended 2026-12-06 (#475, #479). Status: superseded by ADR 0054. `arm64` only.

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
  after the lines of `dev-switches.conf`, while my DXMT fork in the engine has the variable. So
  does the Play's mark, `DXMT_BISECT_PLAY=<its time>`, a variable my fork doesn't read.
- **The next Play judges that session** from the newest DXMT log whose startup line shows that
  Play's session ran the step: my fork's `GW2 fork <version> set:` line names every `DXMT_*`
  variable of the game's process, so it has to have the Play's mark and the step's entry, with
  `DXMT_DEPENDENCY_COMPRESSION=1` at steps 2 to 8 and no `DXMT_MTL4_SERIALIZE` at step 1. The four
  rotated logs count too, since any launch in between, a release's say, rotates the session's log
  and can write its own, even with the same entry from a line of the player's. A `Device error` line means it froze. Without one, 300 STATS
  lines mean clean: my fork writes one for each 2 s of frames, so that is 10 minutes. Fewer is
  short, and the step runs again. A log without Metal 4's startup line is a session that drew with
  Metal 3, and it doesn't count.
- **At the end** the rule keeps `DXMT_MTL4_SERIALIZE=1` at Metal 4, stable at a lower frame rate,
  and nothing is judged any more.
- **The state is `bisect.conf`** next to `settings.conf`: the step, the time of the Play that put
  it in, and each outcome with its date.
- **The session report** prints the step and its value, or where the plan ended, with the
  outcomes so far, from `session.env`'s `BISECT=` line.
- **Not touched.** A `compatdb.local` rule that can reach the game (for `Gw2-64.exe`, for every
  program with `exe=*`, or for GW2's Steam app with `exe=steam:1284210`) or a line of
  `dev-switches.conf` that sets either variable of the plan wins, read as compatdb reads it:
  without case, with a value or without one, which unsets the variable. A player's `DXMT_MTL4_SERIALIZE` hides the freeze step 1
  looks for, and a player's `DXMT_DEPENDENCY_COMPRESSION` the one the later steps do. The plan
  stands aside, `install.log` says so, and that session doesn't count. Neither does a session at
  Metal 3. Amended 2026-12-06 (#475, #479): once my DXMT fork names
  `DXMT_MTL4_RENDER_FENCE_ALL_STAGES` (jdrly/dxmt#384, jdrly/dxmt ADR 0025), the regular Metal 4
  rule emits `DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1` (ADR 0039), and the plan stands aside at every
  step and at `stop` — leaving `DXMT_DEPENDENCY_COMPRESSION=0` and `DXMT_MTL4_SERIALIZE=1` out of
  the game's rule — whenever `DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1` is active in the game's rule,
  `dev-switches.conf` or `compatdb.local` (following compatdb precedence, so an explicit `=0` in
  `dev-switches.conf` or a `Gw2-64.exe`/`steam:1284210` rule in `compatdb.local` lets the bisect
  run again); `bisect_ran` also rejects any log whose startup line ran with
  `DXMT_MTL4_RENDER_FENCE_ALL_STAGES=1`. A release build never reads or writes `bisect.conf`.

## Consequences

- The outcome shows one zip late. The zip after a session names the step that ran, and the next
  one has its outcome. I read the DXMT log in each zip myself anyway.
- Clean counts frames, not time. Loading screens and a game in the background at 30 fps count,
  and a stall without frames doesn't. With `DXMT_STATS=0` my fork writes neither STATS lines nor
  its startup line, so no session counts, a freeze included.
- A freeze after 10 minutes is still a freeze.
- A session counts only with my fork's startup line. Wine cuts a line at 1020 bytes; the tester's
  were 614 to 699, so the step's entry and the mark at its end fit with room to spare. More than four launches
  between two Plays rotate the session's log away, and the step runs again.
- CefHost.exe's rule unsets every entry of the game's, so at step 1 the launcher and the Trading
  Post lose the session's `DXMT_DEPENDENCY_COMPRESSION=1` too and run at my fork's default, off.
- A dev.3 tester's line in `compatdb.local` makes the plan stand aside, so the release notes ask
  for that line to be removed once.
- Uninstall removes `bisect.conf`. A build without the plan ignores the file, and the rule loses
  `DXMT_MTL4_SERIALIZE=1` with it.

## Alternatives I rejected

- **The tester edits `compatdb.local` before each session.** dev.3's way, and the reason for this.
- **Lines in `dev-switches.conf`.** The same edit in another file.
- **Judging when the game quits, in the session's watcher.** A freeze can end with the Mac
  restarted, and the watcher with it. Every next session starts with a Play.
- **Session length from the log file's age.** DXMT's lines have no times, and the file's age
  counts Steam, the launcher and a frozen screen.
- **Any log newer than the Play, or any whose startup line has the step's entry.** A release's
  session would count for the step, with the entry from a line of the player's in the second case.

## Evidence

- #441. jdrly/dxmt#353, #384 and #385 (`da71546`, the parts). v0.2.3-dev.3's release page.
- The tester's logs of 2026-12-02, each judged by `bisect_outcome`. 13:16 with
  `DXMT_MTL4_SERIALIZE=1`: 3,458 STATS lines and no `Device error`, clean. 15:23, 15:28 and 15:32
  without it: a `Device error` after 41, 72 and 26 STATS lines, froze. 21:03 with
  `DXMT_MTL4_RESIDENCY_AUDIT=1`: froze after 37. An earlier session in 21:03's zip ran with
  `DXMT_METAL4=0` and reads as Metal 3.
