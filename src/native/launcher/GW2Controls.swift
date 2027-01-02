import SwiftUI

private enum LauncherMovingKey: EnvironmentKey {
  static let defaultValue = false
}

private enum LauncherReducedMotionKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  var launcherMoving: Bool {
    get { self[LauncherMovingKey.self] }
    set { self[LauncherMovingKey.self] = newValue }
  }

  var launcherReducedMotion: Bool {
    get { self[LauncherReducedMotionKey.self] }
    set { self[LauncherReducedMotionKey.self] = newValue }
  }
}

extension Font {
  enum InterWeight: Int, Hashable { case regular = 400, medium = 500, semibold = 600, bold = 700 }

  private struct InterKey: Hashable {
    let size: CGFloat
    let weight: InterWeight
  }

  @MainActor private static let interDescriptor: CTFontDescriptor? = {
    let url = Kit.resources.appendingPathComponent("Fonts/Inter.ttf")
    return (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])?.first
  }()

  @MainActor private static var interCache = [InterKey: Font]()

  @MainActor static func inter(_ size: CGFloat, _ weight: InterWeight = .regular) -> Font {
    let key = InterKey(size: size, weight: weight)
    if let cached = interCache[key] { return cached }
    guard let interDescriptor else { return .system(size: size, weight: weight == .regular ? .regular : .medium) }
    // wght and opsz: Inter's optical size stays the text cut at every size
    let variations: [NSNumber: CGFloat] = [
      0x77676874 as NSNumber: CGFloat(weight.rawValue),
      0x6f70737a as NSNumber: 14,
    ]
    let attributes = [kCTFontVariationAttribute: variations] as CFDictionary
    let descriptor = CTFontDescriptorCreateCopyWithAttributes(interDescriptor, attributes)
    let font = Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))
    interCache[key] = font
    return font
  }
}

// One of src/art's icons, or else the SF Symbol of that name
struct GW2Icon: View {
  let name: String
  let size: CGFloat

  init(_ name: String, _ size: CGFloat = 17) {
    self.name = name
    self.size = size
  }

  var body: some View {
    Group {
      if let image = Kit.art(name + ".svg") {
        Image(nsImage: image).renderingMode(.template).resizable()
      } else {
        Image(systemName: name).font(.system(size: size * 0.9, weight: .semibold))
      }
    }
    .frame(width: size, height: size).accessibilityHidden(true)
  }
}

struct GW2FocusableButton<Label: View>: View {
  let action: @MainActor () -> Void
  @ViewBuilder let label: () -> Label
  @Environment(\.isEnabled) private var enabled
  @Environment(\.launcherInteractionBlocked) private var blocked

  var body: some View {
    let interactive = enabled && !blocked
    Button(action: action, label: label)
      .focusable(interactive).focusEffectDisabled()
      .onKeyPress(keys: [.space, .return], phases: .down) { _ in
        guard interactive else { return .ignored }
        action()
        return .handled
      }
  }
}

// Text that acts as a link: only its color changes under the pointer.
struct GW2LinkStyle: ButtonStyle {
  let focused: Bool
  var muted = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label.opacity(configuration.isPressed ? 0.7 : 1).modifier(Hover(focused: focused, muted: muted))
  }

  private struct Hover: ViewModifier {
    let focused: Bool
    let muted: Bool
    @Environment(\.launcherMoving) private var moving
    @Environment(\.isEnabled) private var enabled
    @Environment(\.launcherInteractionBlocked) private var blocked
    @Environment(\.keyboardNavigation) private var keyboardNavigation
    @State private var hovered = false

    func body(content: Content) -> some View {
      let interactive = enabled && !blocked
      let palette = LauncherPalette.gw2
      content
        .foregroundStyle(hovered && interactive || focused && keyboardNavigation ? palette.accent
          : muted ? palette.textMuted : palette.textPrimary)
        .contentShape(Rectangle())
        .pointerStyle(interactive ? .link : .default)
        .gw2FocusRing(focused, in: RoundedRectangle(cornerRadius: 6, style: .continuous), inset: -4)
        .opacity(enabled ? 1 : 0.45)
        .onHover { hovered = $0 }
        .animation(moving ? .easeOut(duration: 0.14) : nil, value: hovered)
    }
  }
}

struct GW2TextButton: View {
  let title: String
  let icon: String
  var muted = false
  let action: @MainActor () -> Void
  @FocusState private var focused: Bool

