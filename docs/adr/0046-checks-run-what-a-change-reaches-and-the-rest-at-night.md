# Checks run what a change reaches, and everything at night

Decided 2026-12-24. Status: accepted. `arm64` only. Issue #567. Amends ADR 0011, ADR 0013, ADR 0015
and ADR 0022.

Amended on 2026-12-25 (#669): the macOS jobs of Checks and the Dev build run on `nomac`, a clean Mac
of NoMac's for each job (macOS 26.6, Xcode 27.2), so they no longer wait for GitHub's five. `addon`
stays on GitHub's `xcode-27`: it starts Mach9's real Wine, which is built for macOS 27.0 and exits
134 on 26.6. It moves when NoMac has a macOS 27 image.

Amended on 2026-12-25 (#674): `addon` runs on Depot CI's `depot-macos-27` (macOS 27.2), as
`.depot/workflows/addon.yml`, so nothing on `arm64` waits for `xcode-27` any more. It asks the same
`scripts/classify-changes.py`, and it also runs on every push to `arm64`. A change to that file runs
`addon` alone, and one to `checks.yml` no longer runs it. The Dev build's pre-release is made by a
`publish` job on GitHub's own runner, the one job that may write to the repository. `package`, on
`nomac`, only reads.

Amended on 2026-12-26 (#689, ADR 0060): no pull request, push or schedule starts a macOS job any more.
The nightly run and the Dev build's dry run are gone, and what a change reaches is what
`scripts/verify.sh` runs on my Mac.

I measured my last 68 to 113 workflow runs. A pull request's Checks took 16.7 to 17.4 minutes in the
median. It queued 6 to 10 `xcode-27` jobs, about 3,165 seconds of macOS runner time, and my account
runs five macOS jobs at once. Every failure those runs caught was in the part the pull request had
changed. None came from a dry run of the Dev build or from the packaging scripts' own refusals on a
pull request that didn't touch them.

## Decision

- **A pull request that changes only `prebuilt.lock`, or that and docs, runs `lint`, `compatdb` and
  `build`.** `build` fetches each pinned file, checks its sha256, its `VERSION` and its base, and
  builds the app from them. The sandbox doesn't run: it uses a stand-in engine, and nothing in my
  scripts changed. When a `fex_` line changed, `addon` runs too, as a short smoke test of that FEX.
  `prebuilt.lock` with any other file runs everything it did before, and `THIRD_PARTY_NOTICES.md`
  counts as another file, since `build.sh` copies it into the app.
- **The stress test's modes are in `addon/ui-scale/test/run-stress.sh`**, not in `checks.yml`. A new
  mode is a change to `addon/` alone. `smoke` runs the same modes with a shorter probe and queue.
- **`packaging-checks` is a job of its own.** It has what `build` did after its app was finished:
  what `build.sh`, `stage-components.sh` and `release.sh` refuse, and `build.sh --fast`, about 57 s.
  It runs when one of those three scripts or a workflow changes, and nothing waits for it but the
  run's result. It builds the app itself, because the refusals change `prebuilt/` and `dist/`, and
  `--fast` is a second build in the same checkout.
- **The check that `gw2om.sh` has no recursive `rm` outside `safe_rm` is in `lint`**, as
  `scripts/check-safe-rm.sh`. It reads text, and it was at the end of an 8-minute macOS job. It still
  proves on each run that it finds the four forms it is for.
- **`renders` doesn't wait for `build`.** `ui-render.sh` takes the fonts, the art, the icon and the
  versions from the checkout, and draws up to eight windows at once. Each window keeps its whole
  1.2 s to settle. Settings' panes go one after another, because every `SettingsView` reads its pane
  from the same user default.
- **A pull request's Dev build dry run starts only for `devbuild.yml` and `release.sh`.**
- **A new push to a pull request cancels the run before it, and nothing else is ever cancelled.** A
  push, a nightly run and a run by hand each have a concurrency group of their own, because GitHub
  also drops a run that waits in a group when a third one joins it.
- **Every job runs at night**, at 04:00 UTC, and whenever I start Checks by hand.

## Consequences

- GitHub starts a schedule only from the workflow on the default branch, `main`, and checks out that
  branch for it. **The nightly run starts nothing while this `checks.yml` is only on `arm64`.** Until
  it reaches `main`, `gh workflow run checks.yml --ref arm64` is the full run.
- A pull request that only pins components never ran `sessions`, `addons` and `move`, so ADR 0022's
  shortcut doesn't apply to it: the next dev build from that commit runs every group and `renders`
  before it publishes anything.
- `release.sh` refuses a release whose addon is too old for `imports-only` or `launcher-size`. A pull
  request that only pins components doesn't try that any more. A Checks run by hand and the release
  itself do. A dev build never did, since it builds its addon from the commit.
- A pull request that changes `stage-components.sh`, `build-addon.sh`, `app-files.sh`, `build.sh` or
  `checks.yml` doesn't prove a dev build any more. `packaging-checks` covers `build.sh` and
  `stage-components.sh`. For the rest I dispatch `devbuild.yml` with `publish=false` when the change
  could break it.
- The About picture leaves out my DXMT fork's commit, which only the components archive names.
- Two dev builds I dispatch run side by side. Two that publish the same version can't both do it: the
  plan stops at a tag that exists, and GitHub refuses a second release of one tag.

## Alternatives I rejected

- **`packaging-checks` on `build`'s app.** It would save a build of about 90 s, but then it competes
  with the five sandbox jobs for a runner, and `--fast` would test an unpacked copy.
- **A pane of its own for each `SettingsView`, through `defaultAppStorage`.** All of Settings could
  then draw at once, for the gain of a few seconds, and the pictures would no longer read the pane as
  the app does.
- **A self-hosted runner on my Mac.** Public pull requests would run on the machine with my signing
  keys.

## Evidence

- `docs/research/ci-cd-council-redesign-2026-12-24.md` in my workspace, Phase 1.
- Checks runs 51458610393, 51446248183 and 51325712752: `build`'s steps after the app took 42 to 63 s,
  `ui-render.sh` 337 and 384 s for 136 pictures, and the stress test 110 s, 27 s of it the probe and
  32 s the queue.
