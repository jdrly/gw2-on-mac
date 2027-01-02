import AppKit
@preconcurrency import ScreenCaptureKit
import SwiftUI

// Every state of the window, each brought about by a gw2om.sh of its own (GW2Sandbox). GW2ModelTests
// checks what each one says and offers, and --render draws it.
@MainActor
struct GW2Preview {
  typealias Prepare = @MainActor (GW2LauncherModel, GW2Sandbox) async throws -> Void

  let name: String
  // the stage's status and the titles of its buttons
  let label: String
  let titles: [String]
  var status = GW2Sandbox.ready
  // what a command's `cp "$d/after" "$d/status"` changes the status to
  var after: [String: String]?
  var settings = GW2Sandbox.settings
  var commands = [String: String]()
  var route: GW2Route?
  var place = AppPlace.fine
  var looks = true
  var prepare: Prepare = { _, _ in }

  func open() async throws -> (model: GW2LauncherModel, box: GW2Sandbox) {
    let box = try GW2Sandbox(status, settings: settings, commands)
    do {
      if let after { try box.set(after, file: "after") }
      let model = try await box.model(route: route, place: place, looks: looks)
      try await prepare(model, box)
      return (model, box)
    } catch {
      box.remove()
      throw GW2Failure("\(name): \(error.localizedDescription)")
    }
  }

  // MARK: Steps

  private static func with(_ base: [String: String], _ extra: [String: String]) -> [String: String] { base.merging(extra) { $1 } }

  private static func waits(_ done: @escaping @MainActor (GW2LauncherModel) -> Bool) -> Prepare {
    { model, box in try await box.until("its state") { done(model) } }
  }

  private static func press(_ title: String, _ done: @escaping @MainActor (GW2LauncherModel) -> Bool) -> Prepare {
    { model, box in
      try model.press(title)
      try await box.until("what \(title) does") { done(model) }
    }
  }

  // Uses a row of the drawer, and says yes to its question
  private static func row(_ id: String, _ done: @escaping @MainActor (GW2LauncherModel) -> Bool) -> Prepare {
    { model, box in
      model.change(id)
      try await box.until("the question of \(id)") { model.modal != nil }
      model.modal?.primaryAction.action()
      try await box.until("what \(id) does") { done(model) }
    }
  }

  // MARK: The stage

