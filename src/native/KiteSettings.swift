import AppKit
import SwiftUI

enum DockArtwork: String, CaseIterable {
  case dragon, charr, aurene, tree

  var title: String {
    switch self {
    case .dragon: "Guild Wars 2"
    case .charr: "Charr"
    case .aurene: "Aurene"
    case .tree: "Pale Tree"
    }
  }

  @MainActor func apply() {
    if let image = dockImage() { NSApp.applicationIconImage = image }
  }

  // Only the Dock gets the icon grid: an 824 px face on 1024. The picker uses the full artwork, whose
  // rim follows Kite's own corners. Here the art fills the face without that rim, and the same rim
  // (a lit top edge, a hairline, a dark lower edge) follows the Dock's corners instead.
  @MainActor func dockImage() -> NSImage? {
    guard let art = Kit.art(rawValue + ".png")?.cgImage(forProposedRect: nil, context: nil, hints: nil),
          let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    let face = CGRect(x: 100, y: 100, width: 824, height: 824)
    let mask = RoundedRectangle(cornerRadius: 185, style: .continuous).path(in: face).cgPath
    context.setShadow(offset: CGSize(width: 0, height: -12), blur: 24, color: CGColor(gray: 0, alpha: 0.28))
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    context.addPath(mask)
    context.clip()
    context.interpolationQuality = .high
    context.draw(art, in: face.insetBy(dx: -5, dy: -5))
    // An inset shadow: what the shifted mask leaves uncovered, blurred inwards
    func edge(_ dy: CGFloat, blur: CGFloat, _ color: CGColor) {
      let outside = CGMutablePath()
      outside.addRect(face.insetBy(dx: -200, dy: -200))
      outside.addPath(mask)
      context.saveGState()
      context.setShadow(offset: CGSize(width: 0, height: dy), blur: blur, color: color)
      context.setFillColor(CGColor(gray: 0, alpha: 1))
      context.addPath(outside)
      context.fillPath(using: .evenOdd)
      context.restoreGState()
    }
    edge(4.1, blur: 4.1, CGColor(gray: 0, alpha: 0.32))
    edge(-3.3, blur: 1.6, CGColor(gray: 1, alpha: 0.22))
    context.addPath(mask)
    context.setLineWidth(5)  // (half of it is inside)
    context.setStrokeColor(CGColor(gray: 1, alpha: 0.075))
    context.strokePath()
    context.endTransparencyLayer()
    guard let image = context.makeImage() else { return nil }
    return NSImage(cgImage: image, size: NSSize(width: 1024, height: 1024))
  }
}

