// Headless renders of GW2 on Mac's windows, for reviews and the comparison with the approved
// design (its exports, when given). Compiled with the app's sources (-D GW2_RENDER, which drops the
// app's own entry point) by scripts/ui-render.sh. No window is ever shown: each view is hosted
// in an NSHostingView inside a borderless window that is never ordered on screen, and drawn with
// cacheDisplay at 2x into a PNG. The app never activates (activation policy .prohibited). The
// installer state is made up here; nothing runs gw2om.sh (GW2OM_RENDER=1 keeps Settings from
// reloading).
//
//   ui-render <out dir> [<design exports dir>]   PNGs of every state, light and dark; with the
//                                                exports, compare-*.png: the design | the render

import AppKit
import Sparkle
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
      Brand.registerFonts()
      Task { @MainActor in
        await renderAll(URL(fileURLWithPath: out), exports: args.count > 1 ? URL(fileURLWithPath: args[1]) : nil)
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
    "version": "0.1.2", "engine": "cx-26.3.0-8", "engine_title": "CrossOver 26.3 · Wine 11", "rosetta": "yes",
    "arch": "arm64", "installed": "yes", "installed_version": "0.1.2", "engine_installed": "yes", "graphics": "yes",
    "gamemode": "yes", "route": "steam", "steam": "yes", "game": "yes", "stage": "finished",
    "disk_free": "412000000000", "disk_needed": "75000000000", "busy": "none", "uiscale": "off",
  ]
  i.route = .steam
  switch state {
  case "choose":
    // as the design: the engine and the bottle are there (an earlier run), the game is not, the
    // disk is short
    st["game"] = "no"; st["stage"] = "none"; st["steam"] = "no"; st["route"] = ""
    st["disk_free"] = "62000000000"
  case "ready-update":
    // just updated from 0.1.0: the engine has 0.1.0's pieces, the next Play puts the new ones in
    st["graphics"] = "update"; st["installed_version"] = "0.1.0"
  case "macos-27", "macos-27-existing":
    // 0.1.x on macOS 27: the notice for 0.3.0 in place of What it does
    if state == "macos-27-existing" {
      let e = installer("existing")
      st = e.status; i.route = e.route; i.scanned = true; i.gameFolders = e.gameFolders; i.chosenGame = e.chosenGame
    }
    st["macos"] = "27.2"; st["next_version"] = "0.3.0"
  case "fresh":
    st = st.merging(["installed": "no", "engine_installed": "no", "graphics": "no", "gamemode": "no", "game": "no",
                     "stage": "none", "steam": "no", "route": "", "installed_version": ""]) { $1 }
  case "arenanet":
    st = st.merging(["installed": "no", "engine_installed": "no", "graphics": "no", "gamemode": "no", "game": "no",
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
  case "waiting":
    st["game"] = "no"; st["stage"] = "waiting_game"
    i.operation = .install
    i.phase = .waitingForGame
    i.stepIndex = 3
    i.progress = .init(label: "Guild Wars 2", done: 21_400_000_000, total: 58_900_000_000)
  case "failed":
    st["game"] = "no"; st["stage"] = "none"; st["route"] = ""; st["installed"] = "no"; st["engine_installed"] = "no"
    st["graphics"] = "no"; st["gamemode"] = "no"
    i.phase = .failed(.install, "The download of the Wine engine failed (curl status 6). Check your internet connection and try again.")
  case "existing", "existing-copy", "existing-none", "importing":
    // Game files I already have: what a scan of other Wine apps found
    st = st.merging(["installed": "no", "engine_installed": "no", "graphics": "no", "gamemode": "no", "game": "no",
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
    i.phase = .succeeded(.install, "Guild Wars 2 is ready: its files were cloned from CrossOver · Steam (no extra space), "
                         + "with your game settings. Steam may check the files at the first Play. Press Play.")
  case "move-back", "move-back-waiting", "move-back-blocked", "move-back-other", "moving-back", "move-back-failed":
    // GW2 on Mac 0.2's install on this Mac, none here (gw2om.sh status: move_back)
    st = st.merging(["installed": "no", "engine_installed": "no", "graphics": "no", "gamemode": "no", "game": "no",
                     "stage": "none", "steam": "no", "route": "", "installed_version": "", "disk_free": "62000000000",
                     "move_back": "yes", "move_back_route": "steam", "move_back_bottle": "fresh", "move_back_why": "",
                     "move_back_busy": "none", "move_back_wait": "", "move_back_disk_needed": "3072000000"]) { $1 }
    switch state {
    case "move-back-waiting":
      st["move_back_busy"] = "steam"
      st["move_back_wait"] = "Steam is running in GW2 on Mac 0.2. Quit Steam there first (Steam > Exit)."
    case "move-back-blocked":
      // (the longest of the sentences)
      st["move_back"] = "blocked"
      st["move_back_why"] = "GW2 on Mac 0.2's Steam keeps its games in another library folder (Z:\\Volumes\\Games\\SteamLibrary), "
        + "and GW2 on Mac moves only Steam's own. Move Guild Wars 2 into Steam's own library in GW2 on Mac 0.2 first "
        + "(Properties › Installed Files › Move install folder)."
    case "move-back-other": i.installAnotherWay = true
    case "moving-back":
      i.operation = .moveBack
      i.phase = .working(.moveBack)
      i.stepIndex = 3
    case "move-back-failed":
      i.operation = .moveBack
      i.phase = .failed(.moveBack, "Steam started in GW2 on Mac 0.2 while the move ran, so the move stopped and undid what it had done.")
    default: break
    }
  case "moved-back":
    st["origin"] = "move"
    i.operation = .moveBack
    i.phase = .succeeded(.moveBack, "Guild Wars 2 moved from GW2 on Mac 0.2, on this disk, with your settings and addons "
                         + "(arcdps, ReShade with your presets). Steam may ask you to sign in once. Press Play.")
  case "uninstalling":
    i.operation = .uninstall
    i.phase = .working(.uninstall)
    i.stepIndex = 1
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
           "limiter_hint": "no", "limiter_value": "", "detail": "", "progress": "", "game_elapsed": ""]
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
    stage = .playing; v["game"] = "yes"; v["game_elapsed"] = "72"; v["limiter_hint"] = "yes"; v["limiter_value"] = "60"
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
             "warm": "on", "coolworkers": "off", "fastlocks": "on", "ncpu": "8", "uiscale": "off", "uiscale_state": "off",
             "uiscale_size": "1.75", "uiscale_sans": "on", "uiscale_cinema": "on", "gamemode": "on", "launchopts": "",
             "route": "steam", "updates": "off", "debug": "off", "steambg": "on", "quitsteam": "on", "cpus": "12",
             "steam_login": "no", "rawmouse": "on", "mousespeed": "1", "nativefs": "off", "nativefs_state": "ok",
             "blishhud": "off", "blishhud_state": "off", "blishhud_version": "1.3.2", "arcdps": "off", "arcdps_state": "off",
             "arcdps_foreign": "", "reshade": "off", "reshade_state": "off", "reshade_version": "6.8.0",
             "reshade_dll": "", "reshade_blocker": "", "reshade_folder": "", "addons_layout": "together"].merging(extra) { $1 })
  return s
}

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
    s.blishhud.progress = .init(label: "Wine Mono", done: 21_000_000, total: 85_504_000)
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
    ("main-ready-update-light", "ready-update", false, nil),
    ("main-macos-27-light", "macos-27", false, nil),
    ("main-macos-27-dark", "macos-27", true, nil),
    ("main-macos-27-existing-light", "macos-27-existing", false, nil),
    ("main-choose-dark", "choose", true, nil),
    ("main-installing-dark", "installing", true, nil),
    ("main-fresh-light", "fresh", false, nil),
    ("main-arenanet-light", "arenanet", false, nil),
    ("main-waiting-dark", "waiting", true, nil),
    ("main-waiting-light", "waiting", false, nil),
    ("main-failed-light", "failed", false, nil),
    ("main-uninstalling-light", "uninstalling", false, nil),
    ("main-existing-light", "existing", false, nil),
    ("main-existing-dark", "existing", true, nil),
    ("main-existing-copy-light", "existing-copy", false, nil),
    ("main-existing-none-light", "existing-none", false, nil),
    ("main-arenanet-dark", "arenanet", true, nil),
    ("main-importing-light", "importing", false, nil),
    ("main-imported-light", "imported", false, nil),
    ("main-move-back-light", "move-back", false, nil),
    ("main-move-back-dark", "move-back", true, nil),
    ("main-move-back-waiting-light", "move-back-waiting", false, nil),
    ("main-move-back-blocked-light", "move-back-blocked", false, nil),
    ("main-move-back-blocked-dark", "move-back-blocked", true, nil),
    ("main-move-back-other-light", "move-back-other", false, nil),
    ("main-moving-back-light", "moving-back", false, nil),
    ("main-move-back-failed-light", "move-back-failed", false, nil),
    ("main-moved-back-light", "moved-back", false, nil),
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
    "session-steam-update": .starting]
  for (state, want) in panels where installer(state).panel != want {
    print("FAIL \(state): the panel is \(installer(state).panel), not \(want)")
    exit(1)
  }
  // the move back from GW2 on Mac 0.2: offered in place of the install routes until the player wants
  // another way, with its own disk need; its steps; and gone once the game is here
  do {
    let offered = installer("move-back"), other = installer("move-back-other"), blocked = installer("move-back-blocked")
    let moving = installer("moving-back"), moved = installer("moved-back")
    var why = ""
    if case .blocked(let reason) = blocked.moveBack { why = reason }
    guard offered.panel == .choose, offered.offersMoveBack, offered.moveBack == .offered, offered.diskNeeded == 3_072_000_000,
          !offered.diskLow, !other.offersMoveBack, other.diskNeeded == 75_000_000_000, other.diskLow,
          blocked.offersMoveBack, why.hasPrefix("GW2 on Mac 0.2's Steam keeps"),
          case .waiting = installer("move-back-waiting").moveBack, moving.panel == .installing, moving.steps.count == 5,
          Installer.moveBackSteps(.arenanet, newBottle: true).count == 4, moved.panel == .ready, !moved.offersMoveBack,
          installer("choose").moveBack == nil else {
      print("FAIL the move back from GW2 on Mac 0.2: the window's model")
      exit(1)
    }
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
      let (hosting, win) = makeAppWindow(title: "GW2 on Mac", size: size,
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
      let (hosting, win) = makeAppWindow(title: "GW2 on Mac", size: size,
                                         rootView: MainView(installer: live, settings: settings()))
      let transitions: [(String, CGSize, @MainActor () -> Void)] = [
        ("existing", size, {
          let src = installer("existing")
          live.status = src.status; live.route = src.route; live.gameFolders = src.gameFolders
          live.chosenGame = src.chosenGame; live.phase = src.phase; live.session = nil
        }),
        ("move-back", size, {
          let src = installer("move-back")
          live.status = src.status; live.phase = src.phase; live.session = nil
        }),
        ("move-back-blocked", size, {
          live.status = installer("move-back-blocked").status
        }),
        ("moving-back", size, {
          let src = installer("moving-back")
          live.status = src.status; live.operation = src.operation; live.phase = src.phase; live.stepIndex = src.stepIndex
        }),
        ("failed", CGSize(width: 1120, height: 760), {
          let src = installer("failed")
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
      let (hosting, win) = makeAppWindow(title: "GW2 on Mac Settings", size: settingsSize,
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
  for (name, state, dark, design) in mains {
    let rep = await render(MainView(installer: installer(state), settings: settings()), size: size, dark: dark)
    write(rep, dir.appendingPathComponent(name + ".png"))
    if let exports, let design { compare(design: exports.appendingPathComponent(design), render: rep,
                                         to: dir.appendingPathComponent("compare-" + name + ".png")) }
  }
  for pane in SettingsPane.allCases {
    for dark in [false, true] where !dark || [.performance, .interface, .game, .mouse].contains(pane) {
      UserDefaults.standard.set(pane.rawValue, forKey: SettingsView.selectedPaneKey)
      let name = "settings-\(pane.rawValue)-\(dark ? "dark" : "light")"
      let rep = await render(SettingsView(settings: settings()), size: SettingsView.designSize, dark: dark)
      write(rep, dir.appendingPathComponent(name + ".png"))
      if let exports, pane == .performance, !dark {
        compare(design: exports.appendingPathComponent("4-settings-performance.png"), render: rep,
                to: dir.appendingPathComponent("compare-" + name + ".png"))
      }
    }
  }
  // arcdps in the Interface pane: on, downloading, another addon's d3d11.dll in its place, just placed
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
    write(await render(SettingsView(settings: s), size: SettingsView.designSize, dark: dark),
          dir.appendingPathComponent("settings-interface-arcdps-\(name)-\(dark ? "dark" : "light").png"))
  }
  for dark in [false, true] {
    let sheet = InterfaceWarning(isPresented: .constant(true)) {}
    write(await render(sheet, size: CGSize(width: 460, height: 300), dark: dark, chrome: false),
          dir.appendingPathComponent("sheet-interface-warning-\(dark ? "dark" : "light").png"))
    let arcSheet = AddonWarning.arcdps(isPresented: .constant(true)) {}
    write(await render(arcSheet, size: CGSize(width: 460, height: 248), dark: dark, chrome: false),
          dir.appendingPathComponent("sheet-arcdps-warning-\(dark ? "dark" : "light").png"))
    let reshadeSheet = AddonWarning.reshade(isPresented: .constant(true), version: "6.8.0") {}
    write(await render(reshadeSheet, size: CGSize(width: 460, height: 278), dark: dark, chrome: false),
          dir.appendingPathComponent("sheet-reshade-warning-\(dark ? "dark" : "light").png"))
    let blishhudSheet = AddonWarning.blishhud(isPresented: .constant(true), version: "1.3.2") {}
    write(await render(blishhudSheet, size: CGSize(width: 460, height: 278), dark: dark, chrome: false),
          dir.appendingPathComponent("sheet-blishhud-warning-\(dark ? "dark" : "light").png"))
    let presetSheet = AddonWarning.preset(isPresented: .constant(true), name: "Golden Hour.ini") {}
    write(await render(presetSheet, size: CGSize(width: 460, height: 172), dark: dark, chrome: false),
          dir.appendingPathComponent("sheet-reshade-preset-\(dark ? "dark" : "light").png"))
  }
  // Blish HUD in the Interface pane, in a window tall enough for the notes under the addons, and the
  // Native fullscreen it holds off in the Game pane
  let tall = CGSize(width: 780, height: 620)
  for (name, values, adjust) in blishhudStates {
    for dark in [false, true] {
      let s = settings(values)
      adjust(s)
      write(await render(SettingsView(settings: s), size: tall, dark: dark),
            dir.appendingPathComponent("settings-interface-blishhud-\(name)-\(dark ? "dark" : "light").png"))
    }
  }
  UserDefaults.standard.set(SettingsPane.game.rawValue, forKey: SettingsView.selectedPaneKey)
  for dark in [false, true] {
    write(await render(SettingsView(settings: settings(blishhudOn)), size: tall, dark: dark),
          dir.appendingPathComponent("settings-game-blishhud-on-\(dark ? "dark" : "light").png"))
  }
  UserDefaults.standard.set(SettingsPane.interface.rawValue, forKey: SettingsView.selectedPaneKey)
  // A row's line of buttons with two of them, at the pane's width in the narrowest window (the
  // ReShade row's, alone)
  let rowWidth = SettingsView.designSize.width - 214 - 48 + 24
  for dark in [false, true] {
    let row = SettingsGroup {
      SettingRow("ReShade", "Post-processing effects by crosire, drawn over the finished picture. Downloads ReShade 6.8.0 from reshade.me. Open its menu in the game with the Home key (fn + Left Arrow on a MacBook).") {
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
    write(await render(row, size: CGSize(width: rowWidth, height: 160), dark: dark, chrome: false),
          dir.appendingPathComponent("row-two-buttons-\(dark ? "dark" : "light").png"))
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
    write(await render(SettingsView(settings: s), size: SettingsView.designSize, dark: dark),
          dir.appendingPathComponent("settings-interface-reshade-\(name)-\(dark ? "dark" : "light").png"))
  }
  // The update window when Sparkle finds no update, on macOS 26.3: the usual line, and the one for
  // a newer version that needs macOS 26.4 (a model check: without the reason "system is too old",
  // the feed's item or its minimum, the usual line stays), and on macOS 27 the one for 0.3.0
  let macOS = OperatingSystemVersion(majorVersion: 26, minorVersion: 3, patchVersion: 0)
  let usual = UserDriver.notFound(version: "0.1.5", reason: .onLatestVersion, latest: "0.1.5", minimum: "26.0", macOS: macOS)
  let tooOld = UserDriver.notFound(version: "0.1.5", reason: .systemIsTooOld, latest: "0.2.0", minimum: "26.4", macOS: macOS)
  let fallbacks = [
    UserDriver.notFound(version: "0.1.5", reason: nil, latest: "0.2.0", minimum: "26.4", macOS: macOS),
    UserDriver.notFound(version: "0.1.5", reason: .systemIsTooOld, latest: nil, minimum: "26.4", macOS: macOS),
    UserDriver.notFound(version: "0.1.5", reason: .systemIsTooOld, latest: "0.2.0", minimum: nil, macOS: macOS),
    UserDriver.notFound(version: "0.1.5", reason: .systemIsTooOld, latest: "0.2.0", minimum: "", macOS: macOS),
  ]
  let patch = UserDriver.notFound(version: "0.1.5", reason: .systemIsTooOld, latest: "0.2.0", minimum: "26.4",
                                  macOS: OperatingSystemVersion(majorVersion: 26, minorVersion: 3, patchVersion: 1))
  // on macOS 27: whatever the reason, unless the feed has a version for a still newer macOS
  let macOS27 = OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 0)
  let next = UserDriver.notFound(version: "0.1.5", reason: .systemIsTooNew, latest: "0.1.6", minimum: "26.0",
                                 macOS: macOS27, next: "0.3.0")
  let nextLatest = UserDriver.notFound(version: "0.1.5", reason: .onLatestVersion, latest: "0.1.5", minimum: "26.0",
                                       macOS: macOS27, next: "0.3.0")
  let nextTooOld = UserDriver.notFound(version: "0.1.5", reason: .systemIsTooOld, latest: "0.3.1", minimum: "27.4",
                                       macOS: macOS27, next: "0.3.0")
  guard next.title == "This macOS needs GW2 on Mac 0.3.0",
        next.message == "GW2 on Mac 0.1.5 is made for macOS 26, and this Mac has macOS 27.2. The update feed has no "
          + "version for this Mac right now. Get 0.3.0 or later from github.com/jdrly/gw2-on-mac/releases.",
        nextLatest == next, nextTooOld.message.hasPrefix("GW2 on Mac 0.3.1 needs macOS 27.4 or later") else {
    print("FAIL the update window's line on macOS 27: \(next), \(nextLatest), \(nextTooOld)")
    exit(1)
  }
  guard usual.title == nil, usual.message == "GW2 on Mac 0.1.5 is the latest version.",
        fallbacks.allSatisfy({ $0 == usual }),
        tooOld.title == "The update needs a newer macOS",
        tooOld.message == "GW2 on Mac 0.2.0 needs macOS 26.4 or later, and this Mac has macOS 26.3. "
          + "Version 0.1.5 keeps working here. "
          + "Update macOS in System Settings › General › Software Update to get it.",
        patch.message.contains("this Mac has macOS 26.3.1.") else {
    print("FAIL the update window's no-update line: \(usual), \(tooOld), \(fallbacks), \(patch)")
    exit(1)
  }
  let icon = NSImage(contentsOf: Brand.resources.appendingPathComponent("AppIcon.icns"))
    ?? NSImage(named: NSImage.applicationIconName)!
  let updates: [(String, (title: String?, message: String), Bool)] = [
    ("update-latest-light", usual, false), ("update-too-old-light", tooOld, false), ("update-too-old-dark", tooOld, true),
    ("update-macos-27-light", next, false)]
  for (name, shown, dark) in updates {
    let model = UpdateModel(currentVersion: "0.1.5", icon: icon)
    model.phase = .upToDate(shown.message)
    model.upToDateTitle = shown.title
    model.onAcknowledge = {}
    // ImageRenderer, not render(): cacheDisplay leaves out the glass button, and the text too on a
    // view without a background of its own
    NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let renderer = ImageRenderer(content: UpdateView(model: model)
      .background(Color(nsColor: .windowBackgroundColor))
      .environment(\.colorScheme, dark ? .dark : .light))
    renderer.scale = 2
    guard let tiff = renderer.nsImage?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else {
      print("FAIL the update window \(name) did not render")
      exit(1)
    }
    let size = CGSize(width: rep.pixelsWide / 2, height: rep.pixelsHigh / 2)
    rep.size = size
    write(windowChrome(rep, size: size, dark: dark), dir.appendingPathComponent(name + ".png"))
  }
  NSApp.appearance = nil
}
