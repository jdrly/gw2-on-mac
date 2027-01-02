import SwiftUI

struct GW2Window: View {
  @Environment(\.kitChrome) private var chrome
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.openURL) private var openURL
  @ObservedObject var model: GW2LauncherModel
  @ObservedObject var navigation: LauncherNavigationState
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var opaque
  @ObservedObject private var focusMonitor = GW2FocusMonitor.shared
  @FocusState private var focus: LauncherFocusTarget?
  @FocusState private var footerFocus: String?
  @FocusState private var rowFocus: String?
  // the settings row whose control was used last: a question it asks gives the focus back to it
  @State private var askedFrom: String?
  private let palette = LauncherPalette.gw2

  var body: some View {
    let snapshot = model.snapshot
    let reducedMotion = !model.animations || reduceMotion
    let moving = GW2Motion.active(visible: model.windowVisible, enabled: model.animations, reduceMotion: reduceMotion)
    let decorativeMoving = GW2Motion.decorativeActive(
      visible: model.windowVisible, focused: model.windowFocused, enabled: model.animations, reduceMotion: reduceMotion
    )
    let covered = navigation.activeDrawer != nil || snapshot.modal != nil
    GeometryReader { proxy in
      let size = proxy.size
      ZStack(alignment: .topTrailing) {
        backdrop(size)
          .overlay(alignment: .topLeading) {
            if chrome == .picture { TrafficLights().padding(19) }
          }
        VStack(spacing: 0) {
          HStack {
            Color.clear.frame(minWidth: 96).contentShape(Rectangle()).gesture(WindowDragGesture())
            utilities(snapshot.releases.offeredVersion)
          }
          .frame(height: 40).padding(.top, 20).padding(.trailing, 24)
          GW2Stage(stage: snapshot.stage, actions: snapshot.actions, sessionStart: model.session?.gameStart,
                   windowVisible: chrome == .window && model.windowVisible, moving: moving,
                   decorativeMoving: decorativeMoving, reducedMotion: reducedMotion, height: size.height)
            .frame(width: 364)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 60)
          footer.padding(.horizontal, 60).padding(.top, 31).padding(.bottom, 20)
        }
        .overlay(alignment: .topLeading) { if let notice = snapshot.notice { self.notice(notice) } }
        .environment(\.launcherInteractionBlocked, covered)
        .accessibilityHidden(covered).allowsHitTesting(!covered)
        if let kind = navigation.activeDrawer {
          Color(rgba: opaque ? 0x00000066 : 0x00000035).contentShape(Rectangle()).onTapGesture { close() }
            .accessibilityHidden(true).zIndex(1)
          if snapshot.modal == nil {
            Color.clear.frame(height: 52).frame(maxWidth: .infinity)
              .contentShape(Rectangle()).gesture(WindowDragGesture())
              .zIndex(1.5)
          }
          GW2Drawer(kind: kind, snapshot: snapshot, model: model, navigation: navigation,
                    focus: $focus, rowFocus: $rowFocus, askedFrom: $askedFrom, close: close)
            .frame(width: LauncherShellMetrics.drawerWidth, height: size.height - 24)
            .id(kind)
            .geometryGroup()
            .padding(12)
            .disabled(snapshot.modal != nil)
            .accessibilityHidden(snapshot.modal != nil || navigation.settingsMenuID != nil)
            .transition(.offset(x: 510).combined(with: .opacity)).zIndex(2)
        }
        if let modal = snapshot.modal {
          Color(rgba: 0x05030699).contentShape(Rectangle()).onTapGesture { modal.onDismiss() }
            .accessibilityHidden(true).zIndex(3)
          dialog(modal, height: size.height).frame(maxWidth: .infinity, maxHeight: .infinity).zIndex(4)
        }
        if covered {
          Button("", action: dismiss)
            .keyboardShortcut(.cancelAction).frame(width: 0, height: 0).opacity(0)
            .allowsHitTesting(false).accessibilityHidden(true)
        } else if let play = Self.playOnReturn(snapshot.actions),
                  !focusMonitor.keyboardNavigation || !focusMonitor.hasFocusedControl {
          Button("") { play() }
            .keyboardShortcut(.defaultAction).frame(width: 0, height: 0).opacity(0)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
      }
      .frame(width: size.width, height: size.height)
      .overlayPreferenceValue(LauncherMenuAnchor.self) { menu in
        if let menu, navigation.settingsMenuID == menu.id, snapshot.modal == nil {
          GeometryReader { proxy in
            Color.clear.contentShape(Rectangle()).onTapGesture { navigation.settingsMenuID = nil }
              .accessibilityElement().accessibilityLabel("Dismiss menu").accessibilityAddTraits(.isButton)
            LauncherSettingsMenuPanel(menu: menu, trigger: proxy[menu.bounds], height: proxy.size.height)
              .accessibilityAddTraits(.isModal)
          }
        }
      }
      .clipShape(chrome == .picture ? AnyShape(RoundedRectangle(cornerRadius: 16, style: .continuous)) : AnyShape(Rectangle()))
    }
    .dropDestination(for: URL.self) { urls, _ in return model.dropReshade(urls) }
    .focusEffectDisabled()
    .scrollIndicators(.never)
    .environment(\.launcherMoving, moving)
    .environment(\.launcherReducedMotion, reducedMotion)
    .environment(\.keyboardNavigation, focusMonitor.keyboardNavigation)
    .environment(\.gw2FocusMonitor, focusMonitor)
    .environmentObject(navigation)
    .environment(\.launcherPalette, palette)
    .foregroundStyle(palette.textPrimary)
    .preferredColorScheme(.dark)
    .animation(moving ? .interpolatingSpring(stiffness: 480, damping: 43) : nil, value: navigation.activeDrawer)
    .onAppear {
      if chrome == .window { focusMonitor.start() }
    }
    .onDisappear {
      if chrome == .window { focusMonitor.stop() }
    }
    .onChange(of: navigation.activeDrawer) { _, kind in
      if kind != nil { focus = .drawerClose }
      askedFrom = nil
    }
    .onChange(of: navigation.selectedLicenseID) { _, id in
      if id != nil { focus = .licenseBack }
    }
    .onChange(of: snapshot.modal?.id) { _, id in
      if id != nil {
        navigation.settingsMenuID = nil
        focus = snapshot.modal?.secondaryAction == nil ? .modalPrimary : .modalSecondary
      } else {
        giveFocusBack(in: snapshot.settings)
      }
    }
  }

  // Return plays only when Play is what the stage offers, and nothing is open over it.
  static func playOnReturn(_ actions: LauncherActionBar) -> (@MainActor () -> Void)? {
    guard case .button("Play", _, _, true, let action) = actions.primary.kind else { return nil }
    return action
  }

  private func dismiss() {
    // (the modal's onChange gives the focus back, and a menu its own button)
    if let modal = model.modal { return modal.onDismiss() }
    if let next = navigation.dismissForemostLayer(hasModal: false, dismissModal: {}) { focus = next }
  }

  private func giveFocusBack(in settings: LauncherSettingsModel) {
    defer { askedFrom = nil }
    guard focusMonitor.keyboardNavigation else {
      focus = nil
      rowFocus = nil
      return
    }
    if navigation.activeDrawer == nil { return focus = navigation.lastOpener }
    if let askedFrom, Self.takesFocus(askedFrom, in: settings, tab: navigation.selectedSettingsTabID) { rowFocus = askedFrom }
    else { focus = .drawerClose }
  }

  static func takesFocus(_ id: String, in settings: LauncherSettingsModel, tab: String?) -> Bool {
    let tab = settings.tabs.first { $0.id == tab } ?? settings.tabs.first
    return switch tab?.sections.flatMap(\.rows).first(where: { $0.id == id })?.kind {
    case .toggle(_, let enabled, _): enabled
    case .menu(_, _, let enabled, _): enabled
    case .action(_, let phase, _): phase == .idle
    default: false
    }
  }

  // The art keeps its frame's shape at every size, and the scrim its width: the text over it stays 364 pt wide.
  private func backdrop(_ size: CGSize) -> some View {
    let scale = max(size.width / LauncherShellMetrics.referenceWidth, size.height / LauncherShellMetrics.referenceHeight)
    let art = LauncherProfile.gw2.artwork
    return palette.base
      .overlay {
        if let image = Kit.art(art.backgroundResource) {
          Image(nsImage: image).resizable()
            .frame(width: art.backgroundRect.width * scale, height: art.backgroundRect.height * scale)
            .offset(x: art.backgroundRect.minX * scale / 2)
        }
      }
      .clipped()
      .overlay(alignment: .leading) {
        LinearGradient(stops: palette.horizontalOverlayStops, startPoint: .leading, endPoint: .trailing)
          .frame(width: max(size.width, LauncherShellMetrics.referenceWidth))
      }
      .overlay(LinearGradient(stops: palette.verticalOverlayStops, startPoint: .top, endPoint: .bottom))
      .clipped()
      .accessibilityHidden(true)
  }

  private func utilities(_ version: String?) -> some View {
    HStack(spacing: 10) {
      GW2FocusableButton { navigation.openDrawer(.patchNotes, from: .stagePatchNotes) } label: {
        Text(version.map { "What’s new in " + $0 } ?? "Patch Notes")
          .font(.inter(13, .medium)).lineLimit(1).padding(.horizontal, 16)
          .truncationMode(.tail)
      }
      .buttonStyle(UtilityStyle(focused: focus == .stagePatchNotes))
      .focused($focus, equals: .stagePatchNotes)
      GW2FocusableButton { navigation.openDrawer(.social, from: .topSocial) } label: {
        GW2Icon("brand-discord-filled", 22).frame(width: 40)
      }
      .buttonStyle(UtilityStyle(focused: focus == .topSocial))
      .accessibilityLabel("Social").help("Social").focused($focus, equals: .topSocial)
      GW2FocusableButton { model.openSettings() } label: {
        GW2Icon("sliders-horizontal", 18).frame(width: 40)
      }
      .buttonStyle(UtilityStyle(focused: focus == .topSettings))
      .accessibilityLabel("Settings").help("Settings").focused($focus, equals: .topSettings)
    }
    .layoutPriority(1)
  }

  private func notice(_ notice: LauncherNotice) -> some View {
    HStack(spacing: 8) {
      Image(systemName: notice.symbolName).accessibilityHidden(true)
      Text(notice.message).lineLimit(3).multilineTextAlignment(.leading)
    }
    .font(.inter(13, .medium))
    .foregroundStyle(notice.tone == .accent ? palette.textPrimary : notice.tone.color(in: palette))
    .padding(.horizontal, 16).padding(.vertical, 11)
    .background(palette.drawerTopRGB.color(), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(contrast == .increased ? 0.4 : 0.16)))
    .frame(maxWidth: 340, alignment: .leading).padding(.leading, 110).padding(.top, 20)
    .allowsHitTesting(false).accessibilityElement(children: .combine)
  }

  private var footer: some View {
    HStack(spacing: 12) {
      ForEach(LauncherProfile.gw2.websiteLinks) { link in
        GW2FocusableButton { openURL(link.url) } label: { Text(link.title) }
          .buttonStyle(GW2LinkStyle(focused: footerFocus == link.id))
          .focused($footerFocus, equals: link.id)
          .accessibilityAddTraits(.isLink).accessibilityRemoveTraits(.isButton)
        Divider().frame(height: 13)
      }
      GW2FocusableButton { navigation.openDrawer(.legal, from: .footerLegal) } label: {
        HStack(spacing: 6) { GW2Icon("info", 14); Text("Legal info") }
      }
      .buttonStyle(GW2LinkStyle(focused: focus == .footerLegal, muted: true))
      .focused($focus, equals: .footerLegal)
      Spacer()
      Text("v" + model.version).foregroundStyle(palette.textMuted)
    }
    .font(.inter(13, .medium)).frame(height: 32)
  }

  private func close() {
    let restored = navigation.closeDrawer()
    focus = focusMonitor.keyboardNavigation ? restored : nil
  }

  private func dialog(_ modal: LauncherModal, height: CGFloat) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(modal.title).font(.inter(20, .semibold)).accessibilityAddTraits(.isHeader)
      switch modal.body {
      case .message(let text):
        let message = Text(verbatim: text).font(.inter(14)).lineSpacing(4).foregroundStyle(palette.textMuted)
          .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        ViewThatFits(in: .vertical) {
          message.fixedSize(horizontal: false, vertical: true)
          ScrollView { message }.modifier(GW2ScrollIndicator(trailing: -14))
        }
        .frame(maxHeight: height - 230).fixedSize(horizontal: false, vertical: true)
      case .log(let lines):
        ScrollView {
          Text(verbatim: lines.joined(separator: "\n")).font(.system(size: 12, design: .monospaced))
            .foregroundStyle(palette.textMuted).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(.bottom).defaultScrollAnchor(.top, for: .alignment)
        .modifier(GW2ScrollIndicator(trailing: -14))
        .frame(height: min(360, height - 230))
      }
      HStack(spacing: 10) {
        if let cancel = modal.secondaryAction { choice(cancel, .modalSecondary, primary: false) }
        choice(modal.primaryAction, .modalPrimary, primary: true)
      }.padding(.top, 10)
    }
    .padding(24).frame(width: modal.id == "log" ? 640 : 392)
    .background(Color(rgba: 0x1C181CFF), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(contrast == .increased ? 0.4 : 0.16)))
    .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
  }

  private func choice(_ button: LauncherModalButton, _ target: LauncherFocusTarget, primary: Bool) -> some View {
    GW2FocusableButton(action: button.action) { Text(button.title) }
      .focused($focus, equals: target)
      .buttonStyle(DialogStyle(primary: primary, focused: focus == target))
      .disabled(!button.enabled)
  }
}