struct KiteSettings: View {
  let tab: LauncherSettingsTab
  let actions: LauncherActionBar
  let focus: FocusState<String?>.Binding
  @Binding var askedFrom: String?
  @Environment(\.stageLinks) private var links
  @AppStorage("dockArtwork") private var artwork = DockArtwork.dragon
  @AppStorage("launcherAnimations") private var animations = true
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.launcherMotion) private var motion
  @FocusState private var focusedIcon: DockArtwork?
  private let p = LauncherPalette.gw2

  var body: some View {
    if tab.id == SettingsTab.launcher.rawValue {
      preferences
    } else {
      ForEach(tab.sections) { section in
        KiteSection(section.title) {
          ForEach(section.rows) { row in
            setting(row, first: row.id == section.rows.first?.id)
          }
        }
      }
      if tab.id == SettingsTab.game.rawValue, !links.isEmpty {
        StageLinks(links: links)
      }
      let upkeep = Self.upkeep(actions)
      if tab.id == SettingsTab.help.rawValue, !upkeep.isEmpty {
        KiteSection("Installation") {
          ForEach(upkeep) { setting($0, first: $0.id == upkeep.first?.id) }
        }
      }
    }
  }

  // Repair and Uninstall, which come with the stage's buttons
  static func upkeep(_ actions: LauncherActionBar) -> [LauncherSettingsRow] {
    guard let uninstall = actions.auxiliaryIcon else { return [] }
    func row(_ title: String, _ label: String, _ enabled: Bool, _ action: @escaping @MainActor () -> Void) -> LauncherSettingsRow {
      .init(id: title, title: title, dimmed: !enabled,
            kind: .action(labels: .init(idle: label), phase: enabled ? .idle : .disabled, onTap: action))
    }
    let repair = actions.hasRepair ? actions.secondary : nil
    return (repair.map { [row("Repair Guild Wars 2", "Repair", $0.enabled, $0.action)] } ?? [])
      + [row("Uninstall Guild Wars 2", uninstall.accessibilityLabel, uninstall.enabled, uninstall.action)]
  }

  @ViewBuilder private var preferences: some View {
    VStack(alignment: .leading, spacing: 9) {
      KiteHeading(title: "App icon")
      Grid(horizontalSpacing: 12, verticalSpacing: 12) {
        ForEach(0..<2, id: \.self) { row in
          GridRow {
            ForEach(0..<2, id: \.self) { col in
              iconChoice(DockArtwork.allCases[row * 2 + col])
            }
          }
        }
      }
      .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
        let all = DockArtwork.allCases
        guard let i = all.firstIndex(of: focusedIcon ?? artwork) else { return .ignored }
        let step = switch press.key { case .leftArrow: 3; case .rightArrow: 1; default: 2 }
        focusedIcon = all[(i + step) % 4]
        choose(all[(i + step) % 4])
        return .handled
      }
      Text("Choose which icon appears in the Dock.").font(.inter(12.5)).tracking(-0.16)
        .foregroundStyle(p.textMuted).frame(height: 18)
    }
    KiteSection("Motion") {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 3) {
          Text("Launcher Animations").font(.inter(15, .semibold)).tracking(-0.3).frame(height: 18)
          Text("Animate the status indicator and drawer transitions.")
            .font(.inter(12.5)).tracking(-0.16).foregroundStyle(p.textMuted).frame(height: 16)
        }
        Spacer(minLength: 0)
        toggle("Launcher Animations", animations) { animations = $0 }
      }.frame(height: 58)
    }
  }

  private func choose(_ icon: DockArtwork) {
    artwork = icon
    icon.apply()
  }

  private func iconChoice(_ icon: DockArtwork) -> some View {
    let selected = artwork == icon, high = contrast == .increased
    let card = RoundedRectangle(cornerRadius: 16, style: .circular)
    return KiteButton { choose(icon) } label: {
      VStack(spacing: 8) {
        if let image = Kit.art(icon.rawValue + ".png") {
          Image(nsImage: image).resizable().interpolation(.high).frame(width: 96, height: 96)
        }
        Text(icon.title).font(.inter(15, .semibold)).tracking(-0.32).frame(height: 18)
      }
      .frame(maxWidth: .infinity, minHeight: 148)
      .background(selected ? Color(rgba: 0xC42A1E22) : .white.opacity(high ? 0.13 : 0.063), in: card)
      .overlay(card.strokeBorder(selected ? Color(rgba: 0xFF5749FF) : .white.opacity(high ? 0.4 : 0.102)))
      .overlay(alignment: .topTrailing) {
        Circle().fill(Color(rgba: selected ? 0xD82D21FF : 0x0000001A))
          .overlay(Circle().strokeBorder(Color(rgba: selected ? 0xFF756B77 : 0xFFFFFF3B)))
          .frame(width: 20, height: 20)
          .overlay { if selected { KiteIcon("check", 14).foregroundStyle(.white) } }
          .padding(14)
      }
      .contentShape(card).kiteFocusMark(radius: 16)
      .animation(motion ? .easeOut(duration: 0.14) : nil, value: selected)
    }
    .buttonStyle(KitePress(scales: false)).focused($focusedIcon, equals: icon)
    .accessibilityLabel(icon.title).accessibilityAddTraits(selected ? .isSelected : [])
  }

  // Kite sets each tab's rows so its cards fill the drawer
  private func rowHeight(_ row: LauncherSettingsRow) -> CGFloat {
    if row.subtitle != nil { return 66 }
    return switch SettingsTab(rawValue: tab.id) {
    case .display: 35
    case .help: 45
    default: 54
    }
  }

  private func setting(_ row: LauncherSettingsRow, first: Bool) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          Text(row.title).font(.inter(14, .semibold)).tracking(-0.25)
          if let subtitle = row.subtitle {
            Text(subtitle).font(.inter(12.5)).tracking(-0.14).foregroundStyle(p.textMuted)
          }
        }.padding(.top, first ? 0 : 1)
        Spacer(minLength: 0)
        control(row)
      }
      .padding(.top, first ? 0 : 1).frame(minHeight: rowHeight(row)).opacity(row.dimmed ? 0.5 : 1)
      if let error = row.error {
        Text(error).font(.inter(12.5)).tracking(-0.14).foregroundStyle(row.dimmed ? p.textMuted : p.danger)
          .fixedSize(horizontal: false, vertical: true).padding(.bottom, 8)
      }
    }
    .overlay(alignment: .top) { if !first { KiteDivider(opacity: 0.078) } }
  }

  @ViewBuilder private func control(_ row: LauncherSettingsRow) -> some View {
    switch row.kind {
    case .value(let value, _, _):
      Text(value ?? "").font(.inter(13, .medium)).foregroundStyle(p.textMuted)
    case .custom(let content): content
    case .toggle(let isOn, let enabled, let change):
      toggle(row.title, isOn) { on in
        askedFrom = row.id
        change(on)
      }.disabled(!enabled).focused(focus, equals: row.id)
    case .menu(let options, let selection, let enabled, let select):
      KiteMenu(id: row.id, title: row.title, options: options, selection: selection, enabled: enabled, select: select)
    case .action(let labels, let phase, let press):
      KiteButton {
        askedFrom = row.id
        press()
      } label: {
        Text(phase == .busy ? labels.busy ?? labels.idle : labels.idle)
          .font(.inter(13, .semibold)).tracking(-0.2).lineLimit(1).minimumScaleFactor(0.85)
          .padding(.horizontal, 8).frame(width: 126, height: 28)
          .kiteSurface(radius: 14, fill: 0.067, border: 0.141)
      }.disabled(phase != .idle).accessibilityLabel(row.title).focused(focus, equals: row.id)
    }
  }

  private func toggle(_ name: String, _ isOn: Bool, _ change: @escaping (Bool) -> Void) -> some View {
    Toggle(name, isOn: Binding(get: { isOn }, set: change)).toggleStyle(KiteSwitch())
  }
}

