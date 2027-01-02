## What changes

<!-- Two to five sentences: what this does and why, not a list of files. -->

Closes #

- **Escaped from:** none <!-- or #<issue> for a fix -->
- **ADR:** none <!-- or docs/adr/NNNN-… -->

## How to verify

<!-- What fails without this and passes with it: the command and its real output. Then the steps in the app. -->

## Done

<!-- Keep the lines this change reaches, tick them, and delete the others. A Mac check that is still open keeps this a draft. -->

- [ ] `scripts/verify.sh` passes on the last commit.
- [ ] The launcher: `./build.sh --test-model` passes on a Mac, and what moves, opens or quits was checked there in a running window.
- [ ] The app itself: `./build.sh --sign` and `scripts/eval-built-app.sh` pass.
- [ ] A fix has a check that fails without it.
- [ ] A pin that moved in `prebuilt.lock` has its bleed report below (`scripts/pin-bleed-report.py`).
- [ ] The README says how it works now, and a changed decision has its ADR.

## Review

- **Verdict:** pending

## Risks and what I didn't do

<!-- Known limits, work left for later, what it means for an install that is there and for going back a version. Or "none". -->
