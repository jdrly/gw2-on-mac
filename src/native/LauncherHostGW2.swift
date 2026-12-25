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
  // (what the snapshot says depends on the open drawer and its tab)
  @ObservedObject private var navigation: LauncherNavigationState

  init(stage: GW2Stage, offer: Updates.Offer, legal: LauncherLegalModel) {
    self.stage = stage
    self.offer = offer
    self.legal = legal
    _navigation = ObservedObject(wrappedValue: stage.navigation)
  }

  var body: some View {
    let version = stage.flow.installer.appVersion
    LauncherShellView(profile: .gw2,
                      snapshot: stage.snapshot(legal: legal, releases: .gw2(installed: version, offered: offer.version)),
                      navigation: navigation)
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
      .onChange(of: stage.flow.installer.isBusy) { _, _ in stage.settings.reload() }
      .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
        stage.settings.reload()
      }
      .task(id: stage.settings.finished) {
        guard stage.settings.finished != nil else { return }
        try? await Task.sleep(for: .seconds(5))
        if !Task.isCancelled { stage.settings.finished = nil }
      }
      .dropDestination(for: URL.self) { urls, _ in stage.dropReshade(urls) }
  }
}

struct StageExtras: View {
  let installer: Installer
  let logs: LogCollector
  let route: Installer.Route?
  // after a failure
  let showLog: (() -> Void)?

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      // (above the log: after a failed download, what to do instead fits the default window)
      if route == .arenanet { StageArenaNet(installer: installer) }
      if let showLog {
        HStack(spacing: 18) {
          StageLink("Show log", "doc.plaintext", action: showLog)
          StageLink(logs.busy ? "Collecting logs…" : "Collect logs…", "doc.zipper", action: logs.collect)
            .disabled(logs.busy)
        }
      }
      if route == .existing { StageGameFolders(installer: installer) }
    }
  }
}

private struct StageLink: View {
  let title: String
  let symbolName: String
  let action: () -> Void
  @Environment(\.launcherPalette) private var palette
  @Environment(\.isEnabled) private var isEnabled

  init(_ title: String, _ symbolName: String, action: @escaping () -> Void) {
    self.title = title
    self.symbolName = symbolName
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      Label(title, systemImage: symbolName)
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(palette.textPrimary)
        .opacity(isEnabled ? 1 : 0.45)
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
  }
}

// The kit's box for a control, lit while a file is over it
private struct StageBox: ViewModifier {
  let targeted: Bool
  @Environment(\.launcherPalette) private var palette
  @Environment(\.colorSchemeContrast) private var contrast

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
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
  @Environment(\.launcherPalette) private var palette
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    let download = installer.downloadSetup
    VStack(spacing: 0) {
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
        Link(destination: StageArenaNet.officialDownload) {
          Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(palette.textPrimary)
            .frame(width: 40, height: 40)
            .contentShape(.rect)
        }
        .pointerStyle(.link)
        .help("Official download")
        .accessibilityLabel("Official download")
      }
      .background(download ? .clear : palette.accent.opacity(0.14))
    }
    .modifier(StageBox(targeted: targeted))
    .dropDestination(for: URL.self) { urls, _ in
      guard let url = urls.first(where: \.isFileURL) else { return false }
      installer.choose(setup: url)
      return true
    } isTargeted: { targeted = $0 }
  }

  // A file checked before is chosen again, else the panel asks for one
  private func useSetupFile() {
    if installer.downloadSetup, case .ok = installer.setupCheck { installer.downloadSetup = false } else { installer.chooseSetupFile() }
  }

  private func row(selected: Bool, action: @escaping () -> Void, @ViewBuilder _ label: () -> some View) -> some View {
    Button(action: action) {
      HStack(spacing: 10, content: label)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  @ViewBuilder private func line(_ symbol: String, _ color: Color, _ what: String) -> some View {
    Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(color).accessibilityHidden(true)
    text(what)
  }

  private func text(_ what: String) -> some View {
    Text(what).font(.system(size: 13.5)).foregroundStyle(palette.textPrimary).lineLimit(2)
  }
}

private struct StageGameFolders: View {
  @Bindable var installer: Installer
  @State private var targeted = false
  @Environment(\.launcherPalette) private var palette
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    let hasSettings = installer.chosenGame?.hasSettings ?? false
    VStack(alignment: .leading, spacing: 10) {
      // (above the list, which can be longer than the stage)
      HStack(spacing: 18) {
        StageLink("Choose folder…", "folder", action: installer.chooseGameFolder)
        StageLink("Bring game settings", installer.bringSettings && hasSettings ? "checkmark.square.fill" : "square") {
          installer.bringSettings.toggle()
        }
        .disabled(!hasSettings)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(installer.bringSettings && hasSettings ? "On" : "Off")
      }
      VStack(spacing: 0) {
        if installer.gameFolders.isEmpty {
          HStack(spacing: 10) {
            if installer.scanning { LauncherSpinnerView(size: 14, color: palette.accent) }
            Text(installer.scanning ? "Looking for Guild Wars 2 on this Mac…" : "No installs found. Choose or drop a folder.")
              .font(.system(size: 13.5)).foregroundStyle(palette.textMuted)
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
      if let problem = installer.folderProblem {
        Text(problem).font(.system(size: 12.5)).foregroundStyle(palette.danger).fixedSize(horizontal: false, vertical: true)
      }
      if let game = installer.chosenGame {
        Text("\(game.sameDisk ? "Same disk, fast clone." : "Different disk, full copy.") Up to \(Installer.gigabytes(game.bytes)).")
          .font(.system(size: 12.5)).foregroundStyle(palette.textMuted)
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
    return Button { installer.chosenGame = game; installer.folderProblem = nil } label: {
      HStack(spacing: 10) {
        Image(systemName: selected ? "largecircle.fill.circle" : "circle")
          .font(.system(size: 13, weight: .medium))
          .foregroundStyle(selected ? palette.accent : palette.textMuted)
        VStack(alignment: .leading, spacing: 2) {
          Text(game.source).font(.system(size: 13, weight: .semibold)).foregroundStyle(palette.textPrimary)
          Text(Self.shownPath(game.path)).font(.system(size: 11.5)).foregroundStyle(palette.textMuted).truncationMode(.middle)
        }
        .lineLimit(1)
        Spacer(minLength: 4)
        Text(Installer.gigabytes(game.bytes)).font(.system(size: 12.5)).foregroundStyle(palette.textMuted).monospacedDigit()
      }
      .padding(.horizontal, 14)
      .frame(minHeight: 44)
      .background(selected ? palette.accent.opacity(0.14) : .clear)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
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
