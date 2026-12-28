// I keep the kit's navigation, stage actions and release client. This is the native
// presentation of the 1100 × 700 GW2 frames in onmac-io-v2.
import AppKit
import SwiftUI

extension Font {
  static func inter(_ size: CGFloat, weight: Weight = .regular) -> Font {
    .custom("Inter", fixedSize: size).weight(weight)
  }

  static func barlow(_ size: CGFloat) -> Font { .custom(Kit.displayFont, fixedSize: size) }
}

struct KiteIcon: View {
  let name: String
  let size: CGFloat

  init(_ name: String, _ size: CGFloat = 18) {
    self.name = name
    self.size = size
  }

  var body: some View {
    if let image = Kit.art(name + ".svg") {
      Image(nsImage: image).renderingMode(.template).resizable()
        .frame(width: size, height: size).accessibilityHidden(true)
    }
  }
}

extension EnvironmentValues {
  @Entry var launcherMotion = false
}

struct KitePress: ButtonStyle {
  var primary = false
  @Environment(\.isEnabled) private var enabled
  @Environment(\.launcherMotion) private var motion
  @State private var hovering = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .brightness(enabled && hovering ? 0.08 : 0)
      .scaleEffect(!motion ? 1 : configuration.isPressed ? 0.97 : primary && hovering ? 1.015 : 1)
      .animation(motion ? .easeOut(duration: 0.12) : nil, value: configuration.isPressed)
      .animation(motion ? .easeOut(duration: 0.15) : nil, value: hovering)
      .onHover { hovering = $0 }
      .pointerStyle(.link)
  }
}

extension View {
  func kiteSurface(radius: CGFloat = 16, selected: Bool = false) -> some View {
    modifier(KiteSurface(radius: radius, selected: selected))
  }
}

private struct KiteSurface: ViewModifier {
  let radius: CGFloat
  let selected: Bool
  @Environment(\.colorSchemeContrast) private var contrast

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius)
    let p = LauncherPalette.gw2, high = contrast == .increased
    content
      .background(selected ? p.accent.opacity(0.1) : p.cardFill(increasedContrast: high), in: shape)
      .overlay(shape.strokeBorder(selected ? p.accent : p.cardBorder(increasedContrast: high)))
      .clipShape(shape).contentShape(shape)
  }
}

struct KiteShell: View {
  let snapshot: LauncherSnapshot
  @ObservedObject var navigation: LauncherNavigationState
  var update: UpdateModel?
  @AppStorage("launcherAnimations") private var animations = true
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var opaque
  @FocusState private var focus: LauncherFocusTarget?
  private let p = LauncherPalette.gw2
  private let profile = LauncherProfile.gw2

  private var motion: Bool {
    #if GW2_RENDER
    false
    #else
    animations && !reduceMotion
    #endif
  }

