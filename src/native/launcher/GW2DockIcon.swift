import SwiftUI

enum GW2DockIcon: String, CaseIterable {
  case dragon, charr, aurene, tree

  static let key = "dockArtwork"

  var title: String {
    switch self {
    case .dragon: "Guild Wars 2"
    case .charr: "Charr"
    case .aurene: "Aurene"
    case .tree: "Pale Tree"
    }
  }

  @MainActor var image: NSImage? { Kit.art("dock-" + rawValue + ".icns") }

  // nil brings back the bundle's own icon, which follows the system's icon style
  @MainActor func apply() { NSApp.applicationIconImage = self == .dragon ? nil : image }
}

struct GW2DockPicker: View {
  let selection: GW2DockIcon
  let choose: (GW2DockIcon) -> Void
  @Environment(\.colorSchemeContrast) private var contrast
  @FocusState private var focus: GW2DockIcon?
  @State private var hovered: GW2DockIcon?

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      LauncherDrawerSectionHeader(title: "App Icon")
      LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
        ForEach(GW2DockIcon.allCases, id: \.self) { icon in
          let current = icon == selection
          let hovering = hovered == icon
          let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
          GW2FocusableButton {
            choose(icon)
          } label: {
            VStack(spacing: 2) {
              if let image = icon.image {
                Image(nsImage: image).resizable().frame(width: 112, height: 112).accessibilityHidden(true)
              }
              Text(icon.title).font(.inter(15, .medium))
            }
            .frame(maxWidth: .infinity, minHeight: 148)
            .background(current
              ? LauncherPalette.gw2.toggleOn.opacity(hovering ? 0.22 : 0.16)
              : .white.opacity(hovering ? 0.10 : 0.06), in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(
              current ? Color(rgba: 0xFF5749FF) : .white.opacity(contrast == .increased ? (hovering ? 0.5 : 0.4) : hovering ? 0.26 : 0.12),
              lineWidth: current ? 1.5 : 1
            ))
            .overlay(alignment: .topTrailing) { badge(current).padding(10) }
            .gw2FocusRing(focus == icon, in: shape, inset: 3)
            .contentShape(shape)
          }
          .buttonStyle(.plain).pointerStyle(.link)
          .focused($focus, equals: icon)
          .onHover { inside in
            if inside { hovered = icon }
            else if hovered == icon { hovered = nil }
          }
          .accessibilityLabel(icon.title)
          .accessibilityAddTraits(current ? .isSelected : [])
        }
      }
      Text("Choose which icon appears in the Dock.").font(.inter(12.5)).foregroundStyle(LauncherPalette.gw2.textMuted)
    }
  }

  private func badge(_ current: Bool) -> some View {
    ZStack {
      Circle().fill(Color(rgba: current ? 0xD82D21FF : 0x09080B66))
      Circle().strokeBorder(current ? Color(rgba: 0xFF756B77) : .white.opacity(contrast == .increased ? 0.55 : 0.28))
      if current { GW2Icon("check", 13).foregroundStyle(.white) }
    }
    .frame(width: 20, height: 20)
  }
}
