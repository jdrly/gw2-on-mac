// Headless renders of the app's windows, for reviews and the comparison with the approved
// design (its exports, when given). Compiled with the app's sources (-D GW2_RENDER, which drops the
// app's own entry point) by scripts/ui-render.sh. No window is ever shown: each view is hosted
// in an NSHostingView inside a borderless window that is never ordered on screen, and drawn with
// cacheDisplay at 2x into a PNG, up to eight windows at once. The app never activates (activation
// policy .prohibited). The installer state is made up here; nothing runs gw2om.sh
// (checkStage runs a script of its own in its place), and GW2OM_RENDER=1 keeps Settings from
// reloading.
//
//   ui-render <out dir> [<design exports dir>]   PNGs of every state, light and dark; with the
//                                                exports, compare-*.png: the design | the render

import AppKit
import SwiftUI

@main
struct UIRender {
  static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let args = Array(CommandLine.arguments.dropFirst())
    guard let out = args.first else {
      print("usage: ui-render <out dir> [<design exports dir>]")
      exit(2)
    }
    MainActor.assumeIsolated {
      guard Kit.registerFonts() else {
        print("FAIL \(Kit.displayFont) is not in \(Kit.resources.path)/Fonts")
        exit(1)
      }
      Task { @MainActor in
        await renderAll(URL(fileURLWithPath: out), exports: args.count > 1 ? URL(fileURLWithPath: args[1]) : nil)
        await renderLauncher(URL(fileURLWithPath: out))
        await checkStage()
        await checkSettings()
        await renderStage(URL(fileURLWithPath: out))
        await renderSettings(URL(fileURLWithPath: out))
        exit(0)
      }
    }
    app.run()
  }
}

// MARK: - Drawing

@MainActor
func render<V: View>(_ view: V, size: CGSize, dark: Bool, chrome: Bool = true) async -> NSBitmapImageRep {
  let host = NSHostingView(rootView: view.environment(\.controlActiveState, .key))
  let win = NSWindow(contentRect: CGRect(origin: CGPoint(x: -20000, y: -20000), size: size), styleMask: [.borderless],
                     backing: .buffered, defer: true)
  win.isReleasedWhenClosed = false
  win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
  win.contentView = host
  host.frame = CGRect(origin: .zero, size: size)
  // let SwiftUI lay out, load the art and settle its animations
  for _ in 0..<12 {
    host.layoutSubtreeIfNeeded()
    try? await Task.sleep(for: .milliseconds(100))
  }
  let scale: CGFloat = 2
  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  rep.size = size
  host.cacheDisplay(in: host.bounds, to: rep)
  win.close()
  return chrome ? windowChrome(rep, size: size, dark: dark) : rep
}

// Draws up to `limit` views at once, each in a window of its own with render's whole settle, and
// writes each to its file. Only the waiting overlaps: the layout and the drawing stay on the main
// actor, one window at a time. What a view reads from outside its own window (SettingsView's pane is
// in UserDefaults) may only change after finish().
@MainActor
final class RenderQueue {
  private let limit = 8
  private var tasks: [Task<Void, Never>] = []

  // Returns once the view has its place, which may be before its picture is written. With a design's
  // export, compare-<name> goes next to the picture.
  func draw<V: View>(_ view: V, size: CGSize, dark: Bool, chrome: Bool = true, to url: URL, design: URL? = nil) async {
    if tasks.count >= limit {
      let oldest = tasks.removeFirst()
      await oldest.value
    }
    tasks.append(Task { @MainActor in
      let rep = await render(view, size: size, dark: dark, chrome: chrome)
      write(rep, url)
      if let design {
        compare(design: design, render: rep,
                to: url.deletingLastPathComponent().appendingPathComponent("compare-" + url.lastPathComponent))
      }
    })
  }

  // Waits until every picture is written
  func finish() async {
    for task in tasks { await task.value }
    tasks.removeAll()
  }
}

// The window's frame as the design draws it: rounded corners (12), a hairline and the traffic
// lights (the real window gets the system's own)
@MainActor
func windowChrome(_ content: NSBitmapImageRep, size: CGSize, dark: Bool) -> NSBitmapImageRep {
  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: content.pixelsWide, pixelsHigh: content.pixelsHigh,
                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  rep.size = size
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  let shape = NSBezierPath(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12)
  NSGraphicsContext.saveGraphicsState()
  shape.addClip()
  content.draw(in: CGRect(origin: .zero, size: size))
  NSGraphicsContext.restoreGraphicsState()
  NSColor(white: 0, alpha: 0x26 / 255).setStroke()
  shape.lineWidth = 1
  shape.stroke()
  for (i, hex) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
    let dot = NSBezierPath(ovalIn: CGRect(x: 16 + CGFloat(i) * 20, y: size.height - 16 - 12, width: 12, height: 12))
    NSColor(hex: UInt32(hex)).setFill()
    dot.fill()
    NSColor(white: 0, alpha: 0x1F / 255).setStroke()
    dot.lineWidth = 0.5
    dot.stroke()
  }
  NSGraphicsContext.restoreGraphicsState()
  return rep
}

func write(_ rep: NSBitmapImageRep, _ url: URL) {
  try! rep.representation(using: .png, properties: [:])!.write(to: url)
  print("wrote \(url.path) (\(rep.pixelsWide)x\(rep.pixelsHigh))")
}

// The design's export and the render side by side, the same height, with labels
func compare(design: URL, render: NSBitmapImageRep, to url: URL) {
  guard let d = NSBitmapImageRep(data: (try? Data(contentsOf: design)) ?? Data()) else { return }
  let h = max(d.pixelsHigh, render.pixelsHigh), gap = 40, label = 60
  let w = d.pixelsWide + gap + render.pixelsWide
  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h + label, bitsPerSample: 8,
                             samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                             bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  NSColor(white: 0.5, alpha: 1).setFill()
  CGRect(x: 0, y: 0, width: w, height: h + label).fill()
  d.draw(in: CGRect(x: 0, y: h - d.pixelsHigh, width: d.pixelsWide, height: d.pixelsHigh))
  render.draw(in: CGRect(x: d.pixelsWide + gap, y: h - render.pixelsHigh, width: render.pixelsWide, height: render.pixelsHigh))
  let font: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 30, weight: .semibold), .foregroundColor: NSColor.white]
  ("Design: \(design.lastPathComponent)" as NSString).draw(at: CGPoint(x: 10, y: h + 12), withAttributes: font)
  ("Render" as NSString).draw(at: CGPoint(x: d.pixelsWide + gap + 10, y: h + 12), withAttributes: font)
  NSGraphicsContext.restoreGraphicsState()
  write(rep, url)
}

// MARK: - States

@MainActor
func installer(_ state: String) -> Installer {
  let i = Installer()
  var st: [String: String] = [
    "version": "0.2.0-dev.2", "engine": "mach9-v0.8.1", "engine_title": "Mach9 0.8.1 · Wine 12.0-rc2",
    "mullion_tree": "mullion", "mullion_version": "v0.5-alpha.3-1129-gb0b401d4", "mullion_release": "0.5-alpha.3",
    "mullion_commit": "b0b401d402806d0bfe2e417d633e1e2a40078220",
    "wine": "mine", "wine_ready": "yes", "wine_file": "mine", "wine_commit": "d831f808236c", "wine_release": "12.0-rc2",
    "wine_build": "d831f808236c",
    "macdrv": "mine", "macdrv_ready": "yes", "macdrv_file": "mine", "macdrv_commit": "d831f808236c", "macdrv_release": "12.0-rc2",
    "macdrv_build": "d831f808236c",
    "fex": "engine", "fex_ready": "yes", "fex_file": "engine", "fex_commit": "a51beb137fe", "fex_build": "bff3f7c3686b",
    "macos": "27.2", "macos_min": "27.0", "macos_ok": "yes",
    "arch": "arm64", "installed": "yes", "installed_version": "0.2.0-dev.2", "engine_installed": "yes", "graphics": "yes",
    "gamemode": "engine", "route": "steam", "steam": "yes", "game": "yes", "stage": "finished",
    "disk_free": "412000000000", "disk_needed": "75000000000", "busy": "none", "uiscale": "off",
  ]
  i.route = .steam
  switch state {
  case "choose":
    // as the design: the engine and the bottle are there (an earlier run), the game is not, the
    // disk is short
    st["game"] = "no"; st["stage"] = "none"; st["steam"] = "no"; st["route"] = ""
    st["disk_free"] = "62000000000"
  case "ready-engine":
    // the engine's own ntdll.so and winemac.so, as Settings can ask for them
    st = st.merging(["wine": "engine", "wine_file": "engine",
                     "wine_commit": "ba2c1c0c41e", "wine_release": "", "macdrv": "engine", "macdrv_file": "engine",
                     "macdrv_commit": "ba2c1c0c41e", "macdrv_release": ""]) { $1 }
  case "ready-mixed":
    // my ntdll.so next to the engine's own winemac.so
    st = st.merging(["macdrv": "engine", "macdrv_file": "engine", "macdrv_commit": "ba2c1c0c41e",
                     "macdrv_release": ""]) { $1 }
  case "ready-other":
    // another ntdll.so (an earlier build of mine) that the next Play replaces, next to my winemac.so
    st = st.merging(["wine_ready": "switch", "wine_file": "other", "wine_commit": "", "wine_release": ""]) { $1 }
  case "ready-fex":
    // my FEX in the engine (set fex mine from Terminal), next to my ntdll.so and winemac.so
    st = st.merging(["fex": "mine", "fex_file": "mine", "fex_commit": "bff3f7c3686b"]) { $1 }
  case "ready-repair":
    // an earlier version's install whose engine graphics aren't the engine's own: Repair
    st["graphics"] = "other"; st["installed_version"] = "0.2.0-dev.0"
  case "fresh-old-macos":
    // a Mac below the engine's macOS (26.0-26.4 -> 0.1.4): the macOS check is red and Install says why
    st = st.merging(["installed": "no", "engine_installed": "no", "graphics": "no", "game": "no",
                     "stage": "none", "steam": "no", "route": "", "installed_version": "",
                     "macos": "26.3", "macos_ok": "no",
                     "fallback_version": "0.1.4",
                     "fallback_dmg": "https://github.com/jdrly/gw2-on-mac/releases/download/v0.1.4/GW2-on-Mac-0.1.4.dmg"]) { $1 }
  case "fresh-old-macos-26-5":
    // a Mac on 26.5 when MACOS_MIN=27.0 (0.3.0): gated to 0.2.4, distinct from 0.1.4 Rollback
    st = st.merging(["installed": "no", "engine_installed": "no", "graphics": "no", "game": "no",
                     "stage": "none", "steam": "no", "route": "", "installed_version": "",
                     "macos": "26.5", "macos_min": "27.0", "macos_ok": "no",
                     "fallback_version": "0.2.4",
                     "fallback_dmg": "https://github.com/jdrly/gw2-on-mac/releases/download/v0.2.4/GW2-on-Mac-0.2.4.dmg",
                     "rollback_version": "0.1.4",
                     "rollback_dmg": "https://github.com/jdrly/gw2-on-mac/releases/download/v0.1.4/GW2-on-Mac-0.1.4.dmg"]) { $1 }
  case "fresh":
    st = st.merging(["installed": "no", "engine_installed": "no", "graphics": "no", "game": "no",
                     "stage": "none", "steam": "no", "route": "", "installed_version": ""]) { $1 }
  case "arenanet":
    st = st.merging(["installed": "no", "engine_installed": "no", "graphics": "no", "game": "no",
                     "stage": "none", "steam": "no", "route": ""]) { $1 }
    i.route = .arenanet
    i.setupFile = URL(fileURLWithPath: "/Users/you/Downloads/Gw2Setup-64.exe")
    i.setupCheck = .ok("Gw2Setup-64.exe · signed by ArenaNet, LLC")
  case "installing":
    st["game"] = "no"; st["stage"] = "none"; st["route"] = ""
    i.operation = .install
    i.phase = .working(.install)
    i.stepIndex = 2
    i.progress = .init(label: "SteamSetup.exe", done: 2_100_000, total: 3_400_000)
  case "waiting", "waiting-no-steam", "waiting-no-steam-install":
    st["game"] = "no"; st["stage"] = "waiting_game"
    // (no Steam running: the panel offers Play, which starts it)
    // (the moved install's waiting panel, and an install's)
    if state == "waiting-no-steam" { st["origin"] = "move" } else if state == "waiting" { st["busy"] = "steam" }
    i.operation = .install
    i.phase = .waitingForGame
    i.stepIndex = 3
    i.progress = .init(label: "Guild Wars 2", done: 21_400_000_000, total: 58_900_000_000)
  case "failed":
    st["game"] = "no"; st["stage"] = "none"; st["route"] = ""; st["installed"] = "no"; st["engine_installed"] = "no"
    st["graphics"] = "no"
    i.phase = .failed(.install, "The download of the Wine engine failed (curl status 6). Check your internet connection and try again.")
  case "existing", "existing-copy", "existing-none", "importing":
    // Game files I already have: what a scan of other Wine apps found
    st = st.merging(["installed": "no", "engine_installed": "no", "graphics": "no", "game": "no",
                     "stage": "none", "steam": "no", "route": "", "installed_version": ""]) { $1 }
    i.route = .existing
    i.scanned = true
    let home = "/Users/you"
    i.gameFolders = state == "existing-none" ? [] : [
      .init(source: "CrossOver · Steam", route: .steam, bytes: 71_400_000_000, sameDisk: true, hasSettings: true,
            path: home + "/Library/Application Support/CrossOver/Bottles/Steam/drive_c/Program Files (x86)/Steam/steamapps/common/Guild Wars 2"),
      .init(source: "Whisky · Guild Wars 2", route: .arenanet, bytes: 69_800_000_000, sameDisk: true, hasSettings: true,
            path: home + "/Library/Containers/com.isaacmarovitz.Whisky/Bottles/5F0C2A9E/drive_c/Program Files/Guild Wars 2"),
      .init(source: "Folder · Games", route: .arenanet, bytes: 70_100_000_000, sameDisk: false, hasSettings: false,
            path: "/Volumes/Games/Guild Wars 2"),
    ]
    i.chosenGame = state == "existing-copy" ? i.gameFolders.last : i.gameFolders.first
    if state == "importing" {
      i.operation = .install
      i.phase = .working(.install)
      i.stepIndex = 2
      i.chosenGame = i.gameFolders.last
      i.progress = .init(label: "Guild Wars 2", done: 31_200_000_000, total: 70_100_000_000)
    }
  case "imported":
    // Ready after an import (the summary under the panel)
    st["origin"] = "import"
    i.phase = .succeeded(.install, "Guild Wars 2 is ready: its files were cloned from CrossOver · Steam, "
                         + "with your game settings. Steam may check the files at the first Play. Press Play.")
  case "uninstalling":
    i.operation = .uninstall
    i.phase = .working(.uninstall)
    i.stepIndex = 1
  case "move-waiting", "moving", "move-failed":
    // the first start after the update from 0.1: the move waits for 0.1's Steam, runs (Steam's
    // folder copied from another disk), or failed
    st = st.merging(["installed": "no", "engine_installed": "no", "graphics": "no", "game": "no", "stage": "none",
                     "steam": "no", "route": "", "installed_version": "", "old_install": "yes", "move": "yes",
                     "move_route": "steam", "move_busy": "none", "move_wait": ""]) { $1 }
    i.operation = .move
    if state == "move-waiting" {
      st["move_busy"] = "steam"
      st["move_wait"] = "Steam is running in GW2 on Mac 0.1. Quit Steam there (Steam > Exit), and the move starts."
      i.phase = .waitingForOld
    } else if state == "moving" {
      i.phase = .working(.move)
      i.stepIndex = 3
      i.progress = .init(label: "Steam and Guild Wars 2", done: 31_200_000_000, total: 72_400_000_000)
    } else {
      i.phase = .failed(.move, "The download of the Wine engine failed (curl status 6). Check your internet connection and try again.")
    }
  case "moved":
    // Ready after the move (the summary under the panel)
    st = st.merging(["origin": "move", "old_install": "no", "move": "no", "move_record": "moved", "move_game": "here"]) { $1 }
    i.phase = .succeeded(.move, "Your install moved from GW2 on Mac 0.1: Steam with Guild Wars 2 in its library (moved on this disk, no extra space), "
                         + "your game settings, your addons as they were (arcdps, ReShade with your presets) and your settings. "
                         + "Changed from GW2 on Mac 0.1: Faster locks is on, this version's default. Steam may ask you to sign in once. "
                         + "To play on GW2 on Mac 0.1 again, choose Rollback to 0.1.4 in Settings › Troubleshooting. Press Play.")
  case "rolled-back", "moving-in":
    // after Rollback: installed, the game back in 0.1's folder; then Move it in again running
    st = st.merging(["origin": "moved", "old_install": "yes", "move": "no", "move_record": "moved", "move_game": "01",
                     "game": "no", "steam": "no", "rollback_version": "0.1.4",
                     "rollback_dmg": "https://github.com/jdrly/gw2-on-mac/releases/download/v0.1.4/GW2-on-Mac-0.1.4.dmg"]) { $1 }
    if state == "moving-in" {
      i.operation = .moveIn
      i.phase = .working(.moveIn)
    }
  case "engine-waiting", "engine-updating", "engine-failed":
    st["engine_installed"] = "old"
    st["installed_version"] = "0.2.4"
    i.operation = .repair
    if state == "engine-waiting" {
      st["busy"] = "steam"
      i.updatingEngine = true
      i.phase = .waitingForEngine
    } else if state == "engine-updating" {
      i.updatingEngine = true
      i.phase = .working(.repair)
      i.stepIndex = 0
      i.progress = .init(label: "Wine engine", done: 48_200_000, total: 131_846_212)
    } else {
      i.phase = .failed(.repair, "The download of the Wine engine failed (curl status 6). The engine here, Mach9 0.4.0 · Wine 11.21, stays in place. Click Repair to try again.")
    }
  case let s where s.hasPrefix("session-"):
    // after Play: the start's stages, Playing, Steam closing after the game (Session.swift)
    st["busy"] = "steam"
    // (ArenaNet's status while its game runs: game=no, busy=game; Steam's while it updates or
    // verifies the game: game=no, busy=steam, session=live; the panel must still follow them)
    if s == "session-arenanet" { st["route"] = "arenanet"; st["game"] = "no"; st["busy"] = "game" }
    if s == "session-steam-update" { st["game"] = "no"; st["busy"] = "steam"; st["session"] = "live" }
    i.session = session(String(s.dropFirst(8)))
  default: break
  }
  i.status = st
  return i
}

