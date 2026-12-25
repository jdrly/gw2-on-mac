// The settings behind the launcher's Settings drawer (LauncherSettingsGW2.swift): reads and changes them
// through Resources/gw2om.sh (`settings`, `set <key> <value>`), which keeps them in settings.conf and
// makes the game's environment from them at each start (gw2om.sh play). They take effect the next
// time the game starts.
//
// On this line some settings need pieces of mine that come in later steps. gw2om.sh settings says
// which (<key>_state=off:<reason>): their rows are greyed with the reason under them.

import AppKit
import Observation
import UniformTypeIdentifiers

@MainActor @Observable
final class GameSettings {
  // What gw2om.sh settings printed last, with the changes it has yet to take on top: one it refuses
  // goes by itself
  private(set) var values: [String: String] = [:]
  private var saved: [String: String] = [:]
  private var unsaved: [(id: Int, key: String, value: String)] = []
  private var changes = 0
  private var reloads = 0
  // Everything that takes gw2om.sh's lock runs in the order it was asked for: a second one at the
  // same time would be refused
  private var last: Task<Void, Never>?
  var error: String?
  // the setting or action error is about
  private(set) var failed: String?
  var saving: Bool { !unsaved.isEmpty }
  // Sparkle's automatic checks follow the "updates" setting (set by AppDelegate)
  var updates: Updates?
  // The Help tab's action that runs (reset-shaders, reinstall-engine, start-fresh, rollback)
  var action: String?
  // the last action that finished
  var finished: String?
  // The app's own setting (Installer.play reads it)
  var quitAfterLaunch = UserDefaults.standard.bool(forKey: Installer.quitAfterLaunchKey) {
    didSet { UserDefaults.standard.set(quitAfterLaunch, forKey: Installer.quitAfterLaunchKey) }
  }
  // arcdps, ReShade and Blish HUD (gw2om.sh set arcdps|reshade|blishhud on|off): placing one means
  // downloads, whose progress its row shows. Whether arcdps is on comes from the game folder (arcdps,
  // arcdps_state); reshade and blishhud are the player's wish, reshade_state the game folder and
  // blishhud_state the bottle.
  struct AddonJob {
    var working = false
    var progress: Installer.Progress?
    // (nil: not working; 0 until the first bytes)
    var fraction: Double? {
      guard working else { return nil }
      guard let progress, progress.total > 0 else { return 0 }
      return min(1, Double(progress.done) / Double(progress.total))
    }
    fileprivate var process: Process?
    fileprivate var done: String?
    fileprivate var failure: String?
  }
  var arcdps = AddonJob()
  var reshade = AddonJob()
  var blishhud = AddonJob()
  // (all take the session's lock: while one works, the others would be refused)
  var addonWorking: Bool { arcdps.working || reshade.working || blishhud.working }
  // ReShade's presets and shaders (gw2om.sh reshade import): running; the report; the one preset
  // that came in, for "Use this preset now?"
  var reshadeImporting = false
  var reshadeReport: String?
  var importedPreset: String?
  // An action, an addon or an import runs: the app doesn't quit under it, and onIdle follows its end
  var working: Bool { action != nil || addonWorking || reshadeImporting }
  var onIdle: (() -> Void)?

  private let script: URL
  // (the headless renders show made-up settings, or run a script of their own)
  private let reads: Bool

  init(script: URL? = nil) {
    self.script = script ?? Kit.resources.appendingPathComponent("gw2om.sh")
    reads = script != nil || ProcessInfo.processInfo.environment["GW2OM_RENDER"] == nil
  }

  var loaded: Bool { !values.isEmpty }
  var installed: Bool { values["installed"] == "yes" }
  var running: Bool { values["running"] == "yes" }

