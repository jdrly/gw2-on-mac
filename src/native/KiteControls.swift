// What every part of the Kite launcher draws with: Inter's weights, the icons, the surfaces, the
// buttons with their keyboard focus, and the scroll indicator.
import AppKit
import SwiftUI

extension Font {
  // The weights onmac-io-v2 uses
  enum InterWeight: Int { case regular = 400, text = 450, medium = 500, semibold = 600, title = 650, bold = 700 }

  @MainActor private static let interDescriptor: CTFontDescriptor? = {
    let url = Kit.resources.appendingPathComponent("Fonts/Inter.ttf")
    return (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])?.first
  }()

  // Font.weight() doesn't move the axes of the bundled variable font. Kite draws every size with the
  // text cut (opsz 14), which CoreText would swap for a narrower one as the size grows.
  @MainActor static func inter(_ size: CGFloat, _ weight: InterWeight = .regular) -> Font {
    guard let interDescriptor else { return .system(size: size) }
    let axes = [0x7767_6874: weight.rawValue, 0x6F70_737A: 14]  // wght, opsz
    let descriptor = CTFontDescriptorCreateCopyWithAttributes(interDescriptor, [kCTFontVariationAttribute: axes] as CFDictionary)
    return Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))
  }

  static func barlow(_ size: CGFloat) -> Font { .custom(Kit.displayFont, fixedSize: size) }
}

extension View {
  // A CSS line height: the extra goes between the lines and, by half, above and below them
  func kiteLine(_ height: CGFloat, of size: CGFloat, natural: CGFloat = 1.21) -> some View {
    let extra = height - size * natural
    return lineSpacing(max(0, extra)).padding(.vertical, extra / 2)
  }

  func kiteSurface(radius: CGFloat = 16, fill: Double = 0.063, border: Double = 0.102) -> some View {
    modifier(KiteSurface(radius: radius, fill: fill, border: border))
  }

  // x and y: how far the mark stands outside. Where a card or a list would clip it, it goes inside.
  func kiteFocusMark(radius: CGFloat, x: CGFloat = 3, y: CGFloat = 3) -> some View {
    modifier(KiteFocusMark(radius: radius, x: x, y: y))
  }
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
  // Animations are on, and the window can be seen
  @Entry var launcherMotion = false
  @Entry var windowVisible = true
}

private struct KiteSurface: ViewModifier {
  let radius: CGFloat
  let fill: Double
  let border: Double
  @Environment(\.colorSchemeContrast) private var contrast

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .circular), high = contrast == .increased
    content
      .background(.white.opacity(high ? 0.13 : fill), in: shape)
      .overlay(shape.strokeBorder(.white.opacity(high ? 0.4 : border)))
      .clipShape(shape).contentShape(shape)
      .kiteFocusMark(radius: radius)
  }
}

// Whether the last key or click was a key
@MainActor @Observable
private final class KiteInput {
  static let shared = KiteInput()
  private(set) var keyboard = false

  private init() {
    _ = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { event in
      let key = event.type == .keyDown
      MainActor.assumeIsolated { if Self.shared.keyboard != key { Self.shared.keyboard = key } }
      return event
    }
  }
}

// The accent around the focus while the keyboard is in use. A click also focuses a button, or the
// drawer's Close when it opens one: that isn't marked.
private struct KiteFocusMark: ViewModifier {
  let radius: CGFloat
  let x: CGFloat
  let y: CGFloat
  @Environment(\.isFocused) private var focused

  func body(content: Content) -> some View {
    content
      .overlay {
        if KiteInput.shared.keyboard && focused {
          RoundedRectangle(cornerRadius: radius + max(0, min(x, y)), style: .circular)
            .strokeBorder(LauncherPalette.gw2.accent, lineWidth: 2)
            .padding(.horizontal, -x).padding(.vertical, -y).allowsHitTesting(false)
        }
      }
  }
}

// A button the keyboard reaches without macOS's Full Keyboard Access
struct KiteButton<Label: View>: View {
  let action: @MainActor () -> Void
  @ViewBuilder let label: () -> Label
  @Environment(\.isEnabled) private var enabled

  var body: some View {
    Button(action: action, label: label)
      .focusable(enabled).focusEffectDisabled()
      .onKeyPress(keys: [.space, .return], phases: .down) { _ in
        guard enabled else { return .ignored }
        action()
        return .handled
      }
  }
}

struct KitePress: ButtonStyle {
  var primary = false
  var scales = true
  @Environment(\.isEnabled) private var enabled
  @Environment(\.launcherMotion) private var motion
  @State private var hovering = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .brightness(enabled && hovering ? 0.08 : 0)
      .opacity(configuration.isPressed ? 0.8 : 1)
      .scaleEffect(!motion || !scales ? 1 : configuration.isPressed ? 0.97 : primary && enabled && hovering ? 1.015 : 1)
      .animation(motion ? .easeOut(duration: 0.12) : nil, value: configuration.isPressed)
      .animation(motion ? .easeOut(duration: 0.15) : nil, value: hovering)
      .onHover { hovering = $0 }
      .pointerStyle(enabled ? .link : nil)
  }
}

