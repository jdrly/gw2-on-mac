# One feed with an item for macOS 27 and one for macOS 26

Decided 2026-12-24. Status: accepted. Issue #598. It builds the feed that ADR 0048, on `main`,
decided, and amends ADR 0018's "the appcast has one item".

Every installed version reads the same address, `releases/latest/download/appcast.xml`. 0.3.0 needs
macOS 27, and 0.1.5 is the version for macOS 26, 0.2.4's players there included. Until now
`scripts/release.sh` wrote a feed with this line's release only.

## Decision

- **The feed has up to two items.** Sparkle drops the items this Mac's macOS doesn't fit and takes
  the highest `sparkle:version` left.

  | | Item 1, this line | Item 2, 0.1.x |
  |---|---|---|
  | shown version | 0.3.0 | 0.1.5 |
  | `sparkle:version` | 0.3.0 | 0.2.5 (0.1.Z is 0.2.Z, ADR 0048) |
  | `sparkle:minimumSystemVersion` | 27.0.0 | 26.0.0 |
  | `sparkle:maximumSystemVersion` | none | 26.99.99 |
  | files at | `v0.3.0` | `v0.1.5` |

- **`COMPANION=0.1.5` adds the second item**, in every mode of `release.sh` that builds a feed.
  Without it the feed has one item, as before.
- **The second item comes from 0.1.5's own release.** `main`'s `release.sh` puts an `appcast.xml`
  with one signed item on it: the ceiling, the notes, the URLs of its tag, the deltas between 0.1.x
  versions. I take that item over and sign nothing again. The script downloads the DMG and the
  deltas too, checks the notarization, and compares the item's versions with the app in the DMG,
  since the appcast itself isn't signed.
- **Deltas stay within a line.** Between 0.1.x and this line everybody downloads the DMG. From
  0.3.0 on, with or without `COMPANION`, 0.1.x's DMGs in `release/updates/` are no base for a delta.
- **The release order is 0.3.0, 0.1.5, then the feed.** 0.3.0 becomes the latest release with one
  item. 0.1.5 is published with `--latest=false`, since its own feed would leave macOS 27 without
  0.3.0. Then `COMPANION=0.1.5 scripts/release.sh --feed 0.3.0` replaces the latest release's
  `appcast.xml`. It takes a published version only with `COMPANION` and only if it is the latest
  release, and it leaves that release's own item, DMG and deltas as they are. It
  stops if the item's version or minimum macOS isn't the one of the app in the DMG.
- **`scripts/check-appcast.swift` passes the feed before anything is uploaded.** For any feed: one or
  two items, each with its versions and one full update, every URL at its release's tag, every file's
  length and EdDSA signature, no maximum macOS on item 1, and from 0.3.0 on no delta from 0.1.x. For two items also: item 2 is a 0.1.Z
  with 0.2.Z, above 0.2.4 and below item 1, item 1 is 0.3.0 or later, the ranges are 26.0.0 to
  26.99.99 and 27.0.0 or later and don't overlap, and no delta crosses the lines.
  `scripts/test-appcast.sh` runs both feeds and each refusal in Checks' `packaging-checks`.

## Consequences

- A release of this line without `COMPANION` drops 0.1.x's item from the feed once it is the latest.
  macOS 26 is then offered nothing, until I run `--feed` with `COMPANION` again.
- `gh release upload --clobber` deletes the old `appcast.xml` before it uploads the new one. An update
  check in between fails and the next one works. If the upload fails, the script prints the command
  that puts the checked file there.
- A change of `check-appcast.swift` or `test-appcast.sh` alone doesn't start `packaging-checks` on a
  pull request, because `scripts/classify-changes.py` doesn't list them there.
- `MACOS_FALLBACKS` stays as it is until `v0.1.5` is published (ADR 0040, ADR 0051).

## Alternatives I rejected

- **Running `generate_appcast` on 0.1.5's DMG here.** It has no option for the maximum macOS, it would
  sign a second time what `main` already signed, and it would lose 0.1.x's deltas or need its DMGs
  here.
- **Building 0.3.0's feed again to add 0.1.5.** It would replace deltas players are downloading, for
  an item that hasn't changed.
- **Merging the two by hand**, as ADR 0018 had it. Nothing would check the ranges.
