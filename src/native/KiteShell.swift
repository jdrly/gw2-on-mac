// I keep the kit's navigation, stage actions and release client. This is the native
// presentation of the 1100 × 700 GW2 frames in onmac-io-v2.
import AppKit
import SwiftUI

struct KiteShell: View {
  let snapshot: LauncherSnapshot
  @ObservedObject var navigation: LauncherNavigationState
  var update: UpdateModel?
  @AppStorage("launcherAnimations") private var animations = true
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var opaque
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.windowVisible) private var visible
  @Environment(\.openURL) private var openURL
  @FocusState private var focus: LauncherFocusTarget?
  private let p = LauncherPalette.gw2
  private let profile = LauncherProfile.gw2

  private var motion: Bool {
    #if GW2_RENDER
    false
    #else
    animations && !reduceMotion && visible
    #endif
  }

  private func dismiss() {
    // (its onChange gives the focus back)
    if let modal = snapshot.modal { return modal.onDismiss() }
    // (nil after a menu, whose own button takes the focus)
    if let next = navigation.dismissForemostLayer(hasModal: false, dismissModal: {}) { focus = next }
  }

  var body: some View {
    let blocked = navigation.activeDrawer != nil || snapshot.modal != nil
    GeometryReader { box in
      ZStack(alignment: .topTrailing) {
        backdrop(box.size)
        ZStack(alignment: .topTrailing) {
          KiteStage(snapshot: snapshot, update: update, height: box.size.height)
            .frame(width: 364).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 60)
          HStack(spacing: 0) {
            Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture())
            utilities.padding(.top, 20).padding(.trailing, 24)
          }.frame(height: 60)
          footer.padding(.horizontal, 60).padding(.bottom, 20)
            .frame(maxHeight: .infinity, alignment: .bottom)
          if let notice = snapshot.notice {
            Label(notice.message, systemImage: notice.symbolName).font(.inter(13, .medium))
              .foregroundStyle(notice.tone == .accent ? p.textPrimary : notice.tone.color(in: p))
              .padding(.horizontal, 18).padding(.vertical, 12).background(p.drawerTopRGB.color(), in: Capsule(style: .circular))
              .overlay(Capsule(style: .circular).strokeBorder(.white.opacity(0.15)))
              .frame(maxWidth: 340, alignment: .leading).padding(.leading, 110).padding(.top, 20)
              .frame(maxWidth: .infinity, alignment: .leading).allowsHitTesting(false)
          }
        }
        .allowsHitTesting(!blocked).disabled(blocked).accessibilityHidden(blocked)
        if let kind = navigation.activeDrawer {
          Color(rgba: 0x00000035).contentShape(Rectangle())
            .onTapGesture { focus = navigation.closeDrawer() }.accessibilityHidden(true).zIndex(1)
          KiteDrawer(kind: kind, snapshot: snapshot, navigation: navigation, focus: $focus)
            .frame(width: 512, height: box.size.height - 24)
            .padding(12)
            .disabled(snapshot.modal != nil)
            .accessibilityHidden(snapshot.modal != nil || navigation.settingsMenuID != nil)
            .transition(.offset(x: 510).combined(with: .opacity)).zIndex(2)
        }
        if let modal = snapshot.modal {
          Color(rgba: 0x05030699).contentShape(Rectangle()).onTapGesture(perform: dismiss)
            .accessibilityHidden(true).zIndex(3)
          dialog(modal).frame(maxWidth: .infinity, maxHeight: .infinity).zIndex(4)
        }
        if blocked {
          Button("", action: dismiss).keyboardShortcut(.cancelAction)
            .frame(width: 0, height: 0).opacity(0).allowsHitTesting(false).accessibilityHidden(true)
        }
      }
      .frame(width: box.size.width, height: box.size.height).clipped()
      .overlayPreferenceValue(LauncherMenuAnchor.self) { menu in
        if let menu, navigation.settingsMenuID == menu.id, snapshot.modal == nil {
          GeometryReader { proxy in
            Color.clear.contentShape(Rectangle()).onTapGesture { navigation.settingsMenuID = nil }
            LauncherSettingsMenuPanel(menu: menu, trigger: proxy[menu.bounds], height: proxy.size.height)
              .accessibilityAddTraits(.isModal)
          }
        }
      }
      .animation(motion ? .interpolatingSpring(stiffness: 480, damping: 43) : nil, value: navigation.activeDrawer)
    }
    .focusEffectDisabled().scrollIndicators(.never)
    .environment(\.launcherMotion, motion)
    .environmentObject(navigation)
    .environment(\.launcherPalette, p)
    .environment(\.colorScheme, .dark)
    .foregroundStyle(p.textPrimary)
    .font(.inter(14)).buttonStyle(KitePress())
    .onChange(of: navigation.activeDrawer) { _, kind in if kind != nil { focus = .drawerClose } }
    .onChange(of: snapshot.modal?.id) { _, id in
      if id != nil {
        navigation.settingsMenuID = nil
        focus = .modalPrimary
      } else if navigation.activeDrawer == nil {
        focus = navigation.lastOpener
      }
    }
    .onChange(of: update != nil && update?.isOffer == false) { _, presented in
      if presented { navigation.closeDrawer() }
    }
  }

  private func backdrop(_ size: CGSize) -> some View {
    let scale = max(size.width / 1100, size.height / 700)
    let art = profile.artwork
    return p.base.overlay {
      if let image = Kit.art(art.backgroundResource) {
        Image(nsImage: image).resizable()
          .frame(width: art.backgroundRect.width * scale, height: art.backgroundRect.height * scale)
          .offset(x: art.backgroundRect.minX * scale / 2)
      }
    }
    .clipped()
    // The left column stays 364 pt wide when the window shrinks. Keep
    // the same scrim over its text, including the last line of the notes.
    .overlay(alignment: .leading) {
      LinearGradient(stops: p.horizontalOverlayStops, startPoint: .leading, endPoint: .trailing)
        .frame(width: max(size.width, 1100))
    }
    .overlay(LinearGradient(stops: p.verticalOverlayStops, startPoint: .top, endPoint: .bottom))
    .accessibilityHidden(true)
  }

  private var utilities: some View {
    HStack(spacing: 10) {
      let version = update?.isOffer == true ? update?.update?.version : nil
      utility(.patchNotes, .stagePatchNotes, version.map { "What’s new in \($0)" } ?? "Patch Notes")
      utility(.social, .topSocial, "Social", "brand-discord-filled", size: 22)
      utility(.settings, .topSettings, "Settings", "sliders-horizontal")
    }
  }

  private func utility(_ kind: LauncherDrawerKind, _ target: LauncherFocusTarget, _ label: String,
                       _ icon: String? = nil, size: CGFloat = 18) -> some View {
    KiteButton { navigation.openDrawer(kind, from: target) } label: {
      Group {
        if let icon { KiteIcon(icon, size).frame(width: 40) }
        else { Text(label).font(.inter(13, .semibold)).tracking(-0.15).lineLimit(1).padding(.horizontal, 16) }
      }
      .frame(height: 40)
      .background(Color(rgba: opaque ? 0x161210FF : 0x161210B3), in: Capsule(style: .circular))
      .overlay(Capsule(style: .circular).strokeBorder(.white.opacity(contrast == .increased ? 0.4 : 0.16)))
      .clipShape(Capsule(style: .circular)).contentShape(Capsule(style: .circular))
      .kiteFocusMark(radius: 20)
    }
    .accessibilityLabel(label).help(label).focused($focus, equals: target)
  }

  private var footer: some View {
    HStack(spacing: 12) {
      ForEach([profile.footerDomain, "onmac.io"], id: \.self) { domain in
        KiteButton { openURL(URL(string: "https://" + domain)!) } label: { Text(domain).font(.inter(13, .bold)) }
          .buttonStyle(KiteLinkStyle()).accessibilityRemoveTraits(.isButton).accessibilityAddTraits(.isLink)
        Rectangle().fill(p.textMuted.opacity(0.35)).frame(width: 1, height: 13)
      }
      KiteButton { navigation.openDrawer(.legal, from: .footerLegal) } label: {
        HStack(spacing: 6) { KiteIcon("info", 14); Text("Legal info") }.frame(height: 24)
      }
      .buttonStyle(KiteLinkStyle(color: p.textMuted)).focused($focus, equals: .footerLegal)
      Spacer()
      if let version = snapshot.releases.installedVersion { Text("v" + version).foregroundStyle(p.textMuted) }
    }
    .font(.inter(13)).tracking(-0.18).frame(height: 32)
  }

  private func dialog(_ modal: LauncherModal) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(modal.title).font(.inter(20, .title)).tracking(-0.55).accessibilityAddTraits(.isHeader)
      let message = Group {
          switch modal.body {
          case .message(let text): Text(text).font(.inter(14)).kiteLine(21, of: 14)
          case .log(let lines): Text(lines.joined(separator: "\n")).font(.system(size: 12, design: .monospaced))
          }
      }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
      ViewThatFits(in: .vertical) {
        message.fixedSize(horizontal: false, vertical: true)
        ScrollView { message }.modifier(KiteScrollIndicator(trailing: -14)).frame(height: 310)
      }
      .frame(maxHeight: 310).fixedSize(horizontal: false, vertical: true).foregroundStyle(p.textMuted)
      HStack(spacing: 10) {
        // Cancel stands first, whichever of the two has the focus
        if let other = modal.secondaryAction, other.role == .secondary {
          choice(other, .modalSecondary)
          choice(modal.primaryAction, .modalPrimary)
        } else {
          choice(modal.primaryAction, .modalPrimary)
          if let other = modal.secondaryAction { choice(other, .modalSecondary) }
        }
      }.padding(.top, 12)
    }
    .padding(24).frame(width: modal.id == "log" ? 640 : 392)
    .background(LinearGradient(colors: [Color(rgba: 0x241E22FF), Color(rgba: 0x151215FF)],
                               startPoint: UnitPoint(x: 0.1, y: 0), endPoint: UnitPoint(x: 0.9, y: 1)),
                in: RoundedRectangle(cornerRadius: 22, style: .circular))
    .overlay(RoundedRectangle(cornerRadius: 22, style: .circular).strokeBorder(.white.opacity(contrast == .increased ? 0.4 : 0.18)))
    .shadow(color: .black.opacity(0.5), radius: 20, y: 12)
    .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
  }

  private func choice(_ button: LauncherModalButton, _ target: LauncherFocusTarget) -> some View {
    KiteButton(action: button.action) {
      Text(button.title).font(.inter(14, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, minHeight: 38)
        .background(button.role == .secondary ? Color.white.opacity(0.075) : p.buttonMid, in: Capsule(style: .circular))
        .overlay(Capsule(style: .circular).strokeBorder(.white.opacity(contrast == .increased ? 0.4 : 0.133)))
        .overlay {
          if focus == target {
            Capsule(style: .circular).strokeBorder(p.accent, lineWidth: 2).padding(-3).allowsHitTesting(false)
          }
        }
        .contentShape(Capsule(style: .circular))
    }
    .focused($focus, equals: target).disabled(!button.enabled).opacity(button.enabled ? 1 : 0.5)
  }
}
