# Third-party notices

My own code for GW2 on Mac is under the [zlib license](LICENSE), copyright (c) 2026 Jan Drlý.
That covers the app in `src/native`, `gw2om.sh`, `collect-logs.sh`, `session-report.sh`,
`procpaths`, `sessionlock`, the build, test and release scripts, and the interface addon
`version.dll` from [`addon/ui-scale`](addon/ui-scale).

The patches to Wine in [`patches/`](patches) are changes to Wine, so they're under Wine's
LGPL-2.1-or-later. Five are mine: `ntdll-heat.patch`, `wineserver-msync-unregister.patch`,
`winemac-gw2-launcher.patch`, `winemac-blish-overlay.patch` and
`mmdevapi-session-notifications.patch`. The last two aren't in the bundled components yet. Four come from SWTOR on Mac: `ntdll-msync-alert-fd.patch`,
`winemac-physical-keys.patch`, `winemac-swtor-mouse.patch` and `winemac-native-fullscreen.patch`
(ported onto the others). Two are SWGL on Mac's,
`winemac-swgl-relative-mouse.patch` and `winemac-swgl-input-thread.patch`, as SWTOR on Mac
carries them.

The app bundles a few components and downloads the Wine engine at install time. ReShade and its
effects, and Microsoft's shader compiler when the game has none, are downloaded only when you turn
ReShade on (below), and Blish HUD and Wine Mono only when you turn Blish HUD on. The app never bundles
Guild Wars 2, its installer, its launcher, its files or Steam, and never downloads them from
anywhere but their publishers. Steam's installer comes from Valve's CDN. The game comes from Steam,
or from ArenaNet's own installer, which you download from ArenaNet's site.

## Bundled in the app

