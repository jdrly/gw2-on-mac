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
- **Every dev build delivered for testing on my Mac ends up Developer ID-signed, Apple-notarized,
  stapled, and installed into `/Applications/GW2 on Mac.app` ready to launch** (amended ADR 0004):
  run `scripts/restage-mac.sh` to produce `dist/signed/GW2 on Mac.app`, submit a zip via
  `xcrun notarytool submit --keychain-profile swgl-notary --wait`, run `xcrun stapler staple` +
  `xcrun stapler validate` + `spctl --assess --type execute`, then atomically swap it into
  `/Applications/GW2 on Mac.app` (or use `scripts/release.sh --dev` for notarized tester DMGs).

## Lean verification discipline

- Run `scripts/verify.sh --scope auto` (against `--base origin/arm64` by default) to execute only
  the local gates touched by my diff (`lint`, `compatdb`, `swift`, `renders`, `sandbox:*`, `addon`).
  Use `--scope <area>...` for targeted re-runs or `--scope full` when a full sweep is warranted.
- Day-to-day macOS work (dev builds, sandbox, renders) runs on my M5 Max with `./build.sh --fast` and
  `scripts/verify.sh`. On Linux, use the harnesses that run there: `lint`, `compatdb`, `swift`, the
  addon's build, and the sandbox slices with stand-ins.
- **Paid macOS CI is for public releases and RCs only, and only by hand** (`docs/adr/0060`). A PR and a
  push run `lint`, `compatdb` and `changes` on `ubuntu-latest` and nothing else. Never give a workflow
  with a `nomac` or `depot-macos-27` job a `pull_request`, `push` or `schedule` run of that job. With
  the go for a paid run:
  - `gh workflow run checks.yml --ref arm64`: every macOS check, on NoMac.
  - `depot ci dispatch --repo jdrly/gw2-on-mac --workflow addon.yml --ref arm64`: the addon's stress
    test, on Depot.
  - `gh workflow run devbuild.yml --ref arm64 [-f publish=false]`: fallback ad-hoc NoMac CI packaging
    only (prefer local Mac Developer ID-signed + notarized dev builds above). It runs no sandbox,
    renders or packaging checks.
- `scripts/classify-changes.py` decides what a change runs in `scripts/verify.sh` (`docs/adr/0047`), and
  a PR's `changes` job prints the same list. Its header says what each part needs. Pure Swift/UI changes
  skip the sandbox, `prebuilt.lock`-only ones (docs allowed) skip it too and run `addon` only when a
  `fex_` or `gw2steamclient_` line changed, and `session-report.sh` / `collect-logs.sh`-only ones run every group but `move`.
- A `src/gw2om.sh` change runs `core-smoke` and one or two areas as `sandbox-slice` gates when `OWN`
  in that script names every changed function. Anything else runs all five `sandbox` groups.
  A new area function gets its slices in `OWN`; a shared helper stays out of it.
- **Every PR that changes a pin in `prebuilt.lock` has a pin-bump bleed report in its body**, one per
  fork whose commit moved: `scripts/pin-bleed-report.py --repo <local clone> <old sha> <new sha>`. Read
  each commit it flags as always on and say in the PR what it does to the game. A commit that names a
  switch still needs a look: the script can't prove all of it is behind the switch.
- A sandbox check goes into its area's file in `scripts/sandbox/`. Run it with
  `scripts/test-sandbox.sh --slice <area>`; what it reads from an earlier area has to be in the area's
  fixture too (`fixture_of`).
- A new addon stress mode goes into `addon/ui-scale/test/run-stress.sh`, never into a workflow.
- No PR starts a Dev build. Fix a red PR with a push to the same PR (`docs/adr/0011`, `docs/adr/0046`).
- Every `#!/bin/bash` script must stay macOS `/bin/bash` 3.2 compatible (no `declare -A`, no
  `${var,,}`, no `mapfile`) and pass `/bin/bash -n` and `shellcheck -S warning`; workflows must
  pass `actionlint`.
- Fix real review findings directly in the code without adding bloated or unjustified regression
  tests. Tests earn their place for bug fixes, branching/parsing logic, and integrity contracts —
  not config wiring or restating edits.
- Skip multi-round benchmarks on trivial or non-performance deltas; measure only when a change can
  plausibly move frame rate, frame time, power, or startup latency.

## Native macOS 27 SwiftUI launcher standards

The launcher is `src/native/launcher/` (AppKit app, SwiftUI content), its checks `src/native/tests/`.
What binds it, and the gates G1 to G7 that hold it, are in
[`docs/adr/0062-the-launcher-is-rebuilt-behind-its-own-gates.md`](docs/adr/0062-the-launcher-is-rebuilt-behind-its-own-gates.md).

- After any change to `src/native/` or an icon run `scripts/check-launcher.py`, then
  `scripts/verify.sh --scope swift` on Linux (the launcher compiled to SIL as it ships and with its
  tests) or `./build.sh --test-model` on my Mac. Pictures prove the layout alone: motion, the real
  window, quitting and which process counts as the game need a check on the Mac before a merge.
- Before a build of the app goes to me, `./build.sh --sign` and `scripts/eval-built-app.sh` pass on it.
- Target `MACOS_MIN=27.0` (Xcode 27 SDK) in native SwiftUI + AppKit (`src/native/`); never downgrade
  the deployment target as a fallback.
- `UserDefaults.standard` is named once, in `GW2App.main()`; everything else gets its preferences from
  the model, so no check writes mine.
- Never answer a quit with `.terminateLater`, and never call one off without saying why. Never take an
  animation away with `.transaction` inside a drawer, a tab strip or a scroll thumb.
- Register bundled fonts at startup and resolve variable `Inter.ttf` weights (`wght` `0x77676874`)
  and optical size (`opsz` `0x6f70737a` = 14) via CoreText `CTFontDescriptorCreateCopyWithVariation`
  rather than `.custom(...).weight(...)`.
- Draw no icon in code. The app's icon and the Dock's other three are Icon Composer documents
  (`src/AppIcon.icon`, `src/art/DockIcons/*/AppIcon.icon`) that `actool` alone compiles and pads:
  `"specular": true` at the top level and on no group, and every stop of the background's gradient at
  14% HSL lightness or more.
- Keep native `NSWindow` traffic lights, 19 pt in from the top and the left, with an empty `NSToolbar`
  in the `.unified` style (`fullSizeContentView` + `titlebarAppearsTransparent` + `WindowDragGesture`),
  use custom dark launcher-kit dropdowns and checkboxes instead of stock Aqua
  `Picker`/`.checkbox`, use `.scrollIndicators(.never)` with a `4 pt` overlay thumb via
  `onScrollGeometryChange`, and keep hover subtle and borderless (control-only on pills/switches/buttons,
  accent-color + pointing hand on links with zero background box, never full-width settings row bands).
- Suppress system blue focus rings (`.focusEffectDisabled()`), track keyboard-vs-pointer mode with a
  local `NSEvent` monitor, draw unclipped inset accent focus marks, and gate all continuous
  `TimelineView` animations on `NSWindow.occlusionState`, `Launcher Animations`, and Reduce Motion so
  covered or hidden windows drop to 0 fps.
- Write all player-facing labels, subtitles, and dialogs in plain gameplay terms without Wine/driver
  jargon or GitHub links in the launcher UI.
- Verify UI changes on the Mac with `scripts/ui-render.sh` before pushing: the launcher's checks, among
  them the focus rings, the traffic lights and the Dock icons' faces, then a picture of every state.