// Kite's pill over the kit's list of options (KiteShell draws it above the drawer)
private struct KiteMenu: View {
  let id: String
  let title: String
  let options: [LauncherMenuOption]
  let selection: String
  let enabled: Bool
  let select: @MainActor (String) -> Void
  @EnvironmentObject private var navigation: LauncherNavigationState
  @Environment(\.isEnabled) private var active  // (not under a dialog)
  @FocusState private var focused: Bool

  var body: some View {
    let open = navigation.settingsMenuID == id
    let label = (options.first { $0.id == selection }?.label ?? selection).replacingOccurrences(of: " (default)", with: "")
    KiteButton { navigation.settingsMenuID = id } label: {
      HStack(spacing: 2) {
        Text(label).font(.inter(13, .semibold)).tracking(-0.2).lineLimit(1).minimumScaleFactor(0.85)
        Spacer(minLength: 0)
        KiteIcon("chevrons-up-down", 14).foregroundStyle(Color(rgba: 0xDDD9D4FF))
      }
      .padding(.horizontal, 13).frame(width: 126, height: 28)
      .kiteSurface(radius: 14, fill: open ? 0.12 : 0.071, border: 0.129)
      .overlay { if open { Capsule(style: .circular).strokeBorder(LauncherPalette.gw2.accent) } }
    }
    .focused($focused).disabled(!enabled).help(label)
    .accessibilityLabel(title).accessibilityValue(label)
    .anchorPreference(key: LauncherMenuAnchor.self, value: .bounds) { bounds in
      open && enabled ? .init(id: id, bounds: bounds, options: options, selectionID: selection, onSelect: select) : nil
    }
    .onChange(of: open) { _, open in if !open && enabled && active { focused = true } }
    .onChange(of: enabled) { _, enabled in if open && !enabled { navigation.settingsMenuID = nil } }
    .onDisappear { if navigation.settingsMenuID == id { navigation.settingsMenuID = nil } }
  }
}

private struct KiteSwitch: ToggleStyle {
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.launcherMotion) private var motion

  func makeBody(configuration: Configuration) -> some View {
    KiteButton { configuration.isOn.toggle() } label: {
      Capsule(style: .circular).fill(configuration.isOn ? LauncherPalette.gw2.toggleOn : .white.opacity(contrast == .increased ? 0.42 : 0.18))
        .frame(width: 40, height: 22)
        .overlay(alignment: configuration.isOn ? .trailing : .leading) {
          Circle().fill(.white).frame(width: 18, height: 18).shadow(color: .black.opacity(0.3), radius: 1, y: 1).padding(2)
        }
        .animation(motion ? .easeOut(duration: 0.14) : nil, value: configuration.isOn)
        .kiteFocusMark(radius: 11)
        .frame(height: 28).contentShape(Rectangle())
    }
    .accessibilityRepresentation {
      Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
    }
  }
}
