import SwiftUI

struct GW2Stage: View {
  private enum ContentID: Hashable {
    case session
    case logo
    case heading(String)
  }

  private enum PrimaryActionID: Hashable {
    case busy
    case button(String)
  }

  let stage: LauncherStageState
  let actions: LauncherActionBar
  let sessionStart: Date?
  let windowVisible: Bool
  let moving: Bool
  let decorativeMoving: Bool
  let reducedMotion: Bool
  // the window's height: below 660 pt the logo shrinks to leave room for the text
  let height: CGFloat
  @FocusState private var buttonFocus: String?
  @Environment(\.colorSchemeContrast) private var contrast
  private let palette = LauncherPalette.gw2

  private var compact: Bool { height < 660 }
  private var detailed: Bool { stage.session == nil && (stage.header != .logo || stage.bodyText != nil || stage.footnoteText != nil) }
  private var small: Bool { compact && detailed }
  // The logo's top left is empty at its full size, and the status stands there
  private var headerHeight: CGFloat { small ? 125 : stage.session != nil ? 219 : stage.sourceCards.isEmpty ? 237 : 207 }

  static func sessionElapsedText(fallback: String, start: Date?, at date: Date) -> String {
    guard let start else { return fallback }
    return GW2Motion.elapsed(date.timeIntervalSince(start) + 1e-5)
  }

  private var motion: Animation? { moving ? .easeInOut(duration: 0.22) : nil }
  private var reveal: AnyTransition { moving ? .opacity.combined(with: .offset(y: 5)) : .identity }

  private var contentID: ContentID {
    switch stage.header {
    case .logo: stage.session != nil ? .session : .logo
    case .heading(let title, _): .heading(title)
    }
  }

  private var primaryActionID: PrimaryActionID {
    switch actions.primary.kind {
    case .busy: .busy
    case .button(let label, _, _, _, _): .button(label)
    }
  }

