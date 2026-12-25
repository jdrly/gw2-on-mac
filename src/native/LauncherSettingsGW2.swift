// The kit's Settings drawer for GW2 on Mac: four tabs over GameSettings (Settings.swift). A row is a
// title and one control. Under it stands only why it can't change now, or why its last change failed.
// LauncherHostGW2.swift shows it.

import AppKit
import SwiftUI

enum SettingsTab: String, CaseIterable {
  case game, display, addons, help

  static let lastKey = "settingsTab"
  // the pane open last in the Settings window that 0.2 has
  static let oldPaneKey = "settingsPane"

  // The tab open last, or else the one with what that pane had
  static func last(in defaults: UserDefaults = .standard) -> SettingsTab {
    if let tab = SettingsTab(rawValue: defaults.string(forKey: lastKey) ?? "") { return tab }
    switch defaults.string(forKey: oldPaneKey) {
    case "graphics", "performance", "interface": return .display
    case "updates", "troubleshooting": return .help
    default: return .game
    }
  }

  var title: String {
    switch self {
    case .game: "Game"
    case .display: "Display"
    case .addons: "Addons"
    case .help: "Help"
    }
  }

  var symbolName: String {
    switch self {
    case .game: "gamecontroller"
    case .display: "display"
    case .addons: "puzzlepiece.extension"
    case .help: "lifepreserver"
    }
  }
}

extension GW2Stage {
  private typealias Row = LauncherSettingsRow

  static let frameLimits: [(String, String)] = [("30", "30 fps"), ("45", "45 fps"), ("60", "60 fps"), ("90", "90 fps"), ("120", "120 fps"), ("off", "Unlimited")]

  var settingsModel: LauncherSettingsModel {
    let tab = navigation.selectedSettingsTabID.flatMap(SettingsTab.init(rawValue:)) ?? .game
    let caption = !settings.loaded ? "Reading settings…"
      : !settings.installed ? "Install Guild Wars 2 to change settings"
      : settings.running && tab != .game ? "Quit the game and Steam to change dimmed rows"
      : "Changes apply the next time the game starts"
    return LauncherSettingsModel(footerCaption: caption, tabs: SettingsTab.allCases.map { tab in
      let sections = switch tab {
      case .game: gameSections
      case .display: displaySections
      case .addons: addonSections
      case .help: helpSections
      }
      return LauncherSettingsTab(id: tab.rawValue, title: tab.title, symbolName: tab.symbolName,
                                 sections: sections.filter { !$0.rows.isEmpty })
    })
  }

  // MARK: Tabs

  private var gameSections: [LauncherSettingsSection] {
    let steam = settings.values["route"] != "arenanet"
    var start: [Row] = []
    if settings.installed {
      start.append(Row(id: "route", title: "Installed through", kind: .value(text: steam ? "Steam" : "ArenaNet")))
    }
    if steam {
      start.append(toggle("steambg", "Open Steam in background"))
      if settings.values["steambg"] == "on" { start.append(toggle("quitsteam", "Quit Steam with game")) }
    }
    start.append(Row(id: "launchopts", title: "Launch options", error: failure("launchopts"), dimmed: locked,
                     kind: .custom(AnyView(DrawerLaunchOptions(settings: settings).disabled(locked)))))
    start.append(Row(id: "quitAfterLaunch", title: "Quit \(appName) after launch", dimmed: locked,
                     kind: .toggle(isOn: settings.quitAfterLaunch, enabled: !locked) { settings.quitAfterLaunch = $0 }))
    var mouse = [toggle("rawmouse", "Direct mouse input")]
    if settings.values["rawmouse"] == "on" { mouse.append(menu("mousespeed", "Camera speed", GameSettings.mouseSpeeds, "1")) }
    return [.init(id: "start", title: "Start", rows: start), .init(id: "mouse", title: "Mouse", rows: mouse)]
  }

