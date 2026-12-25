# Third-party notices

My own code for GW2 on Mac is under the [zlib license](LICENSE), copyright (c) 2026 Jan Drlý.
That covers the app in `src/native`, `gw2om.sh`, `collect-logs.sh`, `session-report.sh`,
`procpaths`, `sessionlock`, the build, test and release scripts, and the interface addon
`version.dll` from [`addon/ui-scale`](addon/ui-scale).

The patches to Wine in [`patches/`](patches) belong to 0.1.x. This app doesn't build or ship them.
They're changes to Wine, so they're under Wine's LGPL-2.1-or-later. Three are mine: `ntdll-heat.patch`, `wineserver-msync-unregister.patch` and
`winemac-gw2-launcher.patch`. Three come from SWTOR on Mac: `ntdll-msync-alert-fd.patch`,
`winemac-physical-keys.patch` and `winemac-swtor-mouse.patch`. Two are SWGL on Mac's,
`winemac-swgl-relative-mouse.patch` and `winemac-swgl-input-thread.patch`, as SWTOR on Mac
carries them.

The app bundles a few components and downloads the Wine engine at install time. On this line it
bundles Mullion built for the engine and, in builds that have them, three files of Wine, my
`ntdll.so`, my Mac driver's `winemac.so` and my `mmdevapi.dll`, my build of FEX's x86_64 half and
my build of KosmicKrisp, the engine's Vulkan driver, all built for the engine. ReShade and its
effects, and Microsoft's shader compiler when the game has none, are
downloaded only when you turn ReShade on (below), and Blish HUD and Wine Mono only when you turn
Blish HUD on. The app never bundles
Guild Wars 2, its installer, its launcher, its files or Steam, and never downloads them from
anywhere but their publishers. Steam's installer comes from Valve's CDN. The game comes from Steam,
or from ArenaNet's own installer, which you download from ArenaNet's site.

## Bundled in the app

