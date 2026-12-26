# Paid Mac CI is for releases and starts by hand

Decided 2026-12-26. Status: accepted. `arm64` only. Issue #689. Supersedes ADR 0022 and amends ADR 0011,
ADR 0013, ADR 0046 and ADR 0047. It is this app's part of my workspace's ADR 0020.

Since #669 and #674 the macOS jobs run on NoMac's `nomac` and Depot's `depot-macos-27`, which cost money
by the minute. A pull request started up to eight of them, a push to `arm64` one more, and a dev build
ran `build`, `packaging-checks` and at least two sandbox groups again on files Checks had passed. My
M5 Max runs the same gates for nothing.

My forks are shared too. A new pin of my Wine brings everything merged there since the last one, also
what another game needed. The Blish HUD window hooks reached SWTOR on Mac's `winemac.so` that way,
and they have no switch.

## Decision

- **Day-to-day work runs on my M5 Max**: dev builds with `./build.sh --fast` and `scripts/restage-mac.sh`,
  and the gates a change reaches with `scripts/verify.sh`. On my Linux server the agents run what runs
  there: `lint`, `compatdb`, the addon's build, and the sandbox slices and the Swift model with stand-ins.
- **A pull request and a push run only free Linux jobs**: `lint`, `compatdb` and `changes`, on
  `ubuntu-latest`. `changes` writes what the change reaches into the summary, so I see what to run.
  A push to `arm64` runs them now, not only one to `main`.
- **The paid jobs start by hand, for a public release or a release candidate.**
  `gh workflow run checks.yml --ref arm64` runs every macOS job of Checks, all five sandbox groups
  included. `depot ci dispatch --repo jdrly/gw2-on-mac --workflow addon.yml --ref arm64` runs the addon's
  stress test, always the full one. There is no schedule in either.
- **The Dev build is one `nomac` job.** `package` stages the components, builds the app once and packages
  it, with every digest, signature and refusal check it had. It doesn't call Checks. It still only reads
  the repository, and `publish`, on GitHub's own runner, is still the one job that writes. No pull
  request starts it.
- **A pull request that moves a pin in `prebuilt.lock` carries a bleed report** for each fork whose commit
  moved: `scripts/pin-bleed-report.py --repo <local clone> <old> <new>`. It lists the commits, the parts
  they touch and the switches they read, and flags each one that acts without a switch. It only reads a
  local clone, and `lint` runs its tests.

## Consequences

- A green pull request no longer says that the app builds or that the sandbox passes. `scripts/verify.sh`
  on my Mac says that, and a pull request names what ran and what is still to run.
- macOS's bash 3.2 syntax check isn't on pull requests any more. `scripts/verify.sh`'s `lint` has it on my
  Mac, and the Dev build runs it before it builds.
- A dev build can publish a pre-release of a commit whose sandbox suite nobody ran. It can't become
  `releases/latest` (ADR 0004), and a public release gets Checks and `addon` first.
- Nothing starts Checks before a release by itself. `scripts/release.sh` doesn't ask for it either.
- Homebrew's mingw-w64 and the runners' images can move without a run that shows it. The next dev build
  or release check finds it.
- The report reads patches, not behaviour. It flags too much: a change behind a switch that an older
  commit added has no switch in its own lines. A commit that reads a switch can still change something
  outside it, so I read those as well.

## Alternatives I rejected

- **Paid jobs behind a label on the pull request.** One click would start them again on each push, and a
  label isn't the approval a paid run needs.
- **Keeping the nested Checks in the Dev build, with fewer groups.** Every dev build would still pay for a
  second and third build of the same app.
- **Failing a pull request without a report.** Whether a flagged change is fine for the game is for a
  reader to say, and a required check would only prove that the table is there.

## Evidence

- Dev build run 51813212130: `components` 54 s, `build` 53 s and `package` 84 s are what the one job has
  now. `packaging-checks` 70 s, `sandbox (settings)` 172 s and `sandbox (rest)` 153 s are gone from it.
- `scripts/pin-bleed-report.py` on my Wine from `e26dc87c355` to `973ac716054`: 12 commits, 4 flagged, among
  them both Blish HUD ones (`dd05963f451`, `ff472469502`).
