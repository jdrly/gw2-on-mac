# Artwork

My design's own art. `build.sh` and `scripts/ui-render.sh` put the images into `Resources/Art`, not
this file. The window draws `painting.webp`, `header-dark.png` and `header-light.png`. The launcher
kit's shell draws `gw2-background.webp` and `gw2-logo.png` (`LauncherProfile.gw2`), which I made from
the files here. A new export changes its row below.

| File | Pixels | SHA-256 |
|---|---|---|
| `painting.webp` | 1792x592, with alpha | `2bbcd38d54392a0bf13cfc7d57e948baba93ded3c43cdb878aaef189bb064cbb` |
| `header-dark.png` (a JPEG) | 2736x384 | `80e3fd884e2e8bdb0b035d43f6610ef0c8173a0e0bba9a2ebcc61c403f2e435c` |
| `header-light.png` (a JPEG) | 2736x384 | `91016791d4bf378a0803835dcba48e9f43a742d272880c5a7c9bcc46deaf628a` |
| `gw2-background.webp` | 2200x1400 | `ece5755a4c9d4ed6833be5954945d65c56ea88fd86cc0cdba519b965ea8168b1` |
| `gw2-logo.png` | 432x184, with alpha | `e7a0bffbed93b6c3676b73aef26e1ead31988b91f3f68aaf8f92771df72d600b` |

## gw2-background.webp

The kit's 1100x700 pt window at 2x, on `#14110E`. Both sources are at their own size, one source
pixel to one canvas pixel. Positions are canvas pixels from the top left, and each feather is a
smoothstep.

- `header-dark.png` at (-396, -70), so 140 px run off the right edge and 70 px off the top. It is
  lightened onto the ground, so its black drops out, at 85%. It fades in from x 620 to 1250 and out
  from y 220 to 300.
- `painting.webp` at (508, 420) by its alpha. Its last 100 px columns run off the right edge, past its
  last visible splash. Its left 420 px and its top and bottom 24 px are feathered.
- The columns left of x 508 stay quiet for the kit's stage. The kit's scrims aren't in the image.
- WebP, lossy at quality 90, sRGB.

## gw2-logo.png

The GW2 / ON MAC lockup of the design's dark header (text nodes `aknCo` and `u4Yk2` and the rule next
to `u4Yk2`), 1.7 times its size and at 2x: 216x92 pt. It is set in `src/fonts/Cinzel-Variable.ttf` at
weight 700.

- GW2: 40 pt, tracking 2, `#FFF8EE`.
- The rule: 28x2 pt, `#F2D27A`, 2 pt under GW2's line in a 20 pt row, 10 pt before ON MAC.
- ON MAC: 15 pt, tracking 5, `#FFF8EE`.
- Cut to its visible pixels, with one transparent row added at the bottom for an even height. It
  leaves out the design's text shadow, which was for the red ink behind the header.