// A session as gw2om.sh session-status would report it
@MainActor
func session(_ state: String) -> Installer.LaunchSession {
  var s = Installer.LaunchSession(fromPlay: true)
  var v = ["route": "steam", "steam": "bg", "game": "no", "closing": "no", "quit_steam": "yes", "elapsed": "42",
           "detail": "", "progress": "", "game_elapsed": ""]
  var stage: Installer.Stage? = .checkingFiles
  switch state {
  case "starting", "steam-update":
    // as the design: Steam signed in, then checks the game's files
    v["detail"] = "Steam verifies Guild Wars 2 · 64%"; v["progress"] = "64"
  case "updating":
    stage = .updatingSteam; v["detail"] = "Steam updates itself · 23%"; v["progress"] = "23"; v["elapsed"] = "12"
  case "signing-in":
    // before the first sign-in: Steam's window shows
    stage = .signingIn; v["steam"] = "window"; v["quit_steam"] = "no"; v["elapsed"] = "18"
  case "loading":
    stage = .loading; v["game"] = "yes"; v["elapsed"] = "71"
  case "arenanet":
    stage = .startingGame; v["route"] = "arenanet"; v["steam"] = "none"; v["quit_steam"] = "no"; v["game"] = "yes"
    v["elapsed"] = "6"
  case "playing":
    stage = .playing; v["game"] = "yes"; v["game_elapsed"] = "72"
  case "playing-nohint":
    stage = .playing; v["game"] = "yes"; v["game_elapsed"] = "3725"; v["quit_steam"] = "no"
  case "closing":
    stage = nil; v["closing"] = "yes"; s.gameSeen = true
  default: break
  }
  s.values = v
  s.stage = stage
  if state == "starting" || state == "steam-update" { s.seen = [.startingSteam, .signingIn, .checkingFiles] }
  if let stage { s.seen.insert(stage) }
  return s
}

@MainActor
func settings(_ extra: [String: String] = [:]) -> GameSettings {
  let s = GameSettings()
  s.preview(["installed": "yes", "running": "no", "retina": "on", "fpscap": "off", "metalfx": "off", "hud": "off",
             "fastlocks": "on", "ncpu": "8", "uiscale": "off", "uiscale_addon": "off",
             "uiscale_size": "1.75", "uiscale_sans": "on", "uiscale_cinema": "off", "launchopts": "",
             "route": "steam", "updates": "off", "debug": "off", "steambg": "on", "quitsteam": "on", "cpus": "12",
             "steam_login": "no", "rawmouse": "on", "mousespeed": "1", "wine": "mine", "jobwakes": "on",
             "eventpool": "on", "macdrv": "mine", "launcher": "off", "nativefs": "off",
             "blishhud": "off", "blishhud_state": "off", "blishhud_version": "1.3.2",
             "arcdps": "off", "arcdps_state": "off",
             "arcdps_foreign": "", "reshade": "off", "reshade_state": "off", "reshade_version": "6.8.0",
             "reshade_dll": "", "reshade_blocker": "", "reshade_folder": "", "addons_layout": "together"].merging(engineStates) { $1 }.merging(extra) { $1 })
  return s
}

// The states gw2om.sh settings prints on this line (setting_state; the sandbox suite pins them
// there): the greyed rows with their reasons
let engineStates: [String: String] = [
  "mousespeed_state": "off:My Mac driver in this app (jdrly/wine d831f808236) doesn't have this switch.",
]

// Blish HUD as gw2om.sh settings prints it: on, with the Native fullscreen it holds off, and the
// Interface pane's other states of it
let blishhudOn = [
  "blishhud": "on", "blishhud_state": "on",
  "nativefs_state": "off:Blish HUD can't show over the game in a Space of its own. Turn Blish HUD off first.",
]
@MainActor
let blishhudStates: [(String, [String: String], @MainActor (GameSettings) -> Void)] = [
  ("on", blishhudOn, { s in
    s.blishhud.result = "Blish HUD 1.3.2 is in the bottle. It starts with the game and closes after it. "
      + "Native fullscreen is off now: an overlay can't show over the game in a Space of its own."
  }),
  ("downloading", ["blishhud": "on"], { s in
    s.blishhud.working = true
    s.blishhud.progress = .init(label: "Wine Mono", done: 21_000_000, total: 83_348_992)
  }),
  ("foreign", ["blishhud_state": "foreign"], { _ in }),
  ("running", blishhudOn.merging(["running": "yes"]) { $1 }, { _ in }),
]

