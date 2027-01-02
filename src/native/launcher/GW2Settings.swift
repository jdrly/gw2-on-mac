import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum GW2SettingsTab: String, CaseIterable {
  case game, display, addons, help, launcher

  static let key = "settingsTab"
  // The pane that 0.2's Settings window had open last
  static let oldKey = "settingsPane"

  static func last(in defaults: UserDefaults) -> GW2SettingsTab {
    if let tab = GW2SettingsTab(rawValue: defaults.string(forKey: key) ?? "") { return tab }
    switch defaults.string(forKey: oldKey) {
    case "graphics", "performance", "interface": return .display
    case "updates", "troubleshooting": return .help
    default: return .game
    }
  }

  var title: String { rawValue.capitalized }

  var symbolName: String {
    switch self {
    case .game: "gamepad-2"
    case .display: "monitor"
    case .addons: "puzzle"
    case .help: "life-buoy"
    case .launcher: "app-window"
    }
  }
}

extension GW2LauncherModel {
  private typealias Row = LauncherSettingsRow
  private typealias Section = LauncherSettingsSection
  typealias Choice = (value: String, label: String)

  // gw2om.sh's LAUNCHER_SCALES, interface scales (the nearest of the game's own font sizes), frame
  // limits and MOUSE_SPEEDS
  static let launcherSizes: [Choice] = [("off", "Off"), ("1.5", "1.5×"), ("1.75", "1.75×"), ("2", "2×")]
  static let interfaceSizes: [Choice] = [("1.5", "1.5×"), ("1.75", "1.67×"), ("1.8", "1.83×"), ("2.0", "2.06×")]
  static let frameLimits: [Choice] = ["30", "45", "60", "90", "120"].map { ($0, $0 + " fps") } + [("off", "Unlimited")]
  static let mouseSpeeds: [Choice] = ["0.5", "0.75", "1", "1.25", "1.5", "1.75", "2", "2.5", "3"].map { ($0, $0 + "×") }
  // 2 up to this Mac's logical CPUs, or all
  var cpuCounts: [Choice] {
    let count = Int(settings.values["cpus"] ?? "") ?? ProcessInfo.processInfo.processorCount
    return (2...max(2, count)).map { ("\($0)", "\($0)") } + [("all", "All")]
  }

  var settingsModel: LauncherSettingsModel {
    let caption = settings.unreadable != nil && !settings.loaded ? "The settings can't be read now"
      : !settings.loaded ? "Reading settings…"
      : !settings.installed ? "Install Guild Wars 2 to change settings"
      : settings.running ? "Quit the game to change dimmed rows"
      : "Changes apply the next time the game starts"
    return .init(footerCaption: caption, tabs: GW2SettingsTab.allCases.map { tab in
      let sections = switch tab {
      case .game: gameSections
      case .display: displaySections
      case .addons: addonSections
      case .help: helpSections
      case .launcher: launcherSections
      }
      return .init(id: tab.rawValue, title: tab.title, symbolName: tab.symbolName, sections: sections.filter { !$0.rows.isEmpty })
    })
  }

  // MARK: Tabs

  private var gameSections: [Section] {
    var start = [Row]()
    if settings.installed {
      start.append(.init(id: "route", title: "Installed through",
                         kind: .value(text: settings.values["route"] == "arenanet" ? "ArenaNet" : "Steam")))
    }
    start.append(menu("account", "Sign-in method", [("steam", "Steam"), ("arenanet", "ArenaNet")], "steam"))
    start.append(.init(id: "launchopts", title: "Launch options", error: failure("launchopts"), dimmed: locked,
                       kind: .custom(AnyView(GW2LaunchOptions(settings: settings).disabled(locked)))))
    if canBuyGems { start.append(action("buy-gems", "Gems", "Buy gems…") { self.askBuyGems() }) }
    var mouse = [toggle("rawmouse", "Direct mouse input")]
    if settings.on("rawmouse") { mouse.append(menu("mousespeed", "Camera speed", Self.mouseSpeeds, "1")) }
    return [.init(id: "start", title: "Start", rows: start), .init(id: "mouse", title: "Mouse", rows: mouse)]
  }