private struct UtilityStyle: ButtonStyle {
  let focused: Bool

  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isEnabled) private var enabled
  @Environment(\.launcherInteractionBlocked) private var blocked

  func makeBody(configuration: Configuration) -> some View {
    let interactive = enabled && !blocked
    GW2HoverBox { hovered in
      let hovering = hovered && interactive
      let fill: UInt32 = configuration.isPressed ? 0x302724EE : hovering ? 0x241E1ACC : 0x161210B3
      let borderOpacity = contrast == .increased ? (hovering ? 0.5 : 0.4) : (hovering ? 0.28 : 0.16)
      configuration.label.frame(height: 40)
        .background(Color(rgba: fill), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(borderOpacity)))
        .gw2FocusRing(focused, in: Capsule())
        .contentShape(Capsule())
    }
  }
}

private struct DialogStyle: ButtonStyle {
  let primary: Bool
  let focused: Bool

  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isEnabled) private var enabled

  func makeBody(configuration: Configuration) -> some View {
    GW2HoverBox { hovered in
      let hovering = hovered && enabled
      let fill = primary ? LauncherPalette.gw2.toggleOn : Color.white.opacity(hovering ? 0.14 : 0.08)
      let borderOpacity = contrast == .increased ? (hovering ? 0.5 : 0.4) : (hovering ? 0.26 : 0.14)
      configuration.label.font(.inter(14, .medium)).lineLimit(1).minimumScaleFactor(0.8)
        .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 38)
        .background(fill, in: Capsule())
        .brightness(primary && hovering ? 0.06 : 0)
        .overlay(Capsule().strokeBorder(.white.opacity(borderOpacity)))
        .contentShape(Capsule())
        .gw2FocusRing(focused, in: Capsule(), inset: primary ? -3 : 0)
        .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.75 : 1)
    }
  }
}