  var body: some View {
    GW2FocusableButton(action: action) {
      HStack(spacing: 6) { GW2Icon(icon, 14); Text(title) }.font(.inter(13, .medium))
    }
    .buttonStyle(GW2LinkStyle(focused: focused, muted: muted)).focused($focused)
  }
}

struct GW2PillStyle: ButtonStyle {
  var width: CGFloat? = nil
  var destructive = false
  var busy = false
  var focused = false

  @Environment(\.isEnabled) private var enabled
  @Environment(\.launcherInteractionBlocked) private var blocked
  @Environment(\.colorSchemeContrast) private var contrast
  private let palette = LauncherPalette.gw2

  func makeBody(configuration: Configuration) -> some View {
    let interactive = enabled && !blocked
    GW2HoverBox { hovered in
      let hovering = hovered && interactive
      let fill: Color = destructive
        ? palette.danger.opacity(configuration.isPressed ? 0.26 : hovering ? 0.20 : 0.12)
        : Color.white.opacity(configuration.isPressed ? 0.16 : hovering ? 0.12 : 0.065)
      let stroke: Color = destructive
        ? palette.danger.opacity(contrast == .increased ? 0.72 : hovering ? 0.58 : 0.42)
        : Color.white.opacity(contrast == .increased ? 0.36 : hovering ? 0.28 : 0.16)
      configuration.label
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(destructive ? palette.danger : palette.textPrimary)
        .lineLimit(1)
        .padding(.horizontal, LauncherShellMetrics.settingsButtonHorizontalInset)
        .frame(width: width, height: LauncherShellMetrics.settingsButtonHeight, alignment: .center)
        .background(Capsule().fill(fill))
        .overlay(Capsule().strokeBorder(stroke, lineWidth: 1))
        .gw2FocusRing(focused, in: Capsule())
        .opacity(enabled ? 1 : busy ? 0.85 : 0.45)
        .contentShape(Capsule())
    }
  }
}

// Turns only in a visible window with motion on, and only on the page in front.
struct GW2Spinner: View {
  let size: CGFloat
  var active = true

  @Environment(\.launcherMoving) private var moving
  @Environment(\.launcherReducedMotion) private var reducedMotion
  @Environment(\.launcherInteractionBlocked) private var blocked
  private let palette = LauncherPalette.gw2

  static func turns(active: Bool, moving: Bool, blocked: Bool, reducedMotion: Bool) -> Bool {
    !reducedMotion && active && moving && !blocked
  }

  var body: some View {
    Group {
      if reducedMotion {
        ZStack {
          Circle().fill(palette.accent.opacity(0.22))
          Circle().strokeBorder(palette.accent, lineWidth: 1.5)
          Circle().fill(palette.accent).frame(width: max(4, size * 0.36), height: max(4, size * 0.36))
        }
        .frame(width: size, height: size)
      } else if Self.turns(active: active, moving: moving, blocked: blocked, reducedMotion: reducedMotion) {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: false)) { context in
          GW2Icon("loader-circle", size)
            .rotationEffect(.degrees(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) * 360))
        }
      } else {
        GW2Icon("loader-circle", size)
      }
    }
    .foregroundStyle(palette.accent).accessibilityHidden(true)
  }
}

// A settings row's controls share one focus, so a question gives it back to the row it came from.
struct GW2SwitchStyle: ToggleStyle {
  let id: String
  let focus: FocusState<String?>.Binding

  func makeBody(configuration: Configuration) -> some View {
    Switch(configuration: configuration, id: id, focus: focus)
  }

  private struct Switch: View {
    let configuration: ToggleStyleConfiguration
    let id: String
    let focus: FocusState<String?>.Binding
    @Environment(\.launcherMoving) private var moving
    @Environment(\.isEnabled) private var enabled
    @Environment(\.launcherInteractionBlocked) private var blocked
    @State private var hovered = false

    var body: some View {
      let hovering = hovered && enabled && !blocked
      GW2FocusableButton { configuration.isOn.toggle() } label: {
        Capsule()
          .fill(configuration.isOn ? LauncherPalette.gw2.toggleOn : Color.white.opacity(hovering ? 0.25 : 0.18))
          .brightness(configuration.isOn && hovering ? 0.06 : 0)
          .frame(width: 40, height: 22)
          .overlay(alignment: configuration.isOn ? .trailing : .leading) {
            Circle().fill(.white).frame(width: 18, height: 18)
              .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1).padding(2)
          }
          .gw2FocusRing(focus.wrappedValue == id, in: Capsule(), inset: -3)
          .opacity(enabled ? 1 : 0.45)
          .contentShape(Capsule())
      }
      .buttonStyle(.plain)
      .focused(focus, equals: id)
      .onHover { hovered = $0 }
      .animation(moving ? .easeOut(duration: 0.12) : nil, value: configuration.isOn)
      .accessibilityRepresentation {
        Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
      }
    }
  }
}