@MainActor
func renderAll(_ dir: URL, exports: URL?) async {
  try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  let size = MainView.designSize
  let mains: [(String, String, Bool, String?)] = [
    ("main-choose-light", "choose", false, "1-choose-install.png"),
    ("main-installing-light", "installing", false, "2-installing.png"),
    ("main-ready-light", "ready", false, "3-ready-to-play.png"),
    ("main-ready-dark", "ready", true, "5-ready-to-play-dark.png"),
    ("main-ready-repair-light", "ready-repair", false, nil),
    ("main-ready-engine-light", "ready-engine", false, nil),
    ("main-ready-mixed-light", "ready-mixed", false, nil),
    ("main-ready-other-light", "ready-other", false, nil),
    ("main-ready-fex-light", "ready-fex", false, nil),
    ("main-ready-fex-dark", "ready-fex", true, nil),
    ("main-fresh-old-macos-light", "fresh-old-macos", false, nil),
    ("main-fresh-old-macos-26-5-light", "fresh-old-macos-26-5", false, nil),
    ("main-choose-dark", "choose", true, nil),
    ("main-installing-dark", "installing", true, nil),
    ("main-fresh-light", "fresh", false, nil),
    ("main-arenanet-light", "arenanet", false, nil),
    ("main-waiting-dark", "waiting", true, nil),
    ("main-waiting-light", "waiting", false, nil),
    ("main-waiting-no-steam-light", "waiting-no-steam", false, nil),
    ("main-waiting-no-steam-install-light", "waiting-no-steam-install", false, nil),
    ("main-failed-light", "failed", false, nil),
    ("main-uninstalling-light", "uninstalling", false, nil),
    ("main-existing-light", "existing", false, nil),
    ("main-existing-dark", "existing", true, nil),
    ("main-existing-copy-light", "existing-copy", false, nil),
    ("main-existing-none-light", "existing-none", false, nil),
    ("main-arenanet-dark", "arenanet", true, nil),
    ("main-importing-light", "importing", false, nil),
    ("main-imported-light", "imported", false, nil),
    ("main-move-waiting-light", "move-waiting", false, nil),
    ("main-move-waiting-dark", "move-waiting", true, nil),
    ("main-moving-light", "moving", false, nil),
    ("main-moving-dark", "moving", true, nil),
    ("main-move-failed-light", "move-failed", false, nil),
    ("main-moved-light", "moved", false, nil),
    ("main-moved-dark", "moved", true, nil),
    ("main-rolled-back-light", "rolled-back", false, nil),
    ("main-rolled-back-dark", "rolled-back", true, nil),
    ("main-moving-in-light", "moving-in", false, nil),
    ("main-engine-waiting-light", "engine-waiting", false, nil),
    ("main-engine-waiting-dark", "engine-waiting", true, nil),
    ("main-engine-updating-light", "engine-updating", false, nil),
    ("main-engine-updating-dark", "engine-updating", true, nil),
    ("main-engine-failed-light", "engine-failed", false, nil),
    ("main-starting-light", "session-starting", false, "7-starting.png"),
    ("main-starting-dark", "session-starting", true, "7-starting-dark.png"),
    ("main-playing-light", "session-playing", false, "8-playing.png"),
    ("main-playing-dark", "session-playing", true, "8-playing-dark.png"),
    ("main-closing-light", "session-closing", false, nil),
    ("main-closing-dark", "session-closing", true, nil),
    ("main-starting-updating-light", "session-updating", false, nil),
    ("main-starting-signing-in-light", "session-signing-in", false, nil),
    ("main-starting-loading-dark", "session-loading", true, nil),
    ("main-starting-arenanet-light", "session-arenanet", false, nil),
    ("main-playing-nohint-light", "session-playing-nohint", false, nil),
    ("main-starting-steam-update-light", "session-steam-update", false, nil),
  ]
  // the panel each session state must show (a model check: a wrong one fails the run)
  let panels: [String: Installer.Panel] = ["session-starting": .starting, "session-updating": .starting,
    "session-signing-in": .starting, "session-loading": .starting, "session-arenanet": .starting,
    "session-playing": .playing, "session-playing-nohint": .playing, "session-closing": .ready,
    "session-steam-update": .starting,
    "move-waiting": .installing, "moving": .installing, "move-failed": .installing, "moved": .ready,
    "rolled-back": .rolledBack, "moving-in": .rolledBack,
    "engine-waiting": .installing, "engine-updating": .installing, "engine-failed": .ready]
  // what the window does about the move from 0.1 for a status (a model check): start it, wait for
  // 0.1, or nothing (installed, no move, a Mac below the engine's macOS, a move that failed or was
  // cancelled, whether 0.1 runs or not)
  do {
    let base = ["installed": "no", "move": "yes", "move_busy": "none", "macos_ok": "yes", "arch": "arm64"]
    let failed = Installer.Phase.failed(.move, "x")
    let cases: [([String: String], Installer.Phase, Installer.MoveNext)] = [
      ([:], .idle, .start), (["move_busy": "steam"], .idle, .wait), (["move_busy": "game"], .waitingForOld, .wait),
      ([:], .waitingForOld, .start), ([:], failed, .none), (["move_busy": "steam"], failed, .none),
      ([:], .succeeded(.move, "x"), .none),
      (["installed": "yes"], .idle, .none), (["move": "no"], .idle, .none), (["macos_ok": "no"], .idle, .none),
    ]
    for (extra, phase, want) in cases where Installer.moveNext(base.merging(extra) { $1 }, phase: phase) != want {
      print("FAIL the move's next step, \(extra) \(phase): \(Installer.moveNext(base.merging(extra) { $1 }, phase: phase)), not \(want)")
      exit(1)
    }
  }
  do {
    let base = ["installed": "yes", "engine_installed": "old", "busy": "none", "session": "none",
                "macos_ok": "yes", "arch": "arm64"]
    let failed = Installer.Phase.failed(.repair, "x")
    let cases: [([String: String], Installer.Phase, Bool, Bool, Installer.EngineUpdateNext)] = [
      ([:], .idle, false, false, .start),
      (["busy": "steam"], .idle, false, false, .wait),
      (["busy": "game"], .waitingForEngine, false, false, .wait),
      (["busy": "installer"], .idle, false, false, .wait),
      (["busy": "blishhud"], .idle, false, false, .wait),
      (["busy": "session"], .idle, false, false, .wait),
      (["session": "live"], .idle, false, false, .wait),
      (["busy": "leftovers"], .idle, false, false, .start),
      ([:], .waitingForEngine, false, false, .start),
      ([:], .idle, true, false, .none),
      ([:], failed, true, false, .none),
      (["busy": "steam"], failed, true, false, .none),
      ([:], .succeeded(.repair, "x"), true, false, .none),
      ([:], failed, true, true, .start),
      (["busy": "steam"], failed, true, true, .wait),
      ([:], .waitingForEngine, true, true, .start),
      ([:], .working(.repair), true, true, .none),
      (["engine_installed": "other"], .idle, false, false, .none),
      (["engine_installed": "other"], .idle, false, true, .none),
      (["engine_installed": "yes"], .idle, false, false, .none),
      (["stage": "waiting_game", "game": "no", "busy": "steam"], .idle, false, false, .none),
      (["stage": "waiting_game", "game": "no", "busy": "none"], .idle, false, false, .start),
      (["installed": "no"], .idle, false, false, .none),
      (["macos_ok": "no"], .idle, false, false, .none),
      (["arch": "x86_64"], .idle, false, false, .none),
    ]
    for (extra, phase, attempted, playPending, want) in cases {
      let got = Installer.engineUpdateNext(base.merging(extra) { $1 }, phase: phase,
                                           attempted: attempted, playPending: playPending)
      guard got == want else {
        print("FAIL engineUpdateNext, \(extra) \(phase) attempted=\(attempted) play=\(playPending): \(got), not \(want)")
        exit(1)
      }
    }
  }
  // below the engine's macOS (status macos_ok=no) the window is gated, and the popup's Download
  // opens the tier's fallback DMG from gw2om.sh's MACOS_FALLBACKS (26.0-26.4 -> LAST_01,
  // 26.5-26.x -> 0.2.4), distinct from Rollback's LAST_01; at macos_ok=yes and before the first
  // status, not gated (a model check)
  do {
    let sh = (try? String(contentsOf: Brand.resources.appendingPathComponent("gw2om.sh"), encoding: .utf8)) ?? ""
    let last = sh.split(separator: "\n").first { $0.hasPrefix("LAST_01=") }.map { String($0.dropFirst(8)) } ?? ""
    let rawFallbacks = sh.split(separator: "\n")
      .first { $0.hasPrefix("MACOS_FALLBACKS=\"") && $0.hasSuffix("\"") }
      .map { String($0.dropFirst("MACOS_FALLBACKS=\"".count).dropLast()) } ?? ""
    let resolvedFallbacks = rawFallbacks.replacingOccurrences(of: "$LAST_01", with: last)
    let tiers = resolvedFallbacks.split(separator: " ").compactMap { pair -> (String, String)? in
      let parts = pair.split(separator: ":", maxSplits: 1)
      guard parts.count == 2 else { return nil }
      return (String(parts[0]), String(parts[1]))
    }
    let dmgURL = { (v: String) in "https://github.com/jdrly/gw2-on-mac/releases/download/v\(v)/GW2-on-Mac-\(v).dmg" }
    let rollbackDMG = dmgURL(last)
    guard !last.isEmpty, tiers.count >= 2,
          tiers.contains(where: { $0.0 == "26.0" && $0.1 == last }),
          tiers.contains(where: { $0.0 == "26.5" && $0.1 == "0.2.4" }) else {
      print("FAIL MACOS_FALLBACKS in gw2om.sh: got '\(rawFallbacks)' (LAST_01='\(last)')")
      exit(1)
    }
    for (_, ver) in tiers {
      let fbDMG = dmgURL(ver)
      let i = Installer()
      i.status = ["macos_ok": "no", "fallback_version": ver, "fallback_dmg": fbDMG,
                  "rollback_version": last, "rollback_dmg": rollbackDMG]
      guard i.gated, i.fallbackVersion == ver, i.fallbackDMG?.absoluteString == fbDMG,
            i.rollbackVersion == last, i.rollbackDMG?.absoluteString == rollbackDMG else {
        print("FAIL the macOS gate for fallback \(ver): gated \(i.gated), fallback \(i.fallbackVersion) (\(i.fallbackDMG?.absoluteString ?? "nil")), rollback \(i.rollbackVersion)")
        exit(1)
      }
    }
    for ok in ["yes", nil] as [String?] {
      let i = Installer()
      i.status = ["fallback_version": "", "fallback_dmg": "",
                  "rollback_version": last, "rollback_dmg": rollbackDMG]
      if let ok { i.status["macos_ok"] = ok }
      guard !i.gated, i.fallbackVersion.isEmpty, i.fallbackDMG == nil,
            i.rollbackVersion == last, i.rollbackDMG?.absoluteString == rollbackDMG else {
        print("FAIL the macOS gate, macos_ok=\(ok ?? "nil"): gated \(i.gated), fallback \(i.fallbackVersion)")
        exit(1)
      }
    }
  }
  // the Engine check's texts for the files gw2om.sh status can report (a model check)
  do {
    let engine = "Mach9 0.8.1 · Wine 12.0-rc2"
    let other = ["wine_file": "other", "wine_commit": "", "wine_release": ""]
    let cases: [(String, [String: String], String)] = [
      ("ready", [:], "Wine 12.0-rc2 · d831f80"),
      ("ready-engine", [:], engine),
      ("ready-mixed", [:], "Mach9 0.8.1 · ntdll d831f80"),
      ("ready-mixed", other, "Mach9 0.8.1 · another ntdll"),
      ("ready-other", [:], "another ntdll · winemac d831f80"),
      ("ready-engine", ["macdrv_file": "mine", "macdrv_commit": "d831f808236c", "macdrv_release": "12.0-rc2"],
       "Mach9 0.8.1 · winemac d831f80"),
      ("ready", ["macdrv_commit": "1a2b3c4d5e6f"], "ntdll d831f80 · winemac 1a2b3c4"),
      ("ready", ["macdrv_file": "other", "macdrv_commit": ""], "ntdll d831f80 · another winemac"),
      ("ready", other.merging(["macdrv_file": "other", "macdrv_commit": ""]) { $1 },
       "another ntdll · another winemac"),
      ("ready", ["wine_release": ""], "Wine · d831f80"),
      ("ready-fex", [:], "Wine 12.0-rc2 · d831f80 · FEX bff3f7c"),
      ("ready-engine", ["fex_file": "mine", "fex_commit": "bff3f7c3686b"], "\(engine) · FEX bff3f7c"),
      ("ready-fex", ["fex_file": "mix", "fex_commit": ""], "Wine 12.0-rc2 · d831f80"),
      ("ready", ["macdrv_file": "mix", "macdrv_commit": ""], "ntdll d831f80 · winemac and win32u mixed"),
      ("ready-engine", ["macdrv_file": "mix", "macdrv_commit": ""], "Mach9 0.8.1 · winemac and win32u mixed"),
    ]
    for (state, extra, wantWine) in cases {
      let s = installer(state).status.merging(extra) { $1 }
      let wine = ThisMac.wine(s, engine: engine)
      guard wine == wantWine else {
        print("FAIL the Engine check's text, \(state) \(extra): \"\(wine)\", not \"\(wantWine)\"")
        exit(1)
      }
    }
  }
  // the Graphics check's text: the release and commit of the app's Mullion, the commit alone without one
  do {
    let ready = installer("ready").status
    let cases = [(ready, "Mullion 0.5-alpha.3 · b0b401d"),
                 (ready.merging(["mullion_release": ""]) { $1 }, "Mullion · b0b401d")]
    for (s, want) in cases where ThisMac.mullion(s) != want {
      print("FAIL the Graphics check's text: \"\(ThisMac.mullion(s))\", not \"\(want)\"")
      exit(1)
    }
  }
  for (state, want) in panels where installer(state).panel != want {
    print("FAIL \(state): the panel is \(installer(state).panel), not \(want)")
    exit(1)
  }
  // the session as the poller follows it: a restart's gap (the watcher's grace) keeps the session
  // and its polling, the game back shows Playing again, the watcher's end ends it
  do {
    let i = installer("ready")
    i.session = Installer.LaunchSession(fromPlay: false)
    let steps: [([String: String], Bool, Installer.Panel)] = [
      (["stage": "playing", "game": "yes", "watching": "yes"], true, .playing),
      (["stage": "none", "game": "no", "closing": "no", "watching": "yes"], true, .ready),
      (["stage": "loading", "game": "yes", "watching": "yes"], true, .starting),
      (["stage": "playing", "game": "yes", "watching": "yes"], true, .playing),
      (["stage": "none", "game": "no", "closing": "yes", "watching": "yes"], true, .ready),
      (["stage": "none", "game": "no", "closing": "no", "watching": "no"], false, .ready),
    ]
    for (n, (values, goesOn, panel)) in steps.enumerated() {
      let on = i.applySession(values)
      guard on == goesOn, (i.session != nil) == goesOn, i.panel == panel else {
        print("FAIL the session model, step \(n + 1): polling \(on), the panel \(i.panel), not \(goesOn) and \(panel)")
        exit(1)
      }
    }
  }
  // a second Play while the poller still follows the first (the watcher's grace): the poller is
  // replaced (its in-flight result dropped by generation) and the new one counts from the new Play
  do {
    let i = installer("ready")
    i.followSession(fromPlay: true)
    i.session?.started = Date(timeIntervalSince1970: 1_000)
    let old = Task<Void, Never> { try? await Task.sleep(for: .seconds(60)) }
    i.sessionTask = old
    let generation = i.sessionGeneration
    i.applySession(["stage": "none", "game": "no", "closing": "no", "watching": "yes"])
    i.followSession(fromPlay: true)
    let since = Int(i.session?.started.timeIntervalSince1970 ?? 0)
    guard old.isCancelled, i.sessionGeneration > generation, since > 1_000,
          i.sessionStatusArguments == ["session-status", "--since", String(since)], i.panel == .starting else {
      print("FAIL a second Play during the grace: the poller \(old.isCancelled ? "replaced" : "kept"), "
            + "\(i.sessionStatusArguments), the panel \(i.panel)")
      exit(1)
    }
  }
  // the window opened while Steam updates the game (status: finished, game=no, busy=steam,
  // session=live, no session followed yet): still ready, so it picks the session up; Steam on its
  // own (session=none) and a missing game outside a session are not
  do {
    let base = ["installed": "yes", "stage": "finished", "route": "steam", "game": "no", "busy": "steam"]
    for (extra, want) in [(["session": "live"], true), (["session": "none"], false), ([:], false)] {
      let i = Installer()
      i.status = base.merging(extra) { $1 }
      guard i.ready == want, i.gameInstalled == want else {
        print("FAIL Steam updating the game, \(extra): ready \(i.ready), not \(want)")
        exit(1)
      }
    }
  }
  // Check MainView across all states (and live transitions/resizes) and SettingsView across all
  // panes using the app's own makeAppWindow helper (#429, #310). Both window hosting (empty
  // sizingOptions and safeAreaRegions, exact design contentMinSize and content bounds) and
  // view ideal/minimum sizing (with safeAreaRegions = []) must match the design size.
  do {
    func text(_ s: CGSize) -> String { String(format: "%.1f×%.1f", s.width, s.height) }
    func same(_ a: CGSize, _ b: CGSize) -> Bool { abs(a.width - b.width) <= 0.5 && abs(a.height - b.height) <= 0.5 }
    @MainActor func probeSizes<V: View>(_ view: V, size: CGSize) async -> (CGSize, CGSize, CGSize) {
      let hosting = NSHostingController(rootView: view)
      hosting.sizingOptions = [.minSize, .preferredContentSize]
      hosting.safeAreaRegions = []
      let minimum = hosting.sizeThatFits(in: .zero)
      let win = NSWindow(contentViewController: hosting)
      win.isReleasedWhenClosed = false
      win.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
      win.titlebarAppearsTransparent = true
      win.titleVisibility = .hidden
      win.setContentSize(size)
      for _ in 0..<3 {
        win.layoutIfNeeded()
        try? await Task.sleep(for: .milliseconds(30))
      }
      let preferred = hosting.preferredContentSize, probedMin = win.contentMinSize
      win.close()
      return (minimum, preferred, probedMin)
    }
    var failed = false
    for state in Set(mains.map { $0.1 }).sorted() {
      let (minimum, preferred, probedMin) = await probeSizes(
        MainView(installer: installer(state), settings: settings()), size: size)
      let (hosting, win) = makeAppWindow(title: appName, size: size,
                                         rootView: MainView(installer: installer(state), settings: settings()))
      for _ in 0..<3 {
        win.layoutIfNeeded()
        try? await Task.sleep(for: .milliseconds(30))
      }
      let windowMin = win.contentMinSize, contentSize = hosting.frame.size
      let ok = hosting.sizingOptions.isEmpty && hosting.safeAreaRegions.isEmpty
        && same(minimum, size) && same(preferred, size) && same(probedMin, size)
        && same(windowMin, size) && same(contentSize, size)
      win.close()
      print("\(ok ? "ok" : "FAIL") main window sizes, \(state): minimum \(text(minimum)), preferred \(text(preferred)), "
            + "probed min \(text(probedMin)), window minimum \(text(windowMin)), content \(text(contentSize))")
      failed = failed || !ok
    }
    // Cycle states, status refreshes (changing disk_free), and window resizes in one makeAppWindow.
    // contentMinSize must stay pinned to designSize while content bounds follow resizes cleanly.
    do {
      let live = installer("choose")
      let (hosting, win) = makeAppWindow(title: appName, size: size,
                                         rootView: MainView(installer: live, settings: settings()))
      let transitions: [(String, CGSize, @MainActor () -> Void)] = [
        ("existing", size, {
          let src = installer("existing")
          live.status = src.status; live.route = src.route; live.gameFolders = src.gameFolders
          live.chosenGame = src.chosenGame; live.phase = src.phase; live.session = nil
        }),
        ("rolled-back", CGSize(width: 1120, height: 760), {
          let src = installer("rolled-back")
          live.status = src.status; live.phase = src.phase; live.session = nil
        }),
        ("ready", size, {
          let src = installer("ready")
          live.status = src.status; live.phase = src.phase; live.session = nil
        }),
        ("ready-refresh", size, {
          live.status["disk_free"] = "411999123456"
        }),
        ("session-playing", CGSize(width: 1040, height: 700), {
          let src = installer("session-playing")
          live.status = src.status; live.phase = src.phase; live.session = src.session
        }),
        ("ready-again", size, {
          let src = installer("ready")
          live.status = src.status; live.phase = src.phase; live.session = nil
        }),
      ]
      for (label, targetSize, mutate) in transitions {
        mutate()
        win.setContentSize(targetSize)
        for _ in 0..<5 {
          win.layoutIfNeeded()
          try? await Task.sleep(for: .milliseconds(30))
        }
        let windowMin = win.contentMinSize, contentSize = hosting.frame.size
        let ok = hosting.sizingOptions.isEmpty && hosting.safeAreaRegions.isEmpty
          && same(windowMin, size) && same(contentSize, targetSize)
        print("\(ok ? "ok" : "FAIL") main window live transition, \(label): content \(text(contentSize)), "
              + "window minimum \(text(windowMin))")
        failed = failed || !ok
      }
      win.close()
    }
    let settingsSize = SettingsView.designSize
    // (every pane, and the Interface pane with each state of Blish HUD)
    var panes: [(String, SettingsPane, GameSettings)] = SettingsPane.allCases.map { ($0.rawValue, $0, settings()) }
    for (name, values, adjust) in blishhudStates {
      let s = settings(values)
      adjust(s)
      panes.append(("interface, Blish HUD \(name)", .interface, s))
    }
    for (label, pane, shown) in panes {
      UserDefaults.standard.set(pane.rawValue, forKey: SettingsView.selectedPaneKey)
      let (minimum, preferred, probedMin) = await probeSizes(SettingsView(settings: shown), size: settingsSize)
      let (hosting, win) = makeAppWindow(title: "\(appName) Settings", size: settingsSize,
                                         rootView: SettingsView(settings: shown))
      for _ in 0..<3 {
        win.layoutIfNeeded()
        try? await Task.sleep(for: .milliseconds(30))
      }
      let windowMin = win.contentMinSize, contentSize = hosting.frame.size
      let ok = hosting.sizingOptions.isEmpty && hosting.safeAreaRegions.isEmpty
        && same(minimum, settingsSize) && same(preferred, settingsSize) && same(probedMin, settingsSize)
        && same(windowMin, settingsSize) && same(contentSize, settingsSize)
      win.close()
      print("\(ok ? "ok" : "FAIL") settings window sizes, \(label): minimum \(text(minimum)), preferred \(text(preferred)), "
            + "probed min \(text(probedMin)), window minimum \(text(windowMin)), content \(text(contentSize))")
      failed = failed || !ok
    }
    if failed {
      print("FAIL window sizes drifted from the design size (above)")
      exit(1)
    }
  }
  let queue = RenderQueue()
  for (name, state, dark, design) in mains {
    await queue.draw(MainView(installer: installer(state), settings: settings()), size: size, dark: dark,
                     to: dir.appendingPathComponent(name + ".png"),
                     design: design.flatMap { exports?.appendingPathComponent($0) })
  }
  // The checks' long texts, each in full, light and dark (#134): the Engine's from 38 characters
  // on, its Repair, and every check at its longest at once but Disk space, whose "needs" shows only
  // without the game (main-choose). The Engine text a render shows is checked first.
  do {
    let fex = ["fex": "mine", "fex_file": "mine", "fex_commit": "bff3f7c3686b"]
    let others = ["wine_file": "other", "wine_commit": "", "wine_release": "", "macdrv_file": "other",
                  "macdrv_commit": "", "macdrv_release": ""]
    let longest = fex.merging([
      "wine_ready": "switch", "wine_file": "other", "wine_commit": "", "wine_release": "",
      "macdrv_ready": "switch", "macdrv_file": "mix", "macdrv_commit": "", "macdrv_release": "",
      "graphics": "switch", "macos": "26.3", "macos_ok": "no", "route": "arenanet"]) { $1 }
    let long: [(String, String, [String: String], String)] = [
      ("engine-own-fex", "ready-engine", fex, "Mach9 0.8.1 · Wine 12.0-rc2 · FEX bff3f7c"),
      ("engine-switch", "ready", ["wine_ready": "switch"], "Wine 12.0-rc2 · d831f80 · at the next Play"),
      ("engine-ntdll-fex", "ready-mixed", fex, "Mach9 0.8.1 · ntdll d831f80 · FEX bff3f7c"),
      ("engine-winemac-fex", "ready-engine",
       fex.merging(["macdrv_file": "mine", "macdrv_commit": "d831f808236c", "macdrv_release": "12.0-rc2"]) { $1 },
       "Mach9 0.8.1 · winemac d831f80 · FEX bff3f7c"),
      ("engine-two-builds-fex", "ready", fex.merging(["macdrv_commit": "1a2b3c4d5e6f"]) { $1 },
       "ntdll d831f80 · winemac 1a2b3c4 · FEX bff3f7c"),
      ("engine-others-fex", "ready", fex.merging(others) { $1 }, "another ntdll · another winemac · FEX bff3f7c"),
      ("engine-switch-fex", "ready-fex", ["wine_ready": "switch"], "Wine 12.0-rc2 · d831f80 · FEX bff3f7c · at the next Play"),
      ("engine-repair", "ready",
       fex.merging(others) { $1 }.merging(["wine_ready": "other", "macdrv_ready": "other", "fex_ready": "other",
                                           "fex_file": "other"]) { $1 },
       "Mach9 0.8.1 · ntdll and winemac and FEX needs Repair"),
      ("longest", "ready", longest, "another ntdll · winemac and win32u mixed · FEX bff3f7c · at the next Play"),
    ]
    for (name, state, extra, want) in long {
      for dark in [false, true] {
        let i = installer(state)
        i.status = i.status.merging(extra) { $1 }
        let engine = ThisMac(installer: i).checks.first { $0.id == "Engine" }?.value ?? ""
        guard engine == want else {
          print("FAIL the Engine check in main-\(name): \"\(engine)\", not \"\(want)\"")
          exit(1)
        }
        await queue.draw(MainView(installer: i, settings: settings()), size: size, dark: dark,
                         to: dir.appendingPathComponent("main-\(name)-\(dark ? "dark" : "light").png"))
      }
    }
  }
  for pane in SettingsPane.allCases {
    // (every open SettingsView follows the pane in UserDefaults, so the pictures of the one before
    // are written first)
    await queue.finish()
    UserDefaults.standard.set(pane.rawValue, forKey: SettingsView.selectedPaneKey)
    for dark in [false, true] where !dark || [.graphics, .performance, .interface, .game, .mouse].contains(pane) {
      let name = "settings-\(pane.rawValue)-\(dark ? "dark" : "light")"
      await queue.draw(SettingsView(settings: settings()), size: SettingsView.designSize, dark: dark,
                       to: dir.appendingPathComponent(name + ".png"),
                       design: pane == .performance && !dark ? exports?.appendingPathComponent("4-settings-performance.png") : nil)
      // (Troubleshooting with Start fresh: after a move from 0.1, and before one, nothing installed)
      if pane == .troubleshooting {
        // (moved: with Rollback to 0.1.4 above Start fresh, the game here)
        for (n, extra) in [("moved", ["old_install": "no", "move_record": "moved", "origin": "moved", "move_game": "here",
                                      "rollback_version": "0.1.4"]),
                           ("not-installed", ["installed": "no", "old_install": "yes", "move_record": ""])] {
          await queue.draw(SettingsView(settings: settings(extra)), size: SettingsView.designSize, dark: dark,
                           to: dir.appendingPathComponent("settings-troubleshooting-start-fresh-\(n)-light.png"))
        }
      }
    }
  }
  // arcdps in the Interface pane: on, downloading, another addon's d3d11.dll in its place, just placed
  await queue.finish()
  UserDefaults.standard.set(SettingsPane.interface.rawValue, forKey: SettingsView.selectedPaneKey)
  let arcdps: [(String, Bool, [String: String], (GameSettings) -> Void)] = [
    ("on", false, ["arcdps": "on", "arcdps_state": "on"], { _ in }),
    ("on", true, ["arcdps": "on", "arcdps_state": "on"], { _ in }),
    ("downloading", false, ["arcdps": "on"], { s in
      s.arcdps.working = true
      s.arcdps.progress = .init(label: "arcdps", done: 620_000, total: 1_506_304)
    }),
    ("downloading", true, ["arcdps": "on"], { s in
      s.arcdps.working = true
      s.arcdps.progress = .init(label: "arcdps", done: 620_000, total: 1_506_304)
    }),
    ("foreign", false, ["arcdps_state": "foreign", "arcdps_foreign": "d3d11.dll"], { _ in }),
    ("foreign", true, ["arcdps_state": "foreign", "arcdps_foreign": "d3d11.dll"], { _ in }),
    ("placed", false, ["arcdps": "on", "arcdps_state": "on"], { s in
      s.arcdps.result = "arcdps is in the game folder (d3d11.dll from deltaconnected.com). It loads the next time the game starts, and from then on it updates itself."
    }),
  ]
  for (name, dark, values, adjust) in arcdps {
    let s = settings(values)
    adjust(s)
    await queue.draw(SettingsView(settings: s), size: SettingsView.designSize, dark: dark,
                     to: dir.appendingPathComponent("settings-interface-arcdps-\(name)-\(dark ? "dark" : "light").png"))
  }
  // the About panel's content as AppKit's standard panel lays it out: the icon, the name, the
  // version and the credits (AppActions.aboutOptions, what the menu's About item shows)
  for dark in [false, true] {
    let about = AboutRender(options: AppActions.aboutOptions(credits: Installer().credits))
    await queue.draw(about, size: CGSize(width: 300, height: 470), dark: dark,
                     to: dir.appendingPathComponent("about-\(dark ? "dark" : "light").png"))
  }
  for dark in [false, true] {
    let sheet = InterfaceWarning(isPresented: .constant(true)) {}
    await queue.draw(sheet, size: CGSize(width: 460, height: 300), dark: dark, chrome: false,
                     to: dir.appendingPathComponent("sheet-interface-warning-\(dark ? "dark" : "light").png"))
    let arcSheet = AddonWarning.arcdps(isPresented: .constant(true)) {}
    await queue.draw(arcSheet, size: CGSize(width: 460, height: 248), dark: dark, chrome: false,
                     to: dir.appendingPathComponent("sheet-arcdps-warning-\(dark ? "dark" : "light").png"))
    let reshadeSheet = AddonWarning.reshade(isPresented: .constant(true), version: "6.8.0") {}
    await queue.draw(reshadeSheet, size: CGSize(width: 460, height: 278), dark: dark, chrome: false,
                     to: dir.appendingPathComponent("sheet-reshade-warning-\(dark ? "dark" : "light").png"))
    let blishhudSheet = AddonWarning.blishhud(isPresented: .constant(true), version: "1.3.2") {}
    await queue.draw(blishhudSheet, size: CGSize(width: 460, height: 278), dark: dark, chrome: false,
                     to: dir.appendingPathComponent("sheet-blishhud-warning-\(dark ? "dark" : "light").png"))
    let rollbackSheet = RollbackSheet(version: "0.1.4",
      dmg: URL(string: "https://github.com/jdrly/gw2-on-mac/releases/download/v0.1.4/GW2-on-Mac-0.1.4.dmg"),
      isPresented: .constant(true))
    await queue.draw(rollbackSheet, size: CGSize(width: 460, height: 250), dark: dark, chrome: false,
                     to: dir.appendingPathComponent("sheet-rollback-\(dark ? "dark" : "light").png"))
    // below the engine's macOS: both fallback tiers (26.0-26.4 -> 0.1.4, 26.5-26.x -> 0.2.4),
    // before Download and after it
    let gateCases: [(String, String, RollbackSheet.Gate)] = [
      ("", "0.1.4", .init(macos: "26.4.1", needs: "27.0", appVersion: "0.3.0")),
      ("-26-5", "0.2.4", .init(macos: "26.5", needs: "27.0", appVersion: "0.3.0")),
    ]
    for (suffix, ver, gate) in gateCases {
      for downloaded in [false, true] {
        let gateSheet = RollbackSheet(version: ver,
          dmg: URL(string: "https://github.com/jdrly/gw2-on-mac/releases/download/v\(ver)/GW2-on-Mac-\(ver).dmg"),
          isPresented: .constant(true), gate: gate, downloaded: downloaded)
        await queue.draw(gateSheet, size: CGSize(width: 460, height: downloaded ? 230 : 190), dark: dark, chrome: false,
                         to: dir.appendingPathComponent("sheet-macos-gate\(suffix)-\(downloaded ? "steps" : "download")-\(dark ? "dark" : "light").png"))
      }
    }
    let presetSheet = AddonWarning.preset(isPresented: .constant(true), name: "Golden Hour.ini") {}
    await queue.draw(presetSheet, size: CGSize(width: 460, height: 172), dark: dark, chrome: false,
                     to: dir.appendingPathComponent("sheet-reshade-preset-\(dark ? "dark" : "light").png"))
  }
  // A row's line of buttons with two of them, at the pane's width in the narrowest window (the
  // ReShade row's, alone)
  let rowWidth = SettingsView.designSize.width - 214 - 48 + 24
  for dark in [false, true] {
    let row = SettingsGroup {
      GW2SettingRow("ReShade", "Post-processing shaders (ReShade 6.8.0 from reshade.me). Press Home (fn + Left Arrow on a MacBook) in game to open its menu.") {
        InkSwitch(isOn: .constant(true))
      } buttons: {
        SmallButton("Open ReShade folder", icon: "folder-open") {}
        SmallButton("Add preset or shaders…", icon: "file-down") {}
      }
    }
    // (a fixed size, as the sheets have)
    .padding(12)
    .frame(width: rowWidth, height: 160, alignment: .top)
    .background(Brand.bg)
    await queue.draw(row, size: CGSize(width: rowWidth, height: 160), dark: dark, chrome: false,
                     to: dir.appendingPathComponent("row-two-buttons-\(dark ? "dark" : "light").png"))
  }
  // ReShade in the Interface pane: off with its folder from an earlier time (the pane's own render
  // has no folder yet), downloading, just placed, both on (ReShade loads arcdps), another ReShade,
  // another program's file in the way (alone, and next to arcdps), the game running; in the
  // exclusive layout each addon waiting for the other. (The folder: any one that exists.)
  let folder = dir.path
  // (an import's report as gw2om.sh gives it for a preset with many missing effects: five names,
  // then the number of the others)
  let report = "Added 1 preset to Presets, 148 shader files to Shaders/Golden Hour and 12 images to Textures/Golden Hour. "
    + "This preset uses 14 effects. 9 are missing: qUINT_mxao.fx, qUINT_lightroom.fx, PD80_04_Contrast_Brightness_Saturation.fx, "
    + "PD80_03_Filmic_Adaptation.fx, iMMERSE_Sharpen.fx and 4 more. qUINT_mxao.fx reads the depth buffer: it stays off in "
    + "online games with this build of ReShade."
  let reshade: [(String, Bool, [String: String], (GameSettings) -> Void)] = [
    ("off", false, ["reshade_folder": folder], { _ in }),
    ("off", true, ["reshade_folder": folder], { _ in }),
    ("downloading", false, ["reshade": "on"], { s in
      s.reshade.working = true
      s.reshade.progress = .init(label: "ReShade", done: 1_650_000, total: 4_075_064)
    }),
    ("downloading", true, ["reshade": "on"], { s in
      s.reshade.working = true
      s.reshade.progress = .init(label: "ReShade's standard effects", done: 2_300_000, total: 0)
    }),
    ("on", false, ["reshade": "on", "reshade_state": "on", "reshade_dll": "d3d11.dll", "reshade_folder": folder], { s in
      s.reshade.result = "ReShade 6.8.0 is in the game folder as d3d11.dll. It loads the next time the game starts."
    }),
    ("on", true, ["reshade": "on", "reshade_state": "on", "reshade_dll": "d3d11.dll", "reshade_folder": folder], { _ in }),
    ("both-on", false, ["reshade": "on", "reshade_state": "on", "reshade_dll": "d3d11.dll", "reshade_folder": folder,
                        "arcdps": "on", "arcdps_state": "on", "arcdps_dll": "addons/arcdps/chain/d3d11.dll"], { s in
      s.reshade.result = "ReShade 6.8.0 is in the game folder as d3d11.dll. It loads the next time the game starts. ReShade loads arcdps itself now, so both load."
    }),
    ("both-on", true, ["reshade": "on", "reshade_state": "on", "reshade_dll": "d3d11.dll", "reshade_folder": folder,
                       "arcdps": "on", "arcdps_state": "on", "arcdps_dll": "addons/arcdps/chain/d3d11.dll"], { _ in }),

    ("foreign", false, ["reshade_state": "foreign", "reshade_dll": "d3d11.dll",
                        "arcdps_state": "foreign", "arcdps_foreign": "d3d11.dll"], { _ in }),
    ("blocked-other", false, ["reshade_state": "blocked", "reshade_blocker": "d3d11.dll",
                              "arcdps_state": "foreign", "arcdps_foreign": "d3d11.dll"], { _ in }),
    ("blocked-nexus", false, ["reshade_state": "blocked", "reshade_blocker": "d3d11.dll", "arcdps": "on", "arcdps_state": "on",
                              "arcdps_foreign": "d3d11.dll"], { _ in }),
    ("running", false, ["running": "yes", "reshade": "on", "reshade_state": "on", "reshade_folder": folder,
                        "arcdps": "on", "arcdps_state": "on"], { _ in }),
    ("exclusive-arcdps-in", false, ["addons_layout": "exclusive", "reshade_state": "blocked", "reshade_blocker": "d3d11.dll",
                                    "arcdps": "on", "arcdps_state": "on"], { _ in }),
    ("exclusive-arcdps-in", true, ["addons_layout": "exclusive", "reshade_state": "blocked", "reshade_blocker": "d3d11.dll",
                                   "arcdps": "on", "arcdps_state": "on"], { _ in }),
    ("exclusive-reshade-in", false, ["addons_layout": "exclusive", "reshade": "on", "reshade_state": "on", "reshade_dll": "d3d11.dll",
                                     "reshade_folder": folder, "arcdps_state": "foreign", "arcdps_foreign": "d3d11.dll"], { _ in }),
    // after an import with ReShade off, and while the game runs (under the running note)
    ("report", false, ["reshade_folder": folder], { s in s.reshadeReport = report }),
    ("report", true, ["reshade_folder": folder], { s in s.reshadeReport = report }),
    ("report-running", false, ["running": "yes", "reshade": "on", "reshade_state": "on", "reshade_dll": "d3d11.dll",
                               "reshade_folder": folder], { s in
      s.reshadeReport = report + " Guild Wars 2 is running: pick the preset in ReShade's menu (Home key)."
    }),
    ("importing", false, ["reshade_folder": folder], { s in s.reshadeImporting = true }),
  ]
  for (name, dark, values, adjust) in reshade {
    let s = settings(values)
    adjust(s)
    await queue.draw(SettingsView(settings: s), size: SettingsView.designSize, dark: dark,
                     to: dir.appendingPathComponent("settings-interface-reshade-\(name)-\(dark ? "dark" : "light").png"))
  }
  // Blish HUD in the Interface pane, in a window tall enough for the notes under the addons, and the
  // Native fullscreen it holds off in the Game pane
  for (name, values, adjust) in blishhudStates {
    for dark in [false, true] {
      let s = settings(values)
      adjust(s)
      await queue.draw(SettingsView(settings: s), size: CGSize(width: 780, height: 620), dark: dark,
                       to: dir.appendingPathComponent("settings-interface-blishhud-\(name)-\(dark ? "dark" : "light").png"))
    }
  }
  await queue.finish()
  UserDefaults.standard.set(SettingsPane.game.rawValue, forKey: SettingsView.selectedPaneKey)
  for dark in [false, true] {
    await queue.draw(SettingsView(settings: settings(blishhudOn)), size: CGSize(width: 780, height: 620), dark: dark,
                     to: dir.appendingPathComponent("settings-game-blishhud-on-\(dark ? "dark" : "light").png"))
  }
  await queue.finish()
}

