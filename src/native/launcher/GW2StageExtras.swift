import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum StageCompactKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  var stageCompact: Bool {
    get { self[StageCompactKey.self] }
    set { self[StageCompactKey.self] = newValue }
  }
}

// What the stage shows under its text: the choices of an install source, and the ways to a log
struct GW2StageExtras: View {
  @ObservedObject var model: GW2LauncherModel
  let route: GW2Route?
  let showLog: Bool
  let collectLogs: Bool
  @Environment(\.stageCompact) private var compact

  var body: some View {
    VStack(alignment: .leading, spacing: compact ? 6 : 12) {
      if route == .arenanet { ArenaNetSource(model: model) }
      if compact, route == .existing { GameFolders(model: model) }
      if showLog || collectLogs {
        HStack(spacing: 18) {
          if showLog { GW2TextButton(title: "Show log", icon: "doc.plaintext", action: model.showLog) }
          if collectLogs {
            GW2TextButton(title: model.collectingLogs ? "Collecting logs…" : "Collect logs…", icon: "doc.zipper", action: model.collectLogs)
              .disabled(!model.canCollectLogs)
          }
        }
      }
      // A long list goes below the links, so they stay in sight
      if !compact, route == .existing { GameFolders(model: model) }
    }
  }
}

struct GW2Tile: View {
  let title: String
  let symbolName: String
  let symbolColor: Color?
  let selected: Bool
  let action: @MainActor () -> Void
  @FocusState private var focused: Bool
  private let palette = LauncherPalette.gw2

  init(_ title: String, _ symbolName: String, symbolColor: Color? = nil, selected: Bool, action: @escaping @MainActor () -> Void) {
    self.title = title
    self.symbolName = symbolName
    self.symbolColor = symbolColor
    self.selected = selected
    self.action = action
  }

  var body: some View {
    GW2FocusableButton(action: action) {
      HStack(spacing: 6) {
        Image(systemName: symbolName)
          .foregroundStyle(symbolColor ?? (selected ? palette.accent : palette.textMuted)).accessibilityHidden(true)
        Text(title).foregroundStyle(selected ? palette.textPrimary : palette.textMuted).lineLimit(1).minimumScaleFactor(0.85)
      }
      .font(.inter(13, .semibold)).padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 32)
      .modifier(StageBox(lit: selected))
      .gw2FocusRing(focused, in: StageBox.shape, inset: 2)
      .contentShape(StageBox.shape)
    }
    .buttonStyle(.plain).focused($focused)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

// lit: the chosen one, or a file is over it
private struct StageBox: ViewModifier {
  static let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
  let lit: Bool
  @Environment(\.colorSchemeContrast) private var contrast
  private let palette = LauncherPalette.gw2

  func body(content: Content) -> some View {
    content
      .background(Self.shape.fill(lit ? palette.accent.opacity(0.14) : palette.controlFill(increasedContrast: contrast == .increased)))
      .overlay(Self.shape.strokeBorder(lit ? palette.accent : palette.controlBorder(increasedContrast: contrast == .increased)))
      .clipShape(Self.shape)
  }
}

private struct StageRow<Label: View>: View {
  let selected: Bool
  let action: @MainActor () -> Void
  @ViewBuilder let label: () -> Label
  @FocusState private var focused: Bool