  private var displaySections: [LauncherSettingsSection] {
    var interface = [
      menu("launcher", "Game launcher size", GameSettings.launcherSizes, "off"),
      toggle("uiscale", "Larger interface", blocked: largerBlocked) { on in
        if on { askLarger() } else { settings.set("uiscale", "off") }
      },
    ]
    if settings.values["uiscale"] == "on" {
      interface += [
        menu("uiscale_size", "Interface size", GameSettings.interfaceScales, "1.75"),
        toggle("uiscale_sans", "Cronos for small text"),
        toggle("uiscale_cinema", "Scale story dialogue"),
      ]
    }
    return [
      .init(id: "picture", title: "Picture", rows: [
        toggle("retina", "Retina resolution"),
        menu("fpscap", "Frame limit", GW2Stage.frameLimits, "off"),
        toggle("metalfx", "Sharpen Subsample mode"),
        toggle("nativefs", "Fullscreen in its own Space", enabled: !settings.running),
      ]),
      .init(id: "interface", title: "Interface", rows: interface),
      .init(id: "advanced", title: "Advanced", rows: [
        menu("ncpu", "CPUs the game sees", settings.cpuCounts, "8"),
        toggle("jobwakes", "Job wakes"),
        toggle("eventpool", "Event pool"),
        toggle("fastlocks", "Faster locks"),
      ]),
    ]
  }

  private var addonSections: [LauncherSettingsSection] {
    var files: [Row] = []
    if let folder = settings.reshadeFolder {
      files.append(action("reshade-folder", "ReShade folder", idle: "Open") { NSWorkspace.shared.open(folder) })
    }
    files.append(action("reshade-import", "Presets and shaders", idle: "Add…", busy: "Adding…", isBusy: settings.reshadeImporting,
                        enabled: !locked, settings.chooseReshadeFiles))
    return [
      .init(id: "addons", title: "Addons", rows: [
        addon("arcdps", "arcdps", settings.arcdps, enabled: settings.arcdpsCanSwitch, blocked: arcdpsBlocked) { on in
          if on { askArcdps() } else { settings.setArcdps(false) }
        },
        addon("reshade", "ReShade", settings.reshade, enabled: settings.reshadeCanSwitch, blocked: reshadeBlocked) { on in
          if on { askReshade() } else { settings.setReshade(false) }
        },
        addon("blishhud", "Blish HUD", settings.blishhud, enabled: settings.blishhudCanSwitch,
              blocked: settings.values["blishhud_state"] == "foreign" ? "Your own Blish HUD is in C:\\Blish HUD. Remove it first." : nil) { on in
          if on { askBlishhud() } else { settings.setBlishhud(false) }
        },
      ]),
      .init(id: "reshade-files", title: "ReShade files", rows: files),
    ]
  }

  private var helpSections: [LauncherSettingsSection] {
    let check = settings.updates?.available == true
    let shown = updateRows ?? (check: check, automatic: check && !Updates.isDevBuild && !flow.installer.appVersion.contains("-"))
    var updates: [Row] = []
    if shown.automatic { updates.append(toggle("updates", "Check automatically")) }
    if shown.check {
      updates.append(action("check-updates", "Check for updates", idle: "Check now") { settings.updates?.checkForUpdates() })
    }
    // (they work on the install, which Start fresh doesn't need yet)
    let idle = !working && !flow.installer.gated && !settings.running
    var old: [Row] = []
    if settings.canGoBack {
      let version = settings.values["rollback_version"] ?? ""
      old.append(action("rollback", "Go back to \(version)", idle: "Go back…", busy: "Going back…",
                        isBusy: settings.action == "rollback", enabled: idle) {
        ask("rollback", "Go back to \(version)?",
            "Moves Guild Wars 2 and its earlier addon files back to \(appName) 0.1, with no download. You can move it here again later.",
            yes: "Go back", destructive: true) { settings.run("rollback") }
      })
    }
    if settings.canStartFresh {
      let moved = settings.installed
      old.append(action("start-fresh", "Start fresh", idle: "Start fresh…", busy: "Starting fresh…",
                        isBusy: settings.action == "start-fresh", enabled: idle) {
        ask("start-fresh", "Start fresh?",
            moved ? "Moves Guild Wars 2 back to \(appName) 0.1 and removes this setup, so you can install a new copy. Your ReShade presets stay."
              : "Skips the move from \(appName) 0.1, so you can install a new copy. Your 0.1 install stays as it is.",
            yes: "Start fresh", destructive: true) { settings.run("start-fresh", [moved ? "--moved" : "--before-move"]) }
      })
    }
    return [
      .init(id: "updates", title: "Updates", rows: updates),
      .init(id: "diagnostics", title: "Diagnostics", rows: [
        toggle("hud", "Performance overlay"),
        toggle("debug", "Debug logging"),
        action("collect-logs", "Collect Logs", idle: "Collect…", busy: "Collecting…", isBusy: logs.busy,
               enabled: flow.installer.macosChecked, logs.collect),
      ]),
      .init(id: "repair", title: "Repair", rows: [
        action("reset-shaders", "Clear shader cache", idle: "Clear…", busy: "Clearing…",
               isBusy: settings.action == "reset-shaders", enabled: idle && settings.installed) {
          ask("reset-shaders", "Clear the shader cache?", "The game builds its shaders again as you play, so it may stutter at first.",
              yes: "Clear") { settings.run("reset-shaders") }
        },
        action("reinstall-engine", "Reinstall engine", idle: "Reinstall…", busy: "Reinstalling…",
               isBusy: settings.action == "reinstall-engine", enabled: idle && settings.installed) {
          ask("reinstall-engine", "Reinstall the engine?", "Installs a new copy of the game engine. Guild Wars 2 and your settings stay as they are.",
              yes: "Reinstall") { settings.run("reinstall-engine") }
        },
      ]),
      .init(id: "old", title: "\(appName) 0.1", rows: old),
    ]
  }