  func reload() {
    guard reads else { return }
    reloads += 1
    let reload = reloads
    Task {
      let parsed = Installer.parseStatus(await Installer.capture(script: script, arguments: ["settings"]))
      // (an older answer may come after a newer one)
      guard reload == reloads else { return }
      show(parsed)
      if let updates, let value = values["updates"], parsed["installed"] == "yes" {
        updates.automaticChecks = value == "on"
      }
    }
  }

  private func show(_ values: [String: String]) {
    saved = values
    layer()
  }

  private func layer() {
    values = saved.merging(unsaved.map { ($0.key, $0.value) }) { $1 }
  }

  private func change(_ key: String, _ value: String) -> Int {
    changes += 1
    unsaved.append((changes, key, value))
    layer()
    return changes
  }

  private func settle(_ id: Int, saved ok: Bool) {
    if ok, let change = unsaved.first(where: { $0.id == id }) { saved[change.key] = change.value }
    unsaved.removeAll { $0.id == id }
    layer()
  }

  private func enqueue(_ work: @escaping @MainActor () async -> Void) {
    let before = last
    last = Task {
      await before?.value
      await work()
      onIdle?()
    }
  }

  func fail(_ key: String, _ message: String) {
    error = message
    failed = key
  }

  private static func failure(in output: String) -> String? {
    output.split(separator: "\n").first { $0.hasPrefix("@error ") }.map { String($0.dropFirst(7)) }
  }

  // For the renders: settings as gw2om.sh settings would print them
  func preview(_ values: [String: String]) { show(values) }

  func set(_ key: String, _ value: String) {
    let id = change(key, value)
    error = nil
    if key == "updates" { updates?.automaticChecks = value == "on" }
    enqueue { [self] in
      let output = await Installer.capture(script: script, arguments: ["set", key, value])
      let ok = output.split(separator: "\n").contains { $0.hasPrefix("@done ") }
      settle(id, saved: ok)
      if !ok {
        if key == "updates" { updates?.automaticChecks = values[key] == "on" }
        let reason = Self.failure(in: output) ?? "Couldn't save this setting."
        fail(key, key == "launchopts" && reason.hasPrefix("Unknown setting")
             ? "Use up to 200 letters, digits, spaces and - _ . : = , / + only." : reason)
      }
      reload()
    }
  }

  func setArcdps(_ on: Bool) { setAddon(\.arcdps, key: "arcdps", name: "arcdps", on) }
  func setReshade(_ on: Bool) {
    reshadeReport = nil
    setAddon(\.reshade, key: "reshade", name: "ReShade", on)
  }
  func setBlishhud(_ on: Bool) { setAddon(\.blishhud, key: "blishhud", name: "Blish HUD", on) }

  // Files and folders into the ReShade folder: the report as gw2om.sh gives it (it lists a few
  // missing effects, the output and the log all of them), and the question for a single preset
  // while the game is closed (reshade use refuses while it runs)
  func importReshade(_ urls: [URL]) {
    let paths = urls.filter(\.isFileURL).map(\.path)
    guard !reshadeImporting, !reshade.working, !paths.isEmpty else { return }
    reshadeImporting = true
    error = nil
    enqueue { [self] in
      let output = await Installer.capture(script: script, arguments: ["reshade", "import"] + paths)
      let lines = output.split(separator: "\n").map(String.init)
      reshadeImporting = false
      if let done = lines.last(where: { $0.hasPrefix("@done ") }) {
        reshadeReport = String(done.dropFirst(6))
        let presets = lines.filter { $0.hasPrefix("@preset ") }.map { String($0.dropFirst(8)) }
        if presets.count == 1, !running { importedPreset = presets[0] }
      } else {
        fail("reshade-import", Self.failure(in: output) ?? "Couldn't add the presets or shaders.")
      }
      reload()
    }
  }

