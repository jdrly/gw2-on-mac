// The app's window: the launcher kit's shell around GW2Stage, and what the stage shows of its own
// under the kit's parts: ArenaNet's download or its installer dropped, the game folders on this Mac, and a
// failure's log.

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct LauncherHostGW2: View {
  let stage: GW2Stage
  let offer: Updates.Offer
  let legal: LauncherLegalModel
  let window: WindowActivity?
  // (what the snapshot says depends on the open drawer and its tab)
  @ObservedObject private var navigation: LauncherNavigationState
  init(stage: GW2Stage, offer: Updates.Offer, legal: LauncherLegalModel, window: WindowActivity? = nil) {
    self.window = window
    self.stage = stage
    self.offer = offer
    self.legal = legal
    _navigation = ObservedObject(wrappedValue: stage.navigation)
  }

  var body: some View {
    let version = stage.flow.installer.appVersion
    let snapshot = stage.snapshot(legal: legal, releases: .gw2(installed: version, offered: offer.version))
    let installer = stage.flow.installer
    // Keep Cancel, Pause and Skip reachable throughout a task, even if an automatic
    // update offer arrives. Sparkle retains the offer until the stage is idle.
    KiteShell(snapshot: snapshot, navigation: navigation,
              update: installer.isBusy || installer.launching ? nil : offer.presentation)
      .environment(\.stageLinks, stage.links)
      .environment(\.windowVisible, window?.visible ?? true)
      .follows(stage.flow, settings: stage.settings)
      .onAppear {
        if navigation.selectedSettingsTabID == nil { navigation.selectedSettingsTabID = SettingsTab.last().rawValue }
      }
      .onChange(of: navigation.selectedSettingsTabID) { _, tab in
        UserDefaults.standard.set(tab, forKey: SettingsTab.lastKey)
      }
      .onChange(of: navigation.activeDrawer) { _, drawer in
        guard drawer == .settings else { return }
        stage.settings.error = nil
        stage.settings.reload()
      }
      .onChange(of: installer.isBusy) { _, busy in
        if busy { navigation.closeDrawer() }
        stage.settings.reload()
      }
      .onChange(of: installer.launching) { _, launching in if launching { navigation.closeDrawer() } }
      .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
        stage.settings.reload()
      }
      .task(id: stage.settings.finished) {
        guard stage.settings.finished != nil else { return }
        try? await Task.sleep(for: .seconds(5))
        if !Task.isCancelled { stage.settings.finished = nil }
      }
      .dropDestination(for: URL.self) { urls, _ in return stage.dropReshade(urls) }
  }
}

extension EnvironmentValues {
  @Entry var stageCompact = false
  @Entry var stageLinks: [StageAction] = []
}

// One of a row of choices in a low window
struct StageTile: View {
  let title: String
  let symbolName: String
  let symbolColor: Color?
  let selected: Bool
  let action: @MainActor () -> Void
  @Environment(\.launcherPalette) private var palette

  init(_ title: String, _ symbolName: String, symbolColor: Color? = nil, selected: Bool, action: @escaping @MainActor () -> Void) {
    self.title = title
    self.symbolName = symbolName
    self.symbolColor = symbolColor
    self.selected = selected
    self.action = action
  }

  var body: some View {
    KiteButton(action: action) {
      HStack(spacing: 6) {
        Image(systemName: symbolName).foregroundStyle(symbolColor ?? (selected ? palette.accent : palette.textMuted)).accessibilityHidden(true)
        Text(title).foregroundStyle(selected ? palette.textPrimary : palette.textMuted).lineLimit(1).minimumScaleFactor(0.85)
      }
      .font(.inter(13, .semibold))
      .padding(.horizontal, 8)
      .frame(maxWidth: .infinity, minHeight: 28)
      .modifier(StageBox(targeted: selected))
      .contentShape(.rect)
      .kiteFocusMark(radius: 12)
    }
    .buttonStyle(KitePress(scales: false))
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

struct StageExtras: View {
  let installer: Installer
  let logs: LogCollector
  let route: Installer.Route?
  // after a failure
  let showLog: (() -> Void)?
  @Environment(\.stageCompact) private var compact

  var body: some View {
    VStack(alignment: .leading, spacing: compact ? 6 : 12) {
      // (above the log: after a failed download, what to do instead fits the default window)
      if route == .arenanet { StageArenaNet(installer: installer) }
      if compact, route == .existing { StageGameFolders(installer: installer) }
      if let showLog {
        HStack(spacing: 18) {
          StageLink("Show log", "doc.plaintext", action: showLog)
          StageLink(logs.busy ? "Collecting logs…" : "Collect logs…", "doc.zipper", action: logs.collect)
            .disabled(logs.busy)
        }
      }
      if !compact, route == .existing { StageGameFolders(installer: installer) }
    }
  }
}

struct StageLinks: View {
  let links: [StageAction]

  var body: some View {
    ForEach(links, id: \.title) { StageLink($0.title, $0.symbolName, action: $0.action) }
  }
}

private struct StageLink: View {
  let title: String
  let symbolName: String
  let action: @MainActor () -> Void
  @Environment(\.isEnabled) private var isEnabled

  init(_ title: String, _ symbolName: String, action: @escaping @MainActor () -> Void) {
    self.title = title
    self.symbolName = symbolName
    self.action = action
  }

  var body: some View {
    KiteButton(action: action) {
      Label(title, systemImage: symbolName)
        .font(.inter(13, .semibold))
        .opacity(isEnabled ? 1 : 0.45)
    }
    .buttonStyle(KiteLinkStyle())
  }
}

// The kit's box for a control, lit while a file is over it
private struct StageBox: ViewModifier {
  let targeted: Bool
  @Environment(\.launcherPalette) private var palette
  @Environment(\.colorSchemeContrast) private var contrast

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: 12, style: .circular)
    content
      .background(shape.fill(targeted ? palette.accent.opacity(0.14) : palette.controlFill(increasedContrast: contrast == .increased)))
      .overlay(shape.strokeBorder(targeted ? palette.accent : palette.controlBorder(increasedContrast: contrast == .increased)))
      .clipShape(shape)
  }
}

