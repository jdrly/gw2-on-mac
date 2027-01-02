import Foundation

// A gw2om.sh of its own for one case: status and settings print a file, every other command runs the
// script given for it, and each call is written down. Nothing of a real install is read or changed.
@MainActor
final class GW2Sandbox {
  static let ready: [String: String] = [
    "version": "1.0.0", "macos": "27.2", "macos_min": "27.0", "macos_ok": "yes", "arch": "arm64",
    "fallback_version": "", "fallback_dmg": "", "installed": "yes", "installed_version": "1.0.0",
    "engine_installed": "yes", "engine_sync": "ok", "route": "steam", "account": "steam", "origin": "download",
    "steam_status": "ok", "game": "yes", "stage": "finished", "disk_free": "412000000000", "disk_needed": "75000000000",
    "busy": "none", "session": "none", "move": "no", "old_install": "no", "rollback_version": "0.1.4",
    "rollback_dmg": "https://example.com/0.1.4.dmg",
  ]
  static let empty = ready.merging([
    "installed": "no", "installed_version": "", "engine_installed": "no", "game": "no", "stage": "none", "route": "", "origin": "",
  ]) { $1 }
  static let moving = empty.merging([
    "old_install": "yes", "move": "yes", "move_route": "steam", "move_busy": "none", "move_wait": "", "move_disk_needed": "3000000000",
  ]) { $1 }
  static let moved = ready.merging([
    "origin": "move", "move_record": "moved", "move_game": "here",
    "move_warning": "Don't start GW2 on Mac 0.1 while Guild Wars 2 is in this app.",
  ]) { $1 }
  static let paused = ready.merging(["stage": "image", "game": "no", "game_bytes": "21400000000"]) { $1 }
  static let settings: [String: String] = [
    "installed": "yes", "running": "no", "retina": "on", "fpscap": "off", "metalfx": "off", "hud": "off", "fastlocks": "on",
    "ncpu": "8", "uiscale": "off", "uiscale_addon": "off", "uiscale_size": "1.75", "uiscale_sans": "on", "uiscale_cinema": "off",
    "launchopts": "", "route": "steam", "account": "steam", "updates": "off", "debug": "off", "cpus": "12", "rawmouse": "on",
    "mousespeed": "1", "jobwakes": "on", "eventpool": "on", "launcher": "off", "nativefs": "off", "arcdps": "off",
    "arcdps_state": "off", "arcdps_foreign": "", "reshade": "off", "reshade_state": "off", "reshade_version": "6.8.0",
    "reshade_blocker": "", "reshade_folder": "", "addons_layout": "together",
  ]

  let folder: URL
  let preferences: UserDefaults
  private var models = [GW2LauncherModel]()

  init(_ status: [String: String] = ready, settings: [String: String] = settings, _ commands: [String: String] = [:]) throws {
    folder = FileManager.default.temporaryDirectory.appendingPathComponent("gw2-model-tests.\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    // A file in the folder: a suite known by a name would leave its own in ~/Library/Preferences.
    guard let preferences = UserDefaults(suiteName: folder.appendingPathComponent("preferences").path) else { throw GW2Failure("no preferences") }
    self.preferences = preferences
    try write("gw2om.sh", """
      d=$(dirname "$0")
      echo "$*" >>"$d/calls"
      hold() { until [ -e "$d/go" ] || [ ! -d "$d" ]; do sleep 0.05; done; }
      case "$1" in
        status|settings) [ ! -e "$d/$1.sh" ] || . "$d/$1.sh"; cat "$d/$1" ;;
        *) . "$d/$1.sh" ;;
      esac
      """)
    for (command, body) in commands { try write(command + ".sh", body) }
    try set(status)
    try set(settings, file: "settings")
  }

  func write(_ name: String, _ text: String) throws {
    try text.write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
  }

  func set(_ values: [String: String], file: String = "status") throws {
    var values = values
    if file != "settings" { values["app_dir"] = folder.appendingPathComponent("app").path }
    try write(file, values.map { "\($0.key)=\($0.value)\n" }.joined())
  }

  func go() { _ = FileManager.default.createFile(atPath: folder.appendingPathComponent("go").path, contents: nil) }
  func has(_ name: String) -> Bool { FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path) }