  private var isActivelyWorking: Bool {
    stage.status.indicator == .spinner || stage.progress != nil
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ZStack(alignment: .topLeading) {
        if let logo = Kit.art(LauncherProfile.gw2.artwork.logoResource) {
          Image(nsImage: logo).resizable().scaledToFit()
            .frame(width: small ? 212 : 364)
            .offset(y: small ? 16 : 22).accessibilityHidden(true)
        }
        statusRow.offset(y: small ? -8 : 18)
      }
      .frame(height: headerHeight, alignment: .top)
      content.id(contentID).transition(reveal)
      actionBar.frame(height: actions.secondary == nil ? 52 : 114)
        .id(primaryActionID).transition(reveal)
    }
    .animation(motion, value: stage.status.label)
    .animation(motion, value: contentID)
    .animation(motion, value: primaryActionID)
    .animation(motion, value: actions.secondary?.title)
    .animation(motion, value: stage.progress?.steps)
  }

  private var statusRow: some View {
    HStack(spacing: 8) {
      marker
      Text(stage.status.label.uppercased()).font(.custom(Kit.displayFont, fixedSize: 15)).tracking(1.7)
        .lineLimit(1)
      if reducedMotion && isActivelyWorking {
        Spacer(minLength: 8)
        Text("IN PROGRESS")
          .font(.custom(Kit.displayFont, fixedSize: 12)).tracking(1.1)
          .foregroundStyle(palette.accent)
          .padding(.horizontal, 9).frame(height: 20)
          .background(Capsule().fill(palette.accent.opacity(0.14)))
          .overlay(Capsule().strokeBorder(palette.accent.opacity(0.45), lineWidth: 1))
          .fixedSize()
      }
    }
    .id(stage.status.label).transition(.opacity)
    .frame(height: 26)
    .accessibilityElement(children: .combine).accessibilityLabel(stage.status.label)
    .accessibilityValue(stage.status.badge ?? "")
  }

  @ViewBuilder
  private var content: some View {
    if let session = stage.session {
      HStack(spacing: 16) {
        SessionClock(fallbackText: session.elapsedText, sessionStart: sessionStart,
                     windowVisible: windowVisible, motion: motion)
        TimelineView(.animation(minimumInterval: 1 / 24, paused: !decorativeMoving)) { context in
          waveform(time: decorativeMoving ? context.date.timeIntervalSinceReferenceDate : 0)
        }.frame(height: 28).accessibilityHidden(true)
      }
      Spacer(minLength: 0)
    } else {
      ScrollView {
        details.fixedSize(horizontal: false, vertical: true)
          // (room for the focus rings, which the scroll view would clip)
          .padding(.horizontal, 4).padding(.trailing, 6).padding(.vertical, 4)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .scrollBounceBehavior(.basedOnSize)
      .modifier(GW2ScrollIndicator(trailing: 1))
      .padding(.horizontal, -4).padding(.top, small ? 3 : 0).padding(.bottom, 10)
    }
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: compact ? 9 : 14) {
      if case .heading(let title, _) = stage.header {
        Text(title).font(.custom(Kit.displayFont, fixedSize: 34)).tracking(-0.4)
          .accessibilityAddTraits(.isHeader)
      }
      if !stage.sourceCards.isEmpty {
        HStack(spacing: 6) {
          ForEach(stage.sourceCards) { card in
            GW2Tile(card.title, card.symbolName, selected: card.selected, action: card.select).disabled(!card.enabled)
          }
        }
      }
      if let text = stage.bodyText {
        Text(verbatim: text).font(.inter(15)).lineSpacing(4).foregroundStyle(stage.bodyTone.color(in: palette))
          .textSelection(.enabled)
      }
      if let progress = stage.progress, !progress.steps.isEmpty { steps(progress.steps) }
      if let pill = stage.inlinePill, let action = pill.action {
        GW2FocusableButton(action: action) {
          HStack(spacing: 7) {
            if let symbol = pill.symbolName { Image(systemName: symbol).accessibilityHidden(true) }
            Text(pill.title)
          }
        }
        .buttonStyle(GW2PillStyle(focused: buttonFocus == "pill")).focused($buttonFocus, equals: "pill")
        .disabled(!pill.enabled)
      }
      stage.customContent.environment(\.stageCompact, compact)
      ForEach(stage.summaryChips) { chip in
        let warns = chip.symbolName == "exclamationmark.triangle"
        HStack(spacing: 7) {
          Image(systemName: chip.symbolName).accessibilityHidden(true)
          Text(chip.text)
        }
        .font(.inter(13, .medium)).foregroundStyle(warns ? palette.warning : palette.textMuted)
      }
      if let text = stage.footnoteText {
        Text(verbatim: text).font(.inter(13)).lineSpacing(3).foregroundStyle(palette.textMuted)
      }
    }
  }

  // Below a text, and in the smallest window, there is room for three steps: those that are done make
  // way for the current one.
  private func steps(_ steps: [LauncherProgressStep]) -> some View {
    let left = Array(steps.drop { $0.state == .done })
    return VStack(alignment: .leading, spacing: compact ? 5 : steps.count > 4 ? 7 : 14) {
      ForEach((height < 600 || stage.bodyText != nil) && !left.isEmpty ? left : steps) { step in
        HStack(spacing: 12) {
          stepMarker(step.state)
            .id(step.state).transition(.scale(scale: 0.7).combined(with: .opacity))
          Text(step.title).font(.inter(14, step.state == .current ? .medium : .regular))
        }
        .foregroundStyle(step.state == .current ? palette.textPrimary : palette.textMuted)
        .accessibilityElement(children: .combine)
        .accessibilityValue(String(describing: step.state))
        .transition(reveal)
      }
    }
  }

  @ViewBuilder
  private var marker: some View {
    if stage.status.indicator == .spinner {
      GW2Spinner(size: 14)
    } else if stage.status.tone == .good && stage.session != nil && decorativeMoving {
      TimelineView(.animation(minimumInterval: 1 / 24, paused: false)) { context in
        let time = context.date.timeIntervalSinceReferenceDate
        Circle().fill(stage.status.tone.color(in: palette)).frame(width: 7, height: 7)
          .opacity(0.75 + 0.25 * cos(time * 2 * .pi / 1.6))
      }
      .accessibilityHidden(true)
    } else {
      Circle().fill(stage.status.tone.color(in: palette)).frame(width: 7, height: 7)
        .accessibilityHidden(true)
    }
  }

  private func waveform(time: Double) -> some View {
    Canvas { context, size in
      for (i, bar) in GW2Motion.bars.enumerated() {
        let factor = time == 0 ? 1 : 0.78 + 0.22 * sin(4 * time + Double(i) * 0.7)
        let h = Double(bar) * factor
        let rect = CGRect(x: Double(i) * (size.width - 2) / 45, y: (size.height - h) / 2, width: 2, height: h)
        context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(palette.accent.opacity(0.45 + Double(i) / 100)))
      }
    }
  }

  @ViewBuilder
  private func stepMarker(_ state: StepState) -> some View {
    switch state {
    case .done: GW2Icon("circle-check", 15).foregroundStyle(palette.good)
    case .current: GW2Icon("circle-dot", 15).foregroundStyle(palette.accent)
    case .pending: GW2Icon("circle", 15)
    case .failed: Image(systemName: "xmark.circle").foregroundStyle(palette.danger)
    }
  }

  private func progressBar(_ progress: LauncherProgressBlock) -> some View {
    VStack(spacing: 9) {
      HStack {
        if let detail = progress.detail {
          Text(detail).font(.inter(13)).foregroundStyle(palette.textMuted).lineLimit(1)
            .monospacedDigit().contentTransition(.numericText())
        } else if reducedMotion && progress.fraction == nil {
          Text("Working…").font(.inter(13)).foregroundStyle(palette.textMuted).lineLimit(1)
        }
        Spacer()
        if let fraction = progress.fraction {
          Text(fraction, format: .percent.precision(.fractionLength(0))).font(.inter(15, .medium))
            .monospacedDigit().contentTransition(.numericText(value: fraction))
        }
      }.frame(height: 20)
      if let fraction = progress.fraction {
        let clamped = min(1, max(0, fraction))
        Capsule().fill(.white.opacity(0.16)).frame(height: 6)
          .overlay(alignment: .leading) {
            GeometryReader { proxy in
              Capsule().fill(LinearGradient(colors: [palette.buttonMid, palette.accent],
                                            startPoint: .leading, endPoint: .trailing))
                .frame(width: proxy.size.width * clamped)
                .animation(moving ? .linear(duration: 0.15) : nil, value: clamped)
            }
          }
          .accessibilityElement().accessibilityLabel("Progress").accessibilityValue(Text(clamped, format: .percent))
      } else if reducedMotion {
        Capsule().fill(.white.opacity(0.16)).frame(height: 6)
          .overlay(alignment: .leading) {
            GeometryReader { proxy in
              Capsule().fill(LinearGradient(colors: [palette.buttonMid, palette.accent],
                                            startPoint: .leading, endPoint: .trailing))
                .frame(width: proxy.size.width * 0.35)
                .offset(x: proxy.size.width * 0.15)
            }
          }
          .accessibilityElement().accessibilityLabel("Progress").accessibilityValue("In progress")
      }
    }
  }

  @ViewBuilder
  private var actionBar: some View {
    switch actions.primary.kind {
    case .busy:
      VStack(spacing: 12) {
        if let progress = stage.progress { progressBar(progress).frame(height: 52) } else { Color.clear.frame(height: 52) }
        if let secondary = actions.secondary { secondaryButton(secondary) }
      }
    case .button(let title, let icon, _, let enabled, let action):
      VStack(spacing: 12) {
        if let secondary = actions.secondary { secondaryButton(secondary) }
        GW2FocusableButton(action: action) {
          HStack(spacing: 8) {
            if let icon { GW2Icon(icon.symbolName) }
            Text(title.uppercased())
          }
        }
        .buttonStyle(StageButton(primary: true, moving: moving, focused: buttonFocus == "primary"))
        .focused($buttonFocus, equals: "primary")
        .disabled(!enabled)
      }
    }
  }

  private func secondaryButton(_ action: LauncherSecondaryAction) -> some View {
    GW2FocusableButton(action: action.action) {
      HStack(spacing: 6) {
        if action.title.hasPrefix("Update to ") { GW2Icon("download") }
        Text(action.title.uppercased())
      }
    }
    .buttonStyle(StageButton(primary: false, moving: moving, focused: buttonFocus == "secondary"))
    .focused($buttonFocus, equals: "secondary")
    .disabled(!action.enabled)
  }
}

