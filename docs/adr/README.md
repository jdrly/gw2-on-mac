# Decisions

One file per design decision, numbered in one series for the whole repository. `main` (0.1.x)
holds the ones that bind it. The arm64 line's ADRs, the other numbers up to 0047, live on the
`arm64` branch. The numbers follow the order I wrote them down, not the dates I decided.

| ADR | One line |
|---|---|
| [0001](0001-the-x86-64-engine-is-hosted-in-jdrly-wine-engine.md) | athei's `cx-*` releases vanished, so the 0.1.x engine and its source are hosted in jdrly/wine-engine, byte for byte the same file. |
| [0002](0002-an-approved-release-ships-without-coming-back-to-me.md) | After a fix I approved merges, the dispatcher builds, signs, notarizes and publishes the release. |
| [0011](0011-the-project-rules-that-bind-the-app.md) | The project-wide rules in a sentence each, pointing to the workspace ADRs. Binds both lines. |
| [0014](0014-cooler-job-workers-are-off-by-default-on-0.1.x.md) | *Cooler job workers* defaults to off from 0.1.5, and an untouched 3 from an older install reads as off. |
| [0048](0048-0.1.x-updates-0.2.4-on-macos-26-and-0.3.0-takes-macos-27.md) | 0.1.x is for macOS 26 and 0.3.0 for macOS 27: from 0.1.5 on, 0.1.Z has the bundle version 0.2.Z, and its feed item stops at macOS 26. |
| [0049](0049-reverse-move-from-0.2.4-to-0.1.5.md) | 0.1.5 takes over a 0.2.4 install: the game moves back by one journaled rename, and 0.2's hollow engine and bottle go once it is checked. |
| [0053](0053-0.1.5-blish-hud-overlay-addon.md) | 0.1.5 has Blish HUD as an addon in `C:\Blish HUD` of the bottle with Wine Mono 10.4.1, excludes *Native fullscreen*, and never collects its `settings.json`. |