  private var displaySections: [Section] {
    var interface = [
      menu("launcher", "Game launcher size", Self.launcherSizes, "off"),
      toggle("uiscale", "Larger interface", blocked: largerBlocked) { on in
        if on { self.askLarger() } else { self.settings.set("uiscale", "off") }
      },
    ]
    if settings.on("uiscale") {
      interface += [menu("uiscale_size", "Interface size", Self.interfaceSizes, "1.75"),
                    toggle("uiscale_sans", "Cronos for small text"), toggle("uiscale_cinema", "Scale story dialogue")]
    }
    return [
      .init(id: "picture", title: "Picture", rows: [
        toggle("retina", "Retina resolution"),
        menu("fpscap", "Frame limit", Self.frameLimits, "off"),
        toggle("metalfx", "Sharpen Subsample mode"),
        toggle("nativefs", "Fullscreen in its own Space", enabled: !settings.running),
      ]),
      .init(id: "interface", title: "Interface", rows: interface),
      .init(id: "advanced", title: "Advanced", rows: [
        menu("ncpu", "CPUs the game sees", cpuCounts, "8"),
        toggle("jobwakes", "Job wakes"), toggle("eventpool", "Event pool"), toggle("fastlocks", "Faster locks"),
      ]),
    ]
  }

  private var addonSections: [Section] {
    var files = [Row]()
    if let folder = settings.reshadeFolder {
      files.append(action("reshade-folder", "ReShade folder", "Open") { NSWorkspace.shared.open(folder) })
    }
    files.append(action("reshade-import", "Presets and shaders", "Add…", busy: settings.importing ? "Adding…" : nil,
                        enabled: !locked && !settings.working) { self.chooseReshadeFiles() })
    return [
      .init(id: "addons", title: "Addons", rows: [
        addon("arcdps", "arcdps", "Show combat statistics and squad damage.", enabled: settings.arcdpsCanSwitch, blocked: arcdpsBlocked) { on in
          if on { self.askArcdps() } else { self.settings.setAddon("arcdps", name: "arcdps", false) }
        },
        addon("reshade", "ReShade", "Apply shaders and color presets in game.", enabled: settings.reshadeCanSwitch, blocked: reshadeBlocked) { on in
          if on { self.askReshade() } else { self.settings.setAddon("reshade", name: "ReShade", false) }
        },
      ]),
      .init(id: "reshade-files", title: "ReShade files", rows: files),
    ]
  }