  static let stage: [GW2Preview] = [
    .init(name: "checking", label: "Checking this Mac", titles: ["Checking this Mac"], commands: ["status": "hold"], looks: false),
    .init(name: "check-failed", label: "Check failed", titles: ["Check Again"],
          commands: ["status": "echo '@error The app is incomplete. Download it again.'; exit 1"]),
    .init(name: "disk-image", label: "Can't run here", titles: ["Quit"], place: .diskImage),
    .init(name: "old-macos", label: "Can't run here", titles: ["Download 0.2.4", "Quit"],
          status: with(GW2Sandbox.empty, ["macos": "26.5", "macos_ok": "no", "fallback_version": "0.2.4",
                                          "fallback_dmg": "https://example.com/0.2.4.dmg"])),

    .init(name: "choose", label: "Not installed", titles: ["Install"], status: GW2Sandbox.empty),
    .init(name: "choose-no-room", label: "Not installed", titles: ["Install"], status: with(GW2Sandbox.empty, ["disk_free": "62000000000"])),
    .init(name: "arenanet", label: "Not installed", titles: ["Install"], status: GW2Sandbox.empty, route: .arenanet),
    .init(name: "arenanet-file", label: "Not installed", titles: ["Install"], status: GW2Sandbox.empty,
          commands: ["check-setup": "echo '@done Gw2Setup-64.exe · signed by ArenaNet, LLC'"], prepare: file),
    .init(name: "arenanet-bad-file", label: "Not installed", titles: ["Install"], status: GW2Sandbox.empty,
          commands: ["check-setup": "echo \"@error This program is not signed. Download Gw2Setup-64.exe again from ArenaNet's site.\""],
          prepare: file),
    .init(name: "arenanet-failed", label: "Stopped", titles: ["Install"], status: GW2Sandbox.empty,
          commands: ["install": "echo '@error The download from ArenaNet failed. Try again, or drop Gw2Setup-64.exe below.'"],
          route: .arenanet, prepare: press("Install", stopped)),
    .init(name: "existing", label: "Not installed", titles: ["Install"], status: GW2Sandbox.empty, commands: ["scan": found],
          route: .existing, prepare: waits { !$0.gameFolders.isEmpty }),
    .init(name: "existing-none", label: "Not installed", titles: ["Install"], status: GW2Sandbox.empty, commands: ["scan": ":"],
          route: .existing, prepare: waits { !$0.scanning }),
    .init(name: "existing-refused", label: "Not installed", titles: ["Install"], status: GW2Sandbox.empty,
          commands: ["scan": found, "check-game": "echo '@error This folder has no Guild Wars 2 in it: it needs Gw2-64.exe and a Gw2.dat of more than 1 GB.'"],
          route: .existing, prepare: { model, box in
            model.choose(gameFolder: URL(fileURLWithPath: "/Volumes/Games"))
            try await box.until("the folder's answer") { model.folderProblem != nil && !model.gameFolders.isEmpty }
          }),

    .init(name: "installing", label: "Installing", titles: ["Installing", "Cancel"], status: GW2Sandbox.empty,
          commands: ["install": "echo '@phase 3'; echo '@progress Gw2Setup-64.exe 2100000 3400000'; hold"],
          prepare: press("Install") { $0.progress != nil }),
    .init(name: "importing", label: "Installing", titles: ["Installing", "Cancel"], status: GW2Sandbox.empty,
          commands: ["scan": found, "install": "echo '@phase 4'; echo '@progress Guild Wars 2 31200000000 71400000000'; hold"],
          route: .existing, prepare: { model, box in
            try await box.until("the folders") { !model.gameFolders.isEmpty }
            try model.press("Install")
            try await box.until("the question") { model.modal != nil }
            model.modal?.primaryAction.action()
            try await box.until("the copy") { model.progress != nil }
          }),
    .init(name: "cancelling", label: "Cancelling", titles: ["Cancelling", "Cancel"], status: GW2Sandbox.empty,
          commands: ["install": "trap 'hold; exit 143' TERM; echo '@phase 2'; hold"], prepare: { model, box in
            try await press("Install") { $0.stepIndex == 1 }(model, box)
            try await press("Cancel") { $0.stopping }(model, box)
          }),
    .init(name: "failed", label: "Stopped", titles: ["Install"], status: GW2Sandbox.empty,
          commands: ["install": "echo '@step Downloading the engine'; echo '@error \(noEngine)'"], prepare: press("Install", stopped)),
    .init(name: "steam-downloading", label: "Downloading", titles: ["Downloading", "Pause"], status: GW2Sandbox.empty,
          commands: ["install": download], prepare: press("Install") { $0.progress != nil }),
    .init(name: "steam-paused", label: "Paused", titles: ["Resume"], status: GW2Sandbox.paused),
    .init(name: "arenanet-downloading", label: "Downloading", titles: ["Downloading", "Pause"], status: GW2Sandbox.empty,
          commands: ["install": download], route: .arenanet, prepare: press("Install") { $0.progress != nil }),
    .init(name: "arenanet-paused", label: "Paused", titles: ["Resume"],
          status: with(GW2Sandbox.paused, ["route": "arenanet", "account": "arenanet"]), route: .arenanet),
    .init(name: "waiting", label: "Downloading", titles: ["Downloading", "Stop waiting"],
          status: with(GW2Sandbox.paused, ["route": "arenanet", "account": "arenanet", "stage": "waiting_game", "busy": "installer"]),
          route: .arenanet, prepare: waits { $0.phase == .waitingForGame }),
    .init(name: "uninstalling", label: "Uninstalling", titles: ["Uninstalling"],
          commands: ["uninstall": "echo '@phase 2'; hold"], prepare: row("uninstall") { $0.stepIndex == 1 }),

    .init(name: "move-waiting", label: "Waiting", titles: ["Waiting", "Start fresh…"],
          status: with(GW2Sandbox.moving, [
            "move_busy": "steam", "move_wait": "Steam is running in GW2 on Mac 0.1. Quit Steam there (Steam > Exit), and the move starts.",
          ]), prepare: waits { $0.phase == .waitingForOld }),
    .init(name: "moving", label: "Moving", titles: ["Moving", "Cancel"], status: GW2Sandbox.moving,
          commands: ["install": "echo '@phase 4'; echo '@progress Guild Wars 2 31200000000 72400000000'; hold"],
          prepare: waits { $0.progress != nil }),
    .init(name: "move-failed", label: "Stopped", titles: ["Try again", "Start fresh…"], status: GW2Sandbox.moving,
          commands: ["install": "echo '@error \(noEngine)'"], prepare: waits(stopped)),
    .init(name: "moved", label: "Ready", titles: ["Play"], status: GW2Sandbox.moving, after: GW2Sandbox.moved,
          commands: ["install": """
            cp "$d/after" "$d/status"
            echo "@done Your install moved from GW2 on Mac 0.1: Guild Wars 2 (moved on this disk, no extra space), your game settings, \
            your addons as they were (arcdps, ReShade with your presets) and your settings. To play on GW2 on Mac 0.1 again, choose \
            Go back to 0.1.4 in Settings › Help. Press Play."
            """], prepare: waits { $0.panel == .ready }),
    .init(name: "moved-ready", label: "Ready", titles: ["Play"], status: GW2Sandbox.moved),
    .init(name: "rolled-back", label: "Rolled back", titles: ["Move it back"], status: rolledBack),
    .init(name: "moving-in", label: "Moving in", titles: ["Moving in"], status: rolledBack, commands: ["move-in": "hold"],
          prepare: press("Move it back") { $0.phase == .working(.moveIn) }),

    .init(name: "engine-waiting", label: "Waiting", titles: ["Waiting"],
          status: with(GW2Sandbox.ready, ["engine_installed": "old", "busy": "steam"]), prepare: waits { $0.phase == .waitingForEngine }),
    .init(name: "engine-updating", label: "Updating engine", titles: ["Updating engine", "Cancel"],
          status: with(GW2Sandbox.ready, ["engine_installed": "old", "engine_sync": "needs_sync"]),
          commands: ["repair": "echo '@phase 1'; echo '@progress Game engine 48200000 131846212'; hold"],
          prepare: waits { $0.progress != nil }),
    .init(name: "engine-failed", label: "Repair failed", titles: ["Try Again", "Play"],
          status: with(GW2Sandbox.ready, ["engine_installed": "old", "engine_sync": "needs_sync"]),
          commands: ["repair": "echo '@error \(noEngine) The engine here stays in place. Click Repair to try again.'"],
          prepare: waits(stopped)),
    .init(name: "needs-repair", label: "Engine repair required", titles: ["Repair Engine", "Help"],
          status: with(GW2Sandbox.ready, ["engine_sync": "needs_repair"])),
    .init(name: "repairing", label: "Repairing", titles: ["Repairing", "Cancel"],
          commands: ["repair": "echo '@phase 2'; hold"], prepare: { model, box in
            model.change("repair")
            try await box.until("the repair") { model.stepIndex == 1 }
          }),
    .init(name: "repaired", label: "Ready", titles: ["Play"], commands: ["repair": "echo '@done Repaired.'"], prepare: { model, box in
      model.change("repair")
      try await box.until("the repair") { model.phase == .succeeded(.repair, "Repaired.") }
    }),

    .init(name: "ready", label: "Ready", titles: ["Play"]),
    .init(name: "needs-sync", label: "Ready", titles: ["Play"], status: with(GW2Sandbox.ready, ["engine_sync": "needs_sync"])),
    .init(name: "update", label: "Update available", titles: ["Play", "Update to 1.0.1"], prepare: { model, _ in model.updater.offer("1.0.1") }),
    .init(name: "collecting-logs", label: "Ready", titles: ["Play"], commands: ["collect-logs": holdAlone], prepare: { model, _ in model.collectLogs() }),
    .init(name: "launch-failed", label: "Launch failed", titles: ["Try Again", "Help"],
          commands: ["play": "echo '@error The game closed before it opened its window. Try again.'"],
          prepare: press("Play") { $0.launchFailure != nil }),
    .init(name: "starting", label: "Starting", titles: ["Starting"], commands: ["play": "hold", "session-status": "echo stage=none"],
          prepare: press("Play") { $0.launching }),
    .init(name: "starting-gems", label: "Starting", titles: ["Starting"], commands: ["play": "hold", "session-status": "echo stage=none"],
          prepare: row("buy-gems") { $0.launching }),
    .init(name: "starting-arenanet", label: "Starting", titles: ["Starting"],
          status: with(GW2Sandbox.ready, ["route": "arenanet", "account": "arenanet"]), settings: with(GW2Sandbox.settings, ["account": "arenanet"]),
          commands: ["play": "hold", "session-status": "echo stage=none"], prepare: press("Play") { $0.launching }),
    .init(name: "preparing", label: "Preparing shaders", titles: ["Preparing shaders", "Skip"],
          commands: ["play": "echo '@step Preparing shaders'; echo '@progress shaders 1204 6432'; hold", "session-status": "echo stage=none"],
          prepare: press("Play") { $0.preparing?.progress != nil }),
    .init(name: "playing", label: "Running", titles: ["Show Game"], status: running, settings: with(GW2Sandbox.settings, ["running": "yes"]),
          commands: ["session-status": playing], prepare: waits { $0.panel == .playing }),
    .init(name: "restart-pending", label: "Restart pending", titles: ["Show Game"], status: running, commands: ["session-status": playing],
          prepare: { model, box in
            try await box.until("the session") { model.panel == .playing }
            _ = model.updater.postpone(version: "1.0.1") {}
          }),
  ] + steam