// MARK: - The launcher kit's shell

// LauncherProfile.gw2 in the kit's shell, which no window of the app shows yet
@MainActor
func renderLauncher(_ dir: URL) async {
  func fail(_ message: String) -> Never {
    print("FAIL the launcher: \(message)")
    exit(1)
  }
  let profile = LauncherProfile.gw2
  let palette = profile.palette

  // The artwork decodes, the logo unstretched at 2x in the kit's 364x112 with nothing around it
  func art(_ name: String) -> NSBitmapImageRep {
    guard let data = Kit.art(name)?.tiffRepresentation, let rep = NSBitmapImageRep(data: data) else { fail("\(name) doesn't decode") }
    return rep
  }
  let background = art(profile.artwork.backgroundResource), logo = art(profile.artwork.logoResource)
  let logoBox = profile.artwork.logoBox
  guard background.pixelsWide == 2200, background.pixelsHigh == 1400 else {
    fail("the background is \(background.pixelsWide)x\(background.pixelsHigh)")
  }
  guard CGSize(width: logo.pixelsWide, height: logo.pixelsHigh) == CGSize(width: logoBox.width * 2, height: logoBox.height * 2),
        logoBox.width <= LauncherShellMetrics.stageWidth, logoBox.height <= 112 else {
    fail("the logo is \(logo.pixelsWide)x\(logo.pixelsHigh) for a box of \(logoBox)")
  }
  guard logo.hasAlpha, logo.colorAt(x: 0, y: 0)?.alphaComponent == 0 else { fail("the logo has a ground of its own") }

  // WCAG contrast on the drawer and its cards: 4.5 for text, 3 for the accent, which the kit gives
  // headings and icons
  func parts(_ color: Color) -> [Double] {
    guard let c = NSColor(color).usingColorSpace(.sRGB) else { fail("\(color) has no sRGB value") }
    return [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent].map { Double($0) }
  }
  func over(_ top: Color, _ ground: [Double]) -> [Double] {
    let t = parts(top)
    return (0..<3).map { t[$0] * t[3] + ground[$0] * (1 - t[3]) }
  }
  func ratio(_ a: [Double], _ b: [Double]) -> Double {
    func luminance(_ c: [Double]) -> Double {
      let l = c.prefix(3).map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
      return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]
    }
    let (x, y) = (luminance(a), luminance(b))
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
  }
  let drawer = parts(palette.drawerTopRGB.color())
  let pairs: [(String, Color, [Double], Double)] = [
    ("text on a card", palette.textPrimary, over(palette.cardFill(increasedContrast: true), drawer), 4.5),
    ("muted text on a card", palette.textMuted, over(palette.cardFill(increasedContrast: true), drawer), 4.5),
    ("the accent on the drawer", palette.accent, drawer, 3),
    ("the button's text", palette.buttonText, parts(palette.buttonTop), 4.5),
  ]
  for (what, color, ground, least) in pairs {
    let got = ratio(parts(color), ground)
    guard got >= least else { fail("\(what) has a contrast of \(got), not \(least)") }
  }

  // The licences come from Licenses/ and its folders
  let legal = LauncherLegalModel.gw2()
  if let missing = legal.notices.first(where: { $0.body.contains("is not available in this build") }) {
    fail("no text for \(missing.title)")
  }
  for (id, text) in [("onmac-kit", "MIT License"), ("barlow-condensed", "The Barlow Project Authors")] {
    guard legal.notices.contains(where: { $0.id == id && $0.body.contains(text) }) else { fail("\(id) isn't its licence") }
  }

  // The release notes through the kit's client, from a made-up GitHub: no drafts or prereleases,
  // AVAILABLE only for what Sparkle offers, and the cached notes offline
  let json = Data("""
    [
      {"tag_name": "v0.3.2", "draft": true, "prerelease": false, "published_at": "2027-01-20T10:00:00Z",
       "html_url": "https://github.com/jdrly/gw2-on-mac/releases/tag/v0.3.2"},
      {"tag_name": "v0.3.2-dev.1", "draft": false, "prerelease": true, "published_at": "2027-01-15T10:00:00Z",
       "html_url": "https://github.com/jdrly/gw2-on-mac/releases/tag/v0.3.2-dev.1"},
      {"tag_name": "v0.3.1", "draft": false, "prerelease": false, "published_at": "2027-01-10T10:00:00Z",
       "html_url": "https://github.com/jdrly/gw2-on-mac/releases/tag/v0.3.1",
       "body": "## Changes\\n- The launcher keeps its place after an update.\\n- Release notes open offline."},
      {"tag_name": "v0.3.0", "draft": false, "prerelease": false, "published_at": "2027-01-05T10:00:00Z",
       "html_url": "https://github.com/jdrly/gw2-on-mac/releases/tag/v0.3.0",
       "body": "The new launcher.\\n\\n- Settings, help and licenses open next to the game."}
    ]
    """.utf8)
  let cache = FileManager.default.temporaryDirectory.appendingPathComponent("gw2om-render-\(UUID().uuidString)")
  let online = LauncherReleaseClient(directory: cache) { request in
    (json, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
  }
  let offline = LauncherReleaseClient(directory: cache) { _ in throw URLError(.notConnectedToInternet) }
  let current = await online.load(profile: profile, offered: nil, installed: "0.3.0")
  let withoutNetwork = await offline.load(profile: profile, offered: "0.3.1", installed: "0.3.0")
  try? FileManager.default.removeItem(at: cache)
  guard case .loaded(let entries, _)? = current, entries.map(\.tagName) == ["v0.3.1", "v0.3.0"],
        entries.map(\.badge) == [nil, .installed] else { fail("the release notes without an offer: \(String(describing: current))") }
  guard let notes = withoutNetwork, case .failed(_, let cached) = notes, cached.map(\.tagName) == ["v0.3.1", "v0.3.0"],
        cached.map(\.badge) == [.available, .installed] else { fail("the release notes offline: \(String(describing: withoutNetwork))") }
  let links: [(String, String?, String)] = [
    ("0.3.0-dev.12", nil, "releases/tag/v0.3.0-dev.12"), ("0.3.0-dev.12", "0.3.1", "releases/tag/v0.3.1"),
    ("0.3.0-dev.12", " \n", "releases/tag/v0.3.0-dev.12"), ("0.3.0", nil, "releases/tag/v0.3.0"), ("0.2.9", nil, "releases"),
  ]
  for (installed, offered, want) in links {
    let got = LauncherReleasesModel.gw2(installed: installed, offered: offered).link(for: notes).absoluteString
    guard got == "https://github.com/jdrly/gw2-on-mac/" + want else { fail("\(installed) links to \(got)") }
  }

  // Escape closes a licence, then the drawer, and gives the focus back each time
  func escape(_ navigation: LauncherNavigationState) -> LauncherFocusTarget? {
    navigation.dismissForemostLayer(hasModal: false, dismissModal: {})
  }
  func legalAfterEscape() -> LauncherNavigationState {
    let navigation = LauncherNavigationState()
    navigation.openDrawer(.legal, from: .footerLegal)
    navigation.openLicense("barlow-condensed")
    guard escape(navigation) == .licenseRow("barlow-condensed"), navigation.activeDrawer == .legal,
          navigation.selectedLicenseID == nil else { fail("Escape in a licence doesn't go back to its row") }
    return navigation
  }
  func opened(_ kind: LauncherDrawerKind, from opener: LauncherFocusTarget) -> LauncherNavigationState {
    let navigation = LauncherNavigationState()
    navigation.openDrawer(kind, from: opener)
    return navigation
  }
  let openers: [(LauncherNavigationState, LauncherFocusTarget)] = [
    (legalAfterEscape(), .footerLegal), (opened(.social, from: .topSocial), .topSocial),
    (opened(.patchNotes, from: .stagePatchNotes), .stagePatchNotes),
  ]
  for (navigation, opener) in openers {
    guard escape(navigation) == opener, navigation.activeDrawer == nil else { fail("Escape doesn't close the drawer to \(opener)") }
  }

  let snapshot = LauncherSnapshot(
    stage: LauncherStageState(
      status: LauncherStageStatus(label: "Ready to play", tone: .good, badge: "Steam"),
      header: .logo,
      inlinePill: LauncherInlinePill(title: "Release notes", symbolName: "doc.text", kind: .patchNotes)
    ),
    actions: LauncherActionBar(primary: .button("Play", icon: LauncherActionIcon("play.fill")) {}),
    settings: LauncherSettingsModel(tabs: []),
    legal: legal,
    releases: .gw2(installed: "0.3.0", offered: "0.3.1", state: notes),
    onOpenURL: { _ in }
  )
  let screens: [(String, LauncherNavigationState)] = [
    ("ready", LauncherNavigationState()),
    ("community", LauncherNavigationState(activeDrawer: .social)),
    ("legal", LauncherNavigationState(activeDrawer: .legal)),
    ("legal-escape", legalAfterEscape()),
    ("license-kit", LauncherNavigationState(activeDrawer: .legal, selectedLicenseID: "onmac-kit")),
    ("license-font", LauncherNavigationState(activeDrawer: .legal, selectedLicenseID: "barlow-condensed")),
    ("release-notes", LauncherNavigationState(activeDrawer: .patchNotes)),
  ]
  let queue = RenderQueue()
  var variants: [(URL, URL)] = []
  for size in [CGSize(width: 1100, height: 700), CGSize(width: 760, height: 540)] {
    for (name, navigation) in screens {
      func file(_ variant: String) -> URL {
        dir.appendingPathComponent("launcher-\(name)-\(Int(size.width))x\(Int(size.height))\(variant).png")
      }
      func draw(_ variant: String, contrast: ColorSchemeContrast = .standard, opaque: Bool = false) async {
        // (the public keys of the two are read-only)
        await queue.draw(LauncherShellView(profile: profile, snapshot: snapshot, navigation: navigation)
                           .environment(\._colorSchemeContrast, contrast)
                           .environment(\._accessibilityReduceTransparency, opaque),
                         size: size, dark: true, to: file(variant))
      }
      await draw("")
      await draw("-contrast", contrast: .increased)
      variants.append((file(""), file("-contrast")))
      if navigation.activeDrawer != nil {
        await draw("-opaque", opaque: true)
        variants.append((file(""), file("-opaque")))
      }
    }
  }
  await queue.finish()
  // (the same picture means the setting didn't reach the kit)
  for (plain, variant) in variants {
    guard let a = try? Data(contentsOf: plain), let b = try? Data(contentsOf: variant), a != b else {
      fail("\(variant.lastPathComponent) looks like \(plain.lastPathComponent)")
    }
  }
}