  private var helpSections: [Section] {
    var updates = [Row]()
    if updater.available {
      if !updater.prerelease { updates.append(toggle("updates", "Check automatically")) }
      updates.append(action("check-updates", "Check for updates", "Check now") { self.checkForUpdates() })
    }
    // These go by the status: settings that can't be read take none of them away.
    let free = idle && !has("busy", "game") && !has("session", "live")
    var installation = [Row]()
    if installed || downloadPaused {
      installation = [
        action("repair", "Repair Guild Wars 2", "Repair", enabled: idle) { self.askRepair() },
        action("reset-shaders", "Clear shader cache", "Clear…", busy: action == .resetShaders ? "Clearing…" : nil, enabled: free && installed) {
          self.ask("reset-shaders", "Clear the shader cache?", "The game builds its shaders again as you play, so it may stutter at first.",
                   yes: "Clear") { self.run(.resetShaders) }
        },
        action("reinstall-engine", "Reinstall engine", "Reinstall…", busy: action == .reinstallEngine ? "Reinstalling…" : nil,
               enabled: free && installed) {
          self.ask("reinstall-engine", "Reinstall the engine?",
                   "Installs a new copy of the game engine. Guild Wars 2 and your settings stay as they are.",
                   yes: "Reinstall") { self.run(.reinstallEngine) }
        },
        action("uninstall", "Uninstall Guild Wars 2", "Uninstall…", enabled: idle) { self.askUninstall() },
      ]
    }
    var old = [Row]()
    if canGoBack {
      let version = status["rollback_version"] ?? ""
      old.append(action("rollback", "Go back to \(version)", "Go back…", busy: action == .rollback ? "Going back…" : nil, enabled: free) {
        self.ask("rollback", "Go back to \(version)?",
                 "Moves Guild Wars 2 and its earlier addon files back to \(GW2.appName) 0.1, with no download. "
                   + "You can move it here again later.",
                 yes: "Go back", destructive: true) { self.run(.rollback) }
      })
    }
    if canStartFresh {
      old.append(action("start-fresh", "Start fresh", "Start fresh…", busy: action == .startFresh ? "Starting fresh…" : nil, enabled: free) {
        self.ask("start-fresh", "Start fresh?",
                 self.installed
                   ? "Moves Guild Wars 2 back to \(GW2.appName) 0.1 and removes this setup, so you can install a new copy. Your ReShade presets stay."
                   : "Skips the move from \(GW2.appName) 0.1, so you can install a new copy. Your 0.1 install stays as it is.",
                 yes: "Start fresh", destructive: true) { self.run(.startFresh) }
      })
    }
    return [
      .init(id: "updates", title: "Updates", rows: updates),
      .init(id: "installation", title: "Installation", rows: installation),
      .init(id: "diagnostics", title: "Diagnostics", rows: [
        toggle("hud", "Performance overlay"), toggle("debug", "Debug logging"),
        action("collect-logs", "Collect logs", "Collect…", busy: collectingLogs ? "Collecting…" : nil, enabled: canCollectLogs) {
          self.collectLogs()
        },
      ]),
      .init(id: "old", title: "\(GW2.appName) 0.1", rows: old),
    ]
  }

  private var launcherSections: [Section] {
    [.init(id: "launcher", title: "Launcher", rows: [
      .init(id: "animations", title: "Launcher Animations", subtitle: "Waveform, status pulse and transitions.",
            kind: .toggle(isOn: animations) { self.animations = $0 }),
      .init(id: "quitAfterLaunch", title: "Quit \(GW2.appName) after launch", subtitle: "The game keeps running.",
            kind: .toggle(isOn: quitAfterLaunch) { self.quitAfterLaunch = $0 }),
    ])]
  }

  // MARK: Rows

  private var locked: Bool { !settings.loaded || !settings.installed || isOperating || place != .fine || gated }
  private var isOperating: Bool { launching || action != nil || (job.map { if case .operation = $0 { true } else { false } } ?? false) }

  private func toggle(_ id: String, _ title: String, subtitle: String? = nil, enabled: Bool = true, blocked: String? = nil,
                      change: (@MainActor (Bool) -> Void)? = nil) -> Row {
    let off = off(id), can = enabled && !locked && off == nil
    return .init(id: id, title: title, subtitle: subtitle, error: failure(id) ?? off ?? blocked, dimmed: !can,
                 kind: .toggle(isOn: settings.on(id), enabled: can, onChange: change ?? { self.settings.set(id, $0 ? "on" : "off") }))
  }

  private func menu(_ id: String, _ title: String, _ choices: [Choice], _ fallback: String) -> Row {
    let off = off(id), can = !locked && off == nil
    return .init(id: id, title: title, error: failure(id) ?? off, dimmed: !can,
                 kind: .menu(options: choices.map { .init(id: $0.value, label: $0.label) },
                             selectionID: settings.values[id] ?? fallback, enabled: can) { self.settings.set(id, $0) })
  }

