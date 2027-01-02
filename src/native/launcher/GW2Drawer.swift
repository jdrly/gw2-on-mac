import SwiftUI

struct GW2Drawer: View {
  let kind: LauncherDrawerKind
  let snapshot: LauncherSnapshot
  @ObservedObject var model: GW2LauncherModel
  @ObservedObject var navigation: LauncherNavigationState
  let focus: FocusState<LauncherFocusTarget?>.Binding
  // the settings row whose control has the focus, and the one whose control was used last
  let rowFocus: FocusState<String?>.Binding
  @Binding var askedFrom: String?
  let close: @MainActor () -> Void
  @Namespace private var tabIndicator
  @FocusState private var tabFocus: String?
  @FocusState private var linkFocus: String?
  @State private var hoveredTab: String?
  @Environment(\.launcherMoving) private var moving
  @Environment(\.accessibilityReduceTransparency) private var opaque
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.openURL) private var openURL
  private let palette = LauncherPalette.gw2

  private var title: String {
    switch kind {
    case .settings: "Settings"
    case .social: "Social"
    case .legal: "Legal info"
    case .patchNotes: "Patch Notes"
    }
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: LauncherShellMetrics.drawerRadius, style: .continuous)
    VStack(spacing: 0) {
      HStack {
        Text(title).font(.custom(Kit.displayFont, fixedSize: 30)).accessibilityAddTraits(.isHeader)
        Spacer()
        GW2DrawerCloseButton(focused: focus.wrappedValue == .drawerClose, action: close).focused(focus, equals: .drawerClose)
      }
      .padding(.horizontal, 22).frame(height: 65)
      if kind == .settings { tabs }
      Divider()
      page
      Divider()
      footer.font(.inter(12.5)).foregroundStyle(palette.textMuted)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).frame(height: 44)
    }
    .background {
      if !opaque { shape.fill(.regularMaterial) }
      LinearGradient(colors: [palette.drawerTopRGB.color(alpha: opaque ? 1 : 0.96), palette.drawerBottomRGB.color(alpha: opaque ? 1 : 0.96)],
                     startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    .clipShape(shape)
    .overlay(shape.strokeBorder(.white.opacity(contrast == .increased ? 0.4 : 0.13)))
    .shadow(color: .black.opacity(0.55), radius: 18, x: -12)
  }

  @ViewBuilder
  private var page: some View {
    switch kind {
    case .settings: if let selected { slider(selection: selected.id) }
    case .social:
      GW2DrawerPage {
        links("Discord", LauncherProfile.gw2.discordLinks)
        links("Websites", LauncherProfile.gw2.websiteLinks)
      }
    case .legal: GW2LegalPage(legal: snapshot.legal, navigation: navigation, focus: focus)
    case .patchNotes: GW2PatchNotesPage(releases: snapshot.releases)
    }
  }

  @ViewBuilder
  private var footer: some View {
    switch kind {
    case .settings: Text(selected?.id == GW2SettingsTab.launcher.rawValue ? "Changes apply immediately" : snapshot.settings.footerCaption)
    case .social: Text("Links open in your browser")
    case .legal:
      HStack {
        Text(LauncherProfile.gw2.footerAttribution)
        Spacer()
        GW2TextButton(title: "Settings", icon: "sliders-horizontal", muted: true) { model.openSettings() }
      }
    case .patchNotes: Text("Installed version \(snapshot.releases.installedVersion ?? "unknown")")
    }
  }

  // MARK: Settings

  private var tabAnimation: Animation? { moving ? .smooth(duration: 0.26) : nil }

  static func tabStripOffset(selection: String, in tabs: [String], width: CGFloat) -> CGFloat {
    guard width > 0, let index = tabs.firstIndex(of: selection) else { return 0 }
    return -CGFloat(index) * width
  }

  private var selected: LauncherSettingsTab? {
    snapshot.settings.tabs.first { $0.id == navigation.selectedSettingsTabID } ?? snapshot.settings.tabs.first
  }

  // Every tab is there from the start, side by side, so a change only slides the strip.
  private func slider(selection: String) -> some View {
    let tabs = snapshot.settings.tabs, ids = tabs.map(\.id)
    return GeometryReader { proxy in
      HStack(spacing: 0) {
        ForEach(tabs) { tab in
          let active = tab.id == selection
          settings(tab, active: active)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .geometryGroup()
            .allowsHitTesting(active)
            .accessibilityHidden(!active)
            .environment(\.launcherMoving, moving && active)
            .environment(\.launcherInteractionBlocked, !active)
        }
      }
      .geometryGroup()
      .offset(x: Self.tabStripOffset(selection: selection, in: ids, width: proxy.size.width))
      .animation(tabAnimation, value: selection)
      .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
      .clipped()
    }
    .onChange(of: selection) { _, id in
      navigation.settingsMenuID = nil
      askedFrom = nil
      if tabFocus != nil { tabFocus = id }
    }
  }

  private func settings(_ tab: LauncherSettingsTab, active: Bool) -> some View {
    let buttonWidth = LauncherButtonWidthMeasurer.uniformWidth(for: tab.allActionMeasurements, minimum: 120)
    return GW2DrawerPage(top: 14) {
      if tab.id == GW2SettingsTab.launcher.rawValue { GW2DockPicker(selection: model.dockIcon, choose: model.choose) }
      ForEach(tab.sections) { section in
        VStack(alignment: .leading, spacing: 7) {
          LauncherDrawerSectionHeader(title: section.title)
          LauncherDrawerCard {
            ForEach(section.rows) { row in
              HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                  Text(row.title).font(.inter(15, .medium)).opacity(row.dimmed ? 0.55 : 1)
                  if let subtitle = row.subtitle { note(subtitle).foregroundStyle(palette.textMuted) }
                  if let error = row.error { note(error).foregroundStyle(row.dimmed ? palette.textMuted : palette.danger) }
                }
                Spacer(minLength: 0)
                control(row, width: buttonWidth, active: active)
              }
              .padding(.horizontal, 16).padding(.vertical, 8)
              .frame(minHeight: row.subtitle == nil ? 54 : 58)
            }
          }
        }
      }
    }
  }

  private func note(_ text: String) -> some View {
    Text(text).font(.inter(12)).fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder
  private func control(_ row: LauncherSettingsRow, width: CGFloat, active: Bool) -> some View {
    switch row.kind {
    case .toggle(let on, let enabled, let change):
      Toggle(row.title, isOn: Binding(get: { on }, set: { value in
        askedFrom = row.id
        change(value)
      }))
      .toggleStyle(GW2SwitchStyle(id: row.id, focus: rowFocus)).disabled(!enabled).accessibilityLabel(row.title)
    case .menu(let options, let selection, let enabled, let select):
      GW2Dropdown(id: row.id, title: row.title, options: options, selection: selection, enabled: enabled, focus: rowFocus, select: select)
    case .action(let labels, let phase, let tap):
      GW2FocusableButton {
        askedFrom = row.id
        tap()
      } label: {
        HStack(spacing: 6) {
          if phase == .busy { GW2Spinner(size: 13, active: active) }
          Text(phase == .busy ? labels.busy ?? labels.idle : labels.idle)
        }
      }
      .buttonStyle(GW2PillStyle(width: width, destructive: row.id == "uninstall", busy: phase == .busy,
                                focused: rowFocus.wrappedValue == row.id))
      .focused(rowFocus, equals: row.id).disabled(phase != .idle)
      .accessibilityLabel(row.title).accessibilityValue(phase == .busy ? labels.busy ?? "" : "")
    case .custom(let view): view
    case .value(let text, _, _): Text(text ?? "").font(.inter(14)).foregroundStyle(palette.textMuted)
    }
  }

  private var tabs: some View {
    let all = snapshot.settings.tabs
    return HStack(spacing: 0) {
      ForEach(all) { tab in
        let active = tab.id == selected?.id
        let hovering = !active && hoveredTab == tab.id
        GW2FocusableButton {
          navigation.selectedSettingsTabID = tab.id
          tabFocus = tab.id
        } label: {
          VStack(spacing: 6) {
            GW2Icon(tab.symbolName, 19)
            Text(tab.title).font(.inter(13, active ? .medium : .regular))
          }
          .foregroundStyle(active ? palette.textPrimary : hovering ? palette.textPrimary.opacity(0.85) : palette.textMuted)
          .frame(maxWidth: .infinity, minHeight: 63)
          .background {
            if active {
              LinearGradient(colors: [palette.accent.opacity(0.04), palette.accent.opacity(0.18)],
                             startPoint: .top, endPoint: .bottom)
                .overlay(alignment: .bottom) { palette.accent.frame(height: 2) }
                .matchedGeometryEffect(id: "selection", in: tabIndicator)
                .transition(.identity)
            } else if hovering {
              Color.white.opacity(0.05)
            }
          }
          .gw2FocusRing(tabFocus == tab.id, in: RoundedRectangle(cornerRadius: 8, style: .continuous), inset: 2)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focused($tabFocus, equals: tab.id)
        .onHover { inside in
          if inside { hoveredTab = tab.id }
          else if hoveredTab == tab.id { hoveredTab = nil }
        }
        .accessibilityAddTraits(active ? .isSelected : [])
      }
    }
    .animation(tabAnimation, value: selected?.id)
    .padding(.horizontal, 10)
    .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
      guard let index = all.firstIndex(where: { $0.id == (tabFocus ?? selected?.id) }) else { return .ignored }
      let next = index + (press.key == .leftArrow ? -1 : 1)
      if all.indices.contains(next) {
        tabFocus = all[next].id
        navigation.selectedSettingsTabID = all[next].id
      }
      return .handled
    }
  }

  // MARK: Social

  private func links(_ title: String, _ links: [LauncherSocialLink]) -> some View {
    VStack(alignment: .leading, spacing: 9) {
      LauncherDrawerSectionHeader(title: title)
      LauncherDrawerCard {
        ForEach(links) { link in
          HStack(spacing: 12) {
            GW2Icon(link.symbolName, 19).foregroundStyle(palette.accent)
            Text(link.title).font(.inter(15, .medium))
            Spacer()
            GW2FocusableButton { openURL(link.url) } label: {
              HStack(spacing: 5) { Text(link.actionLabel); GW2Icon("arrow-up-right", 13) }
            }
            .buttonStyle(GW2PillStyle(width: 92, focused: linkFocus == link.id))
            .focused($linkFocus, equals: link.id)
            .accessibilityLabel(link.actionLabel + " " + link.title)
          }
          .padding(.horizontal, 16).frame(height: 54)
        }
      }
    }
  }
}

struct GW2DrawerPage<Content: View>: View {
  var top: CGFloat = 22
  @ViewBuilder let content: () -> Content

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18, content: content)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 22).padding(.top, top).padding(.bottom, 22)
    }
    .scrollBounceBehavior(.basedOnSize)
    .modifier(GW2ScrollIndicator())
  }
}

private struct GW2DrawerCloseButton: View {
  let focused: Bool
  let action: @MainActor () -> Void
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isEnabled) private var enabled
  @State private var hovered = false

  var body: some View {
    let hovering = hovered && enabled
    GW2FocusableButton(action: action) {
      Image(systemName: "xmark").font(.system(size: 11.5, weight: .semibold)).frame(width: 30, height: 30)
        .background(.white.opacity(hovering ? 0.14 : 0.07), in: Circle())
        .overlay(Circle().strokeBorder(.white.opacity(contrast == .increased ? (hovering ? 0.5 : 0.4) : hovering ? 0.28 : 0.16)))
        .gw2FocusRing(focused, in: Circle())
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .onHover { hovered = $0 }
    .help("Close").accessibilityLabel("Close drawer")
  }
}
