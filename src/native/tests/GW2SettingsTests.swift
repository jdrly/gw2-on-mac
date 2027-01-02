import SwiftUI

// The Settings drawer: its rows, what blocks them, and every change through a gw2om.sh of the
// case's own that refuses one which comes while another runs, as the real one does.
extension GW2ModelTests {
  static var settingsCases: [Case] {
    [
      ("the rows of each tab, and when", rows),
      ("a row that can't change says why", blocked),
      ("settings of another version, or none, lock nothing else", tolerance),
      ("changes stay in order, and a refused one goes back alone", changes),
      ("an addon only after a yes, and back without its end", addons),
      ("ReShade presets: added, used and dropped", presets),
      ("the tab that was open last", lastTab),
    ]
  }

  private static func opened(_ settings: [String: String] = [:], status: [String: String] = [:],
                             _ work: (GW2LauncherModel, GW2Sandbox) async throws -> Void) async throws {
    let box = try GW2Sandbox(GW2Sandbox.ready.merging(status) { $1 }, settings: GW2Sandbox.settings.merging(settings) { $1 })
    defer { box.remove() }
    try await work(box.model(), box)
  }

  private static func rows() async throws {
    let game = ["route", "account", "launchopts", "buy-gems", "rawmouse", "mousespeed"]
    let display = ["retina", "fpscap", "metalfx", "nativefs", "launcher", "uiscale", "ncpu", "jobwakes", "eventpool", "fastlocks"]
    let addons = ["arcdps", "reshade", "reshade-import"]
    let logs = ["hud", "debug", "collect-logs"], install = ["repair", "reset-shaders", "reinstall-engine", "uninstall"]
    let moved = ["origin": "moved", "move_game": "here"]
    let tabs: [(GW2SettingsTab, [String: String], [String: String], [String])] = [
      (.game, [:], [:], game), (.game, ["rawmouse": "off"], [:], game.filter { $0 != "mousespeed" }),
      (.game, ["account": "arenanet"], [:], game.filter { $0 != "buy-gems" }),
      (.display, [:], [:], display),
      (.display, ["uiscale": "on"], [:], display.prefix(6) + ["uiscale_size", "uiscale_sans", "uiscale_cinema"] + display.suffix(4)),
      (.addons, [:], [:], addons), (.addons, ["reshade_folder": NSTemporaryDirectory()], [:], addons.prefix(2) + ["reshade-folder", "reshade-import"]),
      (.help, [:], [:], install + logs), (.help, [:], moved, install + logs + ["rollback", "start-fresh"]),
      (.help, [:], moved.merging(["move_game": "01"]) { $1 }, install + logs + ["start-fresh"]),
      (.help, ["installed": "no"], ["installed": "no", "old_install": "yes", "move_record": ""], logs + ["start-fresh"]),
      (.launcher, [:], [:], ["animations", "quitAfterLaunch"]),
    ]
    for (tab, settings, status, want) in tabs {
      try await opened(settings, status: status) { model, _ in try equal(model.rows(tab), want, "\(tab) with \(settings) \(status)") }
    }
    try await opened(["uiscale": "on"]) { model, _ in
      try equal(model.settingsModel.tabs.map(\.title), ["Game", "Display", "Addons", "Help", "Launcher"], "the tabs")
      @MainActor func choices(_ id: String) -> [String] {
        guard case .menu(let options, _, _, _)? = model.row(id)?.kind else { return [] }
        return options.map { "\($0.id) \($0.label)" }
      }
      try equal(choices("fpscap"), ["30 30 fps", "45 45 fps", "60 60 fps", "90 90 fps", "120 120 fps", "off Unlimited"], "the frame limits")
      try equal(choices("uiscale_size"), ["1.5 1.5×", "1.75 1.67×", "1.8 1.83×", "2.0 2.06×"], "the interface sizes")
      try equal(choices("ncpu").suffix(2), ["12 12", "all All"], "the CPUs")
    }
  }

  private static func blocked() async throws {
    let rows: [(String, [String: String], String?)] = [
      ("nativefs", ["running": "yes"], nil), ("arcdps", ["running": "yes"], nil), ("retina", ["installed": "no"], nil),
      ("launcher", ["retina": "off", "launcher_state": "off:Needs Retina, which is off."], "Turn on Retina resolution first."),
      ("jobwakes", ["jobwakes_state": "off:My build in this app doesn't have this switch."], "Not in this build."),
      ("hud", ["hud_state": "off:Set in dev-switches.conf."], "Set in dev-switches.conf. Take its line out first."),
      ("arcdps", ["arcdps_state": "foreign", "arcdps_foreign": "d3d11.dll"], "Another d3d11.dll is in the game folder. Remove it first."),
      ("arcdps", ["addons_layout": "exclusive", "arcdps_state": "foreign", "reshade": "on", "reshade_state": "on"], "Turn off ReShade first."),
      ("reshade", ["reshade_state": "foreign"], "Your own ReShade is in the game folder. Remove it first."),
      ("reshade", ["reshade_state": "blocked", "reshade_blocker": "d3d11.dll dxgi.dll"],
       "Another addon's d3d11.dll and dxgi.dll are in the game folder. Remove them first."),
    ]
    for (id, settings, why) in rows {
      try await opened(settings) { model, box in
        try equal(model.row(id)?.error, why, "\(id) with \(settings)")
        try check(!model.change(id) && model.modal == nil && box.calls("set").isEmpty, "\(id) changes with \(settings)")
      }
    }
    // A reason that a change still being saved takes away
    try await opened(["retina": "off", "launcher_state": "off:Needs Retina, which is off."]) { model, box in
      try box.write("set.sh", "hold")
      model.change("retina")
      try check(model.row("launcher")?.error == nil && model.change("launcher", "2"), "Retina resolution just turned on")
    }
    // Free of the game, or of its session
    for status in [["busy": "game"], ["session": "live"]] {
      try await opened(status: status) { model, _ in
        for id in ["reset-shaders", "reinstall-engine"] { try check(!model.change(id), "\(id) with \(status)") }
      }
    }
  }

