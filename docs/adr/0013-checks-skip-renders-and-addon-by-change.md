# Checks skip renders and addon when the change can't reach them

A Linux job, `changes`, reads the pull request's files and decides two macOS jobs. `renders` is
skipped when every file is on a short list the pictures and the Swift model can't depend on:
`src/gw2om.sh`, `src/collect-logs.sh`, `scripts/test-sandbox.sh`, `scripts/session-report.sh`,
`scripts/compatdb-check/`, `release-notes/`, any `.md`, `addon/` and `scripts/build-addon.sh`.
`scripts/ui-render.swift` draws made-up states and starts no `gw2om.sh`; the sandbox suite pins
the backend's texts. `addon` runs only when the pull request touches `addon/`,
`scripts/build-addon.sh` or `checks.yml`. A dev build skips `addon`, because its `components`
job has run `scripts/build-addon.sh` with its test on the same commit, and runs `renders`. A push
to `main`, or a pull request whose files can't be read, runs both.

Of my last 20 pull requests, 9 changed only files on the list and none touched `addon/`. The two
jobs took about 2.8 macOS runner minutes per pull request, and one of my five macOS runners for
four minutes of every run.

I didn't use `on.pull_request.paths`. It skips the whole workflow, and `lint`, `build` and
`sandbox` run on every pull request. The list names what `renders` can't depend on, not what it
needs, so a new file nobody listed runs it. That is the safe side.

`changes` gets only `contents: read`, the workflow's default. `devbuild.yml` calls `checks.yml`
from a job that grants no more, and a called workflow's job can't ask for more than its caller,
so `pull-requests: read` would stop every dev build from starting. The repository is public, and
a contents-only token reads its pull requests' files. Giving `devbuild.yml`'s `checks` job
`pull-requests: read` was the other way; I kept that file as it is.

## Consequences

- A wrong list skips a job that would have failed. Keep it short. If the app's name or version
  ever comes from `src/gw2om.sh` into a window, take `src/gw2om.sh` off it.
- If the read fails, the job writes a warning on the run and both jobs run. A backend-only pull
  request that still runs `renders` with that warning means the token lost its read.
- Homebrew's mingw-w64 can move without any pull request. Every pull request used to notice that.
  Now the next addon change or the next dev build does.
- A pull request that edits `checks.yml` runs `addon`, so its own run can't show that skip. Its
  dev build dry run shows `addon` skipped.
- `main`'s `checks.yml` is another file and keeps running both. I port this to it after a week
  on `arm64` without a wrong skip.
- Amended 2026-11-30 (#404): `addon` also runs the import bodies' stress test under the engine
  `src/gw2om.sh` pins with my FEX from `prebuilt.lock`, so it runs too when a pull request changes
  `prebuilt.lock`, or a line of `src/gw2om.sh` that starts with `ENGINE_URL=` or `ENGINE_SHA256=`
  (read from the file's patch; a patch GitHub leaves out runs it). A dev build still skips it, and
  its `components` job doesn't run the stress test.
- Amended 2026-12-05 (#471): `changes` also outputs `app`, which gates `build`, `sandbox` and
  `renders`. On a pull request (not a dev build `workflow_call`, not a push to `main`, and failing
  safe to `app=1` when the file list can't be read), `app` is `0` when every changed file is
  unreachable by `build.sh` and `scripts/test-sandbox.sh`: `docs/*`, `release-notes/*`, `*.md`
  other than `THIRD_PARTY_NOTICES.md` (which `build.sh` copies into the bundle), `addon/*` other
  than `addon/ui-scale/gw2-ui-scale.ini` (which `build.sh` checks against the staged addon), and
  `scripts/build-addon.sh`. Pure docs and pure addon pull requests then run `lint`, `compatdb` and
  (for addon changes) `addon`, skipping the macOS app build and sandbox jobs. A dev build always
  sets `app=1`.
- Amended 2026-12-22 (#543): the list `renders` skips also has `prebuilt.lock`, `src/helpers/`,
  `.github/workflows/`, `.github/actionlint.yaml`, `scripts/pgrun.c`, `scripts/verify.sh`,
  `scripts/release.sh`, `scripts/restage-mac.sh`, `scripts/stage-components.sh`,
  `scripts/app-files.sh` and `scripts/check-appcast.swift`. A file nobody listed still runs it.
  `src/gw2om.sh` stays on the list, but since #301 the Swift model check reads its `LAST_01` and
  `MACOS_FALLBACKS`, and the pictures show its `APP_NAME` and `ENGINE_NAME`. A change to one of those
  four lines now runs `renders` (read from the patch, as `ENGINE_URL` is for `addon`). Two things a
  skip leaves out: the component commits in the About picture move with `prebuilt.lock`, and a pull
  request that edits the `renders` job itself doesn't run it, so I check such a change with a Dev
  build I dispatch without `wine_commit`, which runs everything (0022).
- Amended 2026-12-24 (#567, ADR 0046): a pull request that changes only `prebuilt.lock` and docs
  skips `sandbox`, and runs `addon` only when a `fex_` line changed. `packaging-checks` is a job of
  its own with its own list, `renders` no longer waits for `build`, and the stress test's modes are in
  `addon/`, so a new one doesn't change `checks.yml`.
- Amended 2026-12-24 (#571, ADR 0047): the lists are in `scripts/classify-changes.py`, which
  `checks.yml` and `scripts/verify.sh` both run. It reads the diff of the pull request's merge commit,
  not GitHub's list of files, and picks the sandbox's slices as well. `src/Info.plist` and
  `src/native/Updates.swift` run `core-smoke`, which has the check of the bundle id, in place of
  `settings`.
- Amended 2026-12-26 (#689, ADR 0060): the lists pick what `scripts/verify.sh` runs. No pull request
  starts a macOS job. A change to a `fex_` line of `prebuilt.lock` alone asks for the whole `addon` job,
  not the short one.
- Amended 2027-01-02 (#729, ADR 0062): the pictures and the launcher's checks are `src/native/tests`, and
  the Updates file is `src/native/launcher/GW2Updater.swift`. The app's icon needs no sandbox.

Source: `advisor-plans/2026-11-17-ci/005-app-renders-addon-only-when-reached.md` in my
workspace, for #236.
