# A pull request's dry run runs the settings group alone, and no renders

Decided 2026-11-19. Status: superseded by ADR 0060 (#689): no pull request starts a dry run, and a dev
build runs no Checks job. `arm64` only. It narrows two lines of earlier records for a
pull request's dry run: 0013's "a dev build runs `renders`" and 0015's "`package` waits for all
the groups". A dev build I dispatch keeps both.

A pull request that changes a build script or a workflow starts Checks and a Dev build dry run on
the same commit. Both ran the four sandbox groups and `renders`, five macOS jobs each, and my
account runs five at once. In the five dry runs since #286 the jobs waited 44:53 for a runner in
the median, and such a push went green after 31:29 in the median of 7 pushes, against 16:32 for
8 pushes with Checks alone.

The two runs mostly checked the same things. On one commit, dry run 44557321338 and Checks
44557321348 shared about 905 checks. The dry run's app has my real DXMT and none of my `ntdll.so`,
`winemac.so` or FEX, so it ran 22 checks Checks doesn't, 20 of them in `settings`. Its suite went
red where Checks was green four times, each time for the test and never for the app.

So `devbuild.yml` passes `checks.yml` two inputs on a pull request: `groups` `["settings"]` and
`renders` false. The dry run still proves what only it can: the plan, my real DXMT staged with its
refusals, the build from it, `settings` on an app without my other three files, and the package.
Checks runs every group on the same commit, and `renders` when the change can reach them by 0013's
list. A run I dispatch, with publish false or
not, runs every group and `renders`, as before.

## Consequences

- Two checks in `sessions` run in no pull request run, and in no build dispatched with all my
  components: "repair unpacks the engine again and puts the ntdll.so Settings asks for in:
  engine" and "repair unpacks the engine again and puts the winemac.so Settings asks for in:
  engine, and the ntdll.so: engine". Checks runs both with `mine`. A build dispatched without
  `wine_commit` and `macdrv_commit` still runs them with `engine`.
- A pull request no longer runs `sessions`, `rest` and `move` against my real DXMT. The next dev
  build I dispatch does, before it publishes anything.
- A pull request that changes only `scripts/build-addon.sh` starts a dry run, and is on 0013's
  list, so it now runs `renders` nowhere.
- `groups` is a JSON array, because an expression can't split a string. Empty, or Checks run on
  its own, is all four.
- The dry run's `settings` job is a sixth macOS job, so it can wait for a runner while Checks
  holds five.
- Amended 2026-12-22 (#543): a pull request's dry run runs no sandbox group either. I decided this
  after `settings` in the dry run kept taking a sixth macOS runner, for about 4 minutes, from the five
  Checks was using on the same commit. `devbuild.yml` now passes `groups` `[]`. The dry run still
  proves the plan, my real DXMT staged with its refusals, the build from it and the package. What
  it gives up are the 20 checks for an app without my `ntdll.so`, `winemac.so` and FEX: no pull
  request runs them now, and a build I dispatch without those commits still does. That reverses the
  first alternative below.
- Amended 2026-12-22 (#543): a build I dispatch on a commit Checks has passed runs `settings` and
  `rest` alone, and no `renders`. The plan job asks GitHub: the newest Checks run on that exact sha
  ended success, `sandbox (sessions)`, `(addons)` and `(move)` each passed in it, `renders` passed
  or was skipped, and the commit has `arm64`'s head in it, since Checks tests the merge. The run has
  to be a pull request's of this repository, and every pull request with that head has to go into
  `arm64`: one into another branch was tested merged into that branch. A read that
  fails, a missing run or anything else runs everything. A notice on the run names the run that
  counted, or says why everything runs.
- Checks runs on pull requests and on pushes to `main`, not on pushes to `arm64`, and I publish only
  from `arm64`, where a squash commit has no Checks run of its own. For such a commit the run on its
  pull request's head counts instead: the pull request merged into `arm64` as that very commit, both
  commits have the same git tree, so the same files byte for byte, the head has the squash commit's
  parent in it, and the run meets the same conditions. Without the parent, a change `arm64` had while
  Checks ran and reverted before the merge would go unseen: the trees match, and Checks tested other
  files. #542's head `849badd4` and its squash commit `63bcfe4a` are such a pair. A pull request
  squashed when `arm64` had changes its branch didn't have gets another tree, and its build runs
  everything.
- The dispatched components rarely are the ones Checks tested, so the two groups that read which
  switches a component names stay: `settings` (the install, Settings and the game's rules) and
  `rest` (`dev-switches.conf`). The other three only look at whether a component of mine is there and
  put its commit into the texts they expect. Dispatched run 47802716916 and Checks run 47737891535 on
  its pull request had other commits and ran the same checks by name in `sessions`, `addons` and
  `move`. Checks' app has all my components, so a build without `wine_commit`, `macdrv_commit`,
  `fex_commit`, a KosmicKrisp or an `mmdevapi.dll` runs everything.
- Amended 2026-12-24 (#567, ADR 0046): a pull request starts a dry run only when it changes
  `devbuild.yml` or `scripts/release.sh`, and the dry run leaves `packaging-checks` to Checks on the
  same commit. For a change to another build script or to `checks.yml` I dispatch one with
  `publish=false` when I need it. The plan job counts only Checks' pull request runs, not one I
  started by hand on the same commit. A pull request that only pinned components skipped the sandbox,
  so the dev build after it runs every group.

## Alternatives I rejected

- **No sandbox group in the dry run.** That saves the sixth job, but then the 20 checks for an app
  without my files run in no pull request run. No build I ship is such an app today, and I'd
  still rather keep them.
- **Keeping the dry run whole.** Its extra coverage is 22 checks. 15 of my last 27 pull requests
  started a dry run, and the audit puts the cost at about 15 minutes of wall time on each.

## Evidence

- #318. Dry run 44557321338 and Checks 44557321348 on one commit: the `sessions` logs differ by
  the two checks above, run with `engine` in the dry run and with `mine` in Checks.
- `advisor-plans/2026-11-19-ci-audit/AUDIT.md` in my workspace, recommendation 1.
