// The Settings window (the app menu > Settings…, ⌘,; the main window's Settings), as the design's
// "Settings — Performance" draws it: a parchment sidebar of panes with an ink accent, and the
// selected pane's settings in raised groups. Reads and changes the settings through
// Resources/gw2om.sh (`settings`, `set <key> <value>`), which keeps them in settings.conf and
// makes the game's environment from them at each start (gw2om.sh play). They take effect the next
// time the game starts.
//
// On this line some settings need pieces of mine that come in later steps. gw2om.sh settings says
// which (<key>_state=off:<reason>): their rows are greyed with the reason under them.

import AppKit
import SwiftUI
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
  // Sparkle's automatic checks follow the "updates" setting (set by GW2onMacApp)
  var updates: Updates?
  // Troubleshooting's actions (reset the shader cache, reinstall the engine): running, and the
  // last one's answer
  var action: String?
  var actionResult: String?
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
    var result: String?
    // (nil: not working; 0 until the first bytes)
    var fraction: Double? {
      guard working else { return nil }
      guard let progress, progress.total > 0 else { return 0 }
      return min(1, Double(progress.done) / Double(progress.total))
    }
    // the game folder's addon state (addonState) the result was shown with
    fileprivate var resultState: String?
    fileprivate var process: Process?
    fileprivate var done: String?
    fileprivate var failure: String?
  }
  var arcdps = AddonJob()
  var reshade = AddonJob()
  var blishhud = AddonJob()
  // (all take the session's lock: while one works, the others would be refused)
  var addonWorking: Bool { arcdps.working || reshade.working || blishhud.working }
  // ReShade's presets and shaders (gw2om.sh reshade import): running; the report, which takes the
  // place of ReShade's last @done under the group; the one preset that came in, for "Use this
  // preset now?"
  var reshadeImporting = false
  var reshadeReport: String?
  var importedPreset: String?

  private let script: URL
  // (the headless renders show made-up settings, or run a script of their own)
  private let reads: Bool

  init(script: URL? = nil) {
    self.script = script ?? Brand.resources.appendingPathComponent("gw2om.sh")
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
      forgetStaleResults()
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
    }
  }

  func fail(_ key: String, _ message: String) {
    error = message
    failed = key
  }

  private static func failure(in output: String) -> String? {
    output.split(separator: "\n").first { $0.hasPrefix("@error ") }.map { String($0.dropFirst(7)) }
  }

  // A row's result line (an addon's last @done) describes the game folder as it was right after
  // that action: it goes once the addons' files have changed since (the other switch, a Play, the
  // player's own hands)
  private var addonState: String {
    ["arcdps_state", "arcdps_dll", "arcdps_foreign", "reshade_state", "reshade_dll", "reshade_blocker",
     "blishhud_state"]
      .map { values[$0] ?? "" }.joined(separator: "|")
  }
  private func forgetStaleResults() {
    let state = addonState
    for job in [\GameSettings.arcdps, \GameSettings.reshade, \GameSettings.blishhud] where self[keyPath: job].result != nil {
      if let shown = self[keyPath: job].resultState {
        if shown != state { self[keyPath: job].result = nil; self[keyPath: job].resultState = nil }
      } else {
        self[keyPath: job].resultState = state
      }
    }
  }

  // For the renders: settings as gw2om.sh settings would print them
  func preview(_ values: [String: String]) { show(values) }

  func toggle(_ key: String) -> Binding<Bool> {
    Binding(get: { self.values[key] == "on" }, set: { self.set(key, $0 ? "on" : "off") })
  }

  func choice(_ key: String, _ fallback: String) -> Binding<String> {
    Binding(get: { self.values[key] ?? fallback }, set: { self.set(key, $0) })
  }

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
        reshade.result = nil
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
          self[keyPath: job] = AddonJob(result: finished.done)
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

  // Rollback has put the game back in GW2 on Mac 0.1's folder: the window shows how to install
  // 0.1.x (RollbackSheet)
  var rolledBack = false

  // gw2om.sh reset-shaders / reinstall-engine / start-fresh / rollback
  func run(_ command: String, _ extra: [String] = []) {
    guard action == nil else { return }
    action = command
    actionResult = nil
    finished = nil
    error = nil
    enqueue { [self] in
      let output = await Installer.capture(script: script, arguments: [command] + extra)
      action = nil
      if let done = output.split(separator: "\n").last(where: { $0.hasPrefix("@done ") }) {
        actionResult = String(done.dropFirst(6))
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

  // Add preset or shaders…: what a drop on the window takes (gw2om.sh refuses anything else, and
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

  // Frame cap: Mullion's d3d11.preferredMaxFrameRate (gw2om.sh's FPS_CAPS)
  static let frameCaps: [(String, String)] = [
    ("off", "Off"), ("30", "30 fps"), ("45", "45 fps"), ("60", "60 fps"), ("90", "90 fps"), ("120", "120 fps"),
  ]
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

// The panes, in sidebar order
enum SettingsPane: String, CaseIterable, Identifiable {
  case graphics, performance, interface, game, mouse, updates, troubleshooting

  var id: Self { self }

  var title: String {
    switch self {
    case .graphics: "Graphics"
    case .performance: "Performance"
    case .interface: "Interface"
    case .game: "Game"
    case .mouse: "Mouse"
    case .updates: "Updates"
    case .troubleshooting: "Troubleshooting"
    }
  }

  var icon: String {
    switch self {
    case .graphics: "monitor"
    case .performance: "flame"
    case .interface: "type"
    case .game: "swords"
    case .mouse: "mouse"
    case .updates: "refresh-cw"
    case .troubleshooting: "stethoscope"
    }
  }

  // settings the game reads when it starts (Updates are Sparkle's, at once)
  var appliesAtNextGameStart: Bool { self != .updates }
}

struct SettingsView: View {
  static let designSize = CGSize(width: 780, height: 470)
  static let selectedPaneKey = "settingsPane"

  @Bindable var settings: GameSettings
  @AppStorage(Installer.quitAfterLaunchKey) private var quitAfterLaunch = false
  @AppStorage(Self.selectedPaneKey) private var selectedPane: SettingsPane = .graphics
  @State private var confirmInterface = false
  @State private var confirmArcdps = false
  @State private var confirmReshade = false
  @State private var confirmBlishhud = false
  @State private var confirmAction: String?
  // Start fresh's confirmation was opened over the moved install (else before the move): what the
  // confirmation says, and what gw2om.sh start-fresh is told
  @State private var freshMoved = false
  private var rollbackVersion: String { settings.values["rollback_version"] ?? "" }
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    HStack(spacing: 0) {
      sidebar
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          Text(selectedPane.title)
            .font(.head(20))
            .foregroundStyle(Brand.fg)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { Rectangle().fill(Brand.border).frame(height: 1) }
            .accessibilityAddTraits(.isHeader)
          // (Troubleshooting's Start fresh works before an install too: its pane disables the rest)
          pane(selectedPane)
            .disabled(!settings.loaded || !settings.installed && selectedPane != .troubleshooting)
          notes
        }
        .padding(.top, 16)
        .padding(.horizontal, 24)
        .padding(.bottom, 20)
      }
      .scrollBounceBehavior(.basedOnSize)
      // (no scroller column: it would narrow the rows; trackpads and wheels still scroll)
      .scrollIndicators(.hidden)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .background { SettingsBackground() }
    // Pin both the minimum and ideal size to the design size inside ignoresSafeArea(), as
    // MainView does (#429), so preferredContentSize stays fixed across panes and safe-area changes.
    .frame(minWidth: SettingsView.designSize.width, idealWidth: SettingsView.designSize.width, maxWidth: .infinity,
           minHeight: SettingsView.designSize.height, idealHeight: SettingsView.designSize.height, maxHeight: .infinity)
    .ignoresSafeArea()
    // (presets, zips and folders dropped anywhere on the window: into the ReShade folder, and the
    // pane whose row shows the report)
    .dropDestination(for: URL.self) { urls, _ in
      guard settings.installed, !settings.reshadeImporting, !settings.reshade.working, urls.contains(where: \.isFileURL) else { return false }
      selectedPane = .interface
      settings.importReshade(urls)
      return true
    }
    .onAppear { settings.reload() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      settings.reload()
    }
    .sheet(isPresented: $confirmInterface) {
      InterfaceWarning(isPresented: $confirmInterface) { settings.set("uiscale", "on") }
    }
    .sheet(isPresented: $confirmArcdps) {
      AddonWarning.arcdps(isPresented: $confirmArcdps) { settings.setArcdps(true) }
    }
    .sheet(isPresented: $confirmReshade) {
      AddonWarning.reshade(isPresented: $confirmReshade, version: settings.values["reshade_version"]) {
        settings.setReshade(true)
      }
    }
    .sheet(isPresented: $confirmBlishhud) {
      AddonWarning.blishhud(isPresented: $confirmBlishhud, version: settings.values["blishhud_version"]) {
        settings.setBlishhud(true)
      }
    }
    .sheet(isPresented: $settings.rolledBack) {
      RollbackSheet(version: rollbackVersion,
                    dmg: URL(string: settings.values["rollback_dmg"] ?? ""), isPresented: $settings.rolledBack)
    }
    .sheet(isPresented: Binding(get: { settings.importedPreset != nil }, set: { if !$0 { settings.importedPreset = nil } })) {
      let name = settings.importedPreset ?? ""
      AddonWarning.preset(isPresented: Binding(get: { settings.importedPreset != nil }, set: { if !$0 { settings.importedPreset = nil } }),
                          name: name) { settings.usePreset(name) }
    }
    .alert(confirmTitle, isPresented: Binding(get: { confirmAction != nil }, set: { if !$0 { confirmAction = nil } })) {
      Button(confirmButton, role: .destructive) {
        if let a = confirmAction { settings.run(a, a == "start-fresh" ? [freshMoved ? "--moved" : "--before-move"] : []) }
        confirmAction = nil
      }
      Button("Cancel", role: .cancel) { confirmAction = nil }
    } message: {
      Text(confirmMessage)
    }
  }

  // Troubleshooting's confirmations
  private var confirmTitle: String {
    switch confirmAction {
    case "reset-shaders": "Reset the shader cache?"
    case "start-fresh": "Start fresh?"
    case "rollback": "Rollback to \(rollbackVersion)?"
    default: "Reinstall the engine?"
    }
  }
  private var confirmButton: String {
    switch confirmAction {
    case "reset-shaders": "Reset"
    case "start-fresh": "Start Fresh"
    case "rollback": "Rollback"
    default: "Reinstall"
    }
  }
  private var confirmMessage: String {
    switch confirmAction {
    case "reset-shaders":
      "Clears the saved shader cache. The game will rebuild shaders as you play, which may cause brief stutters at first."
    case "start-fresh":
      freshMoved
        ? "Moves Guild Wars 2 back to GW2 on Mac 0.1 and removes this setup so you can install a fresh copy. Your ReShade presets stay."
        : "Skips moving your GW2 on Mac 0.1 install so you can install a fresh copy instead. Your 0.1 install stays untouched."
    case "rollback":
      "Moves Guild Wars 2 and its previous addon files back to GW2 on Mac 0.1 with no download. You can move the game back here later from the main window."
    default:
      "Reinstalls the game engine from a fresh copy. Guild Wars 2 and your settings stay untouched."
    }
  }

  // MARK: Sidebar

  private var sidebar: some View {
    VStack(alignment: .leading, spacing: 2) {
      ForEach(SettingsPane.allCases) { pane in
        let selected = pane == selectedPane
        Button { selectedPane = pane } label: {
          HStack(spacing: 10) {
            LucideIcon(name: pane.icon, size: 16).foregroundStyle(selected ? Brand.onAccent : Brand.accent)
            Text(pane.title).font(.body(14, selected ? .bold : .medium)).bodyBox(14)
              .foregroundStyle(selected ? Brand.onAccent : Brand.fg)
            Spacer(minLength: 0)
          }
          .padding(.vertical, 7).padding(.horizontal, 10)
          .background(selected ? Brand.accent : .clear, in: .rect(cornerRadius: 7))
          .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
      }
      Spacer(minLength: 0)
      SidebarVersion()
    }
    .padding(.top, 44)
    .padding(.horizontal, 10)
    .padding(.bottom, 12)
    .frame(width: 214)
    .frame(maxHeight: .infinity, alignment: .top)
    .overlay(alignment: .trailing) { Rectangle().fill(Brand.border).frame(width: 1) }
  }

  // MARK: Notes under the pane

  @ViewBuilder private var notes: some View {
    let notInstalled = settings.loaded && !settings.installed
    VStack(alignment: .leading, spacing: 8) {
      if let error = settings.error {
        note("triangle-alert", error, Brand.accent)
      } else if notInstalled {
        note("info", "Install \(appName) first.", Brand.fg3)
      }
      if selectedPane.appliesAtNextGameStart {
        note("info", "Changes apply the next time you start the game.", Brand.fg3)
      }
    }
  }

  private func note(_ icon: String, _ text: String, _ color: Color) -> some View {
    HStack(alignment: .top, spacing: 7) {
      LucideIcon(name: icon, size: 13).padding(.top, 1)
      Text(text).font(.body(12.5)).bodyBox(12.5).fixedSize(horizontal: false, vertical: true)
    }
    .foregroundStyle(color)
  }

  // MARK: Panes

  // the reason a setting is off on this engine (gw2om.sh settings: <key>_state=off:<reason>)
  private func off(_ key: String) -> String? {
    guard let state = settings.values["\(key)_state"], state.hasPrefix("off:") else { return nil }
    return String(state.dropFirst(4))
  }

  @ViewBuilder private func pane(_ pane: SettingsPane) -> some View {
    switch pane {
    case .graphics:
      SettingsGroup {
        GW2SettingRow("Retina", "Renders at full Retina resolution for a sharper image, at a lower frame rate.") {
          InkSwitch(isOn: settings.toggle("retina"))
        }
        GW2SettingRow("Frame cap", "Caps the frame rate to a steady limit.") {
          InkPopup(selection: settings.choice("fpscap", "off"), options: GameSettings.frameCaps)
        }
      }
      SettingsGroup {
        GW2SettingRow("MetalFX for Subsample", "Upscales the 3D world with MetalFX while keeping the UI sharp. Works with Render Sampling set to Subsample. Experimental.", off: off("metalfx")) {
          InkSwitch(isOn: settings.toggle("metalfx"))
        }
        GW2SettingRow("Metal HUD", "Shows Apple's frame rate and performance overlay over the game.") {
          InkSwitch(isOn: settings.toggle("hud"))
        }
      }

    case .performance:
      SettingsGroup {
        GW2SettingRow("CPUs the game sees", "Sets how many CPUs the game detects, which controls how many worker threads it starts.") {
          InkPopup(selection: settings.choice("ncpu", "8"), options: settings.cpuCounts)
        }
      }
      // (the switches of my Wine build)
      SettingsGroup {
        GW2SettingRow("Job wakes", "Wakes one worker thread per task instead of all of them to lower CPU use.", off: off("jobwakes")) {
          InkSwitch(isOn: settings.toggle("jobwakes"))
        }
        GW2SettingRow("Event pool", "Reuses internal game events to reduce CPU overhead.", off: off("eventpool")) {
          InkSwitch(isOn: settings.toggle("eventpool"))
        }
        GW2SettingRow("Faster locks", "Reduces wait times when game threads share data.", off: off("fastlocks")) {
          InkSwitch(isOn: settings.toggle("fastlocks"))
        }
      }

    case .interface:
      SettingsGroup {
        GW2SettingRow("Larger interface", interfaceDescription) {
          InkSwitch(isOn: Binding(get: { settings.values["uiscale"] == "on" }, set: { on in
            if on { confirmInterface = true } else { settings.set("uiscale", "off") }
          }))
        }
        GW2SettingRow("arcdps", arcdpsDescription, progress: settings.arcdps.fraction) {
          InkSwitch(isOn: Binding(get: { settings.values["arcdps"] == "on" }, set: { on in
            if on { confirmArcdps = true } else { settings.setArcdps(false) }
          }))
          .disabled(!settings.arcdpsCanSwitch)
        }
        GW2SettingRow("ReShade", reshadeDescription, progress: settings.reshade.fraction) {
          InkSwitch(isOn: Binding(get: { settings.values["reshade"] == "on" }, set: { on in
            if on { confirmReshade = true } else { settings.setReshade(false) }
          }))
          .disabled(!settings.reshadeCanSwitch)
        } buttons: {
          if let folder = settings.reshadeFolder {
            SmallButton("Open ReShade folder", icon: "folder-open") { NSWorkspace.shared.open(folder) }
          }
          SmallButton(settings.reshadeImporting ? "Adding…" : "Add preset or shaders…", icon: "file-down") { settings.chooseReshadeFiles() }
            .disabled(settings.reshadeImporting || settings.reshade.working)
        }
        GW2SettingRow("Blish HUD", blishhudDescription, progress: settings.blishhud.fraction) {
          InkSwitch(isOn: Binding(get: { settings.values["blishhud"] == "on" }, set: { on in
            if on { confirmBlishhud = true } else { settings.setBlishhud(false) }
          }))
          .disabled(!settings.blishhudCanSwitch)
        }
      }
      if let state = settings.values["uiscale_addon"], state != "off", state != "on" {
        note("triangle-alert", interfaceStateNote(state), Brand.accent)
      }
      if let text = otherAddonNote(arcdps: true) {
        note("info", text, Brand.fg3)
      } else if let text = arcdpsStateNote {
        note("triangle-alert", text, Brand.accent)
      } else if let result = settings.arcdps.result, !settings.arcdps.working {
        note("info", result, Brand.fg3)
      }
      if let text = otherAddonNote(arcdps: false) {
        note("info", text, Brand.fg3)
      } else if let text = reshadeStateNote {
        note("triangle-alert", text, Brand.accent)
      } else if let result = settings.reshade.result, !settings.reshade.working {
        note("info", result, Brand.fg3)
      }
      if let report = settings.reshadeReport, !settings.reshade.working {
        note("info", report, Brand.fg3)
      }
      if let text = blishhudStateNote {
        note("triangle-alert", text, Brand.accent)
      } else if let result = settings.blishhud.result, !settings.blishhud.working {
        note("info", result, Brand.fg3)
      }
      SettingsGroup {
        GW2SettingRow("Interface Size \"Larger\"", "Scale used when the game's Interface Size is set to Larger.") {
          InkPopup(selection: settings.choice("uiscale_size", "1.75"), options: GameSettings.interfaceScales)
        }
        GW2SettingRow("Small text in Cronos", "Draws chat, tracker, and label text sharper using the Cronos font.") {
          InkSwitch(isOn: settings.toggle("uiscale_sans"))
        }
        GW2SettingRow("Cinematic dialogue", "Scales story cinematic dialogue to match the larger interface.") {
          InkSwitch(isOn: settings.toggle("uiscale_cinema"))
        }
      }
      .disabled(settings.values["uiscale"] != "on")
      // (the interface addon's launcher=, a small code patch; greyed with Retina off, where the
      // launcher already shows at its Windows size, and with an addon from before launcher=:
      // docs/adr/0035)
      SettingsGroup {
        GW2SettingRow("Launcher size", "Scales the game launcher larger and sharper with Retina on.", off: off("launcher")) {
          InkPopup(selection: settings.choice("launcher", "off"), options: GameSettings.launcherSizes)
        }
      }

    case .game:
      SettingsGroup {
        GW2SettingRow("Installed through", settings.values["route"] == "arenanet"
                      ? "Launches Guild Wars 2 through ArenaNet's launcher."
                      : "Launches Guild Wars 2 through Steam.") {
          Text(settings.values["route"] == "arenanet" ? "ArenaNet" : "Steam").font(.body(13, .semibold)).bodyBox(13).foregroundStyle(Brand.fg2)
        }
        GW2SettingRow("Start Steam in the background", settings.values["route"] == "arenanet"
                      ? "Only used for Steam installs."
                      : "Starts Steam without showing its window once you've signed in.") {
          InkSwitch(isOn: settings.toggle("steambg"))
            .disabled(settings.values["route"] == "arenanet")
        }
        if settings.values["route"] != "arenanet", settings.values["steambg"] == "on" {
          GW2SettingRow("Quit Steam when the game quits", "Closes Steam automatically after you quit the game, unless Steam's window was open.") {
            InkSwitch(isOn: settings.toggle("quitsteam"))
          }
        }
      }
      SettingsGroup {
        GW2SettingRow("Launch options", "Extra Guild Wars 2 launch flags, such as -maploadinfo.") {
          LaunchOptionsField(settings: settings)
        }
        GW2SettingRow("Quit \(appName) after launching", "It doesn't need to stay open while you play.") {
          InkSwitch(isOn: $quitAfterLaunch)
        }
      }
      // Native fullscreen (gw2om.sh nativefs), off by default: players opt in (docs/adr/0032)
      SettingsGroup {
        GW2SettingRow("Native fullscreen (own Space)", settings.running
                      ? "Quit the game and Steam to change this."
                      : "Gives fullscreen its own macOS Space for Cmd-Tab and trackpad swipes. Leave off if you record or stream.", off: off("nativefs")) {
          InkSwitch(isOn: settings.toggle("nativefs"))
            .disabled(settings.running)
        }
      }

    case .mouse:
      SettingsGroup {
        GW2SettingRow("Raw mouse-look", "Reads direct mouse movement for camera turning without macOS pointer acceleration.", off: off("rawmouse")) {
          InkSwitch(isOn: settings.toggle("rawmouse"))
        }
        GW2SettingRow("Mouse-look speed", "Adjusts camera turn speed for raw mouse-look. Stacks with the game's camera sensitivity.", off: off("mousespeed")) {
          InkPopup(selection: settings.choice("mousespeed", "1"), options: GameSettings.mouseSpeeds)
        }
        .disabled(settings.values["rawmouse"] != "on")
      }

    case .updates:
      SettingsGroup {
        GW2SettingRow("Check for updates automatically", settings.updates?.available == true
                      ? "Checks daily for updates. Nothing installs without your confirmation."
                      : "Automatic updates aren't enabled in this build.") {
          InkSwitch(isOn: settings.toggle("updates"))
            .disabled(settings.updates?.available != true)
        }
      }

    case .troubleshooting:
      if settings.canStartFresh {
        SettingsGroup {
          // (Rollback: while the game a move renamed in is in this app's bottle)
          if settings.canGoBack {
            GW2SettingRow("Rollback to \(rollbackVersion)", "Moves Guild Wars 2 back to GW2 on Mac 0.1 with no download, so you can install GW2 on Mac \(rollbackVersion) over this app.") {
              SmallButton(settings.action == "rollback" ? "Rolling back…" : "Rollback…", icon: "undo-2") {
                confirmAction = "rollback"
              }
              .disabled(settings.action != nil || settings.running)
            }
          }
          GW2SettingRow("Start fresh", settings.installed
                        ? "Moves the game back to GW2 on Mac 0.1 and resets this app so you can install a fresh copy."
                        : "Skips moving from GW2 on Mac 0.1 so you can install a fresh copy instead. Your 0.1 install stays untouched.") {
            SmallButton(settings.action == "start-fresh" ? "Starting fresh…" : "Start fresh…", icon: "rotate-ccw") {
              freshMoved = settings.installed
              confirmAction = "start-fresh"
            }
            .disabled(settings.action != nil || settings.running)
          }
        }
      }
      Group {
        SettingsGroup {
          GW2SettingRow("Debug logging", "Records detailed logs for bug reports. May reduce performance, so only turn on when asked.") {
            InkSwitch(isOn: settings.toggle("debug"))
          }
        }
        SettingsGroup {
          GW2SettingRow("Collect Logs", "Saves a zip of recent logs for bug reports, with no account names or passwords.") {
            SmallButton("Collect…", icon: "file-text") {
              NotificationCenter.default.post(name: .collectLogs, object: nil)
            }
          }
          GW2SettingRow("Reset the shader cache", "Clears cached shaders. Try this if graphics look broken after an update.") {
            SmallButton(settings.action == "reset-shaders" ? "Resetting…" : "Reset…", icon: "eraser") {
              confirmAction = "reset-shaders"
            }
            .disabled(settings.action != nil || settings.running)
          }
          GW2SettingRow("Reinstall the engine", "Reinstalls the game engine. Guild Wars 2 and your settings stay untouched.") {
            SmallButton(settings.action == "reinstall-engine" ? "Reinstalling…" : "Reinstall…", icon: "rotate-ccw") {
              confirmAction = "reinstall-engine"
            }
            .disabled(settings.action != nil || settings.running)
          }
        }
        if let result = settings.actionResult { note("info", result, Brand.fg3) }
        SettingsGroup {
          GW2SettingRow("Get help", "Ask Pharaphobia on Discord or open a GitHub issue with your log zip. Don't contact ArenaNet support.") {
            HStack(spacing: 8) {
              Link(destination: Support.discord) { Text("Discord ↗").font(.body(13, .bold)).foregroundStyle(Brand.accent) }
              Link(destination: Support.issues) { Text("GitHub ↗").font(.body(13, .bold)).foregroundStyle(Brand.accent) }
            }
            .fixedSize()
          }
        }
      }
      .disabled(!settings.installed)
    }
  }

  private var interfaceDescription: String {
    "Makes the \"Larger\" interface bigger and sharper for 4K displays. Modifies game memory, which ArenaNet doesn't support."
  }

  // arcdps: what it is, or the download while it runs
  private var arcdpsDescription: String {
    if settings.arcdps.working {
      if settings.values["arcdps"] != "on" { return "Removing arcdps…" }
      guard let p = settings.arcdps.progress, p.total > 0 else { return "Downloading arcdps from deltaconnected.com…" }
      return "Downloading arcdps… \(Installer.megabytes(p.done)) of \(Installer.megabytes(p.total)) MB"
    }
    return "Third-party addon by deltaconnected (auto-updates). Reads game memory, which ArenaNet doesn't support."
  }

  private var arcdpsStateNote: String? {
    if settings.arcdps.working { return nil }
    let foreign = names(settings.values["arcdps_foreign"]) ?? "d3d11.dll"
    switch settings.values["arcdps_state"] {
    case "foreign":
      switch settings.values["reshade_state"] {
      case "foreign": return "Another ReShade (\(foreign)) is already in the game folder, so arcdps can't be added here."
      default: return "Another \(foreign) (maybe Nexus) is already in the game folder, so arcdps can't be added here."
      }
    case "nogame":
      return "Install Guild Wars 2 before turning on arcdps."
    default:
      return settings.running && settings.loaded ? "Quit the game and Steam to change arcdps." : nil
    }
  }

  // In the exclusive layout (gw2om.sh's ADDONS_LAYOUT) each addon's switch waits until the other is
  // off: a normal state, so a calm note (gw2om.sh's refusal names the other). In the together
  // layout they share the game folder, and a file in the way is another program's.
  private func otherAddonNote(arcdps: Bool) -> String? {
    guard settings.values["addons_layout"] == "exclusive" else { return nil }
    if arcdps, !settings.arcdps.working, settings.values["arcdps_state"] == "foreign", settings.values["reshade_state"] == "on" {
      return "Turn ReShade off first to turn on arcdps."
    }
    if !arcdps, !settings.reshade.working, settings.values["reshade_state"] == "blocked", settings.values["arcdps_state"] == "on" {
      return "Turn arcdps off first to turn on ReShade."
    }
    return nil
  }

  // gw2om.sh's space-separated file names ("d3d11.dll dxgi.dll") as a sentence's, or nil for none
  private func names(_ value: String?) -> String? {
    guard let value, !value.isEmpty else { return nil }
    return value.replacingOccurrences(of: " ", with: " and ")
  }

  // ReShade: what it is, or the download while it runs (gw2om.sh's @progress labels: ReShade's
  // installer from reshade.me; the compiler and the two effect packs from GitHub)
  private var reshadeDescription: String {
    if settings.reshade.working {
      if settings.values["reshade"] != "on" { return "Removing ReShade…" }
      guard let p = settings.reshade.progress else { return "Downloading ReShade from reshade.me…" }
      let what = "Downloading \(p.label) from \(p.label == "ReShade" ? "reshade.me" : "GitHub")…"
      return p.total > 0 ? "\(what) \(Installer.megabytes(p.done)) of \(Installer.megabytes(p.total)) MB" : what
    }
    let version = settings.values["reshade_version"].flatMap { $0.isEmpty ? nil : " " + $0 } ?? ""
    return "Post-processing shaders (ReShade\(version) from reshade.me). Press Home (fn + Left Arrow on a MacBook) in game to open its menu."
  }

  private var reshadeStateNote: String? {
    if settings.reshade.working { return nil }
    switch settings.values["reshade_state"] {
    case "foreign":
      let dll = settings.values["reshade_dll"].flatMap { $0.isEmpty ? nil : " (\($0))" } ?? ""
      return "Another ReShade\(dll) is already in the game folder and won't be modified."
    case "blocked":
      let blocker = names(settings.values["reshade_blocker"]) ?? "d3d11.dll"
      let files = blocker.contains(" and ") ? "those files" : "that file"
      return "Another \(blocker) is already in the game folder. Remove \(files) first to add ReShade."
    case "nogame":
      return "Install Guild Wars 2 before turning on ReShade."
    default:
      return settings.running && settings.loaded ? "Quit the game and Steam to change ReShade." : nil
    }
  }

  // Blish HUD: what it is, or the download while it runs (gw2om.sh's @progress labels: Blish HUD
  // from GitHub, Wine Mono from winehq.org)
  private var blishhudDescription: String {
    if settings.blishhud.working {
      if settings.values["blishhud"] != "on" { return "Removing Blish HUD…" }
      guard let p = settings.blishhud.progress else { return "Downloading Blish HUD from GitHub…" }
      let what = "Downloading \(p.label) from \(p.label == "Wine Mono" ? "winehq.org" : "GitHub")…"
      return p.total > 0 ? "\(what) \(Installer.megabytes(p.done)) of \(Installer.megabytes(p.total)) MB" : what
    }
    let version = settings.values["blishhud_version"].flatMap { $0.isEmpty ? nil : " " + $0 } ?? ""
    return "Overlay with maps, timers, and modules (Blish HUD\(version) from GitHub). Starts and closes with the game. Turns off Native fullscreen."
  }

  private var blishhudStateNote: String? {
    if settings.blishhud.working { return nil }
    switch settings.values["blishhud_state"] {
    case "foreign":
      return "Another Blish HUD is already in the game's C:\\Blish HUD folder and won't be modified."
    case "nogame":
      return "Install Guild Wars 2 before turning on Blish HUD."
    default:
      return settings.running && settings.loaded ? "Quit the game and Steam to change Blish HUD." : nil
    }
  }

  private func interfaceStateNote(_ state: String) -> String {
    switch state {
    case "foreign": return "Another version.dll is already in the game folder, so Larger interface is disabled."
    case "missing": return "The interface addon is missing from the game folder. Turn this off and on again to restore it."
    case "nogame": return "Install Guild Wars 2 before turning on Larger interface."
    default: return state
    }
  }
}

// The window's background: the parchment, the sidebar's surface and, as in the design, a faint
// ink stroke near the sidebar's foot that runs on under the panes (the header's stroke, multiplied
// at 22%; lightened in dark)
struct SettingsBackground: View {
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    ZStack(alignment: .topLeading) {
      Brand.bg
      Brand.surface.frame(width: 214)
      ArtImage(name: scheme == .dark ? "header-dark.png" : "header-light.png")
        .frame(width: 300, height: 150)
        .clipped()
        .opacity(scheme == .dark ? 0.35 : 0.22)
        .rotationEffect(.degrees(8))
        .offset(x: -40, y: 330)
        .blendMode(scheme == .dark ? .lighten : .multiply)
    }
    .compositingGroup()
    .clipped()
  }
}

extension Notification.Name {
  static let collectLogs = Notification.Name("GW2onMacCollectLogs")
}

// The warning before the larger interface goes on (my rule: off by default, a clear warning, on
// only after the user confirms). Its addon is in the game folder anyway for the import bodies
// (docs/adr/0030), with the interface as the game draws it.
struct InterfaceWarning: View {
  @Binding var isPresented: Bool
  let confirm: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 10) {
        LucideIcon(name: "triangle-alert", size: 22).foregroundStyle(Brand.accent)
        Text("Turn on Larger interface?").font(.head(19)).foregroundStyle(Brand.fg)
      }
      VStack(alignment: .leading, spacing: 8) {
        bullet("Modifies the game's memory while it runs to draw a sharper, larger interface.")
        bullet("ArenaNet doesn't support addons that modify game memory. Use at your own risk.")
        bullet("A game update may break it. If that happens, turn it off here.")
        bullet("You can turn it off anytime to restore the default interface.")
      }
      HStack {
        Spacer()
        Button("Cancel") { isPresented = false }.keyboardShortcut(.cancelAction)
        Button("Turn On") { isPresented = false; confirm() }.keyboardShortcut(.defaultAction).tint(Brand.accent)
      }
    }
    .padding(22)
    .frame(width: 460)
    .background(Brand.bg)
  }

  private func bullet(_ text: String) -> some View {
    HStack(alignment: .top, spacing: 8) {
      Circle().fill(Brand.accent).frame(width: 5, height: 5).padding(.top, 6)
      Text(text).font(.body(13)).bodyBox(13).foregroundStyle(Brand.fg2).fixedSize(horizontal: false, vertical: true)
    }
  }
}