// MARK: - The stage's handlers

func stageFail(_ message: String) -> Never {
  print("FAIL the stage: \(message)")
  exit(1)
}

@MainActor
func gw2Stage(_ installer: Installer, settings: GameSettings? = nil, place: AppPlace = .fine) -> GW2Stage {
  GW2Stage(flow: PanelFlow(installer: installer), settings: settings ?? GameSettings(), logs: LogCollector(),
           navigation: LauncherNavigationState(), place: place)
}

extension GW2Stage {
  // Its buttons as the action bar has them: the title, and what a press does (nil: greyed or busy)
  var buttons: [(title: String, press: (@MainActor () -> Void)?)] {
    let actions = screen.actions
    var all: [(title: String, press: (@MainActor () -> Void)?)] = []
    switch actions.primary.kind {
    case .button(let title, _, _, let enabled, let action): all.append((title, enabled ? action : nil))
    case .busy(let label): all.append((label, nil))
    }
    if let icon = actions.auxiliaryIcon { all.append((icon.accessibilityLabel, icon.enabled ? icon.action : nil)) }
    if let second = actions.secondary { all.append((second.title, second.enabled ? second.action : nil)) }
    return all
  }

  func button(_ title: String) -> @MainActor () -> Void {
    guard let press = buttons.first(where: { $0.title == title })?.press else {
      stageFail("no \(title) to press among \(buttons.map(\.title)), \(flow.installer.phase)")
    }
    return press
  }
}

