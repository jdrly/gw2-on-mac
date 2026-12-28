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

  // Only the Dock gets the icon grid. The picker uses the full artwork.
  @MainActor func dockImage() -> NSImage? {
    guard let art = Kit.art(rawValue + ".png")?.cgImage(forProposedRect: nil, context: nil, hints: nil),
          let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    let face = CGRect(x: 100, y: 100, width: 824, height: 824)
    let mask = RoundedRectangle(cornerRadius: 185, style: .continuous).path(in: face)
    context.setShadow(offset: CGSize(width: 0, height: -8), blur: 16, color: CGColor(gray: 0, alpha: 0.22))
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    context.addPath(mask.cgPath)
    context.clip()
    context.interpolationQuality = .high
    context.draw(art, in: face)
    context.endTransparencyLayer()
    guard let image = context.makeImage() else { return nil }
    return NSImage(cgImage: image, size: NSSize(width: 1024, height: 1024))
  }
}

struct KiteSettings: View {
  let tab: LauncherSettingsTab
  let actions: LauncherActionBar
  @Environment(\.stageLinks) private var links
  @AppStorage("dockArtwork") private var artwork = DockArtwork.dragon
  @AppStorage("launcherAnimations") private var animations = true
  private let p = LauncherPalette.gw2

  var body: some View {
    if tab.id == SettingsTab.launcher.rawValue {
      preferences
    } else {
      ForEach(tab.sections) { section in
        KiteSection(section.title) {
          ForEach(section.rows) { row in
            if row.id != section.rows.first?.id { KiteDivider() }
            setting(row)
          }
        }
      }
      if tab.id == SettingsTab.game.rawValue, !links.isEmpty {
        StageLinks(links: links)
      }
      if tab.id == SettingsTab.help.rawValue, let uninstall = actions.auxiliaryIcon {
        KiteSection("Installation") {
          if actions.hasRepair, let repair = actions.secondary {
            maintenance("Repair Guild Wars 2", "Repair", repair.enabled, repair.action)
            KiteDivider()
          }
          maintenance("Uninstall Guild Wars 2", uninstall.accessibilityLabel, uninstall.enabled, uninstall.action)
        }
      }
    }
  }