  // What Steam for Mac needs before Play, and before an install
  private static let steam: [GW2Preview] = reasons.keys.sorted().flatMap { word -> [GW2Preview] in
    let commands = ["steam-status": "echo steam_status=\(word); echo \"steam_reason=\(reasons[word] ?? "")\""]
    let buttons = [["not_installed", "untrusted"].contains(word) ? "Get Steam" : "Open Steam", "Retry"]
    let plays = word == "not_running"
    return [
      .init(name: "steam-" + word, label: plays ? "Ready" : "Can't play yet", titles: plays ? ["Play"] : buttons,
            status: with(GW2Sandbox.ready, ["steam_status": word]), commands: commands, prepare: waits { plays || $0.steamAnswer != nil }),
      .init(name: "choose-steam-" + word, label: "Not installed", titles: buttons, status: with(GW2Sandbox.empty, ["steam_status": word]),
            commands: commands, prepare: waits { $0.steamAnswer != nil }),
    ]
  } + [
    .init(name: "steam-checking", label: "Can't play yet", titles: ["Checking Steam"], status: with(GW2Sandbox.ready, ["steam_status": "not_setup"]),
          commands: ["steam-status": "hold"], prepare: { model, _ in model.checkSteam(retry: true) }),
  ]

  // MARK: Questions and the drawers