  private func dismiss() {
    focus = navigation.dismissForemostLayer(hasModal: snapshot.modal != nil) { snapshot.modal?.onDismiss() }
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
          utilities.padding(.trailing, 24).padding(.top, 20)
          footer.padding(.horizontal, 60).padding(.bottom, 20)
            .frame(maxHeight: .infinity, alignment: .bottom)
          if let notice = snapshot.notice {
            Label(notice.message, systemImage: notice.symbolName).font(.inter(13, weight: .medium))
              .foregroundStyle(notice.tone == .accent ? p.textPrimary : notice.tone.color(in: p))
              .padding(.horizontal, 12).padding(.vertical, 8).background(p.base.opacity(0.9), in: Capsule())
              .frame(maxWidth: 340, alignment: .leading).padding(.leading, 110).padding(.top, 16)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
        .allowsHitTesting(!blocked).disabled(blocked).accessibilityHidden(blocked)
        if let kind = navigation.activeDrawer {
          Color(rgba: 0x00000035).contentShape(Rectangle())
            .onTapGesture { focus = navigation.closeDrawer() }.zIndex(1)
          KiteDrawer(kind: kind, snapshot: snapshot, navigation: navigation, focus: $focus)
            .frame(width: 512, height: box.size.height - 24)
            .padding(12)
            .disabled(snapshot.modal != nil).accessibilityHidden(snapshot.modal != nil)
            .transition(.move(edge: .trailing).combined(with: .opacity)).zIndex(2)
        }
        if let modal = snapshot.modal {
          Color(rgba: 0x05030699).onTapGesture(perform: dismiss).zIndex(3)
          dialog(modal).frame(maxWidth: .infinity, maxHeight: .infinity).zIndex(4)
        }
        if blocked {
          Button("", action: dismiss).keyboardShortcut(.cancelAction)
            .frame(width: 0, height: 0).opacity(0).allowsHitTesting(false).accessibilityHidden(true)
        }
      }
      .frame(width: box.size.width, height: box.size.height).clipped()
      .animation(motion ? .interpolatingSpring(stiffness: 480, damping: 43) : nil, value: navigation.activeDrawer)
    }
    .environment(\.launcherMotion, motion)
    .environment(\.launcherPalette, p)
    .environment(\.colorScheme, .dark)
    .foregroundStyle(p.textPrimary)
    .font(.inter(14)).buttonStyle(KitePress())
    .onChange(of: navigation.activeDrawer) { _, kind in if kind != nil { focus = .drawerClose } }
    .onChange(of: snapshot.modal?.id) { _, id in
      if id != nil { focus = .modalPrimary }
      else if navigation.activeDrawer != nil { focus = .drawerClose }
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
    Button { navigation.openDrawer(kind, from: target) } label: {
      Group {
        if let icon { KiteIcon(icon, size).frame(width: 40) }
        else { Text(label).font(.inter(13, weight: .semibold)).tracking(-0.15).padding(.horizontal, 16) }
      }
      .frame(height: 40)
      .background(Color(rgba: opaque ? 0x161210FF : 0x161210B3), in: Capsule())
      .overlay(Capsule().strokeBorder(.white.opacity(0.16)))
      .clipShape(Capsule()).contentShape(Capsule())
    }
    .accessibilityLabel(label).help(label).focused($focus, equals: target)
  }

  private var footer: some View {
    HStack(spacing: 12) {
      ForEach([profile.footerDomain, "onmac.io"], id: \.self) { domain in
        Link(domain, destination: URL(string: "https://" + domain)!)
          .font(.inter(13, weight: .bold)).foregroundStyle(p.textPrimary)
        Rectangle().fill(p.textMuted.opacity(0.35)).frame(width: 1, height: 13)
      }
      Button { navigation.openDrawer(.legal, from: .footerLegal) } label: {
        HStack(spacing: 6) { KiteIcon("info", 14); Text("Legal info") }
          .frame(height: 24).contentShape(Rectangle())
      }.focused($focus, equals: .footerLegal)
      Spacer()
      if let version = snapshot.releases.installedVersion { Text("v" + version) }
    }
    .font(.inter(13)).tracking(-0.18).foregroundStyle(p.textMuted).frame(height: 32)
  }

  private func dialog(_ modal: LauncherModal) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(modal.title).font(.inter(20, weight: .semibold)).tracking(-0.55).accessibilityAddTraits(.isHeader)
      let message = Group {
          switch modal.body {
          case .message(let text): Text(text).font(.inter(14)).lineSpacing(4)
          case .log(let lines): Text(lines.joined(separator: "\n")).font(.system(size: 12, design: .monospaced))
          }
      }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
      ViewThatFits(in: .vertical) {
        message.fixedSize(horizontal: false, vertical: true)
        ScrollView { message }.frame(height: 310)
      }
      .frame(maxHeight: 310).fixedSize(horizontal: false, vertical: true).foregroundStyle(p.textMuted)
      HStack(spacing: 10) {
        choice(modal.primaryAction).focused($focus, equals: .modalPrimary)
        if let other = modal.secondaryAction { choice(other).focused($focus, equals: .modalSecondary) }
      }.padding(.top, 12)
    }
    .padding(24).frame(width: modal.id == "log" ? 640 : 392)
    .background(LinearGradient(colors: [Color(rgba: 0x241E22FF), Color(rgba: 0x151215FF)],
                               startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 22))
    .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.18)))
    .shadow(color: .black.opacity(0.5), radius: 40, y: 12)
  }

  private func choice(_ button: LauncherModalButton) -> some View {
    Button(action: button.action) {
      Text(button.title).font(.inter(14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, minHeight: 38)
        .background(button.role == .secondary ? Color.white.opacity(0.075) : p.buttonMid, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.14))).clipShape(Capsule()).contentShape(Capsule())
    }.disabled(!button.enabled).opacity(button.enabled ? 1 : 0.5)
  }
}