  private func maintenance(_ name: String, _ label: String, _ enabled: Bool, _ action: @escaping () -> Void) -> some View {
    HStack {
      Text(name).font(.inter(14, weight: .semibold)).tracking(-0.25)
      Spacer()
      Button {
        action()
      } label: { pill(label) }.disabled(!enabled)
    }.frame(height: 45).opacity(enabled ? 1 : 0.45)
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
      Text("Choose which icon appears in the Dock.").font(.inter(12.5)).tracking(-0.16)
        .foregroundStyle(p.textMuted).frame(height: 18)
    }.padding(.bottom, 4)
    KiteSection("Motion") {
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Text("Launcher Animations").font(.inter(15, weight: .semibold)).tracking(-0.3)
          Text("Animate the status indicator and drawer transitions.")
            .font(.inter(12.5)).tracking(-0.16).foregroundStyle(p.textMuted)
        }
        Spacer()
        toggle("Launcher Animations", animations) { animations = $0 }
      }.frame(height: 58)
    }
  }

  private func iconChoice(_ icon: DockArtwork) -> some View {
    let selected = artwork == icon
    return Button {
      artwork = icon
      icon.apply()
    } label: {
      VStack(spacing: 8) {
        if let image = Kit.art(icon.rawValue + ".png") {
          Image(nsImage: image).resizable().interpolation(.high).frame(width: 96, height: 96)
        }
        Text(icon.title).font(.inter(15, weight: .semibold)).tracking(-0.32)
      }
      .frame(maxWidth: .infinity, minHeight: 148)
      .kiteSurface(selected: selected)
      .overlay(alignment: .topTrailing) {
        Circle().fill(selected ? p.buttonMid : Color.black.opacity(0.13))
          .overlay(Circle().strokeBorder(.white.opacity(0.23)))
          .frame(width: 20, height: 20)
          .overlay { if selected { KiteIcon("check", 14) } }
          .padding(14)
      }
    }.accessibilityLabel(icon.title).accessibilityAddTraits(selected ? .isSelected : [])
  }

  private func rowHeight(_ id: String) -> CGFloat {
    switch SettingsTab(rawValue: tab.id) {
    case .display: 35
    case .help: 45
    case .addons where id == "arcdps" || id == "reshade": 66
    default: 54
    }
  }

  private func setting(_ row: LauncherSettingsRow) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 10) {
        VStack(alignment: .leading, spacing: 4) {
          Text(row.title).font(.inter(14, weight: .semibold)).tracking(-0.25)
          if row.id == "arcdps" || row.id == "reshade" {
            Text(row.id == "arcdps" ? "Show combat statistics and squad damage." : "Apply shaders and color presets in game.")
              .foregroundStyle(p.textMuted).font(.inter(12.5)).tracking(-0.16)
          }
        }
        Spacer(minLength: 0)
        control(row)
      }
      .frame(minHeight: rowHeight(row.id)).opacity(row.dimmed ? 0.5 : 1)
      if let error = row.error {
        Text(error).font(.inter(12.5)).foregroundStyle(row.dimmed ? p.textMuted : p.danger)
          .fixedSize(horizontal: false, vertical: true).padding(.bottom, 8)
      }
    }
  }

  @ViewBuilder private func control(_ row: LauncherSettingsRow) -> some View {
    switch row.kind {
    case .value(let value, _, _):
      Text(value ?? "").font(.inter(13, weight: .medium)).foregroundStyle(p.textMuted)
    case .custom(let content): content
    case .toggle(let isOn, let enabled, let change):
      toggle(row.title, isOn, change).disabled(!enabled)
    case .menu(let options, let selection, let enabled, let select):
      Menu {
        ForEach(options) { option in
          Button { select(option.id) } label: {
            if option.id == selection { Label(option.label, systemImage: "checkmark") }
            else { Text(option.label) }
          }.disabled(!option.enabled)
        }
      } label: {
        let value = options.first { $0.id == selection }?.label ?? selection
        pill(value.replacingOccurrences(of: " (default)", with: ""), menu: true)
      }
      .menuStyle(.button).buttonStyle(KitePress()).menuIndicator(.hidden).fixedSize()
      .disabled(!enabled).accessibilityLabel(row.title).accessibilityValue(selection)
    case .action(let labels, let phase, let press):
      Button(action: press) {
        pill(phase == .busy ? labels.busy ?? labels.idle : labels.idle)
      }.disabled(phase != .idle).accessibilityLabel(row.title)
    }
  }

  private func pill(_ text: String, menu: Bool = false) -> some View {
    HStack(spacing: 2) {
      Text(text).font(.inter(13, weight: .semibold)).tracking(-0.2).lineLimit(1).minimumScaleFactor(0.85)
      if menu {
        Spacer(minLength: 0)
        KiteIcon("chevrons-up-down", 14).foregroundStyle(p.textMuted)
      }
    }.padding(.horizontal, 13).frame(width: 126, height: 28).kiteSurface(radius: 14)
  }

  private func toggle(_ name: String, _ isOn: Bool, _ change: @escaping (Bool) -> Void) -> some View {
    Toggle(name, isOn: Binding(get: { isOn }, set: change)).toggleStyle(KiteSwitch())
  }
}

private struct KiteSwitch: ToggleStyle {
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.launcherMotion) private var motion

  func makeBody(configuration: Configuration) -> some View {
    Button { configuration.isOn.toggle() } label: {
      Capsule().fill(configuration.isOn ? LauncherPalette.gw2.toggleOn : .white.opacity(contrast == .increased ? 0.42 : 0.19))
        .frame(width: 40, height: 22)
        .overlay(alignment: configuration.isOn ? .trailing : .leading) {
          Circle().fill(.white).frame(width: 18, height: 18).padding(2)
        }
        .animation(motion ? .easeOut(duration: 0.14) : nil, value: configuration.isOn)
        .frame(height: 28).contentShape(Rectangle())
    }
    .accessibilityRepresentation {
      Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
    }
  }
}