  // A preset that came in as ReShade's current one (gw2om.sh reshade use): its answer goes after
  // the import's report
  func usePreset(_ name: String) {
    enqueue { [self] in
      let output = await Installer.capture(script: script, arguments: ["reshade", "use", name])
      if let done = output.split(separator: "\n").last(where: { $0.hasPrefix("@done ") }) {
        reshadeReport = [reshadeReport, String(done.dropFirst(6))].compactMap { $0 }.joined(separator: " ")
      } else {
        fail("reshade-import", Self.failure(in: output) ?? "Couldn't set \(name) as the active preset.")
      }
    }
  }

  // An addon on or off, with gw2om.sh's lines as they come (its @progress while it downloads).
  // Without its @done the switch goes back.
  private func setAddon(_ job: ReferenceWritableKeyPath<GameSettings, AddonJob>, key: String, name: String, _ on: Bool) {
    guard !addonWorking else { return }
    let id = change(key, on ? "on" : "off")
    self[keyPath: job] = AddonJob(working: true)
    error = nil
    enqueue { [self] in
      await withCheckedContinuation { (finished: CheckedContinuation<Void, Never>) in
        runAddon(job, key: key, name: name, on, change: id) { finished.resume() }
      }
    }
  }

  private func runAddon(_ job: ReferenceWritableKeyPath<GameSettings, AddonJob>, key: String, name: String, _ on: Bool,
                        change id: Int, then: @escaping @MainActor () -> Void) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = [script.path, "set", key, on ? "on" : "off"]
    process.standardInput = FileHandle.nullDevice
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    let reader = GW2LineReader { [weak self] line in
      Task { @MainActor in
        guard let self else { return }
        if line.hasPrefix("@progress ") {
          // (@progress <label, maybe with spaces> <bytes> <total>)
          let parts = line.split(separator: " ")
          if parts.count >= 4, let d = Int64(parts[parts.count - 2]), let t = Int64(parts[parts.count - 1]) {
            let label = parts[1..<(parts.count - 2)].joined(separator: " ")
            self[keyPath: job].progress = Installer.Progress(label: label, done: d, total: t)
          }
        } else if line.hasPrefix("@error ") {
          self[keyPath: job].failure = String(line.dropFirst(7))
        } else if line.hasPrefix("@done ") {
          self[keyPath: job].done = String(line.dropFirst(6))
        }
      }
    }
    pipe.fileHandleForReading.readabilityHandler = { handle in
      let data = handle.availableData
      if data.isEmpty { handle.readabilityHandler = nil; reader.finish() } else { reader.feed(data) }
    }
    process.terminationHandler = { [weak self] _ in
      // (after the last lines: they are handled on the main actor in order)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
        MainActor.assumeIsolated {
          defer { then() }
          guard let self else { return }
          let finished = self[keyPath: job]
          self[keyPath: job] = AddonJob()
          self.settle(id, saved: finished.done != nil)
          if finished.done == nil { self.fail(key, finished.failure ?? "Couldn't turn \(name) \(on ? "on" : "off").") }
          self.reload()
        }
      }
    }
    do {
      try process.run()
      self[keyPath: job].process = process
    } catch {
      self[keyPath: job] = AddonJob()
      settle(id, saved: false)
      fail(key, "Couldn't turn \(name) \(on ? "on" : "off"). \(error.localizedDescription)")
      then()
    }
  }

  // Rollback has put the game back in GW2 on Mac 0.1's folder: the window asks to install
  // 0.1.x (GW2Stage's rollback dialog)
  var rolledBack = false

  // gw2om.sh reset-shaders / reinstall-engine / start-fresh / rollback
  func run(_ command: String, _ extra: [String] = []) {
    guard action == nil else { return }
    action = command
    finished = nil
    error = nil
    enqueue { [self] in
      let output = await Installer.capture(script: script, arguments: [command] + extra)
      action = nil
      if output.split(separator: "\n").contains(where: { $0.hasPrefix("@done ") }) {
        finished = command
        if command == "rollback" { rolledBack = true }
      } else {
        fail(command, Self.failure(in: output) ?? "That didn't finish. Try again.")
      }
      reload()
    }
  }

  // Go back to 0.1.x: while the game a move renamed in is in this app's bottle. Start fresh: over an
  // install moved from GW2 on Mac 0.1, or before the move, while 0.1 has an install and neither a
  // move nor Start fresh happened here
  var canGoBack: Bool { installed && canStartFresh && values["move_game"] == "here" && !(values["rollback_version"] ?? "").isEmpty }
  var canStartFresh: Bool {
    installed ? ["move", "moved"].contains(values["origin"] ?? "")
      : values["old_install"] == "yes" && (values["move_record"] ?? "").isEmpty
  }

  // on: always (it can be removed); off: only into an empty place, with the game installed and closed
  var arcdpsCanSwitch: Bool {
    guard !addonWorking, !running else { return false }
    if values["arcdps"] == "on" { return true }
    return values["arcdps_state"] == "off"
  }

  // As gw2om.sh refuses: off goes whenever the player's wish is on (it leaves another ReShade or
  // another program's file alone); on only into an empty place, with the game installed and
  // closed. Disabled in foreign, blocked and nogame unless the wish is still on.
  var reshadeCanSwitch: Bool {
    guard !addonWorking, !running else { return false }
    let state = values["reshade_state"]
    if values["reshade"] == "on" { return state != "nogame" }
    return state == "off" || state == "on"
  }

  // As gw2om.sh refuses: off goes whenever the player's wish is on (it leaves a Blish HUD of the
  // player's own alone); on not over that one, and only with the game installed and closed
  var blishhudCanSwitch: Bool {
    guard !addonWorking, !running else { return false }
    let state = values["blishhud_state"]
    if values["blishhud"] == "on" { return state != "nogame" }
    return state == "off" || state == "on"
  }

  // The ReShade folder, once it exists (gw2om.sh prints it always): it stays when ReShade is off
  var reshadeFolder: URL? {
    guard let path = values["reshade_folder"], !path.isEmpty else { return nil }
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else { return nil }
    return URL(fileURLWithPath: path, isDirectory: true)
  }

  // Presets and shaders, Add…: what a drop on the open drawer takes (gw2om.sh refuses anything else, and
  // says why)
  func chooseReshadeFiles() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = true
    panel.allowsMultipleSelection = true
    panel.allowedContentTypes = [.folder, .zip] + [UTType(filenameExtension: "ini")].compactMap { $0 }
    panel.message = "Choose ReShade presets (.ini), shader folders, or zip files"
    panel.prompt = "Add"
    if panel.runModal() == .OK { importReshade(panel.urls) }
  }

  // CPUs the game sees: 2 up to this Mac's logical CPUs (gw2om.sh settings: cpus, sysctl
  // hw.logicalcpu), or all
  var cpuCount: Int { Int(values["cpus"] ?? "") ?? ProcessInfo.processInfo.processorCount }
  var cpuCounts: [(String, String)] {
    (2...max(2, cpuCount)).map { ("\($0)", "\($0)") } + [("all", "All")]
  }
  // Larger's interface scale with the addon (gw2-ui-scale.ini's scale; the nearest of the game's
  // own font sizes is used)
  static let interfaceScales: [(String, String)] = [
    ("1.5", "1.5×"), ("1.75", "1.67×"), ("1.8", "1.83×"), ("2.0", "2.06×"),
  ]
  // Launcher size: the scale the interface addon gives the game's launcher (gw2om.sh LAUNCHER_SCALES)
  static let launcherSizes: [(String, String)] = [("off", "Off"), ("1.5", "1.5×"), ("1.75", "1.75×"), ("2", "2×")]
  // Mouse-look speed: a factor on the mouse's own counts from GameController (gw2om.sh MOUSE_SPEEDS)
  static let mouseSpeeds: [(String, String)] = ["0.5", "0.75", "1", "1.25", "1.5", "1.75", "2", "2.5", "3"]
    .map { ($0, $0 == "1" ? "1× (default)" : "\($0)×") }
}