// After Rollback: how to play on GW2 on Mac 0.1.x again. Download opens the release's DMG in the
// browser, which downloads it (releases are notarized); version and URL come from gw2om.sh's
// LAST_01, the last 0.1.x release.
// With a gate (below the engine's macOS, Installer.gated): why this Mac needs the fallback release
// for its macOS (gw2om.sh's MACOS_FALLBACKS), with Quit and Download, then after Download the
// steps to install it (docs/adr/0021, docs/adr/0040).
struct RollbackSheet: View {
  // this Mac's macOS, the engine's minimum (gw2om.sh's MACOS_MIN) and this app's version
  struct Gate { let macos: String; let needs: String; let appVersion: String }

  let version: String
  let dmg: URL?
  @Binding var isPresented: Bool
  var gate: Gate?
  @State private var downloaded: Bool

  init(version: String, dmg: URL?, isPresented: Binding<Bool>, gate: Gate? = nil, downloaded: Bool = false) {
    self.version = version
    self.dmg = dmg
    _isPresented = isPresented
    self.gate = gate
    _downloaded = State(initialValue: downloaded)
  }

  @ViewBuilder var body: some View {
    if let gate { gateBody(gate) } else { rollbackBody }
  }

  private func gateBody(_ gate: Gate) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 10) {
        LucideIcon(name: downloaded ? "download" : "triangle-alert", size: 22).foregroundStyle(Brand.accent)
        Text(downloaded ? "Install \(appName) \(version)" : "This Mac needs \(appName) \(version)")
          .font(.head(19)).foregroundStyle(Brand.fg)
      }
      VStack(alignment: .leading, spacing: 8) {
        if downloaded {
          paragraph("Your browser is downloading \(dmg?.lastPathComponent ?? "\(appName) \(version)").")
          ForEach(Array(["Quit this app.", "Open the downloaded file.",
                         "Drag \(appName) to Applications and choose Replace.",
                         "Open \(appName) from Applications."].enumerated()), id: \.offset) { n, text in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
              Text("\(n + 1).").font(.body(13, .semibold)).foregroundStyle(Brand.accent).frame(width: 16, alignment: .trailing)
              Text(text).font(.body(13)).bodyBox(13).foregroundStyle(Brand.fg2).fixedSize(horizontal: false, vertical: true)
            }
          }
        } else {
          paragraph("\(appName) \(gate.appVersion) requires macOS \(gate.needs) or later, and this Mac has macOS \(gate.macos). "
                    + "Use \(appName) \(version) on this macOS instead.")
          paragraph("You can also update macOS in System Settings › General › Software Update to run this version.")
        }
      }
      HStack {
        Spacer()
        if downloaded {
          Button("Download again") { if let dmg { NSWorkspace.shared.open(dmg) } }
          Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut(.defaultAction).tint(Brand.accent)
        } else {
          Button("Quit") { NSApp.terminate(nil) }
          Button("Download \(version)") {
            if let dmg { NSWorkspace.shared.open(dmg) }
            downloaded = true
          }
          .keyboardShortcut(.defaultAction).tint(Brand.accent)
          .disabled(dmg == nil)
        }
      }
    }
    .padding(22)
    .frame(width: 460)
    .background(Brand.bg)
  }

  private func paragraph(_ text: String) -> some View {
    Text(text).font(.body(13)).bodyBox(13).foregroundStyle(Brand.fg2).fixedSize(horizontal: false, vertical: true)
  }

  private var rollbackBody: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 10) {
        LucideIcon(name: "undo-2", size: 22).foregroundStyle(Brand.accent)
        Text("Guild Wars 2 is back in GW2 on Mac 0.1").font(.head(19)).foregroundStyle(Brand.fg)
      }
      VStack(alignment: .leading, spacing: 8) {
        bullet("Download GW2 on Mac \(version) and open the downloaded file.")
        bullet("Quit \(appName), then drag GW2 on Mac into Applications and replace this app.")
        bullet("Your game files and updates stay intact, ready to play in GW2 on Mac \(version).")
        bullet("If you upgrade again later, the main window can move the game back in.")
      }
      HStack {
        Spacer()
        Button("Close") { isPresented = false }.keyboardShortcut(.cancelAction)
        Button("Download GW2 on Mac \(version)") {
          if let dmg { NSWorkspace.shared.open(dmg) }
        }
        .keyboardShortcut(.defaultAction).tint(Brand.accent)
        .disabled(dmg == nil)
      }
    }
    .padding(22)
    .frame(width: 460)
    .background(Brand.bg)
  }

  private func bullet(_ text: String) -> some View {
    HStack(alignment: .top, spacing: 8) {
      Circle().fill(Brand.accent).frame(width: 5, height: 5).padding(.top, 6)
      Text(text).font(.body(13)).bodyBox(13).foregroundStyle(Brand.fg2).fixedSize(horizontal: false, vertical: true)
    }
  }
}