// A gw2om.sh of the test's own under the app's Installer: status prints a file, every other command
// runs the script given for it, and each call is written down
@MainActor
final class FakeBackend {
  let dir: URL
  let installer: Installer
  let stage: GW2Stage

  init(_ status: [String: String], _ commands: [String: String] = [:]) {
    dir = FileManager.default.temporaryDirectory.appendingPathComponent("gw2om-stage-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let script = dir.appendingPathComponent("gw2om.sh")
    try! """
      d=$(dirname "$0")
      echo "$*" >>"$d/calls"
      hold() { until [ -e "$d/go" ]; do sleep 0.05; done; }
      if [ "$1" = status ]; then cat "$d/status"; else . "$d/$1.sh"; fi
      """.write(to: script, atomically: true, encoding: .utf8)
    for (command, body) in commands {
      try! body.write(to: dir.appendingPathComponent(command + ".sh"), atomically: true, encoding: .utf8)
    }
    installer = Installer(script: script)
    installer.route = .steam
    stage = gw2Stage(installer, settings: GameSettings(script: script))
    set(status)
    installer.status = status
  }

  func set(_ status: [String: String], file: String = "status") {
    let text = status.map { "\($0.key)=\($0.value)\n" }.joined()
    try! text.write(to: dir.appendingPathComponent(file), atomically: true, encoding: .utf8)
  }

  func go() { _ = FileManager.default.createFile(atPath: dir.appendingPathComponent("go").path, contents: nil) }

  func calls(_ command: String) -> [String] {
    let text = (try? String(contentsOf: dir.appendingPathComponent("calls"), encoding: .utf8)) ?? ""
    return text.split(separator: "\n").map(String.init).filter { $0 == command || $0.hasPrefix(command + " ") }
  }

  func until(_ what: String, _ done: () -> Bool) async {
    for _ in 0..<1000 {
      if done() { return }
      try? await Task.sleep(for: .milliseconds(20))
    }
    stageFail("waited for \(what): \(installer.phase), \(stage.buttons.map(\.title))")
  }

  func remove() { try? FileManager.default.removeItem(at: dir) }
}

@MainActor
func checkStage() async {
  let ready = installer("ready").status, empty = installer("fresh").status

  // Lines in pieces: cut inside a word, inside a character and at the end of the stream
  do {
    let text = "@phase 2\n\n@progress Žluťoučký 1 2\n@done All set"
    for size in [1, 2, 3, 7, 1000] {
      var lines: [String] = []
      let reader = GW2LineReader { lines.append($0) }
      let bytes = Array(text.utf8)
      for start in stride(from: 0, to: bytes.count, by: size) { reader.feed(Data(bytes[start..<min(start + size, bytes.count)])) }
      reader.finish()
      reader.finish()
      guard lines == ["@phase 2", "", "@progress Žluťoučký 1 2", "@done All set"] else { stageFail("lines of \(size) bytes: \(lines)") }
    }
  }

  // An install: its progress on the stage, then the last line without a newline
  do {
    let b = FakeBackend(empty, ["install": #"""
      printf '@pha'; sleep 0.1; printf 'se 3\n@progress SteamSetup.exe 1700000 34'; sleep 0.1; printf '00000\n'
      hold
      printf 'plain \303'; sleep 0.1; printf '\251\n@done All set'
      """#])
    b.stage.button("Install")()
    await b.until("the progress") { b.installer.progress?.total == 3_400_000 }
    let shown = b.stage.screen.stage
    guard shown.progress?.fraction == 0.5, shown.header == .heading("Installing", trailingMetric: "50%"),
          shown.progress?.steps.map(\.state) == [.done, .done, .current, .pending, .pending],
          b.stage.buttons.map(\.title) == ["Installing…", "Cancel"] else { stageFail("the install shows \(shown.header), \(String(describing: shown.progress))") }
    b.go()
    await b.until("the install's end") { b.installer.phase == .succeeded(.install, "All set") }
    guard b.installer.log == ["plain é"], b.calls("install") == ["install steam"] else { stageFail("the install's log: \(b.installer.log)") }
    b.remove()
  }

  // Cancel stops the script, which cleans up; Stop waiting only asks gw2om.sh to stop following
  do {
    let b = FakeBackend(empty, ["install": #"""
      trap 'touch "$d/cleaned"; exit 143' TERM
      echo "@phase 1"
      hold
      """#])
    b.stage.button("Install")()
    await b.until("the install") { b.installer.stepIndex == 0 }
    b.stage.button("Cancel")()
    await b.until("Cancel") { b.installer.phase == .failed(.install, "Cancelled. Partial files were removed.") }
    guard FileManager.default.fileExists(atPath: b.dir.appendingPathComponent("cleaned").path), b.calls("stop-waiting").isEmpty,
          b.stage.screen.stage.status.label == "Stopped", b.stage.buttons.map(\.title) == ["Install"] else {
      stageFail("Cancel during an install: \(b.stage.buttons.map(\.title))")
    }
    b.remove()
  }
  do {
    let waiting = ready.merging(["game": "no", "stage": "waiting_game", "busy": "steam"]) { $1 }
    let b = FakeBackend(waiting, ["stop-waiting": #"cp "$d/after" "$d/status"; echo "@done Stopped.""#])
    b.set(waiting.merging(["stage": "none"]) { $1 }, file: "after")
    b.installer.refresh()
    await b.until("the download") { b.installer.phase == .waitingForGame }
    guard b.stage.buttons.map(\.title) == ["Downloading…", "Stop waiting"] else { stageFail("the download shows \(b.stage.buttons.map(\.title))") }
    b.stage.button("Stop waiting")()
    await b.until("Stop waiting") { b.installer.phase == .idle && b.installer.status["stage"] == "none" }
    guard b.calls("stop-waiting").count == 1, b.stage.buttons.map(\.title) == ["Install"] else { stageFail("Stop waiting: \(b.stage.buttons.map(\.title))") }
    b.remove()
  }

  // Play with an engine of another release: it waits for Steam, updates, and plays once, however
  // often Play was pressed
  do {
    let old = ready.merging(["engine_installed": "old"]) { $1 }
    let b = FakeBackend(old.merging(["busy": "steam"]) { $1 }, [
      "repair": #"echo "@phase 1"; hold; cp "$d/after" "$d/status"; echo "@done Repaired.""#,
      "play": #"echo "@done Starting Guild Wars 2.""#,
    ])
    b.set(ready, file: "after")
    let play = b.stage.button("Play")
    play()
    play()
    await b.until("Steam to quit") { b.installer.phase == .waitingForEngine }
    guard b.stage.screen.stage.footnoteText != nil, b.stage.buttons.map(\.title) == ["Waiting…"] else {
      stageFail("the wait for the engine: \(b.stage.buttons.map(\.title))")
    }
    play()
    b.set(old)
    b.installer.refresh()
    await b.until("the engine's update") { b.installer.phase == .working(.repair) }
    play()
    b.go()
    await b.until("Play after the update") { b.installer.session != nil && !b.installer.launching }
    try? await Task.sleep(for: .milliseconds(500))
    guard b.calls("repair").count == 1, b.calls("play").count == 1, b.stage.buttons.last?.title == "Show Steam" else {
      stageFail("after the update: \(b.calls("repair")), \(b.calls("play")), \(b.stage.buttons.map(\.title))")
    }
    b.remove()
  }

  // Two presses of Play start the game once. A Play that fails says why and leaves no session
  do {
    let b = FakeBackend(ready, ["play": #"echo "@error Steam is updating."; exit 1"#])
    let play = b.stage.button("Play")
    play()
    play()
    await b.until("the reason") { b.stage.flow.blocked != nil }
    guard b.calls("play").count == 1, b.installer.session == nil, let modal = b.stage.testModal, modal.title == "Can't start Guild Wars 2",
          modal.body == .message("Steam is updating.") else {
      stageFail("a failed Play: \(b.calls("play")), \(String(describing: b.stage.testModal?.body))")
    }
    modal.primaryAction.action()
    guard b.stage.testModal == nil, b.stage.buttons.map(\.title) == ["Play", "Uninstall…", "Repair"] else { stageFail("OK keeps the dialog") }
    b.remove()
  }

  // A copy and an uninstall only after a yes, and Cancel has the focus
  do {
    let b = FakeBackend(empty, ["install": "echo '@done Copied'", "uninstall": "echo '@done Removed'"])
    let game = Installer.GameFolder(source: "Folder · Games", route: .steam, bytes: 5_000_000_000, sameDisk: false, hasSettings: false, path: "/Games/GW2")
    b.installer.scanned = true
    b.installer.route = .existing
    b.installer.chosenGame = game
    b.stage.button("Install")()
    await b.until("the copy's question") { b.stage.flow.confirmCopy != nil }
    guard let modal = b.stage.testModal, modal.primaryAction.title == "Cancel", b.calls("install").isEmpty else { stageFail("the copy's question") }
    modal.secondaryAction?.action()
    await b.until("the copy") { b.installer.phase == .succeeded(.install, "Copied") }
    guard b.stage.testModal == nil, b.calls("install") == ["install import /Games/GW2 --copy --confirm-path /Games/GW2 --confirm-bytes 5000000000 --no-settings"] else {
      stageFail("the copy ran as \(b.calls("install"))")
    }
    b.set(ready)
    b.installer.refresh()
    await b.until("Ready") { b.installer.panel == .ready }
    b.stage.button("Uninstall…")()
    await b.until("the uninstall's question") { b.stage.flow.confirmUninstall }
    guard let question = b.stage.testModal, question.primaryAction.title == "Cancel", b.calls("uninstall").isEmpty else { stageFail("the uninstall's question") }
    question.primaryAction.action()
    guard b.stage.testModal == nil, b.calls("uninstall").isEmpty else { stageFail("Cancel uninstalls") }
    b.remove()
  }

  // The app opened again while the game runs: it follows the session until Steam has closed
  do {
    let b = FakeBackend(ready.merging(["session": "live", "busy": "game"]) { $1 })
    b.installer.refresh()
    await b.until("the session") { b.installer.session != nil }
    let steps: [([String: String], [String])] = [
      (["stage": "loading", "game": "yes", "steam": "bg", "watching": "yes"], ["Loading…", "Show Steam"]),
      (["stage": "playing", "game": "yes", "game_elapsed": "65", "watching": "yes"], ["Bring to front", "Uninstall…", "Repair"]),
      (["stage": "none", "game": "no", "closing": "yes", "watching": "yes"], ["Steam is closing…", "Uninstall…", "Repair"]),
    ]
    for (values, want) in steps {
      b.installer.applySession(values)
      guard b.stage.buttons.map(\.title) == want else { stageFail("the session \(values) shows \(b.stage.buttons.map(\.title))") }
      if values["stage"] == "playing", b.stage.screen.stage.session?.elapsedText != "1:05" { stageFail("the time played") }
    }
    b.installer.applySession(["stage": "none", "game": "no", "closing": "no", "watching": "no"])
    guard b.installer.session == nil else { stageFail("the session goes on after Steam closed") }
    b.remove()
  }

  // Every state's status and buttons
  let quiet = ["Uninstall…", "Repair"]
  let states: [(String, String, [String])] = [
    ("fresh", "Not installed", ["Install"]), ("arenanet", "Not installed", ["Install"]), ("existing", "Not installed", ["Install"]),
    ("failed", "Stopped", ["Install"]), ("fresh-old-macos-26-5", "Can't run here", ["Download 0.2.4", "Quit"]),
    ("installing", "Working", ["Installing…", "Cancel"]), ("importing", "Working", ["Installing…", "Cancel"]),
    ("waiting", "Downloading", ["Downloading…", "Stop waiting"]), ("waiting-no-steam", "Paused", ["Play", "Stop waiting"]),
    ("uninstalling", "Working", ["Uninstalling…"]),
    ("move-waiting", "Waiting", ["Waiting…", "Start fresh…"]), ("moving", "Working", ["Moving from 0.1…", "Cancel"]),
    ("move-failed", "Stopped", ["Try again", "Start fresh…"]),
    ("rolled-back", "Rolled back", ["Move it back"] + quiet), ("moving-in", "Moving in", ["Moving in…"] + quiet),
    ("engine-waiting", "Waiting", ["Waiting…"]), ("engine-updating", "Working", ["Updating engine…", "Cancel"]),
    ("engine-failed", "Ready to play", ["Play"] + quiet), ("ready", "Ready to play", ["Play"] + quiet),
    ("session-signing-in", "Signing in", ["Signing in…", "Show Steam"]), ("session-updating", "Updating Steam", ["Updating Steam…", "Show Steam"]),
    ("session-starting", "Checking game files", ["Checking game files…", "Show Steam"]),
    ("session-arenanet", "Starting Guild Wars 2", ["Starting Guild Wars 2…"]), ("session-loading", "Loading", ["Loading…", "Show Steam"]),
    ("session-playing", "Playing", ["Bring to front"] + quiet), ("session-closing", "Steam is closing", ["Steam is closing…"] + quiet),
  ]
  for (state, label, buttons) in states {
    let s = gw2Stage(installer(state)), shown = s.screen.stage
    guard shown.status.label == label, s.buttons.map(\.title) == buttons else {
      stageFail("\(state) shows \(shown.status.label), \(s.buttons.map(\.title)), not \(label), \(buttons)")
    }
    let text = [shown.status.label, "\(shown.header)", shown.bodyText ?? "", shown.footnoteText ?? "", shown.progress?.detail ?? ""]
      + shown.summaryChips.map(\.text) + (shown.progress?.steps.map(\.title) ?? [])
    if let named = text.first(where: { $0.range(of: "DXMT|Mullion|Metal|Vsync", options: [.regularExpression, .caseInsensitive]) != nil }) {
      stageFail("\(state) names the driver: \(named)")
    }
  }
  let moved = gw2Stage(installer("ready"), place: .diskImage)
  guard moved.buttons.map(\.title) == ["Quit"] else { stageFail("the app on its disk image shows \(moved.buttons.map(\.title))") }
  let waiting = gw2Stage(installer("move-waiting"))
  waiting.button("Start fresh…")()
  guard waiting.navigation.activeDrawer == .settings, waiting.navigation.selectedSettingsTabID == SettingsTab.help.rawValue else {
    stageFail("Start fresh doesn't open Settings")
  }
}

extension GW2Stage {
  var testModal: LauncherModal? { snapshot(legal: LauncherLegalModel(sectionTitle: "", notices: []), releases: .gw2(installed: "0.3.0", offered: nil)).modal }
}

// MARK: - The Settings drawer's handlers

extension GW2Stage {
  func row(_ id: String) -> LauncherSettingsRow? {
    settingsModel.tabs.flatMap(\.sections).flatMap(\.rows).first { $0.id == id }
  }
  func rows(_ tab: SettingsTab) -> [String] {
    settingsModel.tabs.first { $0.id == tab.rawValue }?.sections.flatMap(\.rows).map(\.id) ?? []
  }
  // Presses a row: a switch to its other side, a menu to choice, a button. false: it can't be pressed
  func press(_ id: String, _ choice: String = "") -> Bool {
    switch row(id)?.kind {
    case .toggle(let isOn, true, let change)?: change(!isOn)
    case .menu(_, _, true, let select)?: select(choice)
    case .action(_, .idle, let tap)?: tap()
    default: return false
    }
    return true
  }
}

@MainActor
func checkSettings() async {
  func fail(_ message: String) -> Never {
    print("FAIL the Settings drawer: \(message)")
    exit(1)
  }
  func drawer(_ extra: [String: String] = [:], state: String = "ready") -> GW2Stage {
    gw2Stage(installer(state), settings: settings(extra))
  }

  // Which rows each tab has, and when
  let game = ["route", "steambg", "quitsteam", "launchopts", "quitAfterLaunch", "rawmouse", "mousespeed"]
  let display = ["retina", "fpscap", "metalfx", "nativefs", "launcher", "uiscale", "ncpu", "jobwakes", "eventpool", "fastlocks"]
  let addons = ["arcdps", "reshade", "blishhud", "reshade-import"]
  let help = ["hud", "debug", "collect-logs", "reset-shaders", "reinstall-engine"]
  let moved = ["origin": "moved", "move_game": "here", "rollback_version": "0.1.4"]
  let tabs: [(SettingsTab, [String: String], [String])] = [
    (.game, [:], game), (.game, ["route": "arenanet"], game.filter { !["steambg", "quitsteam"].contains($0) }),
    (.game, ["steambg": "off", "rawmouse": "off"], game.filter { !["quitsteam", "mousespeed"].contains($0) }),
    (.display, [:], display),
    (.display, ["uiscale": "on"], display.prefix(6) + ["uiscale_size", "uiscale_sans", "uiscale_cinema"] + display.suffix(4)),
    (.addons, [:], addons), (.addons, ["reshade_folder": NSTemporaryDirectory()], addons.prefix(3) + ["reshade-folder", "reshade-import"]),
    (.help, [:], help), (.help, moved, help + ["rollback", "start-fresh"]),
    (.help, moved.merging(["move_game": "01"]) { $1 }, help + ["start-fresh"]),
    (.help, ["installed": "no", "old_install": "yes", "move_record": ""], help + ["start-fresh"]),
  ]
  for (tab, extra, want) in tabs {
    let got = drawer(extra).rows(tab)
    guard got == want else { fail("\(tab) with \(extra) has \(got), not \(want)") }
  }
  var shown = drawer()
  guard shown.settingsModel.tabs.map(\.title) == ["Game", "Display", "Addons", "Help"] else { fail("its tabs") }
  if let row = shown.settingsModel.tabs.flatMap(\.sections).flatMap(\.rows).first(where: { $0.subtitle != nil }) { fail("\(row.id) has a subtitle") }
  for (check, automatic) in [(true, true), (true, false), (false, false)] {
    shown.updateRows = (check, automatic)
    guard (shown.row("check-updates") != nil, shown.row("updates") != nil) == (check, automatic) else { fail("the update rows") }
  }
  func choices(_ id: String) -> [String] {
    guard case .menu(let options, _, _, _)? = drawer(["uiscale": "on"]).row(id)?.kind else { return [] }
    return options.map { "\($0.id) \($0.label)" }
  }
  guard choices("fpscap") == ["30 30 fps", "45 45 fps", "60 60 fps", "90 90 fps", "120 120 fps", "off Unlimited"],
        choices("uiscale_size") == ["1.5 1.5×", "1.75 1.67×", "1.8 1.83×", "2.0 2.06×"],
        choices("launcher") == ["off Off", "1.5 1.5×", "1.75 1.75×", "2 2×"] else { fail("a menu's choices") }

  // What can't change now, and the reason under it
  let blish = ["blishhud": "on", "blishhud_state": "on", "nativefs_state": "off:Blish HUD can't show over the game in a Space of its own. Turn Blish HUD off first."]
  let blocked: [(String, [String: String], String?)] = [
    ("nativefs", blish, "Turn off Blish HUD first."), ("nativefs", ["running": "yes"], nil), ("arcdps", ["running": "yes"], nil),
    ("reset-shaders", ["running": "yes"], nil), ("retina", ["installed": "no"], nil),
    ("launcher", ["retina": "off", "launcher_state": "off:Needs Retina, which is off."], "Turn on Retina resolution first."),
    ("jobwakes", ["jobwakes_state": "off:My Wine build in this app (jdrly/wine d831f808236) doesn't have this switch."], "Not in this build."),
    ("arcdps", ["arcdps_state": "foreign", "arcdps_foreign": "d3d11.dll"], "Another d3d11.dll is in the game folder. Remove it first."),
    ("arcdps", ["addons_layout": "exclusive", "arcdps_state": "foreign", "reshade": "on", "reshade_state": "on"], "Turn off ReShade first."),
    ("reshade", ["reshade_state": "blocked", "reshade_blocker": "d3d11.dll dxgi.dll"],
     "Another addon's d3d11.dll and dxgi.dll are in the game folder. Remove them first."),
    ("blishhud", ["blishhud_state": "foreign"], "Your own Blish HUD is in C:\\Blish HUD. Remove it first."),
  ]
  for (id, extra, why) in blocked {
    let s = drawer(extra)
    guard s.row(id)?.error == why, !s.press(id), s.flow.question == nil else { fail("\(id) with \(extra): \(s.row(id)?.error ?? "no reason")") }
  }

  // The old window's panes, until a tab was open here
  let defaults = UserDefaults(suiteName: "gw2om-render-\(UUID().uuidString)")!
  for (pane, tab) in [("graphics", SettingsTab.display), ("performance", .display), ("interface", .display), ("game", .game), ("mouse", .game),
                      ("updates", .help), ("troubleshooting", .help), ("", .game)] {
    defaults.set(pane, forKey: SettingsView.selectedPaneKey)
    guard SettingsTab.last(in: defaults) == tab else { fail("the pane \(pane) opens \(SettingsTab.last(in: defaults))") }
  }
  defaults.set("addons", forKey: SettingsTab.lastKey)
  guard SettingsTab.last(in: defaults) == .addons else { fail("the last tab") }

  // Every change through a script that, as gw2om.sh, refuses one that comes while another runs
  let conf = ["installed": "yes", "running": "no", "route": "steam", "retina": "on", "hud": "off", "fpscap": "off", "launchopts": "",
              "arcdps": "off", "arcdps_state": "off", "nativefs": "on", "blishhud": "off", "blishhud_state": "off"]
  let locked = #"mkdir "$d/lock" 2>/dev/null || { echo "@error Another install is running."; exit 1; }; sleep 0.2; "#
  func backend() async -> FakeBackend {
    let b = FakeBackend(installer("ready").status, [
      "settings": #"cat "$d/conf""#,
      "set": locked + #"""
        if [ -e "$d/refuse-$2" ]; then echo "@error No room for $2.$([ "$2" != launchopts ] || echo " $3")"; else
        { grep -v "^$2=" "$d/conf"; echo "$2=$3"; } >"$d/conf.new"; mv "$d/conf.new" "$d/conf"; echo "@done $2"; fi; rmdir "$d/lock"
        """#,
      "reset-shaders": locked + #"echo "@done Empty."; rmdir "$d/lock""#,
      "reinstall-engine": locked + #"echo "@error No network."; rmdir "$d/lock""#,
      "reshade": locked + #"[ "$2" = use ] || echo "@preset Golden Hour.ini"; echo "@done Did $2"; rmdir "$d/lock""#,
    ])
    b.set(conf, file: "conf")
    b.stage.settings.reload()
    await b.until("the settings") { b.stage.settings.loaded }
    b.stage.navigation.openSettings()
    return b
  }

  // Changes in a row all stay, in order. A refused one goes back alone and its row says why
  do {
    let b = await backend(), s = b.stage.settings
    guard b.stage.press("retina"), b.stage.press("fpscap", "60"), b.stage.press("fpscap", "90"), b.stage.press("reset-shaders") else { fail("a press") }
    b.stage.flow.question?.action()
    guard s.values["retina"] == "off", s.values["fpscap"] == "90", s.saving, !b.stage.press("hud") else { fail("a change doesn't show at once") }
    await b.until("the changes") { !s.saving && s.action == nil }
    try? await Task.sleep(for: .milliseconds(400))
    guard s.error == nil, s.values["retina"] == "off", s.values["fpscap"] == "90", s.finished == "reset-shaders",
          b.calls("set") == ["set retina off", "set fpscap 60", "set fpscap 90"] else { fail("changes in a row: \(b.calls("set")), \(s.error ?? "no error")") }
    _ = FileManager.default.createFile(atPath: b.dir.appendingPathComponent("refuse-hud").path, contents: nil)
    guard b.stage.press("hud"), b.stage.press("retina") else { fail("a press after the action") }
    await b.until("the refusal") { !s.saving }
    guard s.values["hud"] == "off", s.values["retina"] == "on", b.stage.row("hud")?.error == "No room for hud.", b.stage.row("retina")?.error == nil else {
      fail("a refused change: \(s.values), \(s.error ?? "no error")")
    }
    // (gw2om.sh repeats the options it refuses)
    _ = FileManager.default.createFile(atPath: b.dir.appendingPathComponent("refuse-launchopts").path, contents: nil)
    s.set("launchopts", "@done -x")
    await b.until("the refused options") { !s.saving }
    guard b.stage.row("launchopts")?.error == "No room for launchopts. @done -x", s.values["launchopts"] == "" else { fail("refused options count as saved") }
    guard b.stage.press("reinstall-engine") else { fail("Reinstall") }
    b.stage.flow.question?.action()
    await b.until("the reinstall") { s.action == nil }
    guard b.stage.row("reinstall-engine")?.error == "No network.", s.finished == nil else { fail("a failed action") }
    b.remove()
  }

  // An addon goes in only after a yes, which names the fullscreen Space it takes away. Without its
  // @done the switch goes back
  do {
    let b = await backend(), s = b.stage.settings
    guard b.stage.press("blishhud"), let ask = b.stage.testModal, ask.primaryAction.title == "Cancel", case .message(let text) = ask.body,
          text.contains("turns off Fullscreen in its own Space") else { fail("Blish HUD's question") }
    ask.primaryAction.action()
    guard b.stage.testModal == nil, b.calls("set").isEmpty, s.values["blishhud"] == "off", b.stage.press("blishhud") else { fail("Cancel turns Blish HUD on") }
    b.stage.testModal?.secondaryAction?.action()
    guard s.blishhud.working, !b.stage.press("arcdps"), !b.stage.press("retina") else { fail("rows next to an addon at work") }
    await b.until("Blish HUD") { !s.addonWorking }
    guard s.values["blishhud"] == "on", b.calls("set") == ["set blishhud on"] else { fail("Blish HUD: \(b.calls("set"))") }
    _ = FileManager.default.createFile(atPath: b.dir.appendingPathComponent("refuse-arcdps").path, contents: nil)
    guard b.stage.press("arcdps") else { fail("arcdps") }
    b.stage.testModal?.secondaryAction?.action()
    await b.until("arcdps") { !s.addonWorking }
    guard s.values["arcdps"] == "off", b.stage.row("arcdps")?.error == "No room for arcdps." else { fail("arcdps stays on after its error") }
    // One preset in an import: its report with the question, then the answer
    s.importReshade([URL(fileURLWithPath: "/x/Golden Hour.ini")])
    await b.until("the import") { s.importedPreset != nil }
    guard let use = b.stage.testModal, use.body == .message("Did import\n\nGolden Hour.ini loads the next time you start the game.") else { fail("the preset's question") }
    use.secondaryAction?.action()
    await b.until("the preset") { s.reshadeReport != nil }
    guard b.stage.testModal?.body == .message("Did use"), b.calls("reshade") == ["reshade import /x/Golden Hour.ini", "reshade use Golden Hour.ini"] else {
      fail("the preset: \(b.calls("reshade"))")
    }
    b.remove()
  }
}

// MARK: - The stage's pictures

// The stage in every state, through the host the app's window will use
@MainActor
func renderStage(_ dir: URL) async {
  let legal = LauncherLegalModel.gw2()
  let large = CGSize(width: 1100, height: 700), small = CGSize(width: 760, height: 540)
  let states: [(String, String, CGSize, @MainActor (GW2Stage) -> Void)] = [
    ("checking", "ready", large, { $0.flow.installer.status = [:] }),
    ("choose", "choose", large, { _ in }),
    ("choose-small", "choose", small, { _ in }),
    ("arenanet", "arenanet", large, { _ in }),
    ("arenanet-drop", "arenanet", large, { $0.flow.installer.setupCheck = nil }),
    ("existing", "existing", large, { _ in }),
    ("existing-small", "existing", small, { _ in }),
    ("existing-none", "existing-none", large, { _ in }),
    ("failed", "failed", large, { _ in }),
    ("old-macos", "fresh-old-macos-26-5", large, { _ in }),
    ("installing", "installing", large, { _ in }),
    ("installing-small", "installing", small, { _ in }),
    ("importing", "importing", large, { _ in }),
    ("waiting", "waiting", large, { _ in }),
    ("waiting-no-steam", "waiting-no-steam-install", large, { _ in }),
    ("uninstalling", "uninstalling", large, { _ in }),
    ("move-waiting", "move-waiting", large, { _ in }),
    ("moving", "moving", large, { _ in }),
    ("move-failed", "move-failed", large, { _ in }),
    ("moved", "moved", large, { _ in }),
    ("rolled-back", "rolled-back", large, { _ in }),
    ("moving-in", "moving-in", large, { _ in }),
    ("engine-waiting", "engine-waiting", large, { _ in }),
    ("engine-updating", "engine-updating", large, { _ in }),
    ("engine-failed", "engine-failed", large, { _ in }),
    ("ready", "ready", large, { _ in }),
    ("ready-small", "ready", small, { _ in }),
    ("ready-repair", "ready-repair", large, { _ in }),
    ("closing", "session-closing", large, { _ in }),
    ("starting", "session-starting", large, { _ in }),
    ("starting-small", "session-starting", small, { _ in }),
    ("starting-signing-in", "session-signing-in", large, { _ in }),
    ("starting-arenanet", "session-arenanet", large, { _ in }),
    ("starting-loading", "session-loading", large, { _ in }),
    ("playing", "session-playing", large, { _ in }),
    ("playing-small", "session-playing", small, { _ in }),
    ("blocked", "choose", large, { $0.flow.blocked = .init(title: "Can't install now", message: "Steam is running. Quit Steam first (Steam › Exit).") }),
    ("copy", "existing", large, { $0.flow.confirmCopy = $0.flow.installer.chosenGame }),
    ("uninstall", "ready", large, { $0.flow.confirmUninstall = true }),
    ("rollback", "rolled-back", large, { $0.flow.showRollback = true }),
    ("log", "failed", large, { $0.flow.installer.log = ["▸ Checking your Mac", "▸ Downloading the engine", "✕ The download failed (curl status 6)."]; $0.flow.showLog = true }),
    ("collecting-logs", "ready", large, { $0.logs.busy = true }),
  ]
  let queue = RenderQueue()
  for (name, state, size, adjust) in states {
    let shown = gw2Stage(installer(state))
    adjust(shown)
    // (.picture: the kit's spinners and bars stand still)
    await queue.draw(LauncherHostGW2(stage: shown, offer: Updates.Offer(), legal: legal).environment(\.kitChrome, .picture),
                     size: size, dark: true, chrome: false, to: dir.appendingPathComponent("stage-\(name).png"))
  }
  let blocked = gw2Stage(installer("ready"), place: .diskImage)
  await queue.draw(LauncherHostGW2(stage: blocked, offer: Updates.Offer(), legal: legal).environment(\.kitChrome, .picture),
                   size: large, dark: true, chrome: false, to: dir.appendingPathComponent("stage-disk-image.png"))
  await queue.finish()
}

// Settings' four tabs through the same host, with what blocks a row, the addons at work and the
// questions, and each tab with more contrast and without transparency
@MainActor
func renderSettings(_ dir: URL) async {
  let legal = LauncherLegalModel.gw2()
  let folder = ["reshade_folder": dir.path]
  let moved = ["origin": "moved", "move_game": "here", "rollback_version": "0.1.4"]
  let report = "Added 1 preset to Presets, 148 shader files to Shaders/Golden Hour and 12 images to Textures/Golden Hour. "
    + "This preset uses 14 effects. 2 are missing: qUINT_mxao.fx and qUINT_lightroom.fx."
  let plain: @MainActor (GW2Stage) -> Void = { _ in }
  let states: [(String, SettingsTab, [String: String], @MainActor (GW2Stage) -> Void)] = [
    ("game", .game, ["launchopts": "-maploadinfo", "mousespeed_state": "ok"], plain),
    ("game-arenanet", .game, ["route": "arenanet", "rawmouse": "off"], plain),
    ("game-refused", .game, [:], { $0.settings.fail("launchopts", "Use up to 200 letters, digits, spaces and - _ . : = , / + only.") }),
    ("display", .display, ["fpscap": "60"], plain),
    ("display-larger", .display, ["uiscale": "on", "uiscale_addon": "on", "launcher": "1.75"], plain),
    ("display-blocked", .display, blishhudOn.merging(["retina": "off", "launcher_state": "off:Needs Retina, which is off.",
                                                      "uiscale_addon": "foreign"]) { $1 }, plain),
    ("display-running", .display, ["running": "yes"], plain),
    ("display-ask-larger", .display, [:], { _ = $0.press("uiscale") }),
    ("addons", .addons, folder, plain),
    ("addons-on", .addons, blishhudOn.merging(folder) { $1 }.merging(["arcdps": "on", "arcdps_state": "on", "reshade": "on", "reshade_state": "on"]) { $1 }, plain),
    ("addons-downloading", .addons, ["reshade": "on"], { s in
      s.settings.reshade.working = true
      s.settings.reshade.progress = .init(label: "ReShade", done: 1_650_000, total: 4_075_064)
    }),
    ("addons-blocked", .addons, ["arcdps_state": "foreign", "arcdps_foreign": "d3d11.dll", "reshade_state": "blocked",
                                 "reshade_blocker": "d3d11.dll dxgi.dll", "blishhud_state": "foreign"], plain),
    ("addons-ask-arcdps", .addons, [:], { _ = $0.press("arcdps") }),
    ("addons-ask-reshade", .addons, [:], { _ = $0.press("reshade") }),
    ("addons-ask-blishhud", .addons, ["nativefs": "on"], { _ = $0.press("blishhud") }),
    ("addons-ask-preset", .addons, folder, { $0.settings.reshadeReport = report; $0.settings.importedPreset = "Golden Hour.ini" }),
    ("addons-report", .addons, folder, { $0.settings.reshadeReport = report }),
    ("help", .help, ["updates": "on"], plain),
    ("help-moved", .help, moved, plain),
    ("help-working", .help, [:], { $0.settings.action = "reset-shaders"; $0.logs.busy = true }),
    ("help-not-installed", .help, ["installed": "no", "old_install": "yes", "move_record": ""], plain),
    ("help-ask-shaders", .help, [:], { _ = $0.press("reset-shaders") }),
    ("help-ask-engine", .help, [:], { _ = $0.press("reinstall-engine") }),
    ("help-ask-rollback", .help, moved, { _ = $0.press("rollback") }),
    ("help-ask-start-fresh", .help, moved, { _ = $0.press("start-fresh") }),
    ("help-rolled-back", .help, moved, { $0.settings.rolledBack = true }),
  ]
  let large = CGSize(width: 1100, height: 700), small = CGSize(width: 760, height: 540)
  let queue = RenderQueue()
  for (name, tab, values, adjust) in states {
    var shown = gw2Stage(installer("ready"), settings: settings(values))
    // (a release's rows, whatever version the pictures show)
    shown.updateRows = (check: true, automatic: true)
    adjust(shown)
    shown.navigation.openSettings(tabID: tab.rawValue)
    var variants: [(String, CGSize, ColorSchemeContrast, Bool)] = [("", large, .standard, false)]
    if name == tab.rawValue {
      variants += [("-small", small, .standard, false), ("-contrast", large, .increased, false), ("-opaque", large, .standard, true)]
    }
    for (variant, size, contrast, opaque) in variants {
      await queue.draw(LauncherHostGW2(stage: shown, offer: Updates.Offer(), legal: legal)
                         .environment(\.kitChrome, .picture)
                         .environment(\._colorSchemeContrast, contrast)
                         .environment(\._accessibilityReduceTransparency, opaque),
                       size: size, dark: true, chrome: false, to: dir.appendingPathComponent("drawer-\(name)\(variant).png"))
    }
  }
  await queue.finish()
}

// MARK: - The About panel

struct AboutRender: View {
  let options: [NSApplication.AboutPanelOptionKey: Any]
  var body: some View {
    VStack(spacing: 6) {
      Image(nsImage: NSImage(contentsOf: Brand.resources.appendingPathComponent("AppIcon.icns")) ?? NSImage())
        .resizable().frame(width: 64, height: 64)
        .padding(.top, 34)
      Text(options[.applicationName] as? String ?? "?").font(.system(size: 14, weight: .bold))
      Text("Version \(options[.applicationVersion] as? String ?? "?")").font(.system(size: 10))
        .foregroundStyle(.secondary)
      Credits(text: options[.credits] as? NSAttributedString ?? NSAttributedString())
        .frame(width: 260)
        .padding(.top, 8)
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color(nsColor: .windowBackgroundColor))
  }

  struct Credits: NSViewRepresentable {
    let text: NSAttributedString
    func makeNSView(context: Context) -> NSTextField {
      let field = NSTextField(labelWithAttributedString: text)
      field.maximumNumberOfLines = 0
      field.preferredMaxLayoutWidth = 260
      return field
    }
    func updateNSView(_ field: NSTextField, context: Context) {}
  }
}
