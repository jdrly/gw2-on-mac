// Headless renders of the app's window, for reviews, and checks of what it shows and does. Compiled
// with the app's sources (-D GW2_RENDER, which drops the app's own entry point) by
// scripts/ui-render.sh. No window is ever shown: each view is hosted in an NSHostingView inside a
// borderless window that is never ordered on screen, and drawn with cacheDisplay at 2x into a PNG, up
// to eight windows at once. The app never activates (activation policy .prohibited). The installer
// state is made up here; nothing runs gw2om.sh (checkStage runs a script of its own in its place),
// and GW2OM_RENDER=1 keeps Settings from reloading.
//
//   ui-render <out dir>   PNGs of every state

import AppKit
import SwiftUI

@main
struct UIRender {
  static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let args = Array(CommandLine.arguments.dropFirst())
    guard let out = args.first else {
      print("usage: ui-render <out dir>")
      exit(2)
    }
    MainActor.assumeIsolated {
      guard Kit.registerFonts() else {
        print("FAIL \(Kit.displayFont) is not in \(Kit.resources.path)/Fonts")
        exit(1)
      }
      Task { @MainActor in
        let dir = URL(fileURLWithPath: out)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        checkInstaller()
        checkUpdatePresentation()
        await checkWindow()
        await checkStage()
        await checkSettings()
        await renderLauncher(dir)
        if ProcessInfo.processInfo.environment["GW2_KITE_PREVIEWS"] == "1" { exit(0) }
        await renderStage(dir)
        await renderSettings(dir)
        await renderAbout(dir)
        exit(0)
      }
    }
    app.run()
  }
}
// MARK: - Drawing

@MainActor
func render<V: View>(_ view: V, size: CGSize, dark: Bool, chrome: Bool = true, scale: CGFloat = 2) async -> NSBitmapImageRep {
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
  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  rep.size = size
  host.cacheDisplay(in: host.bounds, to: rep)
  win.close()
  return chrome ? windowChrome(rep, size: size) : rep
}

// Draws up to `limit` views at once, each in a window of its own with render's whole settle, and
// writes each to its file. Only the waiting overlaps: the layout and the drawing stay on the main
// actor, one window at a time.
@MainActor
final class RenderQueue {
  private let limit = 8
  private var tasks: [Task<Void, Never>] = []

  // Returns once the view has its place, which may be before its picture is written
  func draw<V: View>(_ view: V, size: CGSize, dark: Bool, chrome: Bool = true, scale: CGFloat = 2, to url: URL) async {
    if tasks.count >= limit {
      let oldest = tasks.removeFirst()
      await oldest.value
    }
    tasks.append(Task { @MainActor in
      write(await render(view, size: size, dark: dark, chrome: chrome, scale: scale), url)
    })
  }

  // Waits until every picture is written
  func finish() async {
    for task in tasks { await task.value }
    tasks.removeAll()
  }
}