  private func action(_ id: String, _ title: String, _ label: String, busy: String? = nil, enabled: Bool = true,
                      _ press: @escaping @MainActor () -> Void) -> Row {
    .init(id: id, title: title, error: failure(id), dimmed: !enabled && busy == nil,
          kind: .action(labels: .init(idle: label, busy: busy), phase: busy != nil ? .busy : enabled ? .idle : .disabled, onTap: press))
  }

  private func addon(_ id: String, _ title: String, _ subtitle: String, enabled: Bool, blocked: String?,
                     change: @escaping @MainActor (Bool) -> Void) -> Row {
    guard let job = settings.addon, job.key == id else {
      return toggle(id, title, subtitle: subtitle, enabled: enabled, blocked: settings.installed ? blocked : nil, change: change)
    }
    return .init(id: id, title: title, subtitle: subtitle, kind: .custom(AnyView(GW2AddonProgress(job: job))))
  }

  // MARK: Why not

  private func failure(_ id: String) -> String? { settings.failure.flatMap { $0.row == id ? $0.message : nil } }

  // gw2om.sh's <key>_state=off:<reason> in a few words. A change that is still being saved can take
  // the reason away.
  private func off(_ key: String) -> String? {
    guard settings.installed, let state = settings.values["\(key)_state"], state.hasPrefix("off:") else { return nil }
    let reason = state.dropFirst(4)
    if reason.hasPrefix("Needs Direct mouse input") { return settings.on("rawmouse") ? nil : "Turn on Direct mouse input first." }
    if reason.hasPrefix("Needs Retina") { return settings.on("retina") ? nil : "Turn on Retina resolution first." }
    if reason.contains("dev-switches.conf") { return "Set in dev-switches.conf. Take its line out first." }
    return "Not in this build."
  }

  private var largerBlocked: String? {
    switch settings.values["uiscale_addon"] {
    case "foreign": "Another version.dll is in the game folder. Remove it first."
    case "missing": "Its file is gone. The next Play puts it back."
    default: nil
    }
  }

  // exclusive: gw2om.sh's ADDONS_LAYOUT with one of the two at a time
  private var arcdpsBlocked: String? {
    guard settings.values["arcdps_state"] == "foreign" else { return nil }
    if settings.values["addons_layout"] == "exclusive", settings.values["reshade_state"] == "on" { return "Turn off ReShade first." }
    return inTheWay(settings.values["arcdps_foreign"])
  }

  private var reshadeBlocked: String? {
    switch settings.values["reshade_state"] {
    case "foreign": return "Your own ReShade is in the game folder. Remove it first."
    case "blocked":
      if settings.values["addons_layout"] == "exclusive", settings.values["arcdps_state"] == "on" { return "Turn off arcdps first." }
      return inTheWay(settings.values["reshade_blocker"])
    default: return nil
    }
  }

  private func inTheWay(_ files: String?) -> String {
    let names = (files ?? "").split(separator: " ")
    return names.count > 1 ? "Another addon's \(names.joined(separator: " and ")) are in the game folder. Remove them first."
      : "Another \(names.first ?? "d3d11.dll") is in the game folder. Remove it first."
  }

  // MARK: Questions

  private func askLarger() {
    ask("uiscale", "Turn on Larger interface?",
        "It changes the game's memory while you play, which ArenaNet doesn't support. Use it at your own risk. "
          + "If a game update breaks it, turn it off here.",
        yes: "Turn on") { self.settings.set("uiscale", "on") }
  }

  private func askArcdps() {
    ask("arcdps", "Turn on arcdps?",
        "arcdps is a third-party addon by deltaconnected that reads the game's memory. ArenaNet and I don't support it. Use it at your own risk."
          + "\n\nIt downloads from deltaconnected.com and updates itself from there.",
        yes: "Download") { self.settings.setAddon("arcdps", name: "arcdps", true) }
  }