// The warning before an addon is downloaded and goes in (as the larger interface's: off by
// default, a clear warning, installed only after the user confirms); its parts also ask whether
// a preset that came in should be ReShade's
struct AddonWarning: View {
  let title: String
  let bullets: [String]
  var icon = "triangle-alert"
  var confirmTitle = "Download and Turn On"
  @Binding var isPresented: Bool
  let confirm: () -> Void

  static func arcdps(isPresented: Binding<Bool>, confirm: @escaping () -> Void) -> AddonWarning {
    AddonWarning(title: "Turn on arcdps?", bullets: [
      "arcdps is a third-party addon by deltaconnected. ArenaNet, NCSOFT, and \(appName) don't support it.",
      "It reads game memory while you play. Use it at your own risk.",
      "Downloads from deltaconnected.com into your game folder and updates itself from there.",
      "Turning it off removes arcdps while keeping your settings.",
    ], isPresented: isPresented, confirm: confirm)
  }

  // (version: gw2om.sh's reshade_version, the pinned one)
  static func reshade(isPresented: Binding<Bool>, version: String?, confirm: @escaping () -> Void) -> AddonWarning {
    let version = version.flatMap { $0.isEmpty ? nil : " " + $0 } ?? ""
    return AddonWarning(title: "Turn on ReShade?", bullets: [
      "ReShade is a third-party tool by crosire. Neither ArenaNet nor I support or endorse it. Use it at your own risk.",
      "Downloads ReShade\(version) from reshade.me along with two effect packs from GitHub.",
      "Your presets and shaders stay saved in their own folder even if you turn ReShade off.",
      "Depth-based effects like ambient occlusion and depth of field stay disabled in online games.",
    ], isPresented: isPresented, confirm: confirm)
  }