struct GW2CheckboxStyle: ToggleStyle {
  func makeBody(configuration: Configuration) -> some View {
    Checkbox(configuration: configuration)
  }

  private struct Checkbox: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.isEnabled) private var enabled
    @Environment(\.launcherInteractionBlocked) private var blocked
    @Environment(\.colorSchemeContrast) private var contrast
    @FocusState private var focused: Bool
    @State private var hovered = false

    var body: some View {
      let box = RoundedRectangle(cornerRadius: 4.5, style: .continuous)
      let border = contrast == .increased ? 0.55 : 0.18
      GW2FocusableButton { configuration.isOn.toggle() } label: {
        HStack(alignment: .top, spacing: 7) {
          box.fill(configuration.isOn ? LauncherPalette.gw2.toggleOn : Color.white.opacity(0.10))
            .overlay(box.strokeBorder(.white.opacity(hovered && enabled && !blocked ? 0.7 : border)))
            .overlay {
              if configuration.isOn {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
              }
            }
            .frame(width: 16, height: 16)
          configuration.label.font(.inter(13)).multilineTextAlignment(.leading)
        }
        .gw2FocusRing(focused, in: RoundedRectangle(cornerRadius: 6, style: .continuous), inset: -3)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .focused($focused)
      .opacity(enabled ? 1 : 0.45)
      .onHover { hovered = $0 }
      .accessibilityRepresentation {
        Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.automatic)
      }
    }
  }
}

struct GW2Dropdown: View {
  let id: String
  let title: String
  let options: [LauncherMenuOption]
  let selection: String
  let enabled: Bool
  let focus: FocusState<String?>.Binding
  let select: @MainActor (String) -> Void
  @EnvironmentObject private var navigation: LauncherNavigationState
  @Environment(\.launcherInteractionBlocked) private var blocked
  @Environment(\.colorSchemeContrast) private var contrast
  @State private var hovered = false

  var body: some View {
    let open = navigation.settingsMenuID == id
    let available = enabled && !blocked
    let hovering = hovered && available
    // A value this app doesn't offer (an older or a newer version's) is shown as it is.
    let label = options.first { $0.id == selection }?.label ?? selection
    let width = LauncherButtonWidthMeasurer.uniformWidth(
      for: options.map { LauncherButtonMeasurement(label: $0.label, extraContentWidth: 48) }, minimum: 148)
    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
    let border = Color.white.opacity(contrast == .increased ? 0.4 : hovering ? 0.28 : 0.14)
    GW2FocusableButton { navigation.settingsMenuID = id } label: {
      HStack(spacing: 8) {
        Text(label).lineLimit(1)
        Spacer(minLength: 0)
        Image(systemName: "chevron.down").font(.system(size: 11, weight: .medium))
      }
      .font(.inter(14, .medium)).padding(.horizontal, 12).frame(width: width, height: 32)
      .background(.white.opacity(hovering || open ? 0.12 : 0.06), in: shape)
      .overlay(shape.strokeBorder(open ? LauncherPalette.gw2.accent : border))
      .gw2FocusRing(focus.wrappedValue == id, in: shape)
      .contentShape(shape)
    }
    .buttonStyle(.plain).focused(focus, equals: id)
    .disabled(!enabled).opacity(enabled ? 1 : 0.45)
    .onHover { hovered = $0 }
    .accessibilityLabel(title).accessibilityValue(label)
    .anchorPreference(key: LauncherMenuAnchor.self, value: .bounds) { bounds in
      open && available ? .init(id: id, bounds: bounds, options: options, selectionID: selection, onSelect: select) : nil
    }
    .onChange(of: open) { _, open in if !open, available { focus.wrappedValue = id } }
    .onChange(of: available) { _, available in if open, !available { navigation.settingsMenuID = nil } }
    .onDisappear { if navigation.settingsMenuID == id { navigation.settingsMenuID = nil } }
  }
}