  static let covered: [GW2Preview] = [
    .init(name: "ask-blocked", label: "Not installed", titles: ["Install"], status: with(GW2Sandbox.empty, ["busy": "steam"]),
          prepare: press("Install") { $0.modal != nil }),
    .init(name: "ask-copy", label: "Not installed", titles: ["Install"], status: GW2Sandbox.empty, commands: ["scan": found],
          route: .existing, prepare: { model, box in
            try await box.until("the folders") { !model.gameFolders.isEmpty }
            try await press("Install") { $0.modal != nil }(model, box)
          }),
    .init(name: "ask-uninstall", label: "Ready", titles: ["Play"], prepare: asks("uninstall", .help)),
    .init(name: "ask-rollback-download", label: "Rolled back", titles: ["Move it back"], status: rolledBack,
          prepare: { model, _ in model.showRollback() }),
    .init(name: "ask-buy-gems", label: "Ready", titles: ["Play"], prepare: asks("buy-gems", .game)),
    .init(name: "log", label: "Stopped", titles: ["Install"], status: GW2Sandbox.empty,
          commands: ["install": "echo '@step Checking your Mac'; echo '@step Downloading the engine'; echo '@error \(noEngine)'"],
          prepare: { model, box in
            try await press("Install", stopped)(model, box)
            model.showLog()
          }),
    drawer("game", .game, ["launchopts": "-maploadinfo"]),
    drawer("game-arenanet", .game, ["route": "arenanet", "account": "arenanet", "rawmouse": "off"]),
    drawer("game-refused", .game, commands: ["set": "echo '@error Unknown setting -shader=%TEMP%'"]) { model, box in
      model.settings.set("launchopts", "-shader=%TEMP%")
      try await box.until("the refusal") { model.settings.failure != nil }
    },
    drawer("display", .display, ["fpscap": "60"]),
    drawer("display-menu", .display) { model, _ in model.navigation.settingsMenuID = "fpscap" },
    drawer("display-larger", .display, ["uiscale": "on", "uiscale_addon": "on", "launcher": "1.75"]),
    drawer("display-blocked", .display, ["retina": "off", "launcher_state": "off:Needs Retina, which is off.", "uiscale_addon": "foreign"]),
    drawer("display-running", .display, ["running": "yes"]),
    drawer("display-ask-larger", .display) { model, _ in model.change("uiscale") },
    drawer("addons", .addons, ["reshade_folder": NSTemporaryDirectory()]),
    drawer("addons-on", .addons, ["arcdps": "on", "arcdps_state": "on", "reshade": "on", "reshade_state": "on"]),
    drawer("addons-downloading", .addons, commands: ["set": "echo '@progress ReShade 1650000 4075064'; hold"]) { model, box in
      try await row("reshade") { $0.settings.addon?.progress != nil }(model, box)
    },
    drawer("addons-blocked", .addons, ["arcdps_state": "foreign", "arcdps_foreign": "d3d11.dll", "reshade_state": "blocked",
                                       "reshade_blocker": "d3d11.dll dxgi.dll"]),
    drawer("addons-ask-arcdps", .addons) { model, _ in model.change("arcdps") },
    drawer("addons-ask-reshade", .addons) { model, _ in model.change("reshade") },
    drawer("addons-ask-preset", .addons, commands: ["reshade": "echo '@preset Golden Hour.ini'; echo '@done \(report)'"], imports),
    drawer("addons-report", .addons, commands: ["reshade": "echo '@done \(report)'"], imports),
    drawer("help", .help),
    drawer("help-moved", .help, status: GW2Sandbox.moved),
    drawer("help-unreadable", .help, commands: ["settings": "exit 1"]),
    drawer("help-working", .help, commands: ["reset-shaders": "hold"]) { model, box in
      try await row("reset-shaders") { $0.action != nil }(model, box)
    },
    drawer("help-ask-engine", .help) { model, _ in model.change("reinstall-engine") },
    drawer("help-ask-go-back", .help, status: GW2Sandbox.moved) { model, _ in model.change("rollback") },
    drawer("help-ask-start-fresh", .help, status: GW2Sandbox.moved) { model, _ in model.change("start-fresh") },
    drawer("launcher", .launcher),
    opened("social") { $0.openDrawer(.social) },
    .init(name: "patch-notes", label: "Ready", titles: ["Play"]) { model, _ in
      model.releaseNotes = notes
      model.navigation.openDrawer(.patchNotes)
    },
    opened("legal") { $0.openDrawer(.legal) },
    opened("license") { navigation in
      navigation.openDrawer(.legal)
      navigation.openLicense("inter")
    },
  ]