  private func askReshade() {
    let version = settings.values["reshade_version"].flatMap { $0.isEmpty ? nil : " " + $0 } ?? ""
    ask("reshade", "Turn on ReShade?",
        "ReShade\(version) is a third-party tool by crosire. ArenaNet and I don't support it. Use it at your own risk."
          + "\n\nIt downloads from reshade.me, with two effect packs from their authors' pages. Effects that need depth stay off in online games.",
        yes: "Download") { self.settings.setAddon("reshade", name: "ReShade", true) }
  }

  // MARK: Files

  // gw2om.sh refuses anything else, and says why
  private func chooseReshadeFiles() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = true
    panel.allowedContentTypes = [.folder, .zip] + [UTType(filenameExtension: "ini")].compactMap { $0 }
    panel.message = "Choose ReShade presets (.ini), shader folders, or zip files"
    panel.prompt = "Add"
    if panel.runModal() == .OK { settings.importReshade(panel.urls) }
  }

  // Dropped on the open drawer: as Add… takes them, with their tab in front for the report
  func dropReshade(_ urls: [URL]) -> Bool {
    guard navigation.activeDrawer == .settings, modal == nil, !locked, !settings.working, urls.contains(where: \.isFileURL) else { return false }
    navigation.selectedSettingsTabID = GW2SettingsTab.addons.rawValue
    settings.importReshade(urls)
    return true
  }
}

// An addon's download or removal, in place of its switch
private struct GW2AddonProgress: View {
  let job: GW2GameSettings.AddonJob

  private var text: String {
    guard job.on else { return "Removing…" }
    guard let progress = job.progress, progress.total > 0 else { return "Downloading…" }
    return "\(GW2Progress.megabytes(progress.done)) of \(GW2Progress.megabytes(progress.total)) MB"
  }

  var body: some View {
    VStack(alignment: .trailing, spacing: 6) {
      Text(text).font(.inter(12.5)).monospacedDigit().foregroundStyle(LauncherPalette.gw2.textMuted)
      if job.on {
        Capsule().fill(.white.opacity(0.14)).frame(width: 150, height: 4)
          .overlay(alignment: .leading) {
            Capsule().fill(LauncherPalette.gw2.accent).frame(width: 150 * (job.progress?.fraction ?? 0))
          }
          .accessibilityHidden(true)
      }
    }
  }
}

// Saved on Return, when the field loses the focus, and when its tab or the drawer closes over it
private struct GW2LaunchOptions: View {
  @ObservedObject var settings: GW2GameSettings
  @State private var text = ""
  @FocusState private var focused: Bool
  @Environment(\.isEnabled) private var enabled
  @Environment(\.launcherInteractionBlocked) private var blocked
  @Environment(\.colorSchemeContrast) private var contrast

  private var stored: String { settings.values["launchopts"] ?? "" }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
    TextField("Launch options", text: $text, prompt: Text("Optional arguments").foregroundStyle(LauncherPalette.gw2.textMuted))
      .textFieldStyle(.plain).labelsHidden().font(.inter(13))
      .padding(.horizontal, 12).frame(width: 224, height: 32)
      .background(.black.opacity(0.27), in: shape)
      .overlay(shape.strokeBorder(.white.opacity(focused ? 0.35 : contrast == .increased ? 0.4 : 0.14)))
      .gw2FocusRing(focused, in: shape)
      .focused($focused).focusEffectDisabled()
      .disabled(blocked)
      .opacity(enabled ? 1 : 0.45)
      .accessibilityLabel("Launch options")
      .onAppear { text = stored }
      .onChange(of: stored) { _, next in if !focused { text = next } }
      .onSubmit(save)
      .onChange(of: focused) { _, now in if !now { save() } }
      .onChange(of: blocked) { _, now in if now { save() } }
      .onDisappear(perform: save)
  }

  private func save() {
    guard enabled else { return text = stored }
    if text != stored { settings.set("launchopts", text) }
  }
}