  var body: some View {
    GW2FocusableButton(action: action) {
      HStack(spacing: 10, content: label)
        .padding(.horizontal, 14).padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        .background(selected ? LauncherPalette.gw2.accent.opacity(0.14) : .clear)
        .gw2FocusRing(focused, in: RoundedRectangle(cornerRadius: 9, style: .continuous), inset: 3)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain).focused($focused)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

// ArenaNet's own download, or the installer the player already has
private struct ArenaNetSource: View {
  static let officialDownload = URL(string: "https://account.arena.net/welcome")!

  @ObservedObject var model: GW2LauncherModel
  @State private var targeted = false
  @FocusState private var linkFocused: Bool
  @Environment(\.openURL) private var openURL
  @Environment(\.stageCompact) private var compact
  @Environment(\.colorSchemeContrast) private var contrast
  private let palette = LauncherPalette.gw2

  var body: some View {
    Group {
      if compact {
        tiles
        if !model.downloadSetup, case .bad(let reason) = model.setupCheck {
          Text(reason).font(.inter(12.5)).foregroundStyle(palette.danger).fixedSize(horizontal: false, vertical: true)
        }
      } else {
        rows.modifier(StageBox(lit: targeted))
      }
    }
    .dropDestination(for: URL.self) { urls, _ in
      guard let url = urls.first(where: \.isFileURL) else { return false }
      model.choose(setup: url)
      return true
    } isTargeted: { targeted = $0 }
  }

  private var tiles: some View {
    let download = model.downloadSetup
    let (symbol, color): (String, Color?) = switch model.setupCheck {
    case .ok: ("checkmark.circle", palette.good)
    case .bad: ("exclamationmark.triangle", palette.danger)
    case .checking: ("hourglass", nil)
    case nil: ("square.and.arrow.down", nil)
    }
    return HStack(spacing: 6) {
      GW2Tile("Download", download ? "largecircle.fill.circle" : "circle", selected: download) { model.downloadSetup = true }
      GW2Tile("Gw2Setup-64.exe", symbol, symbolColor: color, selected: !download || targeted, action: useSetupFile)
        .help("Drop the installer from ArenaNet's site here, or click to choose it")
      official(28)
    }
  }

  private var rows: some View {
    let download = model.downloadSetup
    return VStack(spacing: 0) {
      StageRow(selected: download, action: { model.downloadSetup = true }) {
        line(download ? "largecircle.fill.circle" : "circle", download ? palette.accent : palette.textMuted, "Download from ArenaNet")
      }
      Rectangle().fill(palette.hairline(increasedContrast: contrast == .increased)).frame(height: 1)
      HStack(spacing: 0) {
        StageRow(selected: !download, action: useSetupFile) {
          switch model.setupCheck {
          case .ok(let what): line("checkmark.circle", palette.good, what)
          case .bad(let why): line("exclamationmark.triangle", palette.danger, why)
          case .checking:
            GW2Spinner(size: 14)
            text("Checking Gw2Setup-64.exe…")
          case nil: line("square.and.arrow.down", palette.textMuted, "Or drop Gw2Setup-64.exe here")
          }
        }
        .accessibilityHint("Chooses the installer from ArenaNet's site")
        official(40)
      }
    }
  }

  private func official(_ side: CGFloat) -> some View {
    GW2FocusableButton { openURL(Self.officialDownload) } label: {
      Image(systemName: "arrow.up.right").font(.inter(13, .semibold)).frame(width: side - 8, height: side - 8)
    }
    .buttonStyle(GW2LinkStyle(focused: linkFocused)).focused($linkFocused).padding(4)
    .help("Official download").accessibilityLabel("Official download")
    .accessibilityRemoveTraits(.isButton).accessibilityAddTraits(.isLink)
  }

  // A file that was fine before is chosen again, else the panel asks for one
  private func useSetupFile() {
    if model.downloadSetup, case .ok = model.setupCheck { model.downloadSetup = false } else { model.chooseSetupFile() }
  }

  @ViewBuilder private func line(_ symbol: String, _ color: Color, _ what: String) -> some View {
    Image(systemName: symbol).font(.inter(14, .medium)).foregroundStyle(color).accessibilityHidden(true)
    text(what)
  }

  private func text(_ what: String) -> some View {
    Text(what).font(.inter(13.5)).foregroundStyle(palette.textPrimary)
      .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
  }
}

private struct GameFolders: View {
  @ObservedObject var model: GW2LauncherModel
  @State private var targeted = false
  @Environment(\.stageCompact) private var compact
  @Environment(\.colorSchemeContrast) private var contrast
  private let palette = LauncherPalette.gw2

  var body: some View {
    let hasSettings = model.chosenGame?.hasSettings ?? false
    VStack(alignment: .leading, spacing: compact ? 6 : 10) {
      HStack(spacing: 18) {
        GW2TextButton(title: "Choose folder…", icon: "folder", action: model.chooseGameFolder)
        Toggle("Bring game settings", isOn: Binding(get: { model.bringSettings && hasSettings }, set: { model.bringSettings = $0 }))
          .toggleStyle(GW2CheckboxStyle()).disabled(!hasSettings)
      }
      if let problem = model.folderProblem {
        Text(problem).font(.inter(12.5)).foregroundStyle(palette.danger).fixedSize(horizontal: false, vertical: true)
      }
      VStack(spacing: 0) {
        if model.gameFolders.isEmpty {
          HStack(spacing: 10) {
            if model.scanning { GW2Spinner(size: 14) }
            Text(model.scanning ? "Looking for Guild Wars 2 on this Mac…" : "No installs found. Choose or drop a folder.")
              .font(.inter(13.5)).foregroundStyle(palette.textMuted)
          }
          .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        }
        ForEach(Array(model.gameFolders.enumerated()), id: \.element.id) { index, game in
          if index > 0 { Rectangle().fill(palette.hairline(increasedContrast: contrast == .increased)).frame(height: 1) }
          row(game)
        }
      }
      .modifier(StageBox(lit: targeted))
      if let game = model.chosenGame {
        Text("\(game.sameDisk ? "Same disk, fast clone." : "Different disk, full copy.") Up to \(GW2Progress.gigabytes(game.bytes)).")
          .font(.inter(12.5)).foregroundStyle(palette.textMuted)
      }
    }
    .dropDestination(for: URL.self) { urls, _ in
      guard let url = urls.first(where: \.isFileURL) else { return false }
      model.choose(gameFolder: url)
      return true
    } isTargeted: { targeted = $0 }
  }

  private func row(_ game: GW2GameFolder) -> some View {
    let selected = model.chosenGame?.path == game.path
    return StageRow(selected: selected, action: { model.choose(game) }) {
      Image(systemName: selected ? "largecircle.fill.circle" : "circle").font(.inter(13, .medium))
        .foregroundStyle(selected ? palette.accent : palette.textMuted)
      VStack(alignment: .leading, spacing: 2) {
        Text(game.source).font(.inter(13, .semibold)).foregroundStyle(palette.textPrimary)
        Text(game.shownPath).font(.inter(11.5)).foregroundStyle(palette.textMuted).truncationMode(.middle)
      }
      .lineLimit(1)
      Spacer(minLength: 4)
      Text(GW2Progress.gigabytes(game.bytes)).font(.inter(12.5)).foregroundStyle(palette.textMuted).monospacedDigit()
    }
    .help(game.path)
    .accessibilityLabel("\(game.source), \(game.route.title), \(GW2Progress.gigabytes(game.bytes))")
  }
}

private extension GW2LauncherModel {
  func chooseGameFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.allowedContentTypes = [.folder, .application]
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