  // MARK: Rows

  // gw2om.sh would refuse a change now, since something else has its lock, or the app can't stay where
  // it was opened from
  private var working: Bool { !settings.loaded || flow.installer.isBusy || settings.working || place != .fine }
  private var locked: Bool { working || !settings.installed || flow.installer.gated }

  private func toggle(_ id: String, _ title: String, enabled: Bool = true, blocked: String? = nil,
                      change: (@MainActor (Bool) -> Void)? = nil) -> LauncherSettingsRow {
    let off = off(id), can = enabled && !locked && off == nil
    return Row(id: id, title: title, error: failure(id) ?? off ?? blocked, dimmed: !can,
               kind: .toggle(isOn: settings.values[id] == "on", enabled: can,
                             onChange: change ?? { settings.set(id, $0 ? "on" : "off") }))
  }

  private func menu(_ id: String, _ title: String, _ options: [(String, String)], _ fallback: String) -> LauncherSettingsRow {
    let off = off(id), can = !locked && off == nil
    return Row(id: id, title: title, error: failure(id) ?? off, dimmed: !can,
               kind: .menu(options: options.map { LauncherMenuOption(id: $0.0, label: $0.1) },
                           selectionID: settings.values[id] ?? fallback, enabled: can) { settings.set(id, $0) })
  }

  private func action(_ id: String, _ title: String, idle: String, busy: String? = nil, isBusy: Bool = false,
                      enabled: Bool = true, _ press: @escaping @MainActor () -> Void) -> LauncherSettingsRow {
    Row(id: id, title: title, error: failure(id), dimmed: !enabled && !isBusy,
        kind: .action(labels: .init(idle: idle, busy: busy), phase: isBusy ? .busy : enabled ? .idle : .disabled, onTap: press))
  }

  private func addon(_ id: String, _ title: String, _ job: GameSettings.AddonJob, enabled: Bool, blocked: String?,
                     change: @escaping @MainActor (Bool) -> Void) -> LauncherSettingsRow {
    guard let fraction = job.fraction else {
      return toggle(id, title, enabled: enabled, blocked: settings.installed ? blocked : nil, change: change)
    }
    return Row(id: id, title: title, kind: .custom(AnyView(
      DrawerProgress(fraction: fraction, progress: job.progress, removing: settings.values[id] != "on"))))
  }

  // Presets, zips and folders dropped on the open drawer, as Presets and shaders' Add… takes them.
  // Their tab shows, where the report and an error are
  func dropReshade(_ urls: [URL]) -> Bool {
    guard navigation.activeDrawer == .settings, modal == nil, !locked, urls.contains(where: \.isFileURL) else { return false }
    navigation.selectedSettingsTabID = SettingsTab.addons.rawValue
    settings.importReshade(urls)
    return true
  }

  // MARK: Why not

  private func failure(_ id: String) -> String? { settings.failed == id ? settings.error : nil }

  // gw2om.sh's <key>_state=off:<reason> in a few words. (A reason that a change still being saved
  // takes away is no reason any more)
  private func off(_ key: String) -> String? {
    guard settings.installed, let state = settings.values["\(key)_state"], state.hasPrefix("off:") else { return nil }
    let reason = state.dropFirst(4), on = { settings.values[$0] == "on" }
    if reason.hasPrefix("Needs Direct mouse input") { return on("rawmouse") ? nil : "Turn on Direct mouse input first." }
    if reason.hasPrefix("Needs Retina") { return on("retina") ? nil : "Turn on Retina resolution first." }
    if reason.hasPrefix("Blish HUD") { return on("blishhud") ? "Turn off Blish HUD first." : nil }
    if reason.contains("dev-switches.conf") { return "Set in dev-switches.conf. Take its line out first." }
    return "Not in this build."
  }

