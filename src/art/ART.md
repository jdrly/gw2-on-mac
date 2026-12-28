# My GW2 launcher artwork

I exported the individual layers from [onmac-io-v2](https://kite.new/p/gwd55p4gxfef2nv5).
The native view supplies both scrims, the status, controls, copy, dialogs and drawers.
I use the app icons page for the Dock. Finder keeps the signed bundle's Icon Composer icon.

| File | Pixels | Kite layer |
|---|---|---|
| gw2-background.jpg | 2240 × 1400 | c086cb5a-2772-4c5a-a06a-a3a4065ac619 |
| gw2-logo.png | 1456 × 700 | f3330f14-ff54-4a19-9dcc-15b54d1e83bc |
| dragon.png | 1024 × 1024 | fa6fd41e-83e3-41dd-8aad-aa1743c196b4 |
| charr.png | 1024 × 1024 | fc4ab51f-aa80-497f-b3f3-c3605e99616e |
| aurene.png | 1024 × 1024 | e1ccf5c1-b1a2-4a35-86b8-6f78d4b78037 |
| tree.png | 1024 × 1024 | e564f4d7-969b-45cb-bb5f-b67554859bbc |

I draw the background at −20,0 in a 1120 × 700 box and the transparent Guild Wars 2
logo at 60,82 in a 364 × 175 box. I kept the original PNG embedded in Kite’s SVG logo export.

I extracted the SVG paths from Kite's layer source and set their fill or stroke to black
for use as template images. The Discord mark is from Tabler, Play from Phosphor and the
others from Lucide. The check has Kite's 3 pt stroke. I include their licenses here and in the Legal info drawer.

I run `GW2_KITE_PREVIEWS=1 scripts/ui-render.sh` to capture both scales of the review set.
For the full set of fixtures, including smaller windows, I omit the variable.
