# GW2 on Mac agent guidance

Project-wide rules (first-person voice, no frame cap below 60, no D3DMetal comparisons, root causes
over workarounds, one push per PR after review) live in
[`docs/adr/0011-the-project-rules-that-bind-the-app.md`](docs/adr/0011-the-project-rules-that-bind-the-app.md).

## Shared host cache and fast local builds

- Downloads, extracted dependencies (Sparkle), and `ccache` live in the shared host cache
  `${GW2_ON_MAC_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/gw2-on-mac}` (`downloads/<sha256>/`,
  `deps/<hash>/`, `ccache/`) behind atomic `mkdir` locks, so fresh worktrees reuse downloads and
  compiled objects without re-fetching or clobbering sibling worktrees.
- On macOS, iterate with `./build.sh --fast`: when compiled Swift/helper/Sparkle/resource inputs
  match `dist/.fast-stamp`, it skips `swiftc`, C helpers, Sparkle, Fonts, Art, and `actool`,
  swapping only updated scripts, callsites, components, and metadata before re-signing.
- Use `scripts/restage-mac.sh [--install] [--identity <id>] [--force]` to fast-restage, Developer ID
  sign changed binaries/bundle, verify with `codesign --verify --deep --strict`, and atomically swap
  into `/Applications/GW2 on Mac.app` (skipped while GW2 runs unless `--force`).

## Lean verification discipline

- Run `scripts/verify.sh --scope auto` (against `--base origin/arm64` by default) to execute only
  the local gates touched by my diff (`lint`, `compatdb`, `swift`, `renders`, `sandbox:*`, `addon`).
  Use `--scope <area>...` for targeted re-runs or `--scope full` when a full sweep is warranted.
- `.github/workflows/checks.yml` applies the same scoping in CI: pure Swift/UI PRs (`src/native/*`
  other than `Updates.swift`, `src/art/*`, `src/fonts/*`, `scripts/ui-render.*`) skip all five
  sandbox jobs (running `lint`, `compatdb`, `build`, and `renders`), `src/Info.plist` /
  `src/native/Updates.swift` PRs run `sandbox (settings)`, `session-report.sh` /
  `collect-logs.sh`-only PRs run `settings`, `sessions`, `addons`, and `rest` (skipping `move`),
  and `gw2om.sh` / build / workflow changes run all five groups. `renders` runs for Swift/UI,
  `build.sh` and any unlisted file, and skips when a PR changes only scripts, helpers, workflows,
  `prebuilt.lock` or docs. `prebuilt.lock`-only PRs (docs allowed) skip every sandbox job and run
  `addon` as a smoke test only when a `fex_` line changed. `packaging-checks` runs for `build.sh`,
  `release.sh`, `stage-components.sh` and workflows. Keep both classifiers (`checks.yml` and
  `scripts/verify.sh`) the same.
- A new addon stress mode goes into `addon/ui-scale/test/run-stress.sh`, never into `checks.yml`.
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
