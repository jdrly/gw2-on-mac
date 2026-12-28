# Third-party notices

My own code for GW2 on Mac is under the [zlib license](LICENSE), copyright (c) 2026 Jan Drlý.
That covers the app in `src/native`, `gw2om.sh`, `collect-logs.sh`, `session-report.sh`,
`procpaths`, `sessionlock`, `gw2-shader-extract`, `gw2-steam-probe`, the build, test and release scripts, and the
interface addon `version.dll` from [`addon/ui-scale`](addon/ui-scale).

The app bundles a few components and downloads the Wine engine at install time. On this line it
bundles Mullion built for the engine and, in builds that have them, two files of Wine, my
`ntdll.so` and my Mac driver's `winemac.so`, my Steam adapter `gw2steamclient`, my build of Wine's `dwrite.dll`,
my build of FEX's x86_64 half and
my build of KosmicKrisp, the engine's Vulkan driver, all built for the engine. ReShade and its
effects, and Microsoft's shader compiler when the game has none, are
downloaded only when you turn ReShade on (below). The app never bundles
Guild Wars 2, its installer, its launcher, its files or Steam, and never downloads them from
anywhere but their publishers. Steam's installer comes from Valve's CDN. The game comes from Steam,
or from ArenaNet's own installer, which you download from ArenaNet's site.

## Bundled in the app

