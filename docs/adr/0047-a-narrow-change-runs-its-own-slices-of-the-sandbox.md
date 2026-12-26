# A narrow change runs its own slices of the sandbox

Decided 2026-12-24. Status: accepted. `arm64` only. Issue #571. Amends ADR 0013 and ADR 0015, and
goes on from ADR 0046.

Amended on 2026-12-26 (#689, ADR 0060): the slices run in `scripts/verify.sh` on my Mac. Checks started
by hand runs the five whole groups, and the Dev build runs no group and looks for no pass.

After ADR 0046, a pull request that touches `src/gw2om.sh` still ran the whole sandbox suite: five
macOS jobs of 389 to 482 s, for a change that often reaches one row of Settings. I wanted a narrow
change checked in under five minutes, and everything else checked as before.

## Decision

- **The suite is one file per area.** `scripts/sandbox/<area>.sh` has an area's checks and
  `scripts/sandbox/lib.sh` what every run needs. `scripts/test-sandbox.sh` stays the way in.
  `--group <group>` runs the same five groups in the same order as before, with the same 1,462 checks.
  `--slice <area>` runs one area alone, in a sandbox and on an install of its own (its fixture).
  `core-smoke` is one more slice: a dry run, an install through Steam and a Play.
- **`scripts/classify-changes.py` picks the jobs**, for `checks.yml` and for `scripts/verify.sh`. The
  two copies of the file lists are gone. For `src/gw2om.sh` it finds the function each changed line is
  in. Each function it knows has the slices that check it, and takes over those of every function that
  calls it. One or two slices run next to `core-smoke`, on at most two macOS jobs.
- **What it doesn't know is the whole suite.** That is a line outside a function (the pins and the
  tables), a function it doesn't name (`safe_rm`, `run`, `wine_do`, the locks, `write_rules`,
  `apply_engine_files` and every other shared helper), a caller it doesn't know, three slices or more,
  a file nobody listed, and a diff it can't read. A push, the nightly run, a run by hand and a dev
  build never ask it. A pull request that changes the script itself runs everything, so it can't
  narrow its own run.
- **A slice is never a pass of its group.** Its job is named `sandbox-slice (<areas>)`. Only a job
  that runs a whole group is named `sandbox (<group>)`, and `devbuild.yml`'s plan looks for exactly
  that name before it leaves a group out (ADR 0022). So after a narrowed pull request the next dev
  build runs all five groups. `devbuild.yml` didn't change.
- **The check of Mach9's and my loader's real signatures** runs with the group `settings`, and on one
  slice job when `src/loader/` or a `loader_` function changes. `engine_matches` and the `ENGINE_`
  pins are the whole suite, which has it.
- **`gw2om.sh` starts fewer processes.** `setting_into VAR key` and its kin set a variable where
  `$(setting key)` forked a shell, and the state files are read with `read` where `sed`, `head` and
  `grep` ran. The plain functions stay as thin wrappers where something still calls them.
- **The `move` group no longer hashes a gigabyte of zeros.** Its check that nothing in 0.1's folders
  changed took a sha256 of a sparse 1.1 GB `Gw2.dat` about 50 times, about 270 of its 461 s.
  `scripts/sandbox/sparsesum.c` still reads every byte, and hashes the size and the blocks that aren't
  all zeros. Every rename, rollback, `TERM`, `KILL` and recovery check is as it was.

## Measured

Processes one call starts, with macOS's bash 3.2.57 built to log its forks, on a finished install:

| Command | Before | After |
|---|---|---|
| `gw2om.sh status` | 246 | 97 |
| `gw2om.sh settings` | 331 | 16 |
| `gw2om.sh rules` | 170 | 58 |

I compared the old and the new script on 82 states of an install with `status`, `settings`, `rules`,
`env` and `session-status`: the output, the exit codes and the files they write are the same, but for
the clock in `session-status`. One thing differs on purpose. Launch options that are only `-n`, `-e` or
`-E` now show in `settings`. `echo` used to swallow them.

The jobs before this, from Checks run 51474914377: `settings` 416 s, `sessions` 443, `addons` 436,
`rest` 373 and `move` 461. On my Linux server, with stand-ins for macOS's own
tools, `move` went from 320 s to 153 s. The times on a macOS runner come from
this pull request's own Checks, which runs all five groups, and the first narrow pull request after it.

## Consequences

- A narrow pull request doesn't run the other areas. I take that risk for a function whose callers I
  know, and the nightly run (once it starts, ADR 0046), the next dev build and
  `gh workflow run checks.yml --ref arm64` run them all.
- The commands and lists that call many areas (`cmd_play`, `cmd_install`, `status_*`, `repair_files`
  and the rest of `HUBS`) don't widen what they call. A change in one of them is still the whole
  suite, or its own area's.
- **It will rarely narrow a change as I work now.** Of the last 46 commits on `arm64` that changed
  `gw2om.sh`, it would have narrowed none: 43 also changed a line outside every function, which is the
  whole suite, and the other three a shared helper or a pinned rules text. Most of those lines are comments between functions or rows
  of the tables `DEV_SWITCHES` and `DEV_GONE`. If those tables were the slice `dev-switches`' and such
  comments nobody's, 9 of the 46 would have run slices. I left that out: it loosens the rule for a
  top-level line, and that is a decision of its own.
- arcdps, ReShade and the two together share most of their helpers, so a change there is often three
  slices, which is the whole suite. The same goes for the pair of game folders in the move.
- A function's slices are the areas that check it, not only the one it is named after. With checks in
  three areas or more (`set_arcdps`, `cmd_uninstall`, `cmd_repair`, `sync_uiscale`) it is the whole
  suite. A new check of a function in another area's file needs that area in `OWN` too, and nothing
  finds that by itself.
- A new function in `gw2om.sh` runs the whole suite until I give it its slices in `OWN`. Naming it
  there takes a caller check the script's self-test makes in `lint`, and it refuses an entry that
  would end up as the whole suite anyway.
- An area that needs something an earlier area of its group leaves behind needs it in its fixture too.
  The groups don't show a gap there. Only the slice does.
- `scripts/sandbox/*.sh` have no `#!` line, since only `test-sandbox.sh` reads them. `lint` and the
  syntax check find them by their `# shellcheck shell=bash` line.

## Alternatives I rejected

- **Slices from a coverage run alone.** Every area installs the app first, so most functions run in
  every area. I used the coverage to check the map, not to make it.
- **Narrowing by GitHub's list of files and patches.** GitHub leaves out the patch of a large diff, and
  a patch doesn't have the whole file to find callers in. The merge commit has both.
- **Editing `devbuild.yml` to understand slices.** Its test is an exact name. The name is the safer
  place to keep them apart.