  private var largerBlocked: String? {
    switch settings.values["uiscale_addon"] {
    case "foreign": "Another version.dll is in the game folder. Remove it first."
    case "missing": "Its file is gone. Turn this off and on again."
    default: nil
    }
  }

  // (exclusive: gw2om.sh's ADDONS_LAYOUT with one of the two at a time)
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

  private func ask(_ id: String, _ title: String, _ message: String, yes: String, destructive: Bool = false,
                   _ action: @escaping @MainActor () -> Void) {
    flow.question = .init(id: id, title: title, message: message, yes: yes, destructive: destructive, action: action)
  }

  private func askLarger() {
    ask("uiscale", "Turn on Larger interface?",
        "It changes the game's memory while you play, which ArenaNet doesn't support. Use it at your own risk. "
          + "If a game update breaks it, turn it off here.",
        yes: "Turn on") { settings.set("uiscale", "on") }
  }

  private func askArcdps() {
    ask("arcdps", "Turn on arcdps?",
        "arcdps is a third-party addon by deltaconnected that reads the game's memory. ArenaNet and I don't support it. Use it at your own risk.\n\n"
          + "It downloads from deltaconnected.com and updates itself from there.",
        yes: "Download") { settings.setArcdps(true) }
  }

  private func askReshade() {
    ask("reshade", "Turn on ReShade?",
        "ReShade\(version("reshade_version")) is a third-party tool by crosire. ArenaNet and I don't support it. Use it at your own risk.\n\n"
          + "It downloads from reshade.me, with two effect packs from GitHub. Effects that need depth stay off in online games.",
        yes: "Download") { settings.setReshade(true) }
  }

  private func askBlishhud() {
    ask("blishhud", "Turn on Blish HUD?",
        "Blish HUD\(version("blishhud_version")) is a third-party overlay. ArenaNet and I don't support it. Use it at your own risk.\n\n"
          + "It downloads from GitHub, with Wine Mono from winehq.org. Set the game to Windowed Fullscreen."
          + (settings.values["nativefs"] == "on" ? "\n\nThis turns off Fullscreen in its own Space, where the overlay can't show." : ""),
        yes: "Download") { settings.setBlishhud(true) }
  }

  private func version(_ key: String) -> String {
    settings.values[key].flatMap { $0.isEmpty ? nil : " " + $0 } ?? ""
  }
}

// An addon's download, or its removal, in place of its switch
private struct DrawerProgress: View {
  let fraction: Double
  let progress: Installer.Progress?
  let removing: Bool
  @Environment(\.launcherPalette) private var palette

  var body: some View {
    VStack(alignment: .trailing, spacing: 6) {
      Text(text).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(palette.textMuted)
      if !removing {
        Capsule().fill(Color.white.opacity(0.14))
          .overlay(alignment: .leading) { Capsule().fill(palette.accent).frame(width: 150 * fraction) }
          .frame(width: 150, height: 4)
          .accessibilityHidden(true)
      }
    }
  }

  private var text: String {
    if removing { return "Removing…" }
    guard let progress else { return "Downloading…" }
    return progress.total > 0 ? "\(Installer.megabytes(progress.done)) of \(Installer.megabytes(progress.total)) MB" : "Downloading…"
  }
}

// Saved on Return, when the field loses the focus and when the drawer closes over it
private struct DrawerLaunchOptions: View {
  let settings: GameSettings
  @State private var text = ""
  @FocusState private var focused: Bool
  @Environment(\.launcherPalette) private var palette
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isEnabled) private var isEnabled

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
    TextField("Launch options", text: $text, prompt: Text("None").foregroundStyle(palette.textMuted))
      .textFieldStyle(.plain)
      .font(.system(size: 14, weight: .medium))
      .foregroundStyle(palette.textPrimary)
      .padding(.horizontal, 12)
      .frame(width: 190, height: 32)
      .background(shape.fill(Color.black.opacity(0.32)))
      .overlay(shape.strokeBorder(focused ? palette.accent : Color.white.opacity(contrast == .increased ? 0.4 : 0.14), lineWidth: focused ? 2 : 1))
      .opacity(isEnabled ? 1 : 0.45)
      .focused($focused)
      .onAppear { text = stored }
      .onChange(of: stored) { _, new in if !focused { text = new } }
      .onSubmit(save)
      .onChange(of: focused) { _, now in if !now { save() } }
      .onDisappear(perform: save)
  }

  private var stored: String { settings.values["launchopts"] ?? "" }

  private func save() {
    if text != stored { settings.set("launchopts", text) }
  }
}
