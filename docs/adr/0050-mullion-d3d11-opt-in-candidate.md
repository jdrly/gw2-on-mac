# Mullion is a D3D11 candidate I opt into from Terminal

Decided 2026-12-24. Status: accepted for the side branch `feat/580-mullion-opt-in`, which merges into
`arm64` only after Mullion passes its Phase 0 kill gate. Issue #580. Builds on ADR 0005, ADR 0009 and
ADR 0051.

[jdrly/mullion](https://github.com/jdrly/mullion) is a fork of DXMT that may one day draw the game in
place of my DXMT fork. To find out, I have to play the same account on the same Mac with one and then
the other. Three things make that risky for what I play on now:

- Mullion reads none of the app's usual `DXMT_` variables (my branch has deleted upstream's fallback
  to them). Without variables of its own it has no frame cap, no log where the app looks for one, and
  its shader cache in the per-user cache folder.
- Its shader databases have DXMT's file names. Pointed at DXMT's cache, it could delete
  `shaders_320.db`, and the next session on DXMT would compile every shader again.
- A development build turns on every row of `DEV_SWITCHES` (ADR 0009). A row for Mullion would put it
  in front of every tester.

## Decision

- **`dxmt=mullion` is a third value of the `dxmt` key**, next to `fork` and `engine`. Only
  `gw2om.sh set dxmt mullion` sets it. The window has no row for it (ADR 0005), it is never in
  `DEV_SWITCHES`, and the default stays `fork`. A build that carries no Mullion refuses it, and reads
  a `dxmt=mullion` left in `settings.conf` as `fork`.
- **It takes the DXMT tree's place as the other two do.** `components/mullion` has the same eight DLLs
  and `winemetal.so`. The tree not in use waits next to it as `dxmt.fork`, `dxmt.engine` or
  `dxmt.mullion`, and going back is a rename, so my fork's files come back byte for byte.
- **Any other build of the app undoes it.** Mullion's tree has the same marker file as my fork's
  (`.gw2om-dxmt`). An app that doesn't know Mullion takes the tree for an older build of my fork and
  puts its own there at the next Play.
- **The app sets Mullion's paths and log level, and nothing else.** With Mullion in use it sets
  `MULLION_CONFIG_FILE`, `MULLION_LOG_PATH`, `MULLION_LOG_LEVEL`, `MULLION_DIAG_PATH` (for its
  `.flight` dumps) and `MULLION_SHADER_CACHE_PATH`, and no `DXMT_` variable. They are upstream
  Mullion's own. My Mullion branch adds no switch (its ADR 0002), so the app has none to turn on, and
  `dev-switches.conf` gets no rows or checks for one.
- **Blish HUD draws with the DXMT tree in place too**, so with Mullion in it the app gives it Mullion's
  log, dump and cache folders instead of DXMT's variables (ADR 0051). `DXMT_LAYER_ALPHA` is my DXMT
  fork's and Mullion has nothing like it, so it stays out of Blish HUD's rule as well.
- **Its shader caches are folders of its own**, under `mullion/` in the app's cache folder: one for
  the game, one for `CefHost.exe`, one for Steam and one for Blish HUD. *Reset
  the shader cache* empties them with the others.
- **`mullion.conf` holds the frame cap** (`d3d11.preferredMaxFrameRate`) while one is set, and no
  other option. The app writes it only while Mullion is chosen or in use.
- **Settings that only my DXMT fork has are greyed**: the rows of `metal`, `metalfx`, `warm` and
  `vsync` say "Needs my DXMT fork, and Mullion is chosen."
- **The logs tell the two apart.** Collect Logs takes Mullion's files, versions, `mullion.conf`, its
  `.flight` dumps and its profiles, with the home folder's name taken out as everywhere else. Mullion
  writes no `STATS` lines, so `session-report.sh` names the driver that ran and says that frame rate,
  frame times, hitches and compile waits are not measured. For a profile of the session
  (`mullion-<pid>.diag`) it names Mullion's own reader, `mullion-diag report`.
- **A build carries Mullion only when asked.** `MULLION_BUILD` names an unpacked build for
  `stage-components.sh`, or `prebuilt.lock` pins `mullion_url` and `mullion_sha256`. This branch pins
  neither. Without them the app is built from the same components as before. With them its licence
  (LGPL-2.1-or-later) and notices go into `Licenses/mullion`.

## Consequences

- With `dxmt=fork`, the rules, the environment and the DXMT tree are byte for byte what they were
  before, also in a build that carries Mullion. The sandbox area `mullion` checks that, and the rules
  that were pinned before this change are untouched.
- The first session on Mullion starts with an empty cache and compiles what it draws. A comparison
  with DXMT needs both caches warm.
- **Blish HUD will probably cover the game while Mullion is in use.** My Mac driver makes the overlay's
  Metal view clear, but Mullion `a6adaf7e` sets its layer opaque at each present (`Presenter` in
  `mullion_presenter.cpp`), and the driver's ADR 0033 says that undoes it. The mouse still goes through.
  The fix belongs in Mullion, which can leave the layer as the driver made it. I read this in the
  sources and haven't played it. Until then a session on Mullion is for playing without Blish HUD.
- Comparing frame rates takes something outside the logs, such as the Metal HUD, or a profile. Mullion
  writes a profile only with `MULLION_DIAG=profile`, which the app doesn't set.
- Whether Steam's web helper draws through Mullion is still to be seen in play.
- `gw2om.sh`'s two new functions aren't in `OWN` (ADR 0047). What calls them is the whole suite
  already.
- If the kill gate fails, the branch is closed and `arm64` never had any of this.

## Alternatives I rejected

- **A row in Settings or in `DEV_SWITCHES`.** Either would reach players or testers before I have
  played on it.
- **`DXMT_` variables for both.** My Mullion doesn't read them. Upstream's does, and one forgotten name
  would be enough to open DXMT's cache.
- **`d3d11.timestampQueries = False`.** I had it in `mullion.conf` first, to save the work of
  timestamp queries. In Mullion `835880ef` such a query is then never marked as issued, so `GetData`
  returns `DXGI_ERROR_INVALID_CALL` every time and the game hangs. My branch has deleted the option.
- **Switches of my own in Mullion**, for telemetry, module pinning or Steam's windows. I had seven of
  them here before I started my Mullion branch again from upstream's code without them. Each one is a
  second path to test next to the first.
- **A second engine or bottle.** That is gigabytes for nine files, and the two sessions would differ in
  more than the driver.