// Text that opens something: it takes the accent under the pointer and with the keyboard's focus, no box
struct KiteLinkStyle: ButtonStyle {
  var color = LauncherPalette.gw2.textPrimary

  func makeBody(configuration: Configuration) -> some View {
    configuration.label.opacity(configuration.isPressed ? 0.7 : 1).modifier(Hover(color: color))
  }

  private struct Hover: ViewModifier {
    let color: Color
    @Environment(\.launcherMotion) private var motion
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused
    @State private var hovering = false

    func body(content: Content) -> some View {
      content
        .foregroundStyle(enabled && (hovering || KiteInput.shared.keyboard && focused) ? LauncherPalette.gw2.accent : color)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .pointerStyle(enabled ? .link : nil)
        .animation(motion ? .easeOut(duration: 0.14) : nil, value: hovering)
    }
  }
}

struct KiteCheckbox: ToggleStyle {
  func makeBody(configuration: Configuration) -> some View { Box(configuration: configuration) }

  private struct Box: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovering = false

    var body: some View {
      let box = RoundedRectangle(cornerRadius: 4.5, style: .circular)
      KiteButton { configuration.isOn.toggle() } label: {
        HStack(spacing: 7) {
          box.fill(configuration.isOn ? LauncherPalette.gw2.toggleOn : .white.opacity(0.1))
            .overlay(box.strokeBorder(.white.opacity(enabled && hovering ? 0.7 : contrast == .increased ? 0.55 : 0.18)))
            .overlay { if configuration.isOn { KiteIcon("check", 12) } }
            .frame(width: 16, height: 16)
            .kiteFocusMark(radius: 4.5)
          configuration.label.font(.inter(13, .semibold))
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain).opacity(enabled ? 1 : 0.45)
      .onHover { hovering = $0 }
      .pointerStyle(enabled ? .link : nil)
      .accessibilityRepresentation {
        Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.checkbox)
      }
    }
  }
}

// MARK: - Scrolling

struct KiteScrollThumb: Equatable {
  let viewport: CGFloat
  let height: CGFloat
  let top: CGFloat

  init?(viewport: CGFloat, content: CGFloat, offset: CGFloat) {
    guard viewport > 0, content > viewport + 0.5 else { return nil }
    self.viewport = viewport
    height = min(viewport, max(24, viewport * viewport / content))
    top = (viewport - height) * min(1, max(0, offset / (content - viewport)))
  }
}

// A thumb over the content. macOS's own bars take their width from the cards when it always shows them.
struct KiteScrollIndicator: ViewModifier {
  var trailing: CGFloat = 8
  @State private var thumb: KiteScrollThumb?
  @Environment(\.launcherMotion) private var motion
  @Environment(\.colorSchemeContrast) private var contrast

  func body(content: Content) -> some View {
    content
      .scrollIndicators(.never)
      .onScrollGeometryChange(for: KiteScrollThumb?.self) { geometry in
        let insets = geometry.contentInsets
        return KiteScrollThumb(viewport: geometry.containerSize.height,
                               content: geometry.contentSize.height + insets.top + insets.bottom,
                               offset: geometry.contentOffset.y + insets.top)
      } action: { _, value in
        thumb = value
      }
      .overlay(alignment: .topTrailing) {
        if let thumb {
          Capsule(style: .circular).fill(.white.opacity(contrast == .increased ? 0.6 : 0.28))
            .frame(width: 4, height: thumb.height).offset(x: -trailing, y: thumb.top)
            .allowsHitTesting(false).accessibilityHidden(true)
            .transition(.opacity)
        }
      }
      .animation(motion ? .easeOut(duration: 0.14) : nil, value: thumb != nil)
  }
}

// MARK: - Release notes

// One block of the notes, in the drawer and under an update's offer
struct KiteNote: View {
  enum Kind { case heading, bullet, paragraph }
  let kind: Kind
  let text: Text
  private let p = LauncherPalette.gw2

  init(_ kind: Kind, _ text: Text) {
    self.kind = kind
    self.text = text
  }

  var body: some View {
    let line = text.font(.inter(13.5, kind == .heading ? .semibold : .regular)).tracking(-0.14)
      .foregroundStyle(kind == .heading ? p.textPrimary : p.textMuted)
      .kiteLine(19, of: 13.5).fixedSize(horizontal: false, vertical: true)
    switch kind {
    case .heading: line.padding(.top, 4).accessibilityAddTraits(.isHeader)
    case .paragraph: line
    case .bullet:
      HStack(alignment: .top, spacing: 10) {
        Circle().fill(p.accent).frame(width: 5, height: 5).padding(.top, 7).accessibilityHidden(true)
        line
      }
    }
  }
}