  private static func drawer(_ name: String, _ tab: GW2SettingsTab, _ settings: [String: String] = [:],
                             status: [String: String] = GW2Sandbox.ready, commands: [String: String] = [:],
                             _ then: @escaping Prepare = { _, _ in }) -> GW2Preview {
    .init(name: "settings-" + name, label: "Ready", titles: ["Play"], status: status, settings: with(GW2Sandbox.settings, settings),
          commands: commands, prepare: { model, box in
            model.openSettings(tab)
            try await then(model, box)
          })
  }

  private static func opened(_ name: String, _ open: @escaping @MainActor (LauncherNavigationState) -> Void) -> GW2Preview {
    .init(name: name, label: "Ready", titles: ["Play"], prepare: { model, _ in open(model.navigation) })
  }

  private static func asks(_ id: String, _ tab: GW2SettingsTab) -> Prepare {
    { model, box in
      model.openSettings(tab)
      model.change(id)
      try await box.until("the question") { model.modal != nil }
    }
  }

  private static let notes = LauncherReleasesState.loaded(entries: [
    ("1.0.1", .available, "## What's new\n- The launcher keeps its place after an update.\n- Repair says which file it replaced."),
    ("1.0.0", .installed, "The launcher is new, and looks at home on macOS 27.\n\n## Settings\n- Every setting of 0.3 is still here.\n"
      + "- A change that didn't save says so in its row.\n\n## Known issues\n- The first start after an update takes longer."
      + "\n\nAsk in the [Discord](https://example.com/help)."),
  ].map { (version: String, badge: LauncherReleaseBadge, text: String) in
    .init(id: version, tagName: "v" + version, version: version, title: version, badge: badge, url: GW2.website,
          blocks: LauncherReleaseMarkdownParser.parse(text))
  })