  // (version: gw2om.sh's blishhud_version, the pinned one while it is off)
  static func blishhud(isPresented: Binding<Bool>, version: String?, confirm: @escaping () -> Void) -> AddonWarning {
    let version = version.flatMap { $0.isEmpty ? nil : " " + $0 } ?? ""
    return AddonWarning(title: "Turn on Blish HUD?", bullets: [
      "Blish HUD is a third-party overlay. Neither ArenaNet nor I support or endorse it. Use it at your own risk.",
      "Downloads Blish HUD\(version) from GitHub and Wine Mono, which it runs on, from winehq.org.",
      "Turns off Native fullscreen (own Space), since the overlay can't show there. Set the game to Windowed Fullscreen.",
      "Turning it off removes Blish HUD while keeping its settings and modules.",
    ], isPresented: isPresented, confirm: confirm)
  }

  // (name: as gw2om.sh's @preset line gives it)
  static func preset(isPresented: Binding<Bool>, name: String, confirm: @escaping () -> Void) -> AddonWarning {
    AddonWarning(title: "Use this preset now?", bullets: [
      "Loads \(name) the next time you start the game.",
      "Your other presets stay available in ReShade's in-game menu (Home key).",
    ], icon: "sliders-horizontal", confirmTitle: "Use This Preset", isPresented: isPresented, confirm: confirm)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 10) {
        LucideIcon(name: icon, size: 22).foregroundStyle(Brand.accent)
        Text(title).font(.head(19)).foregroundStyle(Brand.fg)
      }
      VStack(alignment: .leading, spacing: 8) {
        ForEach(bullets, id: \.self) { bullet($0) }
      }
      HStack {
        Spacer()
        Button("Cancel") { isPresented = false }.keyboardShortcut(.cancelAction)
        Button(confirmTitle) { isPresented = false; confirm() }.keyboardShortcut(.defaultAction).tint(Brand.accent)
      }
    }
    .padding(22)
    .frame(width: 460)
    .background(Brand.bg)
  }

  private func bullet(_ text: String) -> some View {
    HStack(alignment: .top, spacing: 8) {
      Circle().fill(Brand.accent).frame(width: 5, height: 5).padding(.top, 6)
      Text(text).font(.body(13)).bodyBox(13).foregroundStyle(Brand.fg2).fixedSize(horizontal: false, vertical: true)
    }
  }
}