// A window's frame: rounded corners (16), a hairline and the traffic lights (the real window gets the
// system's own)
@MainActor
func windowChrome(_ content: NSBitmapImageRep, size: CGSize) -> NSBitmapImageRep {
  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: content.pixelsWide, pixelsHigh: content.pixelsHigh,
                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  rep.size = size
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  let shape = NSBezierPath(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5), xRadius: 16, yRadius: 16)
  NSGraphicsContext.saveGraphicsState()
  shape.addClip()
  content.draw(in: CGRect(origin: .zero, size: size))
  NSGraphicsContext.restoreGraphicsState()
  NSColor(white: 0, alpha: 0x26 / 255).setStroke()
  shape.lineWidth = 1
  shape.stroke()
  let lights: [(CGFloat, CGFloat, CGFloat)] = [(0xFF, 0x5F, 0x57), (0xFE, 0xBC, 0x2E), (0x28, 0xC8, 0x40)]
  for (i, light) in lights.enumerated() {
    let dot = NSBezierPath(ovalIn: CGRect(x: 19 + CGFloat(i) * 23, y: size.height - 19 - 14, width: 14, height: 14))
    NSColor(srgbRed: light.0 / 255, green: light.1 / 255, blue: light.2 / 255, alpha: 1).setFill()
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
    "gamemode": "engine", "route": "steam", "account": "steam", "steam_status": "ok", "game": "yes", "stage": "finished",
    "disk_free": "412000000000", "disk_needed": "75000000000", "busy": "none", "uiscale": "off",
  ]
  i.route = .steam
  switch state {
  case "choose":
    // the engine and the bottle are there (an earlier run), the game is not, the disk is short
    st["game"] = "no"; st["stage"] = "none"; st["route"] = ""
    st["disk_free"] = "62000000000"
  case "ready-repair":
    // an earlier version's install whose engine graphics aren't the engine's own: Repair
    st["graphics"] = "other"; st["installed_version"] = "0.2.0-dev.0"
  case "fresh-old-macos-26-5":
    // a Mac on 26.5 when MACOS_MIN=27.0 (0.3.0): gated to 0.2.4, distinct from 0.1.4 Rollback
    st = st.merging(["installed": "no", "engine_installed": "no", "graphics": "no", "game": "no",
                     "stage": "none", "route": "", "installed_version": "",
                     "macos": "26.5", "macos_min": "27.0", "macos_ok": "no",
                     "fallback_version": "0.2.4",
                     "fallback_dmg": "https://github.com/jdrly/gw2-on-mac/releases/download/v0.2.4/GW2-on-Mac-0.2.4.dmg",
                     "rollback_version": "0.1.4",
                     "rollback_dmg": "https://github.com/jdrly/gw2-on-mac/releases/download/v0.1.4/GW2-on-Mac-0.1.4.dmg"]) { $1 }
  case "fresh":
    st = st.merging(["installed": "no", "engine_installed": "no", "graphics": "no", "game": "no",
                     "stage": "none", "route": "", "installed_version": ""]) { $1 }
  case "arenanet":
    st = st.merging(["installed": "no", "engine_installed": "no", "graphics": "no", "game": "no",
                     "stage": "none", "route": ""]) { $1 }
    i.route = .arenanet
    i.setupFile = URL(fileURLWithPath: "/Users/you/Downloads/Gw2Setup-64.exe")
    i.setupCheck = .ok("Gw2Setup-64.exe · signed by ArenaNet, LLC")
    i.downloadSetup = false
  case "arenanet-download", "arenanet-failed":
    // the app downloads the game from ArenaNet; its address couldn't be reached
    st = st.merging(["installed": "no", "engine_installed": "no", "graphics": "no", "game": "no",
                     "stage": "none", "route": ""]) { $1 }
    i.route = .arenanet
    if state == "arenanet-failed" {
      i.phase = .failed(.install, "The download from ArenaNet failed. Try again, or drop Gw2Setup-64.exe below.")
    }
  case "arenanet-downloading", "arenanet-paused":
    st["route"] = "arenanet"; st["stage"] = "image"; st["game"] = "no"; st["game_bytes"] = "21400000000"
    i.route = .arenanet
    i.operation = .install
    if state == "arenanet-downloading" {
      i.phase = .working(.install)
      i.stepIndex = 3
      i.progress = .init(label: "Guild Wars 2", done: 21_400_000_000, total: 0)
    }
  case "installing":
    st["game"] = "no"; st["stage"] = "none"; st["route"] = ""
    i.operation = .install
    i.phase = .working(.install)
    i.stepIndex = 2
    i.progress = .init(label: "Gw2Setup-64.exe", done: 2_100_000, total: 3_400_000)
  case "steam-downloading", "steam-paused":
    st["stage"] = "image"; st["game"] = "no"; st["game_bytes"] = "21400000000"
    i.operation = .install
    if state == "steam-downloading" {
      i.phase = .working(.install)
      i.stepIndex = 3
      i.progress = .init(label: "Guild Wars 2", done: 21_400_000_000, total: 0)
    }
  case "waiting":
    // ArenaNet's own installer downloads the game
    st["route"] = "arenanet"; st["account"] = "arenanet"; st["game"] = "no"; st["stage"] = "waiting_game"; st["busy"] = "installer"
    i.operation = .install
    i.phase = .waitingForGame
    i.stepIndex = 3
    i.progress = .init(label: "Guild Wars 2", done: 21_400_000_000, total: 0)
  case "failed":
    st["game"] = "no"; st["stage"] = "none"; st["route"] = ""; st["installed"] = "no"; st["engine_installed"] = "no"
    st["graphics"] = "no"
    i.phase = .failed(.install, "The download of the Wine engine failed (curl status 6). Check your internet connection and try again.")
  case "existing", "existing-none", "importing":
    // My files: what a scan of other Wine apps found
    st = st.merging(["installed": "no", "engine_installed": "no", "graphics": "no", "game": "no",
                     "stage": "none", "route": "", "installed_version": ""]) { $1 }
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
    i.chosenGame = i.gameFolders.first
    if state == "importing" {
      i.operation = .install
      i.phase = .working(.install)
      i.stepIndex = 2
      i.chosenGame = i.gameFolders.last
      i.progress = .init(label: "Guild Wars 2", done: 31_200_000_000, total: 70_100_000_000)
    }
  case "uninstalling":
    i.operation = .uninstall
    i.phase = .working(.uninstall)
    i.stepIndex = 1
  case "move-waiting", "moving", "move-failed":
    // the first start after the update from 0.1: the move waits for 0.1's Steam, runs (the
    // game's settings folder being cloned), or failed
    st = st.merging(["installed": "no", "engine_installed": "no", "graphics": "no", "game": "no", "stage": "none",
                     "route": "", "installed_version": "", "old_install": "yes", "move": "yes",
                     "move_route": "steam", "move_busy": "none", "move_wait": ""]) { $1 }
    i.operation = .move
    if state == "move-waiting" {
      st["move_busy"] = "steam"
      st["move_wait"] = "Steam is running in GW2 on Mac 0.1. Quit Steam there (Steam > Exit), and the move starts."
      i.phase = .waitingForOld
    } else if state == "moving" {
      i.phase = .working(.move)
      i.stepIndex = 2
      i.progress = .init(label: "Guild Wars 2", done: 31_200_000_000, total: 72_400_000_000)
    } else {
      i.phase = .failed(.move, "The download of the Wine engine failed (curl status 6). Check your internet connection and try again.")
    }
  case "moved":
    // Ready after the move (the summary under the panel)
    st = st.merging(["origin": "move", "old_install": "no", "move": "no", "move_record": "moved", "move_game": "here",
                     "move_warning": moveWarning]) { $1 }
    i.phase = .succeeded(.move, "Your install moved from GW2 on Mac 0.1: Guild Wars 2 (moved on this disk, no extra space), "
                         + "your game settings, your addons as they were (arcdps, ReShade with your presets) and your settings. "
                         + "Changed from GW2 on Mac 0.1: Faster locks is on, this version's default. "
                         + "To play on GW2 on Mac 0.1 again, choose Go back to 0.1.4 in Settings › Help. Press Play.")
  case "rolled-back", "moving-in":
    // after Rollback: installed, the game back in 0.1's folder; then Move it back running
    st = st.merging(["origin": "moved", "old_install": "yes", "move": "no", "move_record": "moved", "move_game": "01",
                     "game": "no", "rollback_version": "0.1.4",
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
    // after Play: Starting, then Playing (Session.swift)
    st["busy"] = "game"
    // (ArenaNet's status while its game runs: the panel must still follow it)
    if s == "session-arenanet" { st["route"] = "arenanet"; st["account"] = "arenanet"; st["game"] = "no" }
    if s == "session-preparing" {
      st["busy"] = "prewarm"
      i.launching = true
      i.preparing = .init(progress: .init(label: "shaders", done: 1_204, total: 6_432))
    }
    i.session = session(String(s.dropFirst(8)))
  case let s where steamReasons[s] != nil:
    // what Steam for Mac needs before Play or Install
    st["steam_status"] = s
    i.steamAnswer = .init(status: s, reason: steamReasons[s]!)
  default: break
  }
  i.status = st
  return i
}

// status move_warning while the moved game is here (old_warning)
let moveWarning = "Don't start GW2 on Mac 0.1 while Guild Wars 2 is in this app: it no longer finds the game and may download it again, "
  + "and then Go back to 0.1.4 has no place to put this one."

// What gw2om.sh steam-status says to do (steam_check)
let steamReasons = [
  "not_installed": "Steam for Mac isn't in the Applications folder. Install it from store.steampowered.com/about, sign in, then try again.",
  "not_setup": "Steam hasn't finished setting itself up. Open Steam, let it update and sign in, then try again.",
  "not_running": "Steam isn't running. Open Steam and sign in, then try again.",
  "not_signed_in": "Nobody is signed in to Steam. Sign in there, then try again.",
  "not_subscribed": "The account signed in to Steam doesn't have Guild Wars 2. Add it to your library in Steam, or sign in with the account that has it.",
  "untrusted": "The Steam in the Applications folder isn't as Valve signed it, so GW2 on Mac doesn't use it. Install Steam again from store.steampowered.com/about.",
  "error": "Steam didn't answer. Quit Steam and open it again, then try again.",
]

// A session as gw2om.sh session-status would report it
@MainActor
func session(_ state: String) -> Installer.LaunchSession {
  let playing = state.hasPrefix("playing")
  return .init(values: ["game": playing ? "yes" : "no", "elapsed": "6", "game_elapsed": playing ? "3725" : ""],
               fromPlay: true, buyGems: state.hasSuffix("-gems"), stage: playing ? .playing : .startingGame, gameSeen: playing)
}

@MainActor
func settings(_ extra: [String: String] = [:]) -> GameSettings {
  let s = GameSettings()
  s.preview(["installed": "yes", "running": "no", "retina": "on", "fpscap": "off", "metalfx": "off", "hud": "off",
             "fastlocks": "on", "ncpu": "8", "uiscale": "off", "uiscale_addon": "off",
             "uiscale_size": "1.75", "uiscale_sans": "on", "uiscale_cinema": "off", "launchopts": "",
             "route": "steam", "account": "steam", "updates": "off", "debug": "off", "cpus": "12",
             "rawmouse": "on", "mousespeed": "1", "wine": "mine", "jobwakes": "on",
             "eventpool": "on", "macdrv": "mine", "launcher": "off", "nativefs": "off",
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

// MARK: - The installer's model

@MainActor
func checkInstaller() {
  // the panel each session state must show (a model check: a wrong one fails the run)
  let panels: [String: Installer.Panel] = ["session-starting": .starting, "session-preparing": .starting, "session-arenanet": .starting, "session-playing": .playing,
    "not_running": .ready, "steam-downloading": .installing, "steam-paused": .choose,
    "move-waiting": .installing, "moving": .installing, "move-failed": .installing, "moved": .ready,
    "rolled-back": .rolledBack, "moving-in": .rolledBack,
    "arenanet-downloading": .installing, "arenanet-paused": .choose,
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
  // below the engine's macOS (status macos_ok=no) the window is gated, and its Download
  // opens the tier's fallback DMG from gw2om.sh's MACOS_FALLBACKS (26.0-26.4 -> LAST_01,
  // 26.5-26.x -> 0.2.4), distinct from Rollback's LAST_01; at macos_ok=yes and before the first
  // status, not gated (a model check)
  do {
    let sh = (try? String(contentsOf: Kit.resources.appendingPathComponent("gw2om.sh"), encoding: .utf8)) ?? ""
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
      (["stage": "none", "game": "no", "watching": "yes"], true, .ready),
      (["stage": "starting_game", "game": "yes", "watching": "yes"], true, .starting),
      (["stage": "playing", "game": "yes", "watching": "yes"], true, .playing),
      (["stage": "none", "game": "no", "watching": "no"], false, .ready),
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
    i.applySession(["stage": "none", "game": "no", "watching": "yes"])
    i.followSession(fromPlay: true)
    let since = Int(i.session?.started.timeIntervalSince1970 ?? 0)
    guard old.isCancelled, i.sessionGeneration > generation, since > 1_000,
          i.sessionStatusArguments == ["session-status", "--since", String(since)], i.panel == .starting else {
      print("FAIL a second Play during the grace: the poller \(old.isCancelled ? "replaced" : "kept"), "
            + "\(i.sessionStatusArguments), the panel \(i.panel)")
      exit(1)
    }
  }
  // the window opened while a session runs and status doesn't count the game (no session followed yet):
  // still ready, so it picks the session up; a missing game outside a session is not
  do {
    let base = ["installed": "yes", "stage": "finished", "route": "steam", "game": "no"]
    for (extra, want) in [(["session": "live"], true), (["busy": "game"], true), (["session": "none"], false)] {
      let i = Installer()
      i.status = base.merging(extra) { $1 }
      guard i.ready == want, i.gameInstalled == want else {
        print("FAIL a session without its game, \(extra): ready \(i.ready), not \(want)")
        exit(1)
      }
    }
  }
}

@MainActor
func checkUpdatePresentation() {
  let offer = Updates.Offer()
  let presenter = UpdateWindow(currentVersion: "0.3.1", offer: offer)
  let suite = "gw2-render-" + UUID().uuidString
  let defaults = UserDefaults(suiteName: suite)!
  defer { defaults.removePersistentDomain(forName: suite) }
  for build in ["0.3.0", "0.3.1"] {
    defaults.set("0.3.1", forKey: Updates.pendingBuildKey)
    presenter.checkInstalledBuild(build, defaults: defaults)
    guard (offer.presentation?.phase == .complete) == (build == "0.3.1") else { stageFail("wrong update completion") }
    offer.presentation?.onAcknowledge?()
    presenter.checkInstalledBuild(build, defaults: defaults)
    guard offer.presentation == nil else { stageFail("update completion shown twice") }
  }

  var choices: [Int] = []
  presenter.showFound(version: "0.3.2", notes: "", notesFormat: "plain", readyToInstall: false) { choices.append($0) }
  func checkGameControls() {
    for (state, title) in [("ready", "Play"), ("session-playing", "Show Game")] {
      let snapshot = gw2Stage(installer(state)).snapshot(legal: .init(sectionTitle: "", notices: []),
                                                       releases: .gw2(installed: "0.3.1", offered: "0.3.2"))
      guard let model = offer.presentation, model.isOffer else { stageFail("missing offer") }
      let screen = model.screen(over: snapshot)
      guard case .button(let action, _, _, true, _) = screen.actions.primary.kind, action == title,
            screen.stage.session?.elapsedText == snapshot.stage.session?.elapsedText else {
        stageFail("the update offer displaced \(title)")
      }
    }
  }
  checkGameControls()
  let later = offer.presentation?.onLater
  offer.presentation?.onInstall?()
  presenter.showDownloading(cancel: {})
  later?()
  guard choices == [0], offer.presentation?.onCancel != nil else { stageFail("a stale choice dismissed the download") }
  presenter.showReadyToInstall { _ in }
  checkGameControls()
}

// For side-by-side reviews I render the production window at both backing
// scales. Only the backend data, Sparkle replies and GitHub response are fixtures.
@MainActor
func renderKite(_ dir: URL, notes: LauncherReleasesState, legal: LauncherLegalModel) async {
  let queue = RenderQueue()
  let states = [
    ("Ready", "ready"), ("Starting", "session-starting"), ("Running", "session-playing"),
    ("Preparing shaders", "session-preparing"), ("Install", "fresh"), ("Installing", "installing"),
    ("ArenaNet", "arenanet-download"), ("Import", "existing"), ("Moving", "moving"),
    ("Repairing", "ready"), ("Repair complete", "ready"), ("Repair failed", "ready"),
    ("Unsupported macOS", "fresh-old-macos-26-5"), ("Confirm uninstall", "ready"),
    ("Social", "ready"), ("Patch Notes", "ready"), ("Legal", "ready"), ("Collecting logs", "ready"),
    ("Running Settings", "session-playing"), ("Launch failed", "ready"),
    ("Checking for updates", "ready"), ("Update available", "ready"), ("Update available 760x540", "ready"),
    ("Running Update", "session-playing"), ("Update", "ready"), ("Extracting update", "ready"),
    ("Update ready", "ready"), ("Installing update", "ready"), ("Update complete", "ready"),
    ("Restart pending", "ready"), ("Update failed", "ready"), ("Up to date", "ready"),
  ] + SettingsTab.allCases.map { ($0.title, "ready") }
  for (name, state) in states {
    let size = name.hasSuffix("760x540") ? CGSize(width: 760, height: 540) : CGSize(width: 1100, height: 700)
    let i = installer(state)
    let values = ["nativefs": "on", "mousespeed_state": "ok", "reshade_folder": dir.path,
                  "reshade": "on", "reshade_state": "on", "updates": "on"]
    var shown = gw2Stage(i, settings: settings(values))
    shown.updateRows = (true, true)
    let nav = shown.navigation
    let installed = name == "Update complete" ? "0.3.1" : "0.3.0"
    let offer = Updates.Offer()
    let presenter = UpdateWindow(currentVersion: installed, offer: offer)
    func foundUpdate() {
      presenter.showFound(version: "0.3.1", notes: "## Changes\n- The launcher keeps its place after an update.",
                          notesFormat: "markdown", readyToInstall: false) { _ in }
    }
    if let tab = SettingsTab.allCases.first(where: { $0.title == name }) { nav.openSettings(tabID: tab.rawValue) }
    switch name {
    case "Checking for updates": presenter.showChecking(cancel: {})
    case "Update available", "Update available 760x540", "Running Update": foundUpdate()
    case "Update":
      foundUpdate()
      presenter.showDownloading(cancel: {})
      presenter.setExpectedLength(60_000_000)
      presenter.addReceived(33_000_000)
    case "Extracting update": foundUpdate(); presenter.showExtracting(0.65)
    case "Update ready": foundUpdate(); presenter.showReadyToInstall { _ in }
    case "Installing update": foundUpdate(); presenter.showInstalling()
    case "Restart pending": foundUpdate(); presenter.showHeld()
    case "Up to date": presenter.showUpToDate("You have the latest version.", acknowledge: {})
    case "Update failed": presenter.showError("The server is offline.", acknowledge: {})
    case "Update complete":
      let defaults = UserDefaults(suiteName: "gw2-render-" + UUID().uuidString)!
      defaults.set(installed, forKey: Updates.pendingBuildKey)
      presenter.checkInstalledBuild(installed, defaults: defaults)
    case "Social": nav.openDrawer(.social)
    case "Patch Notes": nav.openDrawer(.patchNotes)
    case "Legal": nav.openDrawer(.legal)
    case "Collecting logs": shown.logs.busy = true; nav.openSettings(tabID: "help")
    case "Running Settings": nav.openSettings(tabID: "launcher")
    case "Launch failed": shown.flow.blocked = .init(title: "Can't start Guild Wars 2", message: "Steam isn’t running.")
    case "Confirm uninstall": nav.openSettings(tabID: "help"); shown.flow.confirmUninstall = true
    case "Repairing": i.operation = .repair; i.phase = .working(.repair); i.stepIndex = 1
    case "Repair complete": i.phase = .succeeded(.repair, "Repair finished.")
    case "Repair failed": i.phase = .failed(.repair, "The download stopped. Check your connection and try again.")
    default: break
    }
    let update = offer.presentation
    let snapshot = shown.snapshot(legal: legal, releases: .gw2(installed: installed, offered: update?.update?.version, state: notes))
    let view = KiteShell(snapshot: snapshot, navigation: nav, update: update).environment(\.stageLinks, shown.links)
    for scale in [1, 2] {
      await queue.draw(view, size: size, dark: true, scale: CGFloat(scale),
                       to: dir.appendingPathComponent("\(name)@\(scale)x.png"))
    }
  }
  await queue.finish()
}

// MARK: - The app's window

// The window as makeAppWindow gives it, in every state and through live changes and resizes: AppKit
// alone owns its smallest size, and the content fills it (#429, #310)
@MainActor
func checkWindow() async {
  func text(_ s: CGSize) -> String { String(format: "%.1f×%.1f", s.width, s.height) }
  func same(_ a: CGSize, _ b: CGSize) -> Bool { abs(a.width - b.width) <= 0.5 && abs(a.height - b.height) <= 0.5 }
  let least = CGSize(width: 760, height: 540)
  let visible = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1100, height: 700)
  let first = CGSize(width: min(1100, visible.width), height: min(700, visible.height))
  let live = installer("choose"), stage = gw2Stage(live)
  let (hosting, window) = makeAppWindow(rootView: LauncherHostGW2(stage: stage, offer: Updates.Offer(), legal: .gw2()))
  func show(_ state: String) {
    let next = installer(state)
    live.status = next.status; live.route = next.route; live.gameFolders = next.gameFolders; live.chosenGame = next.chosenGame
    live.phase = next.phase; live.operation = next.operation; live.stepIndex = next.stepIndex; live.progress = next.progress
    live.session = next.session
  }
  let steps: [(String, CGSize, @MainActor () -> Void)] = [
    ("choose", first, {}), ("existing", least, { show("existing") }), ("installing", first, { show("installing") }),
    ("rolled-back", CGSize(width: 1000, height: 640), { show("rolled-back") }), ("ready", least, { show("ready") }),
    ("ready, another free space", least, { live.status["disk_free"] = "411999123456" }),
    ("Settings", least, { stage.navigation.openSettings() }), ("Settings, larger", first, {}),
    ("playing", first, { stage.navigation.closeDrawer(); show("session-playing") }),
    ("a question", least, { stage.flow.confirmUninstall = true }),
  ]
  for (label, size, change) in steps {
    change()
    if label != "choose" { window.setContentSize(size) }
    for _ in 0..<5 {
      window.layoutIfNeeded()
      try? await Task.sleep(for: .milliseconds(30))
    }
    guard hosting.sizingOptions.isEmpty, hosting.safeAreaRegions.isEmpty, same(window.contentMinSize, least),
          same(hosting.frame.size, size) else {
      print("FAIL the window, \(label): content \(text(hosting.frame.size)), not \(text(size)), at least \(text(window.contentMinSize))")
      exit(1)
    }
  }
  window.close()
}

// MARK: - The launcher kit's shell

// LauncherProfile.gw2 in the kit's shell
@MainActor
func renderLauncher(_ dir: URL) async {
  func fail(_ message: String) -> Never {
    print("FAIL the launcher: \(message)")
    exit(1)
  }
  let profile = LauncherProfile.gw2
  let palette = profile.palette

  // The artwork decodes, the logo unstretched at 4x in the 364x175 box with nothing around it
  func art(_ name: String) -> NSBitmapImageRep {
    guard let data = Kit.art(name)?.tiffRepresentation, let rep = NSBitmapImageRep(data: data) else { fail("\(name) doesn't decode") }
    return rep
  }
  let background = art(profile.artwork.backgroundResource), logo = art(profile.artwork.logoResource)
  let logoBox = profile.artwork.logoBox
  guard background.pixelsWide == 2240, background.pixelsHigh == 1400 else {
    fail("the background is \(background.pixelsWide)x\(background.pixelsHigh)")
  }
  guard CGSize(width: logo.pixelsWide, height: logo.pixelsHigh) == CGSize(width: logoBox.width * 4, height: logoBox.height * 4),
        logoBox.width <= LauncherShellMetrics.stageWidth, logoBox.height <= 175 else {
    fail("the logo is \(logo.pixelsWide)x\(logo.pixelsHigh) for a box of \(logoBox)")
  }
  guard logo.hasAlpha, logo.colorAt(x: 0, y: 0)?.alphaComponent == 0 else { fail("the logo has a ground of its own") }

  guard NSFont(name: "Inter", size: 13) != nil else { fail("missing Inter") }
  for icon in DockArtwork.allCases {
    let rep = art(icon.rawValue + ".png")
    guard rep.pixelsWide == 1024, rep.pixelsHigh == 1024, rep.hasAlpha else { fail(icon.title) }
    guard let image = icon.dockImage()?.cgImage(forProposedRect: nil, context: nil, hints: nil),
          image.width == 1024, image.height == 1024 else { fail("Dock canvas for \(icon.title)") }
    let dock = NSBitmapImageRep(cgImage: image)
    func alpha(_ x: Int, _ y: Int) -> CGFloat { dock.colorAt(x: x, y: y)!.alphaComponent }
    // Measure the opaque face separately from the soft shadow on each edge.
    for edge in [0, 1023] {
      let step = edge == 0 ? 1 : -1
      func at(_ inset: Int) -> Int { edge + step * inset }
      guard alpha(at(64), 512) == 0, alpha(512, at(64)) == 0,
            alpha(at(99), 512) < 0.25, alpha(512, at(99)) < 0.25,
            alpha(at(100), 512) > 0.99, alpha(512, at(100)) > 0.99,
            alpha(at(120), at(120)) < 0.25, alpha(at(200), at(200)) > 0.99 else {
        fail("Dock padding or corners for \(icon.title)")
      }
    }
    write(dock, dir.appendingPathComponent(icon == .dragon ? "DockIconPadded@1x.png" : "DockIconPadded \(icon.title)@1x.png"))
  }
  for url in try! FileManager.default.contentsOfDirectory(at: Kit.resources.appendingPathComponent("Art"),
                                                          includingPropertiesForKeys: nil) where url.pathExtension == "svg" {
    _ = art(url.lastPathComponent)
  }

  // The scroll thumb follows the offset and stays in its track through a bounce
  let middle = KiteScrollThumb(viewport: 100, content: 200, offset: 50), end = KiteScrollThumb(viewport: 100, content: 1000, offset: 910)
  guard KiteScrollThumb(viewport: 100, content: 100, offset: 0) == nil, middle?.height == 50, middle?.top == 25,
        end?.height == 24, end?.top == 76 else { fail("the scroll thumb") }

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
    ("the 20 pt bold action at the lightest stop", palette.buttonText, parts(palette.buttonTop), 3),
    ("the button's text at its center", palette.buttonText, parts(palette.buttonMid), 4.5),
  ]
  for (what, color, ground, least) in pairs {
    let got = ratio(parts(color), ground)
    guard got >= least else { fail("\(what) has a contrast of \(got), not \(least)") }
  }

  // The licences come from Licenses/ and its folders. (The checkout has no components: a stand-in for
  // the one whose row the pictures show)
  let adapter = Kit.resources.appendingPathComponent("Licenses/gw2steamclient/COPYING.LIB")
  if !FileManager.default.fileExists(atPath: adapter.path) {
    try? FileManager.default.createDirectory(at: adapter.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? "GNU LESSER GENERAL PUBLIC LICENSE\nVersion 2.1, February 1999\n".write(to: adapter, atomically: true, encoding: .utf8)
  }
  let legal = LauncherLegalModel.gw2()
  if let missing = legal.notices.first(where: { $0.body.contains("is not available in this build") }) {
    fail("no text for \(missing.title)")
  }
  for (id, text) in [("onmac-kit", "MIT License"), ("barlow-condensed", "The Barlow Project Authors"),
                     ("gw2steamclient", "GNU LESSER GENERAL PUBLIC LICENSE")] {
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

  if ProcessInfo.processInfo.environment["GW2_KITE_PREVIEWS"] == "1" {
    await renderKite(dir, notes: .loaded(entries: cached), legal: legal)
    return
  }

  let snapshot = LauncherSnapshot(
    stage: LauncherStageState(
      status: LauncherStageStatus(label: "Ready", tone: .good, badge: "Steam"),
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
        await queue.draw(KiteShell(snapshot: snapshot, navigation: navigation)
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
      printf '@pha'; sleep 0.1; printf 'se 3\n@progress Gw2Setup-64.exe 1700000 34'; sleep 0.1; printf '00000\n'
      hold
      printf 'plain \303'; sleep 0.1; printf '\251\n@done All set'
      """#])
    b.stage.button("Install")()
    await b.until("the progress") { b.installer.progress?.total == 3_400_000 }
    let shown = b.stage.screen.stage
    guard shown.progress?.fraction == 0.5, shown.header == .heading("Installing Guild Wars 2", trailingMetric: "50%"),
          shown.progress?.steps.map(\.state) == [.done, .done, .current, .pending, .pending],
          b.stage.buttons.map(\.title) == ["Installing…", "Cancel"] else { stageFail("the install shows \(shown.header), \(String(describing: shown.progress))") }
    b.go()
    await b.until("the install's end") { b.installer.phase == .succeeded(.install, "All set") }
    guard b.installer.log == ["plain é"], b.calls("install") == ["install steam"] else { stageFail("the install's log: \(b.installer.log)") }
    b.remove()
  }

  // Repair ends on its last step, whichever way the game came in (gw2om.sh repair: phases 1, 2 and 5)
  for (route, origin) in [("steam", "download"), ("steam", "import"), ("arenanet", "download"), ("arenanet", "import")] {
    let b = FakeBackend(ready.merging(["route": route, "account": route, "origin": origin]) { $1 }, ["repair": #"""
      echo "@phase 1"; echo "@phase 2"; echo "@phase 5"; echo "@step Finishing touches"
      hold
      echo "@done Repaired."
      """#])
    if origin == "import" {
      b.installer.phase = .failed(.repair, "The download stopped.")
      b.stage.button("Try Again")()
    } else {
      b.stage.button("Repair")()
    }
    await b.until("Repair's last step") { b.installer.step == "Finishing touches" }
    guard let steps = b.stage.screen.stage.progress?.steps, let last = steps.last, last.title == "Finishing up", last.state == .current,
          steps.dropLast().allSatisfy({ $0.state == .done }) else {
      stageFail("Repair of \(route) \(origin) shows \(String(describing: b.stage.screen.stage.progress?.steps))")
    }
    b.go()
    await b.until("Repair's end") { !b.installer.isBusy }
    b.remove()
  }

  // Why 0.1 must not start: under Play while status says so, next to the move's summary too
  do {
    let b = FakeBackend(ready.merging(["move_game": "here", "move_warning": moveWarning]) { $1 })
    guard b.stage.screen.stage.footnoteText == moveWarning else { stageFail("the moved game without its warning") }
    b.installer.status["steam_status"] = "not_setup"
    guard b.stage.screen.stage.footnoteText == moveWarning else { stageFail("the warning goes when Steam needs something") }
    b.installer.status = ready.merging(["move_warning": ""]) { $1 }
    guard b.stage.screen.stage.footnoteText == nil else { stageFail("an empty warning shows") }
    b.remove()
    let moved = gw2Stage(installer("moved"))
    guard moved.screen.stage.bodyText?.hasPrefix("Your install moved") == true, moved.screen.stage.footnoteText == moveWarning else {
      stageFail("the end of the move: \(moved.screen.stage.footnoteText ?? "no warning")")
    }
    moved.flow.installer.status["steam_status"] = "not_setup"
    guard let note = moved.screen.stage.footnoteText, note.hasPrefix("Your install moved"), note.hasSuffix(moveWarning) else {
      stageFail("the end of the move without Steam: \(moved.screen.stage.footnoteText ?? "no warning")")
    }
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
    let waiting = ready.merging(["route": "arenanet", "game": "no", "stage": "waiting_game", "busy": "installer"]) { $1 }
    let b = FakeBackend(waiting, ["stop-waiting": #"cp "$d/after" "$d/status"; echo "@done Stopped.""#])
    b.set(waiting.merging(["stage": "none"]) { $1 }, file: "after")
    b.installer.refresh()
    await b.until("the download") { b.installer.phase == .waitingForGame }
    guard b.stage.buttons.map(\.title) == ["Downloading…", "Stop waiting"] else { stageFail("the download shows \(b.stage.buttons.map(\.title))") }
    b.stage.button("Stop waiting")()
    await b.until("Stop waiting") { b.installer.phase == .idle && b.installer.status["stage"] == "none" }
    guard b.calls("stop-waiting").count == 1, b.stage.buttons.map(\.title) == ["Install"] else { stageFail("Stop waiting: \(b.stage.buttons.map(\.title))") }
    // (0.2's Windows Steam left its download there: Install completes it)
    b.set(waiting.merging(["route": "steam", "busy": "none"]) { $1 })
    b.installer.refresh()
    await b.until("0.2's download") { b.installer.status["route"] == "steam" }
    guard b.installer.phase == .idle, b.stage.buttons.map(\.title) == ["Install"] else { stageFail("0.2's download: \(b.installer.phase)") }
    b.remove()
  }

  // A Steam account: what Steam for Mac needs, its reason from steam-status, and Retry. Its download
  // pauses as ArenaNet's does
  do {
    let off = empty.merging(["steam_status": "not_running"]) { $1 }
    let b = FakeBackend(off, [
      "steam-status": #"cat "$d/steam""#,
      "install": #"""
        trap 'cp "$d/after" "$d/status"; echo "@done The download is paused."; exit 143' TERM
        echo "@phase 4"
        hold
        """#,
    ])
    b.set(["steam_status": "not_running", "steam_reason": "Open Steam first."], file: "steam")
    b.installer.refresh()
    await b.until("Steam's reason") { b.stage.screen.stage.bodyText == "Open Steam first." }
    guard b.stage.buttons.map(\.title) == ["Open Steam", "Retry"] else { stageFail("Steam isn't running: \(b.stage.buttons.map(\.title))") }
    // (Steam quit since the last look)
    b.stage.flow.askInstall()
    await b.until("Install's look at Steam") { b.calls("status").count == 2 }
    try? await Task.sleep(for: .milliseconds(200))
    guard b.calls("install").isEmpty, b.stage.flow.blocked == nil else { stageFail("Install without Steam") }
    b.installer.route = .arenanet
    guard b.stage.buttons.map(\.title) == ["Install"] else { stageFail("ArenaNet asks for Steam") }
    b.installer.route = .steam
    b.set(["steam_status": "ok", "steam_reason": "Steam is ready."], file: "steam")
    b.set(empty)
    b.stage.button("Retry")()
    guard b.stage.buttons.map(\.title) == ["Checking Steam…"] else { stageFail("Retry shows \(b.stage.buttons.map(\.title))") }
    await b.until("Retry") { b.stage.buttons.map(\.title) == ["Install"] }
    b.set(ready.merging(["stage": "image", "game": "no", "game_bytes": "21400000000"]) { $1 }, file: "after")
    b.stage.button("Install")()
    await b.until("the download") { b.installer.downloading }
    b.stage.button("Pause")()
    await b.until("Pause") { b.installer.downloadPaused && !b.installer.isBusy }
    guard b.stage.screen.stage.status.label == "Paused", b.stage.screen.stage.status.badge == "Steam",
          b.stage.buttons.map(\.title) == ["Resume", "Uninstall…", "Repair"], b.calls("install") == ["install steam"] else {
      stageFail("Steam's paused download: \(b.stage.screen.stage.status), \(b.stage.buttons.map(\.title)), \(b.calls("install"))")
    }
    b.remove()
  }

  // A slow answer about Steam never replaces a newer status, and Retry asks again while one is out
  do {
    let b = FakeBackend(ready.merging(["steam_status": "error"]) { $1 }, [
      "steam-status": #"if mkdir "$d/first" 2>/dev/null; then hold; echo steam_status=not_running; touch "$d/late"; else cat "$d/steam"; fi"#,
    ])
    b.set(["steam_status": "not_signed_in", "steam_reason": "Sign in first."], file: "steam")
    b.installer.refresh()
    await b.until("the slow check") { FileManager.default.fileExists(atPath: b.dir.appendingPathComponent("first").path) }
    b.stage.button("Retry")()
    await b.until("Retry's own answer") { b.stage.screen.stage.bodyText == "Sign in first." }
    b.set(ready)
    b.installer.refresh()
    await b.until("Steam ready") { b.stage.buttons.first?.title == "Play" }
    b.go()
    await b.until("the late answer") { FileManager.default.fileExists(atPath: b.dir.appendingPathComponent("late").path) }
    try? await Task.sleep(for: .milliseconds(200))
    guard b.installer.steamProblem == nil, !b.installer.retryingSteam else { stageFail("a late answer about Steam: \(b.installer.steamProblem ?? "")") }
    b.remove()
  }

  // Steam isn't running: Play is there and starts it (gw2om.sh play). A Play that fails since nobody is
  // signed in turns the stage to that
  do {
    let b = FakeBackend(ready.merging(["steam_status": "not_running"]) { $1 }, [
      "play": #"cp "$d/after" "$d/status"; echo "@error Sign in first.""#, "steam-status": #"cat "$d/steam""#,
    ])
    b.set(ready.merging(["steam_status": "not_signed_in"]) { $1 }, file: "after")
    b.set(["steam_status": "not_signed_in", "steam_reason": "Sign in first."], file: "steam")
    guard b.stage.canBuyGems else { stageFail("Steam isn't running: no Buy gems") }
    b.stage.button("Play")()
    await b.until("what Steam needs") { b.stage.screen.stage.bodyText == "Sign in first." }
    guard b.stage.screen.stage.header == .heading("Sign in to Steam"), b.stage.buttons.first?.title == "Open Steam",
          b.stage.flow.blocked?.message == "Sign in first.", b.calls("play") == ["play"] else {
      stageFail("a Play with nobody signed in: \(b.stage.screen.stage.header), \(b.stage.buttons.map(\.title))")
    }
    b.remove()
  }

  // Who signs in: the launch options' -provider Portal wins over the account, as in gw2om.sh
  for (extra, steam) in [([:], true), (["account": "arenanet"], false), (["launchopts": "-maploadinfo -Provider PORTAL"], false),
                         (["launchopts": "-provider Steam portal"], true), (["launchopts": "-provider"], true)] as [([String: String], Bool)] {
    let s = gw2Stage(installer("not_signed_in"), settings: settings(extra))
    guard s.signsInWithSteam == steam, s.buttons.first?.title == (steam ? "Open Steam" : "Play"),
          s.screen.stage.status.badge == (steam ? "Steam" : "ArenaNet"), !s.canBuyGems else { stageFail("signing in with \(extra): \(s.buttons.map(\.title))") }
  }

  // Buy gems, after a yes, starts the game with Steam's overlay, also when the engine updates first.
  // The next Play is without it
  do {
    let old = ready.merging(["engine_installed": "old"]) { $1 }
    let b = FakeBackend(old, [
      "repair": #"cp "$d/after" "$d/status"; echo "@done Repaired.""#, "play": #"echo "@done Starting Guild Wars 2.""#,
    ])
    b.set(ready, file: "after")
    guard let gems = b.stage.links.first, gems.title == "Buy gems…" else { stageFail("no Buy gems") }
    gems.action()
    guard let ask = b.stage.testModal, ask.primaryAction.title == "Cancel", b.calls("play").isEmpty else { stageFail("Buy gems' question") }
    ask.secondaryAction?.action()
    await b.until("Buy gems") { b.installer.session != nil && !b.installer.launching }
    guard b.calls("play") == ["play --buy-gems"], b.installer.session?.buyGems == true, b.stage.links.isEmpty else { stageFail("Buy gems ran \(b.calls("play"))") }
    b.installer.stopSession()
    b.stage.button("Play")()
    await b.until("Play after it") { b.calls("play").count == 2 && !b.installer.launching }
    guard b.calls("play").last == "play", b.installer.session?.buyGems == false else { stageFail("Play after Buy gems ran \(b.calls("play"))") }
    b.remove()
  }

  // ArenaNet's download: Pause keeps what is there and Resume runs the same install, a failure of it
  // offers the same, and a dropped installer goes in its place
  do {
    let paused = ready.merging(["route": "arenanet", "account": "arenanet", "stage": "image", "game": "no", "game_bytes": "21400000000"]) { $1 }
    let b = FakeBackend(empty, ["install": #"""
      trap 'cp "$d/after" "$d/status"; echo "@done The download is paused."; exit 143' TERM
      echo "@phase 4"
      echo "@progress Guild Wars 2 21400000000 0"
      hold
      """#, "check-setup": #"echo "@done Gw2Setup-64.exe · signed by ArenaNet LLC""#])
    b.set(paused, file: "after")
    b.installer.route = .arenanet
    b.stage.button("Install")()
    await b.until("the download from ArenaNet") { b.installer.progress != nil }
    guard b.stage.buttons.map(\.title) == ["Downloading…", "Pause"], b.stage.screen.stage.progress?.detail == "Guild Wars 2 · 21 GB so far" else {
      stageFail("ArenaNet's download shows \(b.stage.buttons.map(\.title)), \(b.stage.screen.stage.progress?.detail ?? "")")
    }
    b.stage.button("Pause")()
    await b.until("Pause") { b.installer.downloadPaused && !b.installer.isBusy }
    guard b.stage.screen.stage.status.label == "Paused", b.stage.buttons.map(\.title) == ["Resume", "Uninstall…", "Repair"], b.calls("stop-waiting").isEmpty else {
      stageFail("a paused download: \(b.stage.screen.stage.status.label), \(b.stage.buttons.map(\.title))")
    }
    b.stage.button("Resume")()
    await b.until("Resume") { b.installer.downloading }
    b.stage.button("Pause")()
    await b.until("the second Pause") { b.installer.downloadPaused && !b.installer.isBusy }
    b.installer.choose(setup: URL(fileURLWithPath: "/x/Gw2Setup-64.exe"))
    await b.until("the file's check") { b.installer.setupCheck == .ok("Gw2Setup-64.exe · signed by ArenaNet LLC") }
    b.stage.button("Install")()
    await b.until("the dropped installer") { b.calls("install").count == 3 }
    guard b.calls("install") == ["install arenanet --download", "install arenanet --download", "install arenanet /x/Gw2Setup-64.exe"] else {
      stageFail("ArenaNet's installs ran as \(b.calls("install"))")
    }
    b.stage.button("Cancel")()
    await b.until("the end") { !b.installer.isBusy }
    b.remove()
  }

  // Play with an engine of another release: it waits for 0.2's Windows Steam, updates, and plays once,
  // however often Play was pressed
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
    guard b.calls("repair").count == 1, b.calls("play").count == 1, b.stage.buttons.map(\.title) == ["Starting Guild Wars 2…"] else {
      stageFail("after the update: \(b.calls("repair")), \(b.calls("play")), \(b.stage.buttons.map(\.title))")
    }
    b.remove()
  }

  // Play that prepares shaders first: a count of shaders on the stage while it runs, Skip asks once and
  // the same Play goes on into the game
  do {
    let b = FakeBackend(ready, [
      "play": #"echo "@step Preparing shaders"; echo "@progress shaders 1204 6432"; hold; echo "@step Starting Guild Wars 2"; echo "@done Starting Guild Wars 2.""#,
      "skip-prewarm": #"touch "$d/go"; echo "@done Skipped.""#,
    ])
    var idleAfterPlay = false
    b.installer.onIdle = { [weak installer = b.installer] in
      idleAfterPlay = installer?.launching == false && installer?.preparing == nil
    }
    b.stage.button("Play")()
    await b.until("the count") { b.installer.preparing?.progress != nil }
    let shown = b.stage.screen.stage
    guard shown.status.label == "Preparing shaders", shown.progress?.detail == "1,204 of 6,432 shaders", shown.progress?.fraction == 1204.0 / 6432,
          b.stage.buttons.map(\.title) == ["Preparing shaders…", "Skip"] else {
      stageFail("shaders being prepared: \(shown.status.label), \(shown.progress?.detail ?? "no detail"), \(b.stage.buttons.map(\.title))")
    }
    b.installer.session?.started = Date(timeIntervalSinceNow: -300)
    b.stage.button("Skip")()
    b.installer.skipPreparing()
    await b.until("the game's start") { !b.installer.launching }
    guard idleAfterPlay else { stageFail("Play did not release a held update after Skip") }
    guard b.calls("skip-prewarm").count == 1, b.calls("play").count == 1, b.installer.preparing == nil, b.stage.flow.blocked == nil,
          let started = b.installer.session?.started, started.timeIntervalSinceNow > -60, b.installer.applySession(["stage": "none"]),
          b.stage.buttons.map(\.title) == ["Starting Guild Wars 2…"] else {
      stageFail("after Skip: \(b.calls("skip-prewarm")), \(b.calls("play")), \(b.stage.buttons.map(\.title))")
    }
    b.remove()
  }

  // Two presses of Play start the game once. A Play that fails says why and leaves no session
  do {
    let b = FakeBackend(ready, ["play": #"echo "@error The engine is busy."; exit 1"#])
    let play = b.stage.button("Play")
    play()
    play()
    await b.until("the reason") { b.stage.flow.blocked != nil }
    guard b.calls("play").count == 1, b.installer.session == nil, let modal = b.stage.testModal, modal.title == "Can't start Guild Wars 2",
          modal.body == .message("The engine is busy.") else {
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

  // The app opened again while the game runs: it follows the session until the watcher ends it
  do {
    let b = FakeBackend(ready.merging(["session": "live", "busy": "game"]) { $1 })
    b.installer.refresh()
    await b.until("the session") { b.installer.session != nil }
    let steps: [([String: String], [String])] = [
      (["stage": "starting_game", "game": "yes", "watching": "yes"], ["Starting Guild Wars 2…"]),
      (["stage": "playing", "game": "yes", "game_elapsed": "65", "watching": "yes"], ["Show Game", "Uninstall…", "Repair"]),
    ]
    for (values, want) in steps {
      b.installer.applySession(values)
      guard b.stage.buttons.map(\.title) == want else { stageFail("the session \(values) shows \(b.stage.buttons.map(\.title))") }
      if values["stage"] == "playing", b.stage.screen.stage.session?.elapsedText != "1:05" { stageFail("the time played") }
    }
    b.installer.applySession(["stage": "none", "game": "no", "watching": "no"])
    guard b.installer.session == nil else { stageFail("the session goes on after its watcher") }
    b.remove()
  }

  // Every state's status and buttons
  let quiet = ["Uninstall…", "Repair"]
  let states: [(String, String, [String])] = [
    ("fresh", "Not installed", ["Install"]), ("arenanet", "Not installed", ["Install"]),
    ("arenanet-download", "Not installed", ["Install"]), ("arenanet-failed", "Stopped", ["Install"]),
    ("arenanet-downloading", "Downloading", ["Downloading…", "Pause"]), ("arenanet-paused", "Paused", ["Resume"] + quiet), ("existing", "Not installed", ["Install"]),
    ("failed", "Stopped", ["Install"]), ("fresh-old-macos-26-5", "Can't run here", ["Download 0.2.4", "Quit"]),
    ("installing", "Installing", ["Installing…", "Cancel"]), ("importing", "Installing", ["Installing…", "Cancel"]),
    ("waiting", "Downloading", ["Downloading…", "Stop waiting"]),
    ("steam-downloading", "Downloading", ["Downloading…", "Pause"]), ("steam-paused", "Paused", ["Resume"] + quiet),
    ("uninstalling", "Uninstalling", ["Uninstalling…"]),
    ("move-waiting", "Waiting", ["Waiting…", "Start fresh…"]), ("moving", "Moving", ["Moving from 0.1…", "Cancel"]),
    ("move-failed", "Stopped", ["Try again", "Start fresh…"]),
    ("rolled-back", "Rolled back", ["Move it back"] + quiet), ("moving-in", "Moving in", ["Moving in…"] + quiet),
    ("engine-waiting", "Waiting", ["Waiting…"]), ("engine-updating", "Updating engine", ["Updating engine…", "Cancel"]),
    ("engine-failed", "Repair failed", ["Try Again", "Uninstall…", "Play"]), ("ready", "Ready", ["Play"] + quiet),
    ("not_installed", "Can't play yet", ["Get Steam", "Uninstall…", "Retry"]), ("not_setup", "Can't play yet", ["Open Steam", "Uninstall…", "Retry"]),
    ("not_running", "Ready", ["Play"] + quiet),
    ("not_signed_in", "Can't play yet", ["Open Steam", "Uninstall…", "Retry"]), ("not_subscribed", "Can't play yet", ["Open Steam", "Uninstall…", "Retry"]),
    ("untrusted", "Can't play yet", ["Get Steam", "Uninstall…", "Retry"]), ("error", "Can't play yet", ["Open Steam", "Uninstall…", "Retry"]),
    ("session-starting", "Starting", ["Starting Guild Wars 2…"]), ("session-arenanet", "Starting", ["Starting Guild Wars 2…"]),
    ("session-playing", "Running", ["Show Game"] + quiet),
    ("session-preparing", "Preparing shaders", ["Preparing shaders…", "Skip"]),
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
  let game = ["route", "account", "launchopts", "quitAfterLaunch", "rawmouse", "mousespeed"]
  let display = ["retina", "fpscap", "metalfx", "nativefs", "launcher", "uiscale", "ncpu", "jobwakes", "eventpool", "fastlocks"]
  let addons = ["arcdps", "reshade", "reshade-import"]
  let help = ["hud", "debug", "collect-logs", "reset-shaders", "reinstall-engine"]
  let moved = ["origin": "moved", "move_game": "here", "rollback_version": "0.1.4"]
  let tabs: [(SettingsTab, [String: String], [String])] = [
    (.game, [:], game), (.game, ["rawmouse": "off"], game.filter { $0 != "mousespeed" }),
    (.display, [:], display),
    (.display, ["uiscale": "on"], display.prefix(6) + ["uiscale_size", "uiscale_sans", "uiscale_cinema"] + display.suffix(4)),
    (.addons, [:], addons), (.addons, ["reshade_folder": NSTemporaryDirectory()], addons.prefix(2) + ["reshade-folder", "reshade-import"]),
    (.help, [:], help), (.help, moved, help + ["rollback", "start-fresh"]),
    (.help, moved.merging(["move_game": "01"]) { $1 }, help + ["start-fresh"]),
    (.help, ["installed": "no", "old_install": "yes", "move_record": ""], help + ["start-fresh"]),
  ]
  for (tab, extra, want) in tabs {
    let got = drawer(extra).rows(tab)
    guard got == want else { fail("\(tab) with \(extra) has \(got), not \(want)") }
  }
  var shown = drawer()
  guard shown.settingsModel.tabs.map(\.title) == ["Game", "Display", "Addons", "Help", "Launcher"] else { fail("its tabs") }
  let explained = shown.settingsModel.tabs.flatMap(\.sections).flatMap(\.rows).filter { $0.subtitle != nil }.map(\.id)
  guard explained == ["arcdps", "reshade"] else { fail("the rows with a subtitle: \(explained)") }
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
        choices("account") == ["steam Steam", "arenanet ArenaNet"],
        choices("launcher") == ["off Off", "1.5 1.5×", "1.75 1.75×", "2 2×"] else { fail("a menu's choices") }

  // What can't change now, and the reason under it
  let blocked: [(String, [String: String], String?)] = [
    ("nativefs", ["running": "yes"], nil), ("arcdps", ["running": "yes"], nil),
    ("reset-shaders", ["running": "yes"], nil), ("retina", ["installed": "no"], nil),
    ("launcher", ["retina": "off", "launcher_state": "off:Needs Retina, which is off."], "Turn on Retina resolution first."),
    ("jobwakes", ["jobwakes_state": "off:My Wine build in this app (jdrly/wine d831f808236) doesn't have this switch."], "Not in this build."),
    ("arcdps", ["arcdps_state": "foreign", "arcdps_foreign": "d3d11.dll"], "Another d3d11.dll is in the game folder. Remove it first."),
    ("arcdps", ["addons_layout": "exclusive", "arcdps_state": "foreign", "reshade": "on", "reshade_state": "on"], "Turn off ReShade first."),
    ("reshade", ["reshade_state": "blocked", "reshade_blocker": "d3d11.dll dxgi.dll"],
     "Another addon's d3d11.dll and dxgi.dll are in the game folder. Remove them first."),
  ]
  for (id, extra, why) in blocked {
    let s = drawer(extra)
    guard s.row(id)?.error == why, !s.press(id), s.flow.question == nil else { fail("\(id) with \(extra): \(s.row(id)?.error ?? "no reason")") }
  }
  // (its row shows only with Direct mouse input on, which takes that reason away)
  let speed = drawer(["mousespeed_state": "off:Needs Direct mouse input, which is off."]).row("mousespeed")
  guard let speed, speed.error == nil, !speed.dimmed else { fail("Camera speed: \(speed?.error ?? "no row")") }

  // From its disk image the app changes nothing
  let onImage = gw2Stage(installer("ready"), settings: settings(), place: .diskImage)
  guard !onImage.press("retina"), !onImage.press("arcdps"), !onImage.press("reinstall-engine") else { fail("a change from the disk image") }

  // The panes of 0.2's Settings window, until a tab was open here
  let defaults = UserDefaults(suiteName: "gw2om-render-\(UUID().uuidString)")!
  for (pane, tab) in [("graphics", SettingsTab.display), ("performance", .display), ("interface", .display), ("game", .game), ("mouse", .game),
                      ("updates", .help), ("troubleshooting", .help), ("", .game)] {
    defaults.set(pane, forKey: SettingsTab.oldPaneKey)
    guard SettingsTab.last(in: defaults) == tab else { fail("the pane \(pane) opens \(SettingsTab.last(in: defaults))") }
  }
  defaults.set("addons", forKey: SettingsTab.lastKey)
  guard SettingsTab.last(in: defaults) == .addons else { fail("the last tab") }

  // Every change through a script that, as gw2om.sh, refuses one that comes while another runs
  let conf = ["installed": "yes", "running": "no", "route": "steam", "retina": "on", "hud": "off", "fpscap": "off", "launchopts": "",
              "arcdps": "off", "arcdps_state": "off", "reshade": "off", "reshade_state": "off"]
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

  // An addon goes in only after a yes, which names where it downloads from. Without its @done the
  // switch goes back
  do {
    let b = await backend(), s = b.stage.settings
    guard b.stage.press("reshade"), let ask = b.stage.testModal, ask.primaryAction.title == "Cancel", case .message(let text) = ask.body,
          text.contains("It downloads from reshade.me") else { fail("ReShade's question") }
    ask.primaryAction.action()
    guard b.stage.testModal == nil, b.calls("set").isEmpty, s.values["reshade"] == "off", b.stage.press("reshade") else { fail("Cancel turns ReShade on") }
    b.stage.testModal?.secondaryAction?.action()
    guard s.reshade.working, !b.stage.press("arcdps"), !b.stage.press("retina") else { fail("rows next to an addon at work") }
    await b.until("ReShade") { !s.addonWorking }
    guard s.values["reshade"] == "on", b.calls("set") == ["set reshade on"] else { fail("ReShade: \(b.calls("set"))") }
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
    // Files dropped on the window go to ReShade only while the drawer is open with no question in front
    let files = [URL(fileURLWithPath: "/x/Two.ini")]
    guard !b.stage.dropReshade(files) else { fail("a drop behind a report") }
    b.stage.testModal?.primaryAction.action()
    guard b.stage.dropReshade(files), b.stage.navigation.selectedSettingsTabID == SettingsTab.addons.rawValue else { fail("a drop on Settings") }
    await b.until("the drop") { s.importedPreset != nil }
    b.stage.testModal?.primaryAction.action()
    b.stage.navigation.closeDrawer()
    guard !b.stage.dropReshade(files), b.calls("reshade").last == "reshade import /x/Two.ini" else { fail("a drop with the drawer closed") }
    b.remove()
  }
}

// MARK: - The stage's pictures

// The stage in every state, through the host the app's window shows
@MainActor
func renderStage(_ dir: URL) async {
  let legal = LauncherLegalModel.gw2()
  let large = CGSize(width: 1100, height: 700), small = CGSize(width: 760, height: 540)
  @MainActor func needSteam(_ stage: GW2Stage, _ word: String) {
    stage.flow.installer.status["steam_status"] = word
    stage.flow.installer.steamAnswer = .init(status: word, reason: steamReasons[word]!)
  }
  let folderProblem = "This folder has no Guild Wars 2 in it: it needs Gw2-64.exe and a Gw2.dat of more than 1 GB."
  var states: [(String, String, CGSize, @MainActor (GW2Stage) -> Void)] = [
    ("checking", "ready", large, { $0.flow.installer.status = [:] }),
    ("choose", "choose", large, { _ in }),
    ("choose-small", "choose", small, { _ in }),
    ("arenanet", "arenanet", large, { _ in }),
    ("arenanet-download", "arenanet-download", large, { _ in }),
    ("arenanet-download-small", "arenanet-download", small, { _ in }),
    ("arenanet-bad-file", "arenanet", large, { $0.flow.installer.setupCheck = .bad("This program is not signed. Download Gw2Setup-64.exe again from ArenaNet's site.") }),
    ("arenanet-bad-file-small", "arenanet", small, { $0.flow.installer.setupCheck = .bad("This program is not signed. Download Gw2Setup-64.exe again from ArenaNet's site.") }),
    ("arenanet-small", "arenanet", small, { _ in }),
    ("arenanet-failed", "arenanet-failed", large, { _ in }),
    ("arenanet-failed-small", "arenanet-failed", small, { _ in }),
    ("arenanet-downloading", "arenanet-downloading", large, { _ in }),
    ("arenanet-downloading-small", "arenanet-downloading", small, { _ in }),
    ("arenanet-paused", "arenanet-paused", large, { _ in }),
    ("arenanet-paused-small", "arenanet-paused", small, { _ in }),
    ("existing", "existing", large, { _ in }),
    ("existing-small", "existing", small, { _ in }),
    ("existing-none", "existing-none", large, { _ in }),
    ("existing-refused", "existing", large, { $0.flow.installer.folderProblem = folderProblem }),
    ("existing-refused-small", "existing", small, { $0.flow.installer.folderProblem = folderProblem }),
    ("existing-failed-small", "failed", small, { $0.flow.installer.route = .existing; $0.flow.installer.scanned = true }),
    ("failed", "failed", large, { _ in }),
    ("failed-small", "failed", small, { _ in }),
    ("old-macos", "fresh-old-macos-26-5", large, { _ in }),
    ("installing", "installing", large, { _ in }),
    ("installing-small", "installing", small, { _ in }),
    ("importing", "importing", large, { _ in }),
    ("steam-downloading", "steam-downloading", large, { _ in }),
    ("steam-downloading-small", "steam-downloading", small, { _ in }),
    ("steam-paused", "steam-paused", large, { _ in }),
    ("steam-paused-small", "steam-paused", small, { _ in }),
    ("waiting", "waiting", large, { _ in }),
    ("uninstalling", "uninstalling", large, { _ in }),
    ("move-waiting", "move-waiting", large, { _ in }),
    ("moving", "moving", large, { _ in }),
    ("move-failed", "move-failed", large, { _ in }),
    ("moved", "moved", large, { _ in }),
    ("moved-small", "moved", small, { _ in }),
    ("moved-ready", "moved", large, { $0.flow.installer.phase = .idle }),
    ("moved-ready-small", "moved", small, { $0.flow.installer.phase = .idle }),
    ("rolled-back", "rolled-back", large, { _ in }),
    ("moving-in", "moving-in", large, { _ in }),
    ("engine-waiting", "engine-waiting", large, { _ in }),
    ("engine-updating", "engine-updating", large, { _ in }),
    ("engine-failed", "engine-failed", large, { _ in }),
    ("ready", "ready", large, { _ in }),
    ("ready-small", "ready", small, { _ in }),
    ("ready-repair", "ready-repair", large, { _ in }),
    ("ready-repair-small", "ready-repair", small, { _ in }),
    ("engine-failed-small", "engine-failed", small, { _ in }),
    ("rolled-back-small", "rolled-back", small, { _ in }),
    ("steam-checking", "not_setup", large, { $0.flow.installer.retryingSteam = true }),
    ("steam-moved", "moved", large, { needSteam($0, "not_installed") }),
    ("steam-moved-ready-small", "moved", small, { $0.flow.installer.phase = .idle; needSteam($0, "not_installed") }),
    ("buy-gems", "ready", large, { $0.askBuyGems() }),
    ("buy-gems-small", "ready", small, { $0.askBuyGems() }),
    ("starting-gems", "session-starting-gems", large, { _ in }),
    ("playing-gems", "session-playing-gems", large, { _ in }),
    ("playing-gems-small", "session-playing-gems", small, { _ in }),
    ("starting", "session-starting", large, { _ in }),
    ("starting-small", "session-starting", small, { _ in }),
    ("preparing", "session-preparing", large, { _ in }),
    ("preparing-small", "session-preparing", small, { _ in }),
    ("starting-arenanet", "session-arenanet", large, { _ in }),
    ("playing", "session-playing", large, { _ in }),
    ("playing-small", "session-playing", small, { _ in }),
    ("blocked", "choose", large, { $0.flow.blocked = .init(title: "Can't install now", message: "Guild Wars 2 is running. Quit it first.") }),
    ("copy", "existing", large, { $0.flow.confirmCopy = $0.flow.installer.chosenGame }),
    ("uninstall", "ready", large, { $0.flow.confirmUninstall = true }),
    ("rollback", "rolled-back", large, { $0.flow.showRollback = true }),
    ("log", "failed", large, { $0.flow.installer.log = ["▸ Checking your Mac", "▸ Downloading the engine", "✕ The download failed (curl status 6)."]; $0.flow.showLog = true }),
    ("collecting-logs", "ready", large, { $0.logs.busy = true }),
  ]
  // What Steam for Mac needs, before Play and before an install
  for word in steamReasons.keys.sorted() {
    for (suffix, size) in [("", large), ("-small", small)] {
      states.append(("steam-\(word)\(suffix)", word, size, { _ in }))
      states.append(("choose-steam-\(word)\(suffix)", "choose", size, { needSteam($0, word) }))
    }
  }
  let queue = RenderQueue()
  for (name, state, size, adjust) in states {
    let shown = gw2Stage(installer(state))
    adjust(shown)
    // (.picture: the kit's spinners and bars stand still)
    await queue.draw(LauncherHostGW2(stage: shown, offer: Updates.Offer(), legal: legal).environment(\.kitChrome, .picture),
                     size: size, dark: true, to: dir.appendingPathComponent("stage-\(name).png"))
  }
  let blocked = gw2Stage(installer("ready"), place: .diskImage)
  await queue.draw(LauncherHostGW2(stage: blocked, offer: Updates.Offer(), legal: legal).environment(\.kitChrome, .picture),
                   size: large, dark: true, to: dir.appendingPathComponent("stage-disk-image.png"))
  await queue.finish()
}

// Settings' five tabs through the same host, with what blocks a row, the addons at work and the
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
    ("launcher", .launcher, [:], plain),
    ("game", .game, ["launchopts": "-maploadinfo", "mousespeed_state": "ok"], plain),
    ("game-arenanet", .game, ["route": "arenanet", "account": "arenanet", "rawmouse": "off"], plain),
    ("game-refused", .game, [:], { $0.settings.fail("launchopts", "Use up to 200 letters, digits, spaces and - _ . : = , / + only.") }),
    ("display", .display, ["fpscap": "60"], plain),
    ("display-larger", .display, ["uiscale": "on", "uiscale_addon": "on", "launcher": "1.75"], plain),
    ("display-blocked", .display, ["retina": "off", "launcher_state": "off:Needs Retina, which is off.", "uiscale_addon": "foreign"], plain),
    ("display-running", .display, ["running": "yes"], plain),
    ("display-ask-larger", .display, [:], { _ = $0.press("uiscale") }),
    ("addons", .addons, folder, plain),
    ("addons-on", .addons, folder.merging(["arcdps": "on", "arcdps_state": "on", "reshade": "on", "reshade_state": "on"]) { $1 }, plain),
    ("addons-downloading", .addons, ["reshade": "on"], { s in
      s.settings.reshade.working = true
      s.settings.reshade.progress = .init(label: "ReShade", done: 1_650_000, total: 4_075_064)
    }),
    ("addons-blocked", .addons, ["arcdps_state": "foreign", "arcdps_foreign": "d3d11.dll", "reshade_state": "blocked",
                                 "reshade_blocker": "d3d11.dll dxgi.dll"], plain),
    ("addons-ask-arcdps", .addons, [:], { _ = $0.press("arcdps") }),
    ("addons-ask-reshade", .addons, [:], { _ = $0.press("reshade") }),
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
                       size: size, dark: true, to: dir.appendingPathComponent("drawer-\(name)\(variant).png"))
    }
  }
  await queue.finish()
}

// MARK: - The About panel

// The About panel's content as AppKit's standard panel lays it out: the icon, the name, the version
// and the credits (AppActions.aboutOptions, what the menu's About item shows)
@MainActor
func renderAbout(_ dir: URL) async {
  let queue = RenderQueue()
  for dark in [false, true] {
    await queue.draw(AboutRender(options: AppActions.aboutOptions(credits: Installer().credits)),
                     size: CGSize(width: 300, height: 470), dark: dark,
                     to: dir.appendingPathComponent("about-\(dark ? "dark" : "light").png"))
  }
  await queue.finish()
}

struct AboutRender: View {
  let options: [NSApplication.AboutPanelOptionKey: Any]
  var body: some View {
    VStack(spacing: 6) {
      Image(nsImage: NSImage(contentsOf: Kit.resources.appendingPathComponent("AppIcon.icns")) ?? NSImage())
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