  func calls(_ command: String) -> [String] {
    let text = (try? String(contentsOf: folder.appendingPathComponent("calls"), encoding: .utf8)) ?? ""
    return text.split(separator: "\n").map(String.init).filter { $0 == command || $0.hasPrefix(command + " ") }
  }

  // A model as the window shows it, after its first look at the status and the settings
  func model(route: GW2Route? = nil, place: AppPlace = .fine, looks: Bool = true,
             monitor: GW2SessionMonitor = GW2SessionMonitor(find: { _, _ in nil })) async throws -> GW2LauncherModel {
    if let route { preferences.set(route.rawValue, forKey: GW2LauncherModel.routeKey) }
    let model = GW2LauncherModel(resources: folder, version: "1.0.0", channel: "release", place: place,
                                 preferences: preferences, monitor: monitor, watchInterval: .milliseconds(100))
    models.append(model)
    model.start()
    guard place == .fine, looks else { return model }
    try await until("the first look") { (model.loaded || model.statusFailure != nil) && (model.settings.loaded || model.settings.unreadable != nil) }
    return model
  }

  func until(_ what: String, seconds: Double = 10, _ done: () -> Bool) async throws {
    let end = Date(timeIntervalSinceNow: seconds)
    while !done() {
      guard Date() < end else {
        let shown = models.last.map { "\($0.screen.stage.status.label), \($0.titles), \($0.phase)" } ?? "no model"
        throw GW2Failure("waited for \(what): \(shown)")
      }
      try await Task.sleep(for: .milliseconds(10))
    }
  }

  func remove() {
    for model in models { model.cancelEverything() }
    try? FileManager.default.removeItem(at: folder)
  }
}

// The stage's buttons and the drawer's rows, pressed as the window presses them
extension GW2LauncherModel {
  var buttons: [(title: String, press: (@MainActor () -> Void)?)] {
    let actions = screen.actions
    var all = [(title: String, press: (@MainActor () -> Void)?)]()
    switch actions.primary.kind {
    case .button(let title, _, _, let enabled, let action): all.append((title, enabled ? action : nil))
    case .busy(let label): all.append((label, nil))
    }
    if let second = actions.secondary { all.append((second.title, second.enabled ? second.action : nil)) }
    return all
  }

  var titles: [String] { buttons.map(\.title) }

  func press(_ title: String) throws {
    guard let press = buttons.first(where: { $0.title == title })?.press else {
      throw GW2Failure("no \(title) to press among \(titles)")
    }
    press()
  }

  func row(_ id: String) -> LauncherSettingsRow? {
    settingsModel.tabs.flatMap(\.sections).flatMap(\.rows).first { $0.id == id }
  }

  func rows(_ tab: GW2SettingsTab) -> [String] {
    settingsModel.tabs.first { $0.id == tab.rawValue }?.sections.flatMap(\.rows).map(\.id) ?? []
  }

  // Changes a row: a switch to its other side, a menu to choice, a button. False when the row is off.
  @discardableResult
  func change(_ id: String, _ choice: String = "") -> Bool {
    switch row(id)?.kind {
    case .toggle(let on, true, let change)?: change(!on)
    case .menu(_, _, true, let select)?: select(choice)
    case .action(_, .idle, let tap)?: tap()
    default: return false
    }
    return true
  }

  // Everything the window says right now
  var texts: [String] {
    let snapshot = snapshot, stage = snapshot.stage
    var all = [stage.status.label, stage.status.badge, stage.bodyText, stage.footnoteText, stage.progress?.detail, stage.inlinePill?.title,
               snapshot.notice?.message, snapshot.modal?.title, snapshot.modal?.primaryAction.title, snapshot.modal?.secondaryAction?.title,
               snapshot.settings.footerCaption].compactMap { $0 }
    if case .heading(let title, _) = stage.header { all.append(title) }
    if case .message(let text)? = snapshot.modal?.body { all.append(text) }
    all += stage.summaryChips.map(\.text) + stage.sourceCards.map(\.title) + (stage.progress?.steps.map(\.title) ?? []) + titles
    for tab in snapshot.settings.tabs {
      all.append(tab.title)
      for section in tab.sections {
        all.append(section.title)
        for row in section.rows { all += [row.title, row.subtitle, row.error].compactMap { $0 } }
      }
    }
    return all
  }
}