// A raised group of settings rows (the design's "Group")
struct SettingsGroup<Content: View>: View {
  @ViewBuilder var content: Content
  var body: some View {
    VStack(spacing: 0) {
      Group(subviews: content) { rows in
        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
          row
          if index < rows.count - 1 { Rectangle().fill(Brand.border).frame(height: 1) }
        }
      }
    }
    .brandPanel()
  }
}

// One setting: its title and description on the left, the control on the right, and under the
// description, for a few rows, a line of SmallButtons
struct GW2SettingRow<Control: View, Buttons: View>: View {
  let title: String
  let detail: String
  // a bar under the detail while something runs (0 to 1), as the install's steps draw theirs
  var progress: Double?
  // why the setting is off on this engine: the control is greyed and this shows under the detail
  var off: String?
  @ViewBuilder var control: Control
  // (outside the control's VoiceOver label: each button reads its own title)
  @ViewBuilder var buttons: Buttons

  init(_ title: String, _ detail: String, progress: Double? = nil, off: String? = nil,
       @ViewBuilder control: () -> Control, @ViewBuilder buttons: () -> Buttons) {
    self.title = title
    self.detail = detail
    self.progress = progress
    self.off = off
    self.control = control()
    self.buttons = buttons()
  }

  var body: some View {
    HStack(alignment: .top, spacing: 16) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.body(14, .bold)).bodyBox(14).foregroundStyle(Brand.fg)
        Text(detail).font(.body(12.5)).bodyBox(12.5, 1.3).foregroundStyle(Brand.fg2)
          .fixedSize(horizontal: false, vertical: true)
        if let off {
          HStack(alignment: .top, spacing: 6) {
            LucideIcon(name: "info", size: 12).padding(.top, 1)
            Text(off).font(.body(12.5, .semibold)).bodyBox(12.5, 1.3).fixedSize(horizontal: false, vertical: true)
          }
          .foregroundStyle(Brand.fg3)
          .padding(.top, 3)
        }
        if let progress {
          GeometryReader { geo in
            ZStack(alignment: .leading) {
              Capsule().fill(Brand.surface)
              Capsule().fill(Brand.accent).frame(width: geo.size.width * progress)
            }
          }
          .frame(height: 5)
          .padding(.top, 4)
        }
        // (no buttons, no line: the other rows stay as they were; one under the other when the
        // line doesn't fit)
        Group(subviews: buttons) { list in
          if !list.isEmpty {
            ViewThatFits(in: .horizontal) {
              HStack(spacing: 8) { buttons }
              VStack(alignment: .leading, spacing: 6) { buttons }
            }
            .padding(.top, 4)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      control.labelsHidden().accessibilityLabel(Text(title)).disabled(off != nil)
    }
    .padding(.vertical, 11)
    .padding(.horizontal, 14)
    .accessibilityElement(children: .contain)
  }
}

