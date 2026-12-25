# Metal 4 stays the default while two Macs freeze on it

Decided 2026-12-03. Status: superseded by ADR 0054. `arm64` only.

Two testers' Macs freeze on Metal 4 (jdrly/dxmt#353): an M2 Max at 75 and 60 Hz, after seconds to
hours, and an M3 at 120 Hz, at the character selection within seconds of every launch. Both log the
same GPU page faults and hangs. With `DXMT_MTL4_SERIALIZE=1` the M2 Max ran for hours clean, so one
pass on Metal 4 starts before a pass it depends on has finished. Metal 3 runs on both. The app's
default is Metal 4, presented through a Metal 3 command buffer (since dev.15), and it's what my
other 50 and more players run without a report like these.

## Decision

- The *Metal* row keeps its default, 4, in releases and development builds. Two Macs out of more
  than 50 are too few to take Metal 4's frame rate from everyone else.
- A player whose game freezes on Metal 4 switches the row to 3. That is my answer to such a report
  until the fix ships.
- The fix goes in as the one missing order that jdrly/dxmt#384's bisect names (ADR 0034), not as
  `DXMT_MTL4_SERIALIZE=1` or another wider wait for everyone.

## Consequences

- A player who meets the freeze and doesn't report it keeps freezing until they find the row or
  the fix ships.
- No release carries a serialize switch by default.
- A development build still runs ADR 0034's bisect. On a Mac whose step 1 runs clean, the plan
  stops there and the game's rule keeps `DXMT_MTL4_SERIALIZE=1`, so that tester plays Metal 4
  with the serialize switch until `bisect.conf` goes.

## Alternatives I rejected

- **Metal 3 by default until the fix.** It costs every player Metal 4's frames for a bug two
  Macs report.
- **Metal 3 by default on some Macs only** (by chip or refresh rate). The two Macs share neither a
  chip nor a refresh rate, so there is no rule to pick them by.