  // settings.conf can be from an older or a newer version, or not be read at all. Play, Repair, the
  // two resets and Uninstall go by the status alone.
  private static func tolerance() async throws {
    func works(_ model: GW2LauncherModel, _ what: String) throws {
      try equal(model.titles, ["Play"], "the buttons with \(what)")
      try check(model.buttons[0].press != nil, "Play with \(what)")
      for id in ["repair", "reset-shaders", "reinstall-engine", "uninstall", "rollback", "start-fresh"] {
        guard case .action(_, .idle, _)? = model.row(id)?.kind else { throw GW2Failure("\(id) is off with \(what)") }
      }
    }
    let status = GW2Sandbox.moved.merging(["steam_status": "ok"]) { $1 }
    let odd = ["fpscap": "144", "retina": "maybe", "future_key": "7", "removed-key": "x", "cpus": "many", "launcher_state": "later:New.", "uiscale_addon": "later"]
    let box = try GW2Sandbox(status, settings: GW2Sandbox.settings.merging(odd) { $1 }.filter { !["metalfx", "ncpu", "account"].contains($0.key) },
                             ["set": "echo '@done Saved.'"])
    defer { box.remove() }
    let model = try await box.model()
    try works(model, "another version's settings")
    guard case .menu(_, "144", true, _)? = model.row("fpscap")?.kind, case .menu(_, "8", true, _)? = model.row("ncpu")?.kind else {
      throw GW2Failure("a value I don't offer, or one that is missing")
    }
    try check(model.change("fpscap", "60") && model.change("metalfx") && model.change("retina"), "a change of another version's settings")
    try await box.until("the changes") { !model.settings.saving }
    try equal(box.calls("set"), ["set fpscap 60", "set metalfx on", "set retina on"], "what is saved")

    for (what, script) in [("settings that can't be read", "exit 1"), ("no settings", "exit 0"), ("an error", "echo '@error settings.conf is damaged.'; exit 1")] {
      let box = try GW2Sandbox(status, ["settings": script])
      defer { box.remove() }
      let model = try await box.model()
      try works(model, what)
      try check(!model.change("retina") && model.settingsModel.footerCaption == "The settings can't be read now", "the settings with \(what)")
      // and they come back by themselves
      try box.write("settings.sh", "")
      model.openSettings()
      try await box.until("the settings again") { model.settings.loaded }
      try check(model.change("retina"), "a change after \(what)")
    }
  }

  private static let lock = #"mkdir "$d/lock" 2>/dev/null || { echo "@error Another install is running."; exit 1; }; sleep 0.1; "#

