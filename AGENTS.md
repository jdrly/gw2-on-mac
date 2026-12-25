# GW2 on Mac agent guidance

Project-wide rules (first-person voice, no frame cap below 60, no D3DMetal comparisons, root causes
over workarounds, one push per PR after review) live in
[`docs/adr/0011-the-project-rules-that-bind-the-app.md`](docs/adr/0011-the-project-rules-that-bind-the-app.md).

## Shared host cache and fast local builds

- Downloads, extracted dependencies (Sparkle, the launcher kit `onmac-kit.lock` pins), and `ccache`
  live in the shared host cache
  `${GW2_ON_MAC_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/gw2-on-mac}` (`downloads/<sha256>/`,
  `deps/<hash>/`, `ccache/`) behind atomic `mkdir` locks, so fresh worktrees reuse downloads and
  compiled objects without re-fetching or clobbering sibling worktrees.
- On macOS, iterate with `./build.sh --fast`: when compiled Swift/helper/Sparkle/kit/resource inputs
  match `dist/.fast-stamp`, it skips `swiftc`, C helpers, Sparkle, Fonts, Art, and `actool`,
  swapping only updated scripts, callsites, components, and metadata before re-signing.
- Use `scripts/restage-mac.sh [--install] [--identity <id>] [--force]` to fast-restage, Developer ID
  sign changed binaries/bundle, verify with `codesign --verify --deep --strict`, and atomically swap
  into `/Applications/GW2 on Mac.app` (skipped while GW2 runs unless `--force`).

## Lean verification discipline

- Run `scripts/verify.sh --scope auto` (against `--base origin/arm64` by default) to execute only
  the local gates touched by my diff (`lint`, `compatdb`, `swift`, `renders`, `sandbox:*`, `addon`).
  Use `--scope <area>...` for targeted re-runs or `--scope full` when a full sweep is warranted.
- `scripts/classify-changes.py` decides what a change runs, for `checks.yml`, `.depot/workflows/addon.yml`
  (the `addon` job, on Depot CI) and `scripts/verify.sh` alike (`docs/adr/0047`). Its header says
  what each job needs. Pure Swift/UI PRs skip the sandbox,
  `prebuilt.lock`-only PRs (docs allowed) skip it too and run `addon` as a smoke test only when a
  `fex_` line changed, and `session-report.sh` / `collect-logs.sh`-only PRs run every group but `move`.
- A `src/gw2om.sh` PR runs `core-smoke` and one or two areas as `sandbox-slice (...)` jobs when `OWN`
  in that script names every changed function. Anything else runs all five `sandbox (<group>)` jobs.
  A new area function gets its slices in `OWN`; a shared helper stays out of it. Never name a job
  that runs less than a whole group `sandbox (<group>)`: `devbuild.yml` counts that as the group's pass.
- A sandbox check goes into its area's file in `scripts/sandbox/`. Run it with
  `scripts/test-sandbox.sh --slice <area>`; what it reads from an earlier area has to be in the area's
  fixture too (`fixture_of`).
- A new addon stress mode goes into `addon/ui-scale/test/run-stress.sh`, never into a workflow.
- A PR starts a Dev build dry run only when it changes `devbuild.yml` or `scripts/release.sh`. Fix a
  red PR with a push to the same PR (`docs/adr/0011`, `docs/adr/0046`).
- Every `#!/bin/bash` script must stay macOS `/bin/bash` 3.2 compatible (no `declare -A`, no
  `${var,,}`, no `mapfile`) and pass `/bin/bash -n` and `shellcheck -S warning`; workflows must
  pass `actionlint`.
- Fix real review findings directly in the code without adding bloated or unjustified regression
  tests. Tests earn their place for bug fixes, branching/parsing logic, and integrity contracts —
  not config wiring or restating edits.
- Skip multi-round benchmarks on trivial or non-performance deltas; measure only when a change can
  plausibly move frame rate, frame time, power, or startup latency.
