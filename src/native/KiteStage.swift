import SwiftUI

struct KiteStage: View {
  let snapshot: LauncherSnapshot
  let update: UpdateModel?
  let height: CGFloat
  @Environment(\.launcherMotion) private var motion
  @Environment(\.colorSchemeContrast) private var contrast
  private let p = LauncherPalette.gw2

  var body: some View {
    let offer = update?.isOffer == true ? update : nil
    let (stage, actions) = update?.screen(over: snapshot) ?? (snapshot.stage, snapshot.actions)
    let compact = height < 660
    let detailed = !stage.sourceCards.isEmpty || stage.progress != nil || stage.bodyText != nil
      || stage.footnoteText != nil || stage.customContent != nil || offer != nil
    let logoWidth: CGFloat = compact && detailed ? 212 : 364
    let bodyTop: CGFloat = compact && detailed ? 185 : stage.session != nil ? 279 : stage.sourceCards.isEmpty ? 297 : 267
    let actionY = height - 135
    // Two actions stack, 12 pt apart
    let second = actions.hasRepair ? nil : actions.secondary
    let stacked: Bool = if case .busy = actions.primary.kind { stage.progress != nil } else { true }
    let secondY = second != nil && stacked ? actionY - 62 : actionY
    let controlsTop = secondY - (offer == nil ? 0 : 104)
    ZStack(alignment: .topLeading) {
      if let image = Kit.art(LauncherProfile.gw2.artwork.logoResource) {
        Image(nsImage: image).resizable().scaledToFit().frame(width: logoWidth)
          .accessibilityLabel("Guild Wars 2").offset(y: compact && detailed ? 76 : 82)
      }
      status(stage.status, running: stage.session != nil)
        .offset(y: compact && detailed ? 52 : 78)
      ScrollView {
        VStack(alignment: .leading, spacing: compact ? 9 : 14) {
          if let session = stage.session { sessionClock(session.elapsedText) }
          if case .heading(let title, let metric) = stage.header, stage.session == nil {
            HStack {
              Text(title).font(.barlow(34)).tracking(-0.4).kiteLine(37, of: 34, natural: 1.2).accessibilityAddTraits(.isHeader)
              if let metric, stage.progress?.fraction == nil {
                Spacer()
                Text(metric).font(.inter(18, .medium)).monospacedDigit()
              }
            }
          }
          if !stage.sourceCards.isEmpty {
            HStack(spacing: 6) {
              ForEach(stage.sourceCards) { card in
                StageTile(card.title, card.symbolName, selected: card.selected, action: card.select)
                  .disabled(!card.enabled)
              }
            }
          }
          if let text = stage.bodyText {
            Text(text).font(.inter(15, .text)).tracking(-0.18).kiteLine(22, of: 15)
              // (a failure is red in its status dot alone)
              .foregroundStyle(stage.bodyTone == .danger ? p.textMuted : stage.bodyTone.color(in: p))
              .frame(maxWidth: 350, alignment: .leading).padding(.top, -1)
          }
          if let progress = stage.progress, !progress.steps.isEmpty { steps(progress) }
          if let pill = stage.inlinePill, pill.kind != .patchNotes {
            KiteButton { pill.action?() } label: {
              Label(pill.title, systemImage: pill.symbolName ?? "arrow.up.right")
                .font(.inter(13, .semibold)).tracking(-0.2)
                .padding(.horizontal, 14).frame(height: 34).kiteSurface(radius: 17, fill: 0.067, border: 0.141)
            }.disabled(!pill.enabled).opacity(pill.enabled ? 1 : 0.5)
          }
          stage.customContent
          ForEach(stage.summaryChips) { chip in
            if chip.id != "version" || chip.symbolName != "checkmark" {
              Label(chip.text, systemImage: chip.symbolName).font(.inter(13, .medium))
                .foregroundStyle(chip.symbolName == "exclamationmark.triangle" ? p.warning : p.textMuted)
            }
          }
          if let text = stage.footnoteText { Text(text).font(.inter(13)).tracking(-0.15).kiteLine(19, of: 13).foregroundStyle(p.textMuted) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.stageCompact, compact)
        .padding(.horizontal, 4)
      }
      .scrollBounceBehavior(.basedOnSize)
      .modifier(KiteScrollIndicator(trailing: -6))
      .padding(.horizontal, -4)  // (room for the focus mark, which the scroll view would clip)
      .frame(height: max(40, controlsTop - bodyTop - 14))
      .offset(y: bodyTop)
      .id(stage.status.label).transition(.opacity)
      if let offer { updateControls(offer).offset(y: controlsTop) }
      if let second {
        KiteButton(action: second.action) { quiet(second.title, size: stacked ? 19 : 20, height: stacked ? 50 : 52) }
          .disabled(!second.enabled).opacity(second.enabled ? 1 : 0.5).offset(y: secondY)
      }
      if second == nil || stacked { primary(actions.primary, progress: stage.progress).offset(y: actionY) }
    }
    .frame(width: 364, height: height, alignment: .topLeading)
    .animation(motion ? .easeOut(duration: 0.28) : nil, value: stage.status.label)
  }

  private func status(_ status: LauncherStageStatus, running: Bool) -> some View {
    let spinner = status.indicator == .spinner, pulse = status.tone == .good
    return HStack(spacing: 8) {
      TimelineView(.animation(minimumInterval: 1 / 24, paused: !motion || (!spinner && !pulse))) { context in
        let time = motion ? context.date.timeIntervalSinceReferenceDate : 0
        if spinner {
          KiteIcon("loader-circle", 15).foregroundStyle(Color(rgba: 0xFF7466FF))
            .rotationEffect(.degrees(time.truncatingRemainder(dividingBy: 1) * 360))
        } else {
          Circle().fill(status.tone.color(in: p)).frame(width: 7, height: 7)
            .opacity(pulse && motion ? 0.75 + 0.25 * cos(time * 2 * .pi / (running ? 1.6 : 2.8)) : 1)
        }
      }
      Text(status.label.uppercased()).font(.barlow(15)).tracking(1.7)
    }
    .frame(height: 26).accessibilityElement(children: .combine)
    .accessibilityValue(status.badge ?? "")
  }

  private func sessionClock(_ elapsed: String) -> some View {
    let time = elapsed.split(separator: ":").map { $0.count < 2 ? "0" + $0 : String($0) }
    return HStack(spacing: 18) {
      Text((time.count == 2 ? "00:" : "") + time.joined(separator: ":"))
        .font(.inter(22, .medium)).tracking(-0.4).monospacedDigit()
        .frame(width: 96, alignment: .leading).lineLimit(1).minimumScaleFactor(0.75)
      TimelineView(.animation(minimumInterval: 1 / 24, paused: !motion)) { context in
        waveform(motion ? context.date.timeIntervalSinceReferenceDate : 0)
      }
      .frame(width: 250, height: 26).accessibilityHidden(true)
    }.frame(height: 26)
  }

  // Kite's 46 bars, 2.5 pt wide and 3 pt apart. At 0 they stand as drawn there.
  private func waveform(_ time: Double) -> some View {
    let bars: [Double] = [8,12,16,11,9,14,18,22,19,14,10,12,16,13,10,10,14,18,15,12,16,20,23,
                          19,14,9,11,15,19,16,12,13,18,24,20,15,11,9,12,15,12,9,14,19,23,25]
    return Canvas { context, size in
      for (i, bar) in bars.enumerated() {
        let h = time == 0 ? bar : bar * (0.78 + 0.22 * sin(4 * time + Double(i) * 0.7))
        context.fill(Path(roundedRect: CGRect(x: Double(i) * 5.5, y: (size.height - h) / 2, width: 2.5, height: h), cornerRadius: 1.25),
                     with: .color(p.accent.opacity(0.35 + Double(i) * 0.0118)))
      }
    }
  }

  private func steps(_ progress: LauncherProgressBlock) -> some View {
    let left = Array(progress.steps.drop { $0.state == .done })
    // (a fifth step still fits above Cancel)
    return VStack(alignment: .leading, spacing: compactSteps || progress.steps.count > 4 ? 7 : 14) {
      // (the smallest window has room for three: those done make way for the current one)
      ForEach(height < 600 && !left.isEmpty ? left : progress.steps) { step in
        let done = step.state == .done, current = step.state == .current
        HStack(spacing: 11) {
          KiteIcon(done ? "circle-check" : current ? "circle-dot" : "circle", 16)
            .foregroundStyle(done ? p.good : Color(rgba: current ? 0xFF6556FF : 0xA59A98FF))
          Text(step.title).font(.inter(14, current ? .semibold : .medium))
            .foregroundStyle(current ? p.textPrimary : p.textMuted)
        }
        .frame(minHeight: 21)
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? "Done" : current ? "Current" : "Pending")
      }
    }.padding(.top, compactSteps ? 0 : 5)
  }