private struct SessionClock: View {
  let fallbackText: String
  let sessionStart: Date?
  let windowVisible: Bool
  let motion: Animation?

  var body: some View {
    if let sessionStart, windowVisible {
      TimelineView(.periodic(from: sessionStart, by: 1)) { context in
        elapsedLabel(GW2Stage.sessionElapsedText(fallback: fallbackText, start: sessionStart, at: context.date))
      }
    } else {
      elapsedLabel(GW2Stage.sessionElapsedText(fallback: fallbackText, start: sessionStart, at: Date()))
    }
  }

  private func elapsedLabel(_ text: String) -> some View {
    Text(text).font(.inter(22, .medium)).monospacedDigit().tracking(-0.4)
      .lineLimit(1).minimumScaleFactor(0.75).frame(width: 96, alignment: .leading)
      .contentTransition(.numericText()).animation(motion, value: text)
      .accessibilityLabel("Elapsed time").accessibilityValue(text)
  }
}

private struct StageButton: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  @Environment(\.launcherInteractionBlocked) private var blocked
  @Environment(\.colorSchemeContrast) private var contrast
  let primary: Bool
  let moving: Bool
  let focused: Bool
  private let palette = LauncherPalette.gw2

  func makeBody(configuration: Configuration) -> some View {
    let interactive = enabled && !blocked
    GW2HoverBox { hovered in
      let hovering = hovered && interactive
      let secondaryFill = Color(rgba: hovering ? 0x2B2629D9 : 0x181519BD)
      let secondaryStroke = Color.white.opacity(contrast == .increased ? (hovering ? 0.55 : 0.45) : (hovering ? 0.34 : 0.22))
      configuration.label.font(.custom(Kit.displayFont, fixedSize: primary ? 20 : 19)).tracking(0.65)
        .lineLimit(1).minimumScaleFactor(0.65).foregroundStyle(.white)
        .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: primary ? 52 : 50)
        .background {
          if primary {
            Capsule().fill(LinearGradient(colors: [palette.buttonTop, palette.buttonMid, palette.buttonBottom],
                                          startPoint: .top, endPoint: .bottom))
              .shadow(color: palette.buttonShadow, radius: 16, y: 6)
          } else { Capsule().fill(secondaryFill) }
        }
        .brightness(primary && hovering ? 0.04 : 0)
        .overlay(Capsule().strokeBorder(primary ? palette.buttonStroke : secondaryStroke))
        .contentShape(Capsule())
        .gw2FocusRing(focused, in: Capsule(), inset: primary ? -3 : 0)
        .scaleEffect(moving && configuration.isPressed ? 0.97 : (primary && moving && hovering ? 1.015 : 1))
        .animation(moving ? .easeOut(duration: 0.13) : nil, value: hovering)
        .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.55)
    }
  }
}