  private static func changing() throws -> GW2Sandbox {
    try GW2Sandbox(GW2Sandbox.ready, [
      "set": lock + #"""
        if rm "$d/refuse-$2" 2>/dev/null; then echo "@error No room for $2."; else
        { grep -v "^$2=" "$d/settings"; echo "$2=$3"; } >"$d/new"; mv "$d/new" "$d/settings"; echo "@done $2"; fi; rmdir "$d/lock"
        """#,
      "reset-shaders": lock + #"echo "@done Empty."; rmdir "$d/lock""#,
      "reinstall-engine": lock + #"echo "@error No network."; rmdir "$d/lock""#,
      "reshade": lock + #"[ "$2" = use ] || echo "@preset Golden Hour.ini"; echo "@done Did $2"; rmdir "$d/lock""#,
    ])
  }

  private static func changes() async throws {
    let box = try changing()
    defer { box.remove() }
    let model = try await box.model(), settings = model.settings
    model.openSettings(.display)
    try check(model.change("retina") && model.change("fpscap", "60") && model.change("fpscap", "90") && model.change("reset-shaders"), "a press")
    model.modal?.primaryAction.action()
    try check(settings.values["retina"] == "off" && settings.values["fpscap"] == "90" && settings.saving, "a change doesn't show at once")
    try check(!model.change("hud") && model.action == .resetShaders, "a change next to an action")
    try await box.until("the changes") { !settings.saving && model.action == nil }
    try equal(box.calls("set"), ["set retina off", "set fpscap 90"], "what is saved")
    try check(settings.failure == nil && model.finished == .resetShaders, "the end: \(settings.failure?.message ?? "no failure")")

    try box.write("refuse-hud", "")
    try check(model.change("hud") && model.change("retina"), "a press after the action")
    try await box.until("the refusal") { !settings.saving }
    try check(settings.values["hud"] == "off" && settings.values["retina"] == "on", "a refused change: \(settings.values)")
    try check(model.row("hud")?.error == "No room for hud." && model.row("retina")?.error == nil, "its reason: \(model.row("hud")?.error ?? "none")")
    try check(model.snapshot.notice?.id != "settings", "a notice next to the row that says it")
    model.navigation.closeDrawer()
    try equal(model.snapshot.notice?.message, "No room for hud.", "the notice without the drawer")
    model.openSettings(.help)
    try check(settings.failure == nil, "an old reason comes back")
    model.change("reinstall-engine")
    model.modal?.primaryAction.action()
    try await box.until("the reinstall") { model.action == nil }
    try check(model.row("reinstall-engine")?.error == "No network." && model.finished == nil, "a failed action")

    // refused, and then taken with another value
    try box.write("refuse-fpscap", "")
    model.openSettings(.display)
    model.change("fpscap", "60")
    try await box.until("the first change") { box.calls("set").last == "set fpscap 60" }
    model.change("fpscap", "120")
    try await box.until("both changes") { !settings.saving }
    try check(settings.values["fpscap"] == "120" && settings.failure == nil && !box.has("refuse-fpscap"),
              "the change after a refused one: \(settings.failure?.message ?? "no reason"), \(settings.values["fpscap"] ?? "")")
  }

  private static func addons() async throws {
    let box = try changing()
    defer { box.remove() }
    let model = try await box.model(), settings = model.settings
    model.change("reshade")
    guard let ask = model.modal, ask.secondaryAction?.title == "Cancel", case .message(let text) = ask.body, text.contains("It downloads from reshade.me") else {
      throw GW2Failure("ReShade's question: \(String(describing: model.modal?.body))")
    }
    ask.secondaryAction?.action()
    try check(model.modal == nil && box.calls("set").isEmpty && settings.values["reshade"] == "off", "Cancel turns ReShade on")
    model.change("reshade")
    model.modal?.primaryAction.action()
    try check(settings.addon?.key == "reshade" && !model.change("arcdps") && !model.change("reshade-import"), "rows next to an addon at work")
    try await box.until("ReShade") { !settings.working && !settings.saving }
    try check(settings.values["reshade"] == "on" && box.calls("set") == ["set reshade on"], "ReShade: \(box.calls("set"))")
    try box.write("refuse-arcdps", "")
    model.change("arcdps")
    model.modal?.primaryAction.action()
    try await box.until("arcdps") { !settings.working && !settings.saving }
    try check(settings.values["arcdps"] == "off" && model.row("arcdps")?.error == "No room for arcdps.", "arcdps stays on after its error")
  }

  private static func presets() async throws {
    let box = try changing()
    defer { box.remove() }
    let model = try await box.model()
    model.settings.importReshade([URL(fileURLWithPath: "/x/Golden Hour.ini")])
    try await box.until("the preset's question") { model.modal?.id == "preset" }
    try equal(model.modal?.body, .message("Did import\n\nGolden Hour.ini loads the next time you start the game."), "the question")
    model.modal?.primaryAction.action()
    try await box.until("the preset") { model.modal?.body == .message("Did use") }
    try equal(box.calls("reshade"), ["reshade import /x/Golden Hour.ini", "reshade use Golden Hour.ini"], "what ran")
    // Files dropped on the window go to ReShade only while the drawer is open with no question in front
    let files = [URL(fileURLWithPath: "/x/Two.ini")]
    model.dismissModal()
    try check(!model.dropReshade(files), "a drop with the drawer closed")
    model.openSettings(.game)
    try check(!model.dropReshade([URL(string: "https://example.com/x.ini")!]), "a dropped link")
    try check(model.dropReshade(files) && model.navigation.selectedSettingsTabID == GW2SettingsTab.addons.rawValue, "a drop on Settings")
    try await box.until("the drop") { model.modal != nil }
    try check(!model.dropReshade(files) && box.calls("reshade").last == "reshade import /x/Two.ini", "a drop behind a question")
  }

  private static func lastTab() async throws {
    let box = try GW2Sandbox()
    defer { box.remove() }
    let defaults = box.preferences
    for (pane, tab) in [("graphics", GW2SettingsTab.display), ("performance", .display), ("interface", .display), ("game", .game),
                        ("mouse", .game), ("updates", .help), ("troubleshooting", .help), ("", .game)] {
      defaults.set(pane, forKey: GW2SettingsTab.oldKey)
      try equal(GW2SettingsTab.last(in: defaults), tab, "0.2's pane \(pane)")
    }
    let model = try await box.model()
    model.navigation.selectedSettingsTabID = GW2SettingsTab.addons.rawValue
    model.animations = false
    let next = try await box.model()
    try check(next.navigation.selectedSettingsTabID == GW2SettingsTab.addons.rawValue && !next.animations, "what the next start shows")
  }
}