  private var compactSteps: Bool { height < 660 }

  // Kite's second button: UPDATE TO, LATER, CANCEL
  private func quiet(_ title: String, icon: String? = nil, size: CGFloat = 19, height: CGFloat = 50) -> some View {
    HStack(spacing: 8) {
      if let icon { KiteIcon(icon, 17) }
      Text(title.uppercased()).font(.barlow(size)).tracking(0.65).lineLimit(1).minimumScaleFactor(0.75)
    }
    .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: height)
    .background(Color(rgba: 0x181519BD), in: Capsule(style: .circular))
    .overlay(Capsule(style: .circular).strokeBorder(.white.opacity(contrast == .increased ? 0.45 : 0.21))).contentShape(Capsule(style: .circular))
    .kiteFocusMark(radius: height / 2)
  }

  private func updateControls(_ offer: UpdateModel) -> some View {
    VStack(spacing: 8) {
      HStack(spacing: 20) {
        if let skip = offer.onSkip { KiteButton(action: skip) { Text("Skip This Version") } }
        Spacer()
        if let later = offer.onLater { KiteButton(action: later) { Text("Later") } }
      }
      .buttonStyle(KiteLinkStyle(color: p.textMuted)).font(.inter(13, .medium)).frame(height: 34)
      KiteButton { offer.onInstall?() } label: {
        quiet(offer.restart ? "Restart now" : "Update to \(offer.update?.version ?? "")", icon: offer.restart ? nil : "download")
      }
    }
  }

  @ViewBuilder private func primary(_ action: LauncherPrimaryAction, progress: LauncherProgressBlock?) -> some View {
    switch action.kind {
    case .button(let title, let icon, _, let enabled, let press):
      KiteButton(action: press) {
        HStack(spacing: 8) {
          if let icon { symbol(icon.symbolName) }
          Text(title.uppercased()).font(.barlow(20)).tracking(0.65).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(p.buttonText)
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(LinearGradient(colors: [contrast == .increased ? p.buttonMid : p.buttonTop, p.buttonMid, p.buttonBottom],
                                   startPoint: .top, endPoint: .bottom), in: Capsule(style: .circular))
        .overlay(Capsule(style: .circular).strokeBorder(p.buttonStroke)).clipShape(Capsule(style: .circular)).contentShape(Capsule(style: .circular))
        .shadow(color: p.buttonShadow, radius: 12.5, y: 5)
        .kiteFocusMark(radius: 26)
      }
      .buttonStyle(KitePress(primary: true)).disabled(!enabled).opacity(enabled ? 1 : 0.5)
    case .busy(let label):
      VStack(alignment: .leading, spacing: 13) {
        HStack {
          Text(progress?.detail ?? label).font(.inter(13, .medium)).foregroundStyle(p.textMuted)
            .lineLimit(1).minimumScaleFactor(0.8)
          Spacer(minLength: 4)
          if let f = progress?.fraction { Text("\(Int(f * 100))%").font(.inter(15, .semibold)).tracking(-0.3).monospacedDigit() }
        }.frame(height: 19)
        if let f = progress?.fraction {
          Capsule(style: .circular).fill(.white.opacity(0.14)).overlay(alignment: .leading) {
            Capsule(style: .circular).fill(LinearGradient(colors: [p.buttonMid, Color(rgba: 0xFF5846FF)], startPoint: .leading, endPoint: .trailing))
              .frame(width: 364 * min(1, max(0, f)))
          }
          .frame(height: 7).accessibilityHidden(true)
          .animation(motion ? .linear(duration: 0.1) : nil, value: f)
        }
      }
      .padding(.top, 3).frame(height: 52, alignment: .top)
      .accessibilityElement(children: .combine)
    }
  }

  @ViewBuilder private func symbol(_ name: String) -> some View {
    switch name {
    case "play.fill": KiteIcon("play-fill", 17)
    case "arrow.down.to.line": KiteIcon("download", 17)
    case "arrow.clockwise": KiteIcon("rotate-cw", 17)
    case "arrow.up.right": KiteIcon("arrow-up-right", 17)
    default: Image(systemName: name).font(.system(size: 15, weight: .semibold))
    }
  }
}