// Download from ArenaNet, or the installer the player already has
private struct StageArenaNet: View {
  static let officialDownload = URL(string: "https://account.arena.net/welcome")!

  let installer: Installer
  @State private var targeted = false
  @Environment(\.openURL) private var openURL
  @Environment(\.launcherPalette) private var palette
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.stageCompact) private var compact

  var body: some View {
    Group {
      if compact {
        tiles
        if !installer.downloadSetup, case .bad(let reason) = installer.setupCheck {
          Text(reason).foregroundStyle(palette.danger)
        }
      } else { rows.modifier(StageBox(targeted: targeted)) }
    }
    .dropDestination(for: URL.self) { urls, _ in
      guard let url = urls.first(where: \.isFileURL) else { return false }
      installer.choose(setup: url)
      return true
    } isTargeted: { targeted = $0 }
  }

  // A refused file has its reason below the choices.
  private var tiles: some View {
    let download = installer.downloadSetup
    let (symbol, color): (String, Color?) = switch installer.setupCheck {
    case .ok: ("checkmark.circle", palette.good)
    case .bad: ("exclamationmark.triangle", palette.danger)
    case .checking: ("hourglass", nil)
    case nil: ("square.and.arrow.down", nil)
    }
    return HStack(spacing: 6) {
      StageTile("Download", download ? "largecircle.fill.circle" : "circle", selected: download) { installer.downloadSetup = true }
      StageTile("Gw2Setup-64.exe", symbol, symbolColor: color, selected: !download || targeted, action: useSetupFile)
        .help("Drop the installer from ArenaNet's site here, or click to choose it")
      officialLink(28)
    }
  }

  private var rows: some View {
    let download = installer.downloadSetup
    return VStack(spacing: 0) {
      row(selected: download, action: { installer.downloadSetup = true }) {
        line(download ? "largecircle.fill.circle" : "circle", download ? palette.accent : palette.textMuted, "Download from ArenaNet")
      }
      .background(download ? palette.accent.opacity(0.14) : .clear)
      Rectangle().fill(palette.hairline(increasedContrast: contrast == .increased)).frame(height: 1)
      HStack(spacing: 0) {
        row(selected: !download, action: useSetupFile) {
          switch installer.setupCheck {
          case .ok(let what): line("checkmark.circle", palette.good, what)
          case .bad(let why): line("exclamationmark.triangle", palette.danger, why)
          case .checking:
            LauncherSpinnerView(size: 14, color: palette.accent)
            text("Checking Gw2Setup-64.exe…")
          case nil: line("square.and.arrow.down", palette.textMuted, "Or drop Gw2Setup-64.exe here")
          }
        }
        .accessibilityHint("Chooses the installer from ArenaNet's site")
        officialLink(40)
      }
      .background(download ? .clear : palette.accent.opacity(0.14))
    }
  }

  private func officialLink(_ side: CGFloat) -> some View {
    KiteButton { openURL(StageArenaNet.officialDownload) } label: {
      Image(systemName: "arrow.up.right").font(.inter(13, .semibold))
        .frame(width: side, height: side)
        .contentShape(.rect)
    }
    .buttonStyle(KiteLinkStyle())
    .help("Official download")
    .accessibilityLabel("Official download")
    .accessibilityRemoveTraits(.isButton).accessibilityAddTraits(.isLink)
  }

  // A file checked before is chosen again, else the panel asks for one
  private func useSetupFile() {
    if installer.downloadSetup, case .ok = installer.setupCheck { installer.downloadSetup = false } else { installer.chooseSetupFile() }
  }

  private func row(selected: Bool, action: @escaping () -> Void, @ViewBuilder _ label: @escaping () -> some View) -> some View {
    KiteButton(action: action) {
      HStack(spacing: 10, content: label)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        .contentShape(.rect)
        .kiteFocusMark(radius: 9, x: -3, y: -3)
    }
    .buttonStyle(KitePress(scales: false))
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  @ViewBuilder private func line(_ symbol: String, _ color: Color, _ what: String) -> some View {
    Image(systemName: symbol).font(.inter(14, .medium)).foregroundStyle(color).accessibilityHidden(true)
    text(what)
  }

  private func text(_ what: String) -> some View {
    Text(what).font(.inter(13.5)).foregroundStyle(palette.textPrimary)
      .multilineTextAlignment(.leading)
      .fixedSize(horizontal: false, vertical: true)
  }
}