extension GW2SettingRow where Buttons == EmptyView {
  init(_ title: String, _ detail: String, progress: Double? = nil, off: String? = nil,
       @ViewBuilder control: () -> Control) {
    self.init(title, detail, progress: progress, off: off, control: control) { EmptyView() }
  }
}

struct SmallButton: View {
  let title: String
  let icon: String
  let action: () -> Void
  init(_ title: String, icon: String, action: @escaping () -> Void) {
    self.title = title
    self.icon = icon
    self.action = action
  }
  var body: some View {
    Button(action: action) {
      HStack(spacing: 6) {
        LucideIcon(name: icon, size: 13)
        Text(title).font(.body(13, .semibold)).bodyBox(13)
      }
      .foregroundStyle(Brand.fg)
      .padding(.vertical, 4).padding(.horizontal, 10)
      .background(Brand.bg, in: .rect(cornerRadius: 6))
      .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Brand.borderStrong, lineWidth: 1))
    }
    .buttonStyle(.plain)
    .fixedSize()
  }
}

// Launch options: saved when the field is submitted or loses focus
struct LaunchOptionsField: View {
  let settings: GameSettings
  @State private var text = ""
  @FocusState private var focused: Bool

  var body: some View {
    TextField("", text: $text, prompt: Text("none"))
      .textFieldStyle(.plain)
      .font(.body(13)).bodyBox(13)
      .padding(.vertical, 4).padding(.horizontal, 8)
      .frame(width: 170)
      .background(Brand.bg, in: .rect(cornerRadius: 6))
      .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Brand.borderStrong, lineWidth: 1))
      .focused($focused)
      .onAppear { text = settings.values["launchopts"] ?? "" }
      .onChange(of: settings.values["launchopts"]) { _, new in if !focused { text = new ?? "" } }
      .onSubmit(save)
      .onChange(of: focused) { _, now in if !now { save() } }
  }

  private func save() {
    if text != (settings.values["launchopts"] ?? "") { settings.set("launchopts", text) }
  }
}

// The foot of the sidebar: the versions (selectable, for bug reports)
struct SidebarVersion: View {
  private var version: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
  }
  var body: some View {
    let parts = [version.isEmpty ? "" : "\(appName) \(version)",
                 AppActions.componentVersions().components(separatedBy: " · ").first ?? ""].filter { !$0.isEmpty }
    Text(parts.joined(separator: " · "))
      .font(.body(11)).bodyBox(11)
      .foregroundStyle(Brand.fg3)
      .textSelection(.enabled)
      .lineLimit(1)
      .padding(.horizontal, 10)
  }
}
