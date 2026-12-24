# Two-tier macOS fallback below `MACOS_MIN`

Decided 2026-12-07. Status: accepted, its two tiers amended 2026-12-24 by ADR 0051: `MACOS_FALLBACKS`
is `26.0:0.1.5`, one row for all of macOS 26. The table, its keys and `release.sh`'s check stay as
below. `arm64` only. Amends ADR 0021. Issue #490; workspace ADR 0016 (`0.2.4` is the macOS 26 cutoff and `0.3.0` moves to Mach9 `0.6+` on macOS 27).

ADR 0021 assumed a single fallback release below `MACOS_MIN`: the last 0.1.x (`LAST_01`, `0.1.4`),
which also serves *Rollback to 0.1.4* (ADR 0020). With Mach9 `v0.5.0` and `v0.6.0` raising their
floor to macOS 27.0, `0.2.4` is my final release for macOS 26.5–26.x, and `0.3.0` will raise
`MACOS_MIN` to `27.0`. When a macOS 26 player opens `0.3.0` by hand, a single fallback target can
no longer be right for every macOS 26 Mac: macOS 26.0–26.4 still needs `0.1.4`, while macOS
26.5–26.x should get `0.2.4`.

## Decision

- **`LSMinimumSystemVersion` stays `26.0`, and `MACOS_MIN` stays `26.5` for `0.2.4`.** The app
  keeps opening on any macOS 26 Mac, and `0.2.4` continues to run normally on macOS 26.5+.
  Flipping `MACOS_MIN=27.0` waits for `0.3.0`, after `0.2.4` has shipped.
- **One data-driven fallback table (`MACOS_FALLBACKS`) in `src/gw2om.sh`.** Ordered highest macOS
  floor first as `<min-macos>:<version>` pairs:
  `MACOS_FALLBACKS="26.5:0.2.4 26.0:$LAST_01"`.
  Below `MACOS_MIN`, `macos_fallback` ignores any row whose floor is at or above `MACOS_MIN` and
  returns the first remaining row whose floor is at or below the running macOS (or the lowest
  active row if older still). At `MACOS_MIN=26.5`, only `26.0 -> 0.1.4` is below `MACOS_MIN`;
  flipping `MACOS_MIN=27.0` for `0.3.0` activates `26.5–26.x -> 0.2.4` alongside
  `26.0–26.4 -> 0.1.4` with no logic changes.
- **OS fallback keys are distinct from Rollback's.** `gw2om.sh status` emits `fallback_version`
  and `fallback_dmg` (populated when `macos_ok=no`, empty when `macos_ok=yes`) separately from
  `rollback_version` and `rollback_dmg`. Rollback (`gw2om.sh rollback`, Settings › Troubleshooting,
  and the post-rollback main window) keeps reading `LAST_01` (`0.1.4`), since it restores a moved
  `GW2 on Mac 0.1` install. `MainWindow.swift` passes `installer.fallbackVersion` and
  `installer.fallbackDMG` to `RollbackSheet`'s macOS gate. `macos_gate` names the chosen fallback
  version at the end of its refusal message.
- **`scripts/release.sh` checks every active fallback DMG.** Before publishing, `release.sh`
  verifies that `LAST_01`'s DMG and every `MACOS_FALLBACKS` entry whose floor is strictly below the
  built app's `MACOS_MIN` are published GitHub release assets. While `MACOS_MIN=26.5`, `0.2.4`'s
  row is inactive so `0.2.4` and its development builds can release before `v0.2.4` exists; once
  `0.3.0` sets `MACOS_MIN=27.0`, `release.sh` refuses to publish unless both `0.1.4` and `0.2.4`
  DMGs are live.

## Consequences

- `0.2.4` ships with `MACOS_MIN=26.5` unchanged and zero behaviour change for macOS 26.5+ players.
- Cutting `0.3.0` only flips `MACOS_MIN=27.0` in `src/gw2om.sh` (and updates release notes /
  `devbuild.yml`'s notes blurb): the Sparkle feed (`scripts/release.sh`'s `feed_min`), the backend
  gate, the macOS gate sheet, and `release.sh`'s asset check all switch to two tiers automatically.
- Adding a future tier (for example `27.0:0.3.x` when `MACOS_MIN` moves to `28.0`) is one entry
  prepended to `MACOS_FALLBACKS`.
- `scripts/test-sandbox.sh` exercises both tiers using sandbox-only `GW2_ON_MAC_MACOS_MIN=27.0`
  (ignored when `GW2_ON_MAC_ROOT` is unset), and `scripts/ui-render.swift` checks the model and
  renders both `26.4 -> 0.1.4` and `26.5 -> 0.2.4` gate sheets and main window states.

## Alternatives I rejected

- **Overloading `rollback_version` / `rollback_dmg` for the OS fallback tier.** That would either
  mispoint *Rollback to 0.1.4* at `0.2.4` or require special-casing Rollback against status keys.
  Keeping `fallback_version` / `fallback_dmg` separate makes the two concepts unmistakable.
- **Unconditionally checking every `MACOS_FALLBACKS` DMG in `scripts/release.sh`.** That would
  block `0.2.4-dev.N` builds and `0.2.4` itself from publishing before `v0.2.4` is a live asset.
  Filtering to rows with `floor < MACOS_MIN` checks every reachable download target and nothing
  unreachable.
- **Waiting to build the two-tier table until `0.3.0` cuts.** Building and testing it now while
  `0.2.4` is on `arm64` keeps `0.3.0`'s engine upgrade PR smaller and proves both tiers in CI
  ahead of time.

## Evidence

- Issue #490 and workspace ADR 0016 (`0.2.4` macOS 26 cutoff / `0.3.0` Mach9 `v0.6.0+` on macOS
  27.0).
- `scripts/test-sandbox.sh` ("macOS and the engine's checks" and "Below the engine's macOS nothing
  is written"): tests both `MACOS_MIN=26.5` and `GW2_ON_MAC_MACOS_MIN=27.0` across `26.0–27.2`.
- `scripts/ui-render.swift`: verifies `MACOS_FALLBACKS` parsing, `Installer.fallbackVersion` /
  `fallbackDMG` vs `rollbackVersion` / `rollbackDMG`, exact `960×652` sizing, and renders both
  gate sheet tiers.
