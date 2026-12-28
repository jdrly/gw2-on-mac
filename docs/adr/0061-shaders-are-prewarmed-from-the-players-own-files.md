# Shaders are prewarmed from the player's own files

Decided 2026-12-28. Status: accepted. `arm64` only. Issue #721. Amends ADR 0054.

The first time Guild Wars 2 draws something new, Mullion converts its shaders and Metal compiles the
pipeline, and the frame waits for both. In my cold trace at most 59% of the excess hitch time overlaps
pipeline builds, and 25% in the session after it. That work could be done before Play, but it needs the
shaders, and those are ArenaNet's.

`Gw2-64.exe` alone isn't enough: it has 120 of the 2,235 shaders one of my sessions compiled. With the
materials in `Gw2.dat` it is 2,233. The other two aren't in the game's files at all and look like
arcdps's window.

## Decision

- **The shaders come from the player's own `Gw2-64.exe` and `Gw2.dat`, on the player's Mac.** I decided
  for this over compiling only what earlier sessions drew, which does nothing for a first session.
- **I never redistribute anything of the game's.** No shader, no converted or compiled one, no cache and
  no file of the game goes into this repository, a release, a test or a log.
- **`helpers/gw2-shader-extract` reads those two files and changes nothing.** It gets SHA-1s on stdin
  and writes the containers that match to stdout. No shader touches the disk. Its optional index holds
  SHA-1s and entry numbers. It checks every offset and length, and hands out a container only if its
  bytes have a SHA-1 that was asked for, so a container that is whole counts even where the entry
  around it stops decoding.
- **The list of what to compile is metadata alone**: hashes, formats, layouts and states as numbers,
  recorded by Mullion, with its own SHA-256 pinned by the app. It has no bytecode and no names. What the
  player never draws stays in memory and isn't saved as if it had been played.
- **The game's rule sets `MULLION_USE_DEFAULT_METAL_CACHE=1`**, a variable Mullion already has. Mullion
  asks Metal for a cache folder per program, which works only before the process makes its first device.
  In the game my Mac driver is first, so the game uses the folder of its loader's bundle anyway. A
  prewarm without a window would get the other folder, and warm a cache the game never reads. With the
  variable both use the bundle's. `CefHost.exe` gets it unset and keeps what it had.
- **The prewarm runs under the same loader as the game**, with the same bundle id, that variable and the
  game's shader cache path.
- **Nothing of it starts before a test of two processes passes**: after a prewarm, a second process with
  the same bundle id reports the same Metal cache folder, converts no shader, and builds at least 99% of
  the prewarmed pipelines in under 2 ms each. If it fails, Mullion gets a pipeline archive of its own first.
- **The launcher shows it as the other games' launchers do**: a step with a count, a *Skip* that always
  goes on to the game and keeps what is done, and a stamp that makes the next check take under 50 ms. The
  stamp has the macOS build, the GPU, Mullion's version, the loader's bundle id, the list's SHA-256, and
  the size and time of both game files. An error of the prewarm never stops Play.
- **The list is the app's seed, if it pins one, with the recipes Mullion recorded on this Mac.** The stamp
  says only whether there are recipes. Mullion writes to that database in every session, so its size or
  time would make every Play prepare again what the session has just compiled (#724).
- **The helper has a Wine prefix of its own**, with no sound and no Steam. While it runs, its processes
  are a kind of their own (`prewarm`), so *Skip* and the cleanup never reach a session's, and nothing
  that needs the game closed runs beside it.

## Consequences

- Play starts it only when Mullion's build carries `mullion-prewarm.exe`. The pinned one doesn't, so until
  a pin that has passed the test above brings it, a session starts as it did (#724).
- An older version of this app doesn't know that file in the engine, so going back to one asks for Repair.
- Metal's cache for the game doesn't move, so nobody compiles anything again because of the variable.
- The reader knows the format of `Gw2.dat`. If ArenaNet changes it, the extractor finds fewer shaders or
  refuses the file, and the game compiles the rest as it does today.
- *Reset shader caches* empties Mullion's cache and not the bundle's Metal cache, as before.
- I promise fewer shader hitches in a first session, never none: loading the world has hitches of its own.

## Alternatives I rejected

- **Shipping compiled shaders or a filled cache.** They are ArenaNet's work in another form, and they fit
  one GPU, one macOS and one Mullion.
- **`Gw2-64.exe` alone.** It has 5% of the shaders.
- **Shipping the numbers of the entries to read.** They would save a second once, need care at every
  patch, and publish more of the archive's layout than the reader needs.
- **Compiling every shader in the files.** There are 69,412, and a session draws about 2,200.

## Evidence

- On my M5 Max, against the shaders Mullion's cache has from a session of 2026-12-27: 2,233 of 2,235
  found, 120 of them in `Gw2-64.exe`. The whole archive took 1.06 s with the files warm in macOS's cache, and
  0.07 s with the index. The index is 1.6 MB for 68,514 shaders.
- In that session's logs the game said its own Metal cache folder "is not used", and that folder was
  empty. Other programs had filled theirs.
