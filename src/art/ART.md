# My GW2 launcher artwork

I exported the background and the logo from my own design. The window draws everything over them: the
scrims, the status, the controls, the texts, the questions and the drawers.

| File | Pixels | Where |
|---|---|---|
| `gw2-background.jpg` | 2240 × 1400 | at −20,0 in a 1120 × 700 box, filling the window at any size |
| `gw2-logo.png` | 1456 × 700 | at most 364 × 175, top left |

**The icons.** There are four, each an Icon Composer document that `actool` compiles in `build.sh`:
[`src/AppIcon.icon`](../AppIcon.icon) is the app's own, a dragon, and *Guild Wars 2* in Settings ›
Launcher. `DockIcons/` has *Charr*, *Aurene* and *Pale Tree*. Each has one SVG layer over a gradient.
The document itself is `specular`, which gives the icon macOS's rim, and no group in it is. Every stop
of the gradient has a lightness of at least 14%, so the rim doesn't melt into a dark Dock.
`scripts/check-launcher.py` checks that. No code of mine draws, pads or scales an icon.

**The symbols.** The SVGs are template images, black paths the window tints: the Discord mark from
Tabler, Play from Phosphor and the others from Lucide, with a 3 pt stroke for the check. Their licences
are here and in the window under Legal.

`scripts/ui-render.sh` draws every state of the window into `work/app-renders`.