| Component | Where in the app | License | License text in the app |
|---|---|---|---|
| **Mullion**, the Direct3D 11 driver, [jdrly/mullion](https://github.com/jdrly/mullion), my fork of [3Shain/dxmt](https://github.com/3Shain/dxmt), built for Mach9 0.8.1's engine (`aarch64-windows`, `i386-windows`, `aarch64-unix/winemetal.so`); `VERSION` names the commit, whose source is the complete corresponding source. `NOTICES` has the licences of the code it includes. `gw2om.sh` puts it into the engine's `lib/wine/dxgi/dxmt`, the engine's own tree kept next to it | `Contents/Resources/components/mullion` | LGPL-2.1-or-later, with the licences in `NOTICES` | `Resources/Licenses/mullion/LICENSE`, `NOTICES`, `VERSION` |
| **Wine's `ntdll.so`**, my build from my fork [jdrly/wine](https://github.com/jdrly/wine) of [athei/wine](https://github.com/athei/wine), the Wine Mach9 0.8.1's engine is built from, for that engine; only in builds that have it. `VERSION` names the commit, whose source is the complete corresponding source. `gw2om.sh` puts it into the engine's `lib/wine/aarch64-unix`, the engine's own kept next to it | `Contents/Resources/components/ntdll` | LGPL-2.1-or-later | `Resources/Licenses/wine/COPYING.LIB`, `LICENSE`, `VERSION` |
| **Wine's Mac driver, `winemac.so`**, my build from the same fork for the same engine; only in builds that have it. `VERSION` names the commit, whose source is the complete corresponding source. `gw2om.sh` puts it into the engine's `lib/wine/aarch64-unix`, the original kept next to it | `Contents/Resources/components/macdrv` | LGPL-2.1-or-later | `Resources/Licenses/macdrv/COPYING.LIB`, `LICENSE`, `VERSION` |
| **Wine's `mmdevapi.dll`**, my ARM64X PE build from the same fork for the same engine; only in builds that have it. `VERSION` names the commit, whose source is the complete corresponding source. `gw2om.sh` puts it into the engine's `lib/wine/aarch64-windows` with the `wine` setting, the engine's own kept next to it | `Contents/Resources/components/mmdevapi` | LGPL-2.1-or-later | `Resources/Licenses/mmdevapi/COPYING.LIB`, `LICENSE`, `VERSION` |
| **FEX**, my build from my fork [jdrly/FEX](https://github.com/jdrly/FEX) of [athei/FEX](https://github.com/athei/FEX), the FEX Mach9 0.8.1's engine is built from, for that engine: its x86_64 half, `libarm64ecfex.dll` and `libarm64ecfex.so`; only in builds that have it. `VERSION` names the commit, whose source is the complete corresponding source. `gw2om.sh` puts it into the engine's `lib/wine` after `set fex mine` from Terminal, the engine's own kept next to it. It includes or links statically the code listed below this table | `Contents/Resources/components/fex` | MIT, with the licences below | `Resources/Licenses/fex/LICENSE`, `NOTICES`, `VERSION` |
| **KosmicKrisp**, Mesa's Vulkan driver on Metal, my build from my fork [jdrly/mesa](https://github.com/jdrly/mesa) of [athei/mesa](https://github.com/athei/mesa), the Mesa Mach9 0.8.1's engine is built from, for that engine: `libvulkan_kosmickrisp.dylib`; only in builds that have it. `VERSION` names the commit, whose source is the complete corresponding source. `gw2om.sh` puts it into the engine's `lib/external`, the engine's own kept next to it | `Contents/Resources/components/kosmickrisp` | MIT, and the other licences Mesa's `LICENSE.rst` lists | `Resources/Licenses/kosmickrisp/LICENSE.rst`, `VERSION` |
| **Sparkle** 2.10.0, <https://sparkle-project.org> (app updates, off in builds without a feed; with bsdiff, sais, and other notices) | `Contents/Frameworks/Sparkle.framework` | MIT | `Resources/Licenses/sparkle/LICENSE` |
| **Cinzel** (variable, `wght` 400 to 900), copyright 2020 The Cinzel Project Authors, <https://github.com/NDISCOVER/Cinzel>, from [google/fonts `ofl/cinzel`](https://github.com/google/fonts/tree/main/ofl/cinzel) (`Cinzel[wght].ttf`, sha256 `f4d83d34…2a4e0f34`), unmodified | `Contents/Resources/Fonts/Cinzel-Variable.ttf` | SIL Open Font License 1.1 | `Resources/Licenses/fonts/Cinzel-OFL.txt` |
| **Marcellus**, copyright 2012 Brian J. Bonislawsky DBA Astigmatic (AOETI), from [google/fonts `ofl/marcellus`](https://github.com/google/fonts/tree/main/ofl/marcellus) (`Marcellus-Regular.ttf`, sha256 `1cf0cd10…4abb2f81`), unmodified | `Contents/Resources/Fonts/Marcellus-Regular.ttf` | SIL Open Font License 1.1 | `Resources/Licenses/fonts/Marcellus-OFL.txt` |
| **Alegreya Sans** (Regular, Medium, Bold), copyright 2013 The Alegreya Sans Project Authors, <https://github.com/huertatipografica/Alegreya-Sans>, from [google/fonts `ofl/alegreyasans`](https://github.com/google/fonts/tree/main/ofl/alegreyasans) (sha256 `8fab6341…1b14ea10`, `4b89fe78…44815b43`, `a3055a18…92c9fb8e`), unmodified | `Contents/Resources/Fonts/AlegreyaSans-*.ttf` | SIL Open Font License 1.1 | `Resources/Licenses/fonts/AlegreyaSans-OFL.txt` |
| **Barlow Condensed** (Bold), copyright 2017 The Barlow Project Authors, <https://github.com/jpt/barlow>, from the launcher kit below (sha256 `e476562e…0eeb5b65`), unmodified | `Contents/Resources/Fonts/BarlowCondensed-Bold.ttf` | SIL Open Font License 1.1 | `Resources/Licenses/fonts/BarlowCondensed-OFL.txt` |
| **The launcher kit** 1.0.0, my own SwiftUI sources from [jdrly/onmac-io `kit-v1.0.0`](https://github.com/jdrly/onmac-io/releases/tag/kit-v1.0.0), copyright 2026 Jan Drlý | in the app's binary | MIT | `Resources/Licenses/onmac-kit/LICENSE` |
| **Lucide** icons (lucide-static 0.460.0), <https://lucide.dev>, drawn from their SVG path data (`src/icons`, `src/native/LucideData.swift`) | in the app's binary | ISC (portions from Feather, MIT) | `Resources/Licenses/lucide/LICENSE.txt` |

FEX's files include or link statically, each under its own licence, whose text is in
`Resources/Licenses/fex/NOTICES` as it is in FEX's tree at the commit `VERSION` names: SoftFloat
3e (BSD-3-Clause), cephes (BSD), fmt (MIT), range-v3 (Boost Software License 1.0, with parts under
libc++'s, Stepanov and McJones' and the SGI STL's licences), rpmalloc (a permission notice with no
conditions), tiny-json (MIT), unordered_dense (MIT) and xxHash (BSD-2-Clause).

The artwork is my design's own, made for GW2 on Mac. That's the ink strokes behind the header,
the painting, the launcher's background and logo made from them and Cinzel
([`src/art/ART.md`](src/art/ART.md)), and the app icon's ensō. The app has no ArenaNet or NCSOFT logo, font or art in it.

Mullion's, `ntdll.so`'s, `winemac.so`'s, `mmdevapi.dll`'s, FEX's, KosmicKrisp's and the addon's binaries aren't in this repository.
`scripts/stage-components.sh` copies them from my development workspace's `work/` folder into the
ignored `prebuilt/`, or takes them from the downloads that `prebuilt.lock` pins. The workspace is
`GW2_ON_MAC_WORKSPACE`, by default `../gw2-on-mac`. Mullion is its CI build for this
engine, the release asset `mullion-gw2-<commit>.tar.xz` of jdrly/mullion's `gw2-builds`, and its
source is the commit its `VERSION` names. `ntdll.so` is my Wine fork's CI build,
the release asset `ntdll-arm64-<commit>.tar.xz` of jdrly/wine's `arm64-builds`, and its source is
the commit its `VERSION` names. `winemac.so` is the same, from the asset
`macdrv-arm64-<commit>.tar.xz`, and `mmdevapi.dll` from `mmdevapi-arm64-<commit>.tar.xz`. FEX is my FEX fork's CI build, the release asset
`fex-arm64-<commit>.tar.xz` of jdrly/FEX's `arm64-builds`, and its source is the commit its
`VERSION` names. KosmicKrisp is my Mesa fork's CI build, the release asset
`kosmickrisp-arm64-<commit>.tar.xz` of jdrly/mesa's `arm64-builds`, and its source is the commit
its `VERSION` names. The addon's source is [`addon/ui-scale`](addon/ui-scale), and
`scripts/build-addon.sh` builds it. `build.sh` downloads Sparkle at a pinned version
and sha256, and the launcher kit at the one `onmac-kit.lock` pins.

## Downloaded at install time

The app doesn't contain or redistribute these. When you click Install, `gw2om.sh` downloads them
onto your Mac from their publishers:

| Component | Source | License |
|---|---|---|
| **Wine engine**, athei's Mach9 0.8.1, `wine-v0.8.1-macos-arm64.tar.xz`: an arm64 Wine 12.0-rc2 that runs x86_64 Windows code with FEX. Its release page lists what it's built from: Wine `athei/wine@ba2c1c0c41e` (wine-12.0-rc2-99), FEX `a51beb137fe`, DXMT `athei/dxmt@1308b66e930`, Mesa `ec4684d4786`, vkd3d-proton `1c2521d999c`, GStreamer 1.28.10 and FFmpeg meson-9.1. The loader `wine.app` (which holds the runtime under `Contents/SharedSupport/wine`) is signed by its author with Developer ID and notarized. The app checks the archive against its pinned size and sha256, and the loader and `winerealloc.dylib` against their sha256 and signature | [athei/mach9 v0.8.1](https://github.com/athei/mach9/releases/tag/v0.8.1), with the sources of each component in the repositories it names | each component's own license, as published by its project. Wine is LGPL-2.1-or-later |
| **Steam** (the Windows client, Steam route only): Valve's `SteamSetup.exe` | `https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe` (Valve) | Valve's Steam Subscriber Agreement |

The runtime archive already excludes Mach9's SDK (shipped separately as `-dev.tar.xz`); the
installer takes the quarantine attribute off what it unpacks and verifies `wine.app` before
changing anything. Then it moves the
engine's DXMT tree, `lib/wine/dxgi/dxmt`, aside unchanged as `dxmt.engine` and puts a copy with
Mullion's files in its place, with no setting, moves the engine's `lib/wine/aarch64-unix/ntdll.so` and `winemac.so` aside
unchanged as `ntdll.so.engine` and `winemac.so.engine` and puts mine in their place, and moves
`lib/wine/aarch64-windows/mmdevapi.dll` aside as `mmdevapi.dll.engine` and puts mine in its place;
settings switch back to these three. After `set fex mine` it does the same with FEX's
`lib/wine/aarch64-windows/xtajit64.dll`, `libarm64ecfex.dll` and
`lib/wine/aarch64-unix/libarm64ecfex.so`. In a build that carries my KosmicKrisp it moves the
engine's `lib/external/libvulkan_kosmickrisp.dylib` aside unchanged as
`libvulkan_kosmickrisp.dylib.engine` and puts mine in its place, with no setting. It changes
nothing else in the engine, and the loader's own bundle files (`MacOS/wine`,
`Frameworks/winerealloc.dylib`, `Info.plist`) stay untouched.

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
`~/Library/Application Support/GW2 on Mac arm64/ReShade`, and presets or shaders you add there keep
their own licenses.

## Blish HUD, downloaded only when you turn it on

The app doesn't contain or redistribute these. The *Blish HUD* switch in Settings › Interface
downloads them onto your Mac, from their publishers, only after you turn it on and confirm, and after
a move from GW2 on Mac 0.1 that had it on:

| Component | Source | License |
|---|---|---|
| **Blish HUD** 1.3.2 by Dade Lamkins and contributors, `Blish.HUD.zip`, checked by size and sha256. It updates itself after that | `https://github.com/blish-hud/Blish-HUD/releases/download/v1.3.2/Blish.HUD.zip`, built from [blish-hud/Blish-HUD](https://github.com/blish-hud/Blish-HUD) `v1.3.2` | MIT, copyright 2022 Dade Lamkins |
| **Wine Mono** 11.3.0, the x86 installer, checked by size and sha256 | `https://dl.winehq.org/wine/wine-mono/11.3.0/wine-mono-11.3.0-x86.msi`, built from [wine-mono/wine-mono](https://github.com/wine-mono/wine-mono) | several, listed in its `COPYING`: MIT for Mono, LGPL and others for the libraries it includes |

GW2 on Mac doesn't change these files. Modules you add to Blish HUD keep their own licenses.

## Trademarks

GW2 on Mac is an unofficial fan project. ArenaNet and NCSOFT don't make, endorse or support it.
Guild Wars 2 is a trademark of NCSOFT Corporation. Steam is a trademark of Valve Corporation. Mac
is a trademark of Apple Inc.
