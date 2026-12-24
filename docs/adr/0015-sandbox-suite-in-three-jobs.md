# The sandbox suite runs as three groups in three jobs

Decided 2026-11-17. Status: accepted. `arm64` only. It changes 0012, which made two groups.

0012's `steam` group was the life of one Steam install, and it set the run's length: 646 s on a
pull request (run 43873442914), with no place to start over. Its second half, from "Steam in the
background after the first login" to `Uninstall`, worked on the install and the settings its first
half left. Now `GROUP` cuts `scripts/test-sandbox.sh` there too, and the second half makes its own
install. `settings` is the dry runs to Collect Logs on one Steam install. `sessions` is Steam in
the background to `Uninstall`, and when it runs alone it starts with `fixture_install`. `rest` is
unchanged: what starts from nothing after `Uninstall`. The Checks workflow runs the three as a
matrix of three jobs with a limit of 15 minutes, 20 for `sessions` since #269. Without `GROUP` the
suite runs as it always did and never calls the fixture.

`fixture_install` is the install from "Install through Steam" and "Steam downloads the game", then
the few lines the first half's other sections leave behind and the session checks read: launch
options, `ncpu` below 8 CPUs, the interface scale, Metal 3 with debug off, and Steam's `config/`
folder. I found each by copying the sandbox at the cut once after the first half and once after the
fixture, and comparing the two.

In the pull request run 44123244664, on a slow runner, the suite's own seconds were 577, 435 and
382 for `settings`, `sessions` and `rest`, and the jobs took about 10, 8 and 7 minutes. In the dev
build dry run of the same commit the three groups took 254, 270 and 411 s.

## Consequences

- For about six minutes a run holds four macOS runners, the three groups and `renders`. My account
  gets five at once across all my repositories.
- A section before Collect Logs (or before ReShade, for `addons`) that leaves state later checks
  read needs the same line in `fixture_install`, or `GROUP=sessions` and `GROUP=addons` start from
  another install than the full run. The full run never calls the fixture, so only the group jobs
  show the difference.
- The stand-in engine's `ok` counts in each group, so the three counts add up to two more than a
  full run's.
- The dev build calls the same jobs through `checks.yml`, and its `package` job waits for all
  three.
- On 2026-11-19 I gave `sessions` 20 minutes and kept 15 for `settings` and `rest` (#269). After
  #278 brought ReShade's sections from `main`, `sessions` took 13 min 58 s (Checks run
  44448554814), about 226 s of that in ReShade's sections.
- 0012's rule for a new section still holds: it goes into the group whose install it uses, and a
  section that starts from nothing goes into `rest`, or into a group of its own once `rest` passes
  8 minutes.
- On 2026-11-19 the move of 0.1's install (#281) got that group of its own, `move` (#285): `rest`
  ran out of its 15 minutes in the 0.2.0-rc.1 dev build (run 44464935469). Each group's limit is
  now about 1.7 times its slowest job, as `checks.yml` says. The stand-in engine's `ok` isn't a
  pass in `move`, so the four counts still add up to two more than a full run's.
- Amended 2026-12-05 (#471): `sessions` grew to 959 s (16 min) in run 47544231024 after the loader
  and Metal 4 bisect sections joined it, and `rest` grew to 828 s (13 min 48 s) as
  `dev-switches.conf` migrations piled up. The suite now runs as five groups: `settings` (dry runs
  to Collect Logs), `sessions` (the `CALL_LIMIT` self-test plus Steam in the background to My
  loader and Metal's cache), `addons` (ReShade to Uninstall on its own `fixture_install`, plus the
  ArenaNet route, a failed first install and Stop waiting), `rest` (existing game files and
  `dev-switches.conf`) and `move` (the move of 0.1's install). That updates 0012's start-from-nothing
  rule above: sections after Uninstall that start from nothing split between `addons` and `rest` to
  keep group lengths even. Without `GROUP`, the suite still runs every section in file order. The
  stand-in engine's `ok` isn't a pass in `move` or `addons`, so the five pass counts still add up to
  two more than a full run's. Job limits stay at the earlier conservative caps (19 min for
  `settings`, 24 min for `sessions` and `addons`, 21 min for `rest`, 20 min for `move`) until the
  five-group split has measured dev-build timings.
- Amended 2026-12-22 (#543): `sessions` had become the slowest group. In Checks runs 50905067867 and
  50918784103 its job took 519 and 540 s, against 408 and 363 s for `rest`. The `CALL_LIMIT`
  self-test (30 to 33 s) starts from nothing and moved to `rest`. "My loader and Metal's cache" (28 to
  36 s) moved to `settings`, where it goes on from the install Collect Logs leaves. On those two runs'
  numbers the jobs come to about 435 s for `settings`, 465 for `sessions`, 440 for `addons` and
  `move` and 415 for `rest`. `move` is one long section, so the split can't get much below that. The
  file's order, a run without `GROUP` and the 1,420 passes the groups add up to are unchanged. A
  check that reads which switches a component names belongs in `settings` or `rest` (0022).
- Amended 2026-12-24 (#567, ADR 0046): the five groups don't run for a pull request that changes only
  `prebuilt.lock` and docs. The check that `gw2om.sh` has no recursive `rm` outside `safe_rm`, and the
  check of that check, moved from `move` to `lint` (`scripts/check-safe-rm.sh`), so the suite has two
  passes fewer. `renders` runs next to `build` now, so it no longer holds a runner for all of the time
  the groups need theirs.
- Amended 2026-12-24 (#571, ADR 0047): the sections are files, one per area, in `scripts/sandbox/`, and
  the five groups run them in the same order. An area can also run alone as a slice, from a fixture of
  its own (`fixture_of` in `scripts/test-sandbox.sh`), so what an area reads from the one before it has
  to be in that fixture too.

## Alternatives I rejected

- **Cutting `steam` without a fixture.** The second half then needs the first half's install, so the
  two can't run side by side.

## Evidence

- #250, PR #255 (`6d3e44b`): the three pass counts on the rented M1 (412, 213 and 143, the whole
  suite's 766 plus 2) and `GROUP=sessions` five times in a row.
- Checks run 44123244664 and Dev build dry run 44123244879, both at PR #255's last commit.

Source: `advisor-plans/2026-11-17-ci/003-app-sandbox-sessions-group-own-install.md` in my
workspace, for #250.