private struct StageGameFolders: View {
  @Bindable var installer: Installer
  @State private var targeted = false
  @Environment(\.launcherPalette) private var palette
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.stageCompact) private var compact

  var body: some View {
    let hasSettings = installer.chosenGame?.hasSettings ?? false
    VStack(alignment: .leading, spacing: compact ? 6 : 10) {
      // (above the list, which can be longer than the stage)
      HStack(spacing: 18) {
        StageLink("Choose folder…", "folder", action: installer.chooseGameFolder)
        Toggle("Bring game settings", isOn: Binding(get: { installer.bringSettings && hasSettings },
                                                    set: { installer.bringSettings = $0 }))
          .toggleStyle(KiteCheckbox()).disabled(!hasSettings)
      }
      if let problem = installer.folderProblem {
        Text(problem).font(.inter(12.5)).foregroundStyle(palette.danger).fixedSize(horizontal: false, vertical: true)
      }
      VStack(spacing: 0) {
        if installer.gameFolders.isEmpty {
          HStack(spacing: 10) {
            if installer.scanning { LauncherSpinnerView(size: 14, color: palette.accent) }
            Text(installer.scanning ? "Looking for Guild Wars 2 on this Mac…" : "No installs found. Choose or drop a folder.")
              .font(.inter(13.5)).foregroundStyle(palette.textMuted)
          }
          .padding(.horizontal, 14)
          .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        }
        ForEach(Array(installer.gameFolders.enumerated()), id: \.element.id) { index, game in
          if index > 0 { Rectangle().fill(palette.hairline(increasedContrast: contrast == .increased)).frame(height: 1) }
          row(game)
        }
      }
      .modifier(StageBox(targeted: targeted))
      if let game = installer.chosenGame {
        Text("\(game.sameDisk ? "Same disk, fast clone." : "Different disk, full copy.") Up to \(Installer.gigabytes(game.bytes)).")
          .font(.inter(12.5)).foregroundStyle(palette.textMuted)
      }
    }
    .dropDestination(for: URL.self) { urls, _ in
      guard let url = urls.first(where: \.isFileURL) else { return false }
      installer.choose(gameFolder: url)
      return true
    } isTargeted: { targeted = $0 }
    .task { if !installer.scanned { installer.scanGames() } }
  }

  private func row(_ game: Installer.GameFolder) -> some View {
    let selected = installer.chosenGame?.path == game.path
    return KiteButton { installer.chosenGame = game; installer.folderProblem = nil } label: {
      HStack(spacing: 10) {
        Image(systemName: selected ? "largecircle.fill.circle" : "circle")
          .font(.inter(13, .medium))
          .foregroundStyle(selected ? palette.accent : palette.textMuted)
        VStack(alignment: .leading, spacing: 2) {
          Text(game.source).font(.inter(13, .semibold)).foregroundStyle(palette.textPrimary)
          Text(Self.shownPath(game.path)).font(.inter(11.5)).foregroundStyle(palette.textMuted).truncationMode(.middle)
        }
        .lineLimit(1)
        Spacer(minLength: 4)
        Text(Installer.gigabytes(game.bytes)).font(.inter(12.5)).foregroundStyle(palette.textMuted).monospacedDigit()
      }
      .padding(.horizontal, 14)
      .frame(minHeight: 44)
      .background(selected ? palette.accent.opacity(0.14) : .clear)
      .contentShape(.rect)
      .kiteFocusMark(radius: 9, x: -3, y: -3)
    }
    .buttonStyle(KitePress(scales: false))
    .help(game.path)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(game.source), \(game.route == .steam ? "Steam" : "ArenaNet"), \(Installer.gigabytes(game.bytes))")
    .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
  }

  // In a bottle, the game's Windows path ("C:\Program Files\Guild Wars 2"; the source names the
  // bottle); elsewhere the folder, with ~ for the home folder
  private static func shownPath(_ path: String) -> String {
    if let r = path.range(of: "/drive_c/") {
      return "C:\\" + path[r.upperBound...].replacingOccurrences(of: "/", with: "\\")
    }
    let home = NSHomeDirectory()
    return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
  }
}

extension Installer {
  // Choose folder…, and a click on the drop zone
  func chooseGameFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = true
    panel.allowedContentTypes = [.folder, .application]
    panel.allowsMultipleSelection = false
    panel.message = "Choose your Guild Wars 2 folder (containing Gw2-64.exe), or an app wrapper"
    panel.prompt = "Use"
    if panel.runModal() == .OK, let url = panel.url { choose(gameFolder: url) }
  }

  func chooseSetupFile() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [UTType(filenameExtension: "exe") ?? .data]
    panel.message = "Choose Gw2Setup-64.exe downloaded from ArenaNet's site"
    if panel.runModal() == .OK, let url = panel.url { choose(setup: url) }
  }
}