  // MARK: What the scripts say

  private static let stopped: @MainActor (GW2LauncherModel) -> Bool = { if case .failed = $0.phase { !$0.busy } else { false } }
  private static let noEngine = "The download of the game engine failed (curl status 6). Check your internet connection and try again."
  private static let download = "trap 'exit 143' TERM; echo '@phase 4'; echo '@progress Guild Wars 2 21400000000 0'; hold"
  private static let holdAlone = #"d=$(dirname "$0"); until [ -e "$d/go" ] || [ ! -d "$d" ]; do sleep 0.05; done"#
  private static let playing = "echo stage=playing; echo game=yes; echo watching=yes; echo game_elapsed=3725"
  private static let running = with(GW2Sandbox.ready, ["busy": "game", "session": "live"])
  private static let rolledBack = with(GW2Sandbox.ready, ["origin": "moved", "old_install": "yes", "move_record": "moved", "move_game": "01", "game": "no"])
  private static let report = "Added 1 preset to Presets, 148 shader files to Shaders/Golden Hour and 12 images to Textures/Golden Hour. "
    + "This preset uses 14 effects. 2 are missing: qUINT_mxao.fx and qUINT_lightroom.fx."

  private static let file: Prepare = { model, box in
    model.choose(setup: URL(fileURLWithPath: "/Users/you/Downloads/Gw2Setup-64.exe"))
    try await box.until("the file's check") { model.setupCheck != .checking }
  }

  private static let imports: Prepare = { model, box in
    model.settings.importReshade([URL(fileURLWithPath: "/x/Golden Hour.ini")])
    try await box.until("the import") { model.modal != nil }
  }

  // gw2om.sh scan: source, route, bytes, same disk, has settings, path
  private static let found = [
    ["CrossOver · Steam", "steam", "71400000000", "yes", "yes",
     "/Users/you/Library/Application Support/CrossOver/Bottles/Steam/drive_c/Program Files (x86)/Steam/steamapps/common/Guild Wars 2"],
    ["Whisky · Guild Wars 2", "arenanet", "69800000000", "yes", "yes",
     "/Users/you/Library/Containers/com.isaacmarovitz.Whisky/Bottles/5F0C2A9E/drive_c/Program Files/Guild Wars 2"],
    ["Folder · Games", "arenanet", "70100000000", "no", "no", "/Volumes/Games/Guild Wars 2"],
  ].map { "printf 'game\\t%s\\n' '" + $0.joined(separator: "\t") + "'" }.joined(separator: "\n")