| Component | Where in the app | License | License text in the app |
|---|---|---|---|
| **DXMT** `v0.80-441-ge02a4d6`, the [jdrly/dxmt](https://github.com/jdrly/dxmt) fork of [3Shain/dxmt](https://github.com/3Shain/dxmt) (Feifan He for CodeWeavers, and contributors), built in my development workspace, see below | `Contents/Resources/components/dxmt/` (`d3d11.dll`, `dxgi.dll`, `d3d10core.dll`, `winemetal.dll` for x86_64 and i386, `winemetal.so`) | LGPL-2.1-or-later. Complete source: [jdrly/dxmt at `e02a4d6`](https://github.com/jdrly/dxmt/tree/e02a4d6) | `Resources/Licenses/dxmt/LICENSE`, `COPYING.LIB` |
| **Wine's ntdll and wineserver** (the x86_64 unix `ntdll.so` and `wineserver`) from the Wine sources of the app's engine: CodeWeavers' CrossOver 26.3 sources (<https://www.codeweavers.com/crossover/source>) with athei's patches, [athei/wine `d23b397`](https://github.com/athei/wine/tree/d23b39774528237cafe49f9a073286f854b779c0) (also as an [archive in jdrly/wine-engine](https://github.com/jdrly/wine-engine/releases/download/cx-26.3.0-8/wine-d23b39774528237cafe49f9a073286f854b779c0-source.tar.gz)), changed by SWTOR on Mac's [`patches/ntdll-msync-alert-fd.patch`](patches/ntdll-msync-alert-fd.patch), [`patches/ntdll-heat.patch`](patches/ntdll-heat.patch) and [`patches/wineserver-msync-unregister.patch`](patches/wineserver-msync-unregister.patch) (dappermint/winecx `8df1826853`), configured and built at -O0 as the engine | `Contents/Resources/components/heat/` | LGPL-2.1-or-later. Complete source: those sources plus the patches (also in the app) | `Resources/Licenses/wine/COPYING.LIB`, `LICENSE`, the patches, `ntdll-VERSION.txt`, `wineserver-VERSION.txt` |
| **Wine's Mac driver and win32u** (the x86_64 unix `winemac.so` and `win32u.so`, and the Mac driver's x86_64 and i386 PE sides `winemac.drv`) from the same sources, the Mac driver changed by [`patches/winemac-gw2-launcher.patch`](patches/winemac-gw2-launcher.patch) (the launcher's flashing), [`patches/winemac-physical-keys.patch`](patches/winemac-physical-keys.patch) (game keys by keyboard position, which the app doesn't turn on), [`patches/winemac-swgl-relative-mouse.patch`](patches/winemac-swgl-relative-mouse.patch), [`patches/winemac-swgl-input-thread.patch`](patches/winemac-swgl-input-thread.patch) [`patches/winemac-swtor-mouse.patch`](patches/winemac-swtor-mouse.patch) (raw mouse-look) and [`patches/winemac-native-fullscreen.patch`](patches/winemac-native-fullscreen.patch) (native fullscreen), in that order; `win32u.so` with its layered-window drawing built at -O2 | `Contents/Resources/components/winemac/` | LGPL-2.1-or-later. Complete source: those sources plus the patches | `Resources/Licenses/wine/COPYING.LIB`, `LICENSE`, the six `winemac-*.patch`, `winemac-win32u-VERSION.txt` |
| **Sparkle** 2.10.0, <https://sparkle-project.org> (app updates, off in builds without a feed; with bsdiff, sais, and other notices) | `Contents/Frameworks/Sparkle.framework` | MIT | `Resources/Licenses/sparkle/LICENSE` |
| **Cinzel** (variable, `wght` 400 to 900), copyright 2020 The Cinzel Project Authors, <https://github.com/NDISCOVER/Cinzel>, from [google/fonts `ofl/cinzel`](https://github.com/google/fonts/tree/main/ofl/cinzel) (`Cinzel[wght].ttf`, sha256 `f4d83d34…2a4e0f34`), unmodified | `Contents/Resources/Fonts/Cinzel-Variable.ttf` | SIL Open Font License 1.1 | `Resources/Licenses/fonts/Cinzel-OFL.txt` |
| **Marcellus**, copyright 2012 Brian J. Bonislawsky DBA Astigmatic (AOETI), from [google/fonts `ofl/marcellus`](https://github.com/google/fonts/tree/main/ofl/marcellus) (`Marcellus-Regular.ttf`, sha256 `1cf0cd10…4abb2f81`), unmodified | `Contents/Resources/Fonts/Marcellus-Regular.ttf` | SIL Open Font License 1.1 | `Resources/Licenses/fonts/Marcellus-OFL.txt` |
| **Alegreya Sans** (Regular, Medium, Bold), copyright 2013 The Alegreya Sans Project Authors, <https://github.com/huertatipografica/Alegreya-Sans>, from [google/fonts `ofl/alegreyasans`](https://github.com/google/fonts/tree/main/ofl/alegreyasans) (sha256 `8fab6341…1b14ea10`, `4b89fe78…44815b43`, `a3055a18…92c9fb8e`), unmodified | `Contents/Resources/Fonts/AlegreyaSans-*.ttf` | SIL Open Font License 1.1 | `Resources/Licenses/fonts/AlegreyaSans-OFL.txt` |
| **Lucide** icons (lucide-static 0.460.0), <https://lucide.dev>, drawn from their SVG path data (`src/icons`, `src/native/LucideData.swift`) | in the app's binary | ISC (portions from Feather, MIT) | `Resources/Licenses/lucide/LICENSE.txt` |

The artwork is my design's own, made for GW2 on Mac. That's the ink strokes behind the header,
the painting and the app icon's ensō. The app has no ArenaNet or NCSOFT logo, font or art in it.

The bundled DXMT, Wine and addon binaries aren't in this repository. Today only my private
development workspace builds them. `scripts/stage-components.sh` copies them from that
workspace's `work/` folder into the ignored `prebuilt/`. It checks the Wine pieces against their
build records and this repository's `patches/`. The workspace is `GW2_ON_MAC_WORKSPACE`, by default
`../gw2-on-mac`. Their complete corresponding source is public. It's the pinned upstreams named
above, jdrly/dxmt `e02a4d6` and athei/wine `d23b397` with CodeWeavers' CrossOver 26.3 sources and
athei's patches, plus the patches in [`patches/`](patches). The app also carries those patches in
`Resources/Licenses/wine/` with the Wine pieces' build records. The addon's source is
[`addon/ui-scale`](addon/ui-scale), and `scripts/build-addon.sh` builds it. `build.sh` downloads
Sparkle at a pinned version and sha256.

## Downloaded at install time

The app doesn't contain or redistribute these. When you click Install, `gw2om.sh` downloads them
onto your Mac from their publishers:

| Component | Source | License |
|---|---|---|
| **Wine engine** `cx-26.3.0-8`: Wine 11.0 from CodeWeavers' CrossOver 26.3 sources with athei's patches (athei/wine, commit `d23b397`), built and bundled by athei, the engine SWTOR on Mac and SWGL on Mac use. athei's release of it is gone, so I host the same file. The app checks it against its pinned size and sha256 | [jdrly/wine-engine cx-26.3.0-8](https://github.com/jdrly/wine-engine/releases/tag/cx-26.3.0-8), with its source, [`wine-d23b397…-source.tar.gz`](https://github.com/jdrly/wine-engine/releases/download/cx-26.3.0-8/wine-d23b39774528237cafe49f9a073286f854b779c0-source.tar.gz) (athei/wine [`d23b397`](https://github.com/athei/wine/tree/d23b39774528237cafe49f9a073286f854b779c0)) | LGPL-2.1-or-later ([Wine](https://www.winehq.org); CrossOver sources: <https://www.codeweavers.com/crossover/source>) |
| Inside that engine, as athei bundled it: its libraries in `lib/external`, DXMT v0.80, mtld3d, x87sidecar and Apple's D3DMetal (Game Porting Toolkit redistributables) | the same release | each component's own license, as published there. GW2 on Mac draws with its own DXMT build instead of the engine's, and turns x87sidecar off |
| **Steam** (the Windows client, Steam route only): Valve's `SteamSetup.exe` | `https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe` (Valve) | Valve's Steam Subscriber Agreement |

The installer leaves out the engine's SDK, meaning its headers, Wine's tests and man pages, and
changes its copy of the engine in two places. The bundled DXMT goes over the engine's
`lib/wine/dxgi/dxmt` tree, where the engine's `d3d10.dll` and `d3d10_1.dll` stay. The bundled
`ntdll.so`, `wineserver`, `winemac.so`, the `x86_64-windows` and `i386-windows` `winemac.drv` and
`win32u.so` replace the engine's, which stay next to them as `<name>.stock`.

## ReShade, downloaded only when you turn it on

The app doesn't contain or redistribute these either. The *ReShade* switch in Settings › Interface
downloads them onto your Mac, from their publishers, only after you turn it on and confirm:

| Component | Source | License |
|---|---|---|
| **ReShade** 6.8.0 by crosire (Patrick Mours), the signed build: the app downloads `ReShade_Setup_6.8.0.exe`, checks its size and sha256, and takes `ReShade64.dll` out of it, checked by sha256 too. The installer never runs | `https://reshade.me/downloads/ReShade_Setup_6.8.0.exe`, built from [crosire/reshade](https://github.com/crosire/reshade) `v6.8.0` | BSD-3-Clause, copyright 2014 Patrick Mours ([`LICENSE.md`](https://github.com/crosire/reshade/blob/v6.8.0/LICENSE.md)) |
| **Microsoft's `d3dcompiler_47.dll`**, the shader compiler ReShade needs. The app copies the game's own from `bin64/cef` when the game has one, and downloads this copy (10.0.17134.12, Microsoft-signed, pinned by sha256) only when it doesn't | [mozilla/fxc2 `9aba9b1`](https://github.com/mozilla/fxc2/tree/9aba9b11079303d5577e0e3eb455f4d00f3b5946/dll), `dll/d3dcompiler_47.dll` | Microsoft's |
| **ReShade's standard effects** by crosire and contributors, downloaded by the ReShade switch | [crosire/reshade-shaders `fd00221`](https://github.com/crosire/reshade-shaders/tree/fd0022170615ce0d8162d219bff07232fa6dd84f) (the `slim` branch) | no license file for the pack; each file carries its own notice, if any. `ReShade.fxh` is CC0-1.0 |
| **SweetFX** by CeeJayDK, downloaded by the ReShade switch | [CeeJayDK/SweetFX `93ddf39`](https://github.com/CeeJayDK/SweetFX/tree/93ddf39b357f5da534ed6d34ba4ec8cc7dcfa361) | MIT, copyright 2014 CeeJayDK. Some files carry their own notices, such as SMAA's and NVIDIA's FXAA |

GW2 on Mac doesn't change these files. ReShade's settings, presets and shaders live in
`~/Library/Application Support/GW2 on Mac/ReShade`, and presets or shaders you add there keep
their own licenses.

## Blish HUD, downloaded only when you turn it on

The app doesn't contain or redistribute these. The *Blish HUD* switch in Settings › Interface
downloads them onto your Mac, from their publishers, only after you turn it on and confirm, and after
a move from GW2 on Mac 0.2 that had it on:

| Component | Source | License |
|---|---|---|
| **Blish HUD** 1.3.2 by Dade Lamkins and contributors, `Blish.HUD.zip`, checked by size and sha256. It updates itself after that | `https://github.com/blish-hud/Blish-HUD/releases/download/v1.3.2/Blish.HUD.zip`, built from [blish-hud/Blish-HUD](https://github.com/blish-hud/Blish-HUD) `v1.3.2` | MIT, copyright 2026 Dade Lamkins |
| **Wine Mono** 10.4.1, the x86 installer, checked by size and sha256 | `https://dl.winehq.org/wine/wine-mono/10.4.1/wine-mono-10.4.1-x86.msi`, built from [wine-mono/wine-mono](https://github.com/wine-mono/wine-mono) `wine-mono-10.4.1` | several, listed in its `COPYING`: MIT for Mono, LGPL and others for the libraries it includes |

GW2 on Mac doesn't change these files. Modules you add to Blish HUD keep their own licenses.

## Trademarks

GW2 on Mac is an unofficial fan project. ArenaNet and NCSOFT don't make, endorse or support it.
Guild Wars 2 is a trademark of NCSOFT Corporation. Steam is a trademark of Valve Corporation. Mac
is a trademark of Apple Inc.