| Component | Where in the app | License | License text in the app |
|---|---|---|---|
| **Mullion**, the Direct3D 11 driver, [jdrly/mullion](https://github.com/jdrly/mullion), my fork of [3Shain/dxmt](https://github.com/3Shain/dxmt), built for Mach9 0.8.1's engine (`aarch64-windows`, `i386-windows`, `aarch64-unix/winemetal.so`); `VERSION` names the commit, whose source is the complete corresponding source. `NOTICES` has the licences of the code it includes. `gw2om.sh` puts it into the engine's `lib/wine/dxgi/dxmt`, the engine's own tree kept next to it | `Contents/Resources/components/mullion` | LGPL-2.1-or-later, with the licences in `NOTICES` | `Resources/Licenses/mullion/LICENSE`, `NOTICES`, `VERSION` |
| **Wine's `ntdll.so`**, my build from my fork [jdrly/wine](https://github.com/jdrly/wine) of [athei/wine](https://github.com/athei/wine), the Wine Mach9 0.8.1's engine is built from, for that engine; only in builds that have it. `VERSION` names the commit, whose source is the complete corresponding source. `gw2om.sh` puts it into the engine's `lib/wine/aarch64-unix`, the engine's own kept next to it | `Contents/Resources/components/ntdll` | LGPL-2.1-or-later | `Resources/Licenses/wine/COPYING.LIB`, `LICENSE`, `VERSION` |
| **Wine's Mac driver, `winemac.so`**, my build from the same fork for the same engine; only in builds that have it. `VERSION` names the commit, whose source is the complete corresponding source. `gw2om.sh` puts it into the engine's `lib/wine/aarch64-unix`, the original kept next to it | `Contents/Resources/components/macdrv` | LGPL-2.1-or-later | `Resources/Licenses/macdrv/COPYING.LIB`, `LICENSE`, `VERSION` |
| **`gw2steamclient`**, my Steam adapter for Wine, `gw2steamclient.dll` (ARM64X PE) and `gw2steamclient.so`, built from the same fork for the same engine; only in builds that have it. It contains no file or header of Valve's. `VERSION` names the commit, whose source is the complete corresponding source. The app doesn't use it yet | `Contents/Resources/components/gw2steamclient` | LGPL-2.1-or-later | `Resources/Licenses/gw2steamclient/COPYING.LIB`, `LICENSE`, `VERSION` |
| **Wine's DirectWrite, `dwrite.dll`** (ARM64X PE), my build from the same fork for the same engine; only in builds that have it. `VERSION` names the commit, whose source is the complete corresponding source. `gw2om.sh` puts it into the engine's `lib/wine/aarch64-windows`, the engine's own kept next to it | `Contents/Resources/components/dwrite` | LGPL-2.1-or-later | `Resources/Licenses/dwrite/COPYING.LIB`, `LICENSE`, `VERSION` |
| **FEX**, my build from my fork [jdrly/FEX](https://github.com/jdrly/FEX) of [athei/FEX](https://github.com/athei/FEX), the FEX Mach9 0.8.1's engine is built from, for that engine: its x86_64 half, `libarm64ecfex.dll` and `libarm64ecfex.so`; only in builds that have it. `VERSION` names the commit, whose source is the complete corresponding source. `gw2om.sh` puts it into the engine's `lib/wine` after `set fex mine` from Terminal, the engine's own kept next to it. It includes or links statically the code listed below this table | `Contents/Resources/components/fex` | MIT, with the licences below | `Resources/Licenses/fex/LICENSE`, `NOTICES`, `VERSION` |
| **KosmicKrisp**, Mesa's Vulkan driver on Metal, my build from my fork [jdrly/mesa](https://github.com/jdrly/mesa) of [athei/mesa](https://github.com/athei/mesa), the Mesa Mach9 0.8.1's engine is built from, for that engine: `libvulkan_kosmickrisp.dylib`; only in builds that have it. `VERSION` names the commit, whose source is the complete corresponding source. `gw2om.sh` puts it into the engine's `lib/external`, the engine's own kept next to it | `Contents/Resources/components/kosmickrisp` | MIT, and the other licences Mesa's `LICENSE.rst` lists | `Resources/Licenses/kosmickrisp/LICENSE.rst`, `VERSION` |
| **Sparkle** 2.10.0, <https://sparkle-project.org> (app updates, off in builds without a feed; with bsdiff, sais, and other notices) | `Contents/Frameworks/Sparkle.framework` | MIT | `Resources/Licenses/sparkle/LICENSE` |
| **Inter** variable, [Google Fonts](https://github.com/google/fonts/tree/main/ofl/inter), unmodified | `Contents/Resources/Fonts/Inter.ttf` | SIL Open Font License 1.1 | `Resources/Licenses/fonts/Inter-OFL.txt` |
| **Lucide**, **Tabler** and **Phosphor** template icons from my Kite design | `Contents/Resources/Art` | ISC and MIT | `Resources/Licenses/icons/` |
| **Barlow Condensed** (Bold), copyright 2017 The Barlow Project Authors, <https://github.com/jpt/barlow>, from the launcher kit below (sha256 `e476562e…0eeb5b65`), unmodified | `Contents/Resources/Fonts/BarlowCondensed-Bold.ttf` | SIL Open Font License 1.1 | `Resources/Licenses/fonts/BarlowCondensed-OFL.txt` |
| **The launcher kit** 1.0.0, my own SwiftUI sources from [jdrly/onmac-io `kit-v1.0.0`](https://github.com/jdrly/onmac-io/releases/tag/kit-v1.0.0), copyright 2026 Jan Drlý | in the app's binary | MIT | `Resources/Licenses/onmac-kit/LICENSE` |

FEX's files include or link statically, each under its own licence, whose text is in
`Resources/Licenses/fex/NOTICES` as it is in FEX's tree at the commit `VERSION` names: SoftFloat
3e (BSD-3-Clause), cephes (BSD), fmt (MIT), range-v3 (Boost Software License 1.0, with parts under
libc++'s, Stepanov and McJones' and the SGI STL's licences), rpmalloc (a permission notice with no
conditions), tiny-json (MIT), unordered_dense (MIT) and xxHash (BSD-2-Clause).

I use the background, Guild Wars 2 logo and four Dock images from my
[Kite design](src/art/ART.md). Guild Wars 2 is a trademark of NCSOFT Corporation.
The bundle icon uses [Cinzel](https://github.com/NDISCOVER/Cinzel) (SIL Open Font
License 1.1, [`src/fonts`](src/fonts)), a font the app doesn't include.

Mullion's, `ntdll.so`'s, `winemac.so`'s, `gw2steamclient`'s, `dwrite.dll`'s, FEX's, KosmicKrisp's and the addon's binaries aren't in this repository.
`scripts/stage-components.sh` copies them from my development workspace's `work/` folder into the
ignored `prebuilt/`, or takes them from the downloads that `prebuilt.lock` pins. The workspace is
`GW2_ON_MAC_WORKSPACE`, by default `../gw2-on-mac`. Mullion is its CI build for this
engine, the release asset `mullion-gw2-<commit>.tar.xz` of jdrly/mullion's `gw2-builds`, and its
source is the commit its `VERSION` names. `ntdll.so` is my Wine fork's CI build,
the release asset `ntdll-arm64-<commit>.tar.xz` of jdrly/wine's `arm64-builds`, and its source is
the commit its `VERSION` names. `winemac.so` is the same, from the asset
`macdrv-arm64-<commit>.tar.xz`, `gw2steamclient` from
`gw2steamclient-arm64-<commit>.tar.xz`, and `dwrite.dll` from `dwrite-arm64-<commit>.tar.xz`. FEX is my FEX fork's CI build, the release asset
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
unchanged as `ntdll.so.engine` and `winemac.so.engine` and puts mine in their place;
settings switch back to these two. After `set fex mine` it does the same with FEX's
`lib/wine/aarch64-windows/xtajit64.dll`, `libarm64ecfex.dll` and
`lib/wine/aarch64-unix/libarm64ecfex.so`. In a build that carries my KosmicKrisp it moves the
engine's `lib/external/libvulkan_kosmickrisp.dylib` aside unchanged as
`libvulkan_kosmickrisp.dylib.engine` and puts mine in its place, with no setting. In a build that carries my `dwrite.dll` it does the same with
`lib/wine/aarch64-windows/dwrite.dll`. It changes
nothing else in the engine, and the loader's own bundle files (`MacOS/wine`,
`Frameworks/winerealloc.dylib`, `Info.plist`) stay untouched.

## ReShade, downloaded only when you turn it on

The app doesn't contain or redistribute these either. The *ReShade* switch in Settings › Addons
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

## Trademarks

GW2 on Mac is an unofficial fan project. ArenaNet and NCSOFT don't make, endorse or support it.
Guild Wars 2 is a trademark of NCSOFT Corporation. Steam is a trademark of Valve Corporation. Mac
is a trademark of Apple Inc.