  // gw2om.sh steam-status
  private static let reasons = [
    "not_installed": "Steam for Mac isn't in the Applications folder. Install it from store.steampowered.com/about, sign in, then try again.",
    "not_setup": "Steam hasn't finished setting itself up. Open Steam, let it update and sign in, then try again.",
    "not_running": "Steam isn't running. Open Steam and sign in, then try again.",
    "not_signed_in": "Nobody is signed in to Steam. Sign in there, then try again.",
    "not_subscribed": "The account signed in to Steam doesn't have Guild Wars 2. Add it to your library in Steam, or sign in with the account that has it.",
    "untrusted": "The Steam in the Applications folder isn't as Valve signed it, so GW2 on Mac doesn't use it. Install Steam again from store.steampowered.com/about.",
    "error": "Steam didn't answer. Quit Steam and open it again, then try again.",
  ]
}

// MARK: - Pictures

extension GW2Preview {
  static func render(to folder: URL) async throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let large = CGSize(width: LauncherShellMetrics.referenceWidth, height: LauncherShellMetrics.referenceHeight)
    let small = CGSize(width: LauncherShellMetrics.minimumWidth, height: LauncherShellMetrics.minimumHeight)
    try await GW2ModelTests.together(stage + covered) { preview in
      let (model, box) = try await preview.open()
      defer { box.remove() }
      let window = GW2Window(model: model, navigation: model.navigation).environment(\.kitChrome, .picture)
      let file = folder.appendingPathComponent(preview.name)
      try await picture(of: window, size: large).write(to: file.appendingPathExtension("png"))
      try await picture(of: window, size: small).write(to: URL(fileURLWithPath: file.path + "-small.png"))
      guard ["ready", "choose", "settings-display", "settings-addons", "settings-help", "legal"].contains(preview.name) else { return }
      // (the public keys of the two are read-only)
      let contrast = try await picture(of: window.environment(\._colorSchemeContrast, .increased), size: large)
      try contrast.write(to: URL(fileURLWithPath: file.path + "-contrast.png"))
      let opaque = try await picture(of: window.environment(\._accessibilityReduceTransparency, true), size: large)
      try opaque.write(to: URL(fileURLWithPath: file.path + "-opaque.png"))
    }
  }

  // A view at 2x, in a borderless window of its own
  static func picture(of view: some View, size: CGSize) async throws -> Data {
    let hosting = NSHostingView(rootView: view.environment(\.controlActiveState, .key))
    hosting.sizingOptions = []
    let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .darkAqua)
    window.backgroundColor = .clear
    window.isOpaque = false
    window.contentView = hosting
    defer { window.close() }
    let camera = try await GW2Camera(window, scale: 2)
    try await Task.sleep(for: .milliseconds(300))
    return try GW2Camera.png(try await camera.photo())
  }
}

// A window as macOS shows it, photographed while all but a sliver of it is past the edge of the last
// screen. (What a view draws into a bitmap has lines at its round ends that no screen shows.)
@MainActor
struct GW2Camera {
  private let filter: SCContentFilter
  private let settings = SCStreamConfiguration()

  init(_ window: NSWindow, scale: CGFloat = 1) async throws {
    guard let screen = NSScreen.screens.max(by: { $0.frame.maxX < $1.frame.maxX }) else { throw GW2Failure("no screen") }
    window.level = .statusBar
    window.alphaValue = 0
    window.orderFrontRegardless()
    window.setFrameOrigin(NSPoint(x: screen.frame.maxX - 2, y: screen.frame.minY))
    window.alphaValue = 1
    let id = CGWindowID(window.windowNumber)
    guard let shown = try await SCShareableContent.currentProcess.windows.first(where: { $0.windowID == id }) else {
      throw GW2Failure("macOS has no picture of the window")
    }
    filter = SCContentFilter(desktopIndependentWindow: shown)
    settings.width = Int(window.frame.width * scale)
    settings.height = Int(window.frame.height * scale)
    settings.colorSpaceName = CGColorSpace.sRGB
    settings.showsCursor = false
    settings.ignoreShadowsSingleWindow = true
  }

  func photo() async throws -> CGImage { try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings) }

  static func png(_ image: CGImage) throws -> Data {
    guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw GW2Failure("no PNG") }
    return png
  }
}
