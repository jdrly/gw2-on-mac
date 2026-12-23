# Native fullscreen starts the monitor below the camera housing

Decided 2026-12-23. Status: accepted. `arm64` only. Issue #553. Amends ADR 0032.

On a MacBook with a camera housing a fullscreen Space starts below it, while Windows' monitor was
still the whole display. On a 14-inch one at 1512x982 points the Space's content is 1512x949. GW2
takes its size from the monitor, so with *Native fullscreen* on, its picture and its clicks were 66
pixels apart (#548).

My Mac driver can now report the part below the housing as the monitor, with the registry option
`MonitorBelowHousing` (jdrly/wine's ADR 0029). The option is off until the app writes it. Without
it, that driver takes a game that insists on the whole monitor out of its Space again.

## Decision

- **`nativefs` writes both values.** `MonitorBelowHousing` is `y` while *Native fullscreen* is on
  and `n` while it is off, always written together with `NativeFullscreen`: at `set nativefs`, and
  wherever the app writes the bottle's registry settings (Install, Repair, the finishing touches,
  each Play that starts a session).
- **For the whole bottle.** It goes under `HKCU\Software\Wine\Mac Driver`, next to `RetinaMode`.
  The driver doesn't read it from `AppDefaults`, because all processes of a bottle share its
  monitors. `NativeFullscreen` stays with `Gw2-64.exe`.
- **`n`, not a missing value, while off.** The driver takes both as off, and `RetinaMode` and
  `NativeFullscreen` are written the same way.
- **No row and no key of its own.** With *Native fullscreen* on, a player has no reason to want
  the picture and the clicks apart.

## Consequences

- A bottle that already has *Native fullscreen* on gets the value at its next Play that starts a
  session. Nobody has to switch the setting off and on.
- With the setting on, Steam and the launcher see the shorter monitor too. While the game's window
  is out of its Space, the strip beside the housing shows the desktop and the menu bar.
- A display without a housing has no strip, so nothing changes there. With the setting off, nothing
  changes on any display.
- A driver without the option ignores the value, so the app needs no check for it. The fix reaches
  players once `prebuilt.lock` pins a `winemac.so` that has the option.
- The sandbox checks what the app writes, not what the driver does with it. That picture and clicks
  agree is a check on a Mac with a camera housing.

## Alternatives I rejected

- **Writing it always.** With *Native fullscreen* off, the game's borderless window covers the whole
  display. It would lose the strip beside the housing for nothing.
- **Writing it only on a Mac with a housing.** The driver already asks each display, and the
  displays can change after the app has written the value.
