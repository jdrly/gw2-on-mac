# Native fullscreen is off by default

Decided 2026-11-30, amended 2026-12-23 by ADR 0042 (#553): `nativefs` also writes
`MonitorBelowHousing`, for the whole bottle. Status: accepted. `arm64` only.

My Mac driver gets SWTOR on Mac's native fullscreen (jdrly/gw2-on-mac#422, ported from SWTOR on
Mac's `winemac-native-fullscreen.patch`): with the option `NativeFullscreen` on, it moves the game's
borderless, screen-covering window into a fullscreen Space of its own, so Cmd-Tab, Mission Control
and Space swipes treat the game as a Mac game. The cost is that while another app is in front the
game is hidden and isn't drawn, so a recording or stream of the game from the same Mac freezes at
every Cmd-Tab.

SWTOR on Mac shipped it as the setting *Native fullscreen (own Space)*, off by default, first in
development builds only (its #122) and then in every build (its #154). It works there without
trouble. 0.2.2.1 is a hotfix on 0.2.2 that adds only this, the same way (#423).

## Decision

- Settings › Game has the row *Native fullscreen (own Space)*, key `nativefs`, in every build.
  It is off by default, in a release and in a development build. It isn't in `DEV_ROWS`: it is no
  switch for performance, and the freeze would show in my own recordings of dev builds.
- `nativefs` writes `NativeFullscreen=y` or `n` for `Gw2-64.exe`, under
  `HKCU\Software\Wine\AppDefaults\Gw2-64.exe\Mac Driver`, at the change and wherever the app writes
  the bottle's registry settings (Install, Repair, the finishing touches, each Play that starts a
  session). A bottle without the setting gets `n`, and no other program gets the option.
- `gw2om.sh set nativefs` refuses while the game or Steam runs, or a Play is starting them (it
  holds the session's lock). Wine reads the registry when its session starts, and the game's
  `WINEDEBUG` is Steam's environment, so a change during a session would wait for its end without
  saying so. It writes `NativeFullscreen` alone, none of the bottle's other registry settings.
- With the setting on, the game's `WINEDEBUG` takes my driver's `nativefs` channel for `Gw2-64.exe`
  (`Gw2-64.exe:warn+nativefs`), with or without *Debug logging*, so its `NATIVEFS:` lines are in
  `wine.log`. `session.env` records the setting and that `WINEDEBUG`, and the session report sums
  the lines up as SWTOR on Mac's report does: whether the driver read the option, entries, exits by
  reason, failures and the longest transition.
- The row isn't greyed with the engine's own `winemac.so` chosen (`set macdrv engine`, my
  comparisons from Terminal). That driver ignores the option, and the session report says the
  driver never wrote `NATIVEFS: on`.

## Consequences

- A player who records or streams the game from the same Mac keeps today's fullscreen unless they
  turn the row on.
- A move from 0.1.x gives `nativefs` its default, off. 0.1.x's `settings.conf` has no such key, and
  `SETTINGS_FROM_01` has no row for it.
- `prebuilt.lock` pins my `winemac.so` at jdrly/wine `31029e1`, the commit with the option, and my
  `ntdll.so` at `acfd77f`, 0.2.2's. Between 0.2.2's `acfd77f` and `31029e1` there is the one
  commit of #422, which changes only `dlls/winemac.drv` (and the fork's tests and docs), so 0.2.2.1
  is 0.2.2 with that driver. `acfd77f`'s `ntdll-arm64` asset holds the build of `ntdll.so` 0.2.2
  shipped (sha256 `e4d4d8d9…`, the file before `release.sh` signs it with my Developer ID);
  `31029e1`'s is a rebuild of the same source with other bytes, so the pin stays on `acfd77f`.
  The app bundles no `mmdevapi` of mine.
- A driver without the option ignores the value, and the app needs no check for it.

## Alternatives I rejected

- **On by default.** I'd turn it on for everyone only once testers on M1 to M5 report it's at
  least as good as today's fullscreen, as SWTOR on Mac's #96 asks.
- **Development builds only at first, as SWTOR on Mac's #122.** SWTOR's own play test is done, and
  this driver change is the same port.
