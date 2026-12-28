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
    let bodyTop: CGFloat = compact && detailed ? 185 : stage.session != nil ? 268 : stage.sourceCards.isEmpty ? 297 : 267
    let actionY = height - 135
    let controlsTop = actionY - (offer == nil ? 0 : 104)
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
              Text(title).font(.barlow(34)).tracking(-0.4).accessibilityAddTraits(.isHeader)
              if let metric, stage.progress?.fraction == nil {
                Spacer()
                Text(metric).font(.inter(18, weight: .medium)).monospacedDigit()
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
            Text(text).font(.inter(15)).lineSpacing(4).tracking(-0.18)
              .foregroundStyle(stage.bodyTone.color(in: p))
          }
          if let progress = stage.progress { steps(progress) }
          if let pill = stage.inlinePill, pill.kind != .patchNotes {
            Button { pill.action?() } label: {
              Label(pill.title, systemImage: pill.symbolName ?? "arrow.up.right")
                .padding(.horizontal, 14).frame(height: 34).kiteSurface(radius: 17)
            }.disabled(!pill.enabled).opacity(pill.enabled ? 1 : 0.5)
          }
          stage.customContent
          ForEach(stage.summaryChips) { chip in
            if chip.id != "version" || chip.symbolName != "checkmark" {
              Label(chip.text, systemImage: chip.symbolName).font(.inter(13, weight: .medium))
                .foregroundStyle(chip.symbolName == "exclamationmark.triangle" ? p.warning : p.textMuted)
            }
          }
          if let text = stage.footnoteText { Text(text).foregroundStyle(p.textMuted) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.stageCompact, compact)
      }
      .scrollBounceBehavior(.basedOnSize)
      .frame(height: max(80, controlsTop - bodyTop - 14))
      .offset(y: bodyTop)
      .id(stage.status.label)
      if let offer { updateControls(offer).offset(y: controlsTop) }
      actionBar(actions, progress: stage.progress).offset(y: actionY)
    }
    .frame(width: 364, height: height, alignment: .topLeading)
    .animation(motion ? .easeOut(duration: 0.28) : nil, value: stage.status.label)
  }

  private func status(_ status: LauncherStageStatus, running: Bool) -> some View {
    HStack(spacing: 8) {
      if status.indicator == .spinner {
        KiteIcon("loader-circle", 16).foregroundStyle(p.accent)
          .phaseAnimator(motion ? [0.0, 360.0] : [0.0]) { icon, angle in
            icon.rotationEffect(.degrees(angle))
          } animation: { $0 == 0 ? nil : .linear(duration: 1) }
      } else {
        Circle().fill(status.tone.color(in: p)).frame(width: 7, height: 7)
          .phaseAnimator(motion ? [1.0, 0.55] : [1.0]) { dot, opacity in
            dot.opacity(opacity)
          } animation: { _ in .easeInOut(duration: running ? 0.8 : 1.4) }
      }
      Text(status.label.uppercased()).font(.barlow(15)).tracking(1.7)
    }
    .frame(height: 26).accessibilityElement(children: .combine)
    .accessibilityValue(status.badge ?? "")
  }

  private func sessionClock(_ elapsed: String) -> some View {
    let bars: [CGFloat] = [8,12,16,11,9,14,18,22,19,14,10,12,16,13,10,10,14,18,15,12,16,20,23,
                           19,14,9,11,15,19,16,12,13,18,24,20,15,11,9,12,15,12,9,14,19,23,25]
    let time = elapsed.split(separator: ":").map { $0.count < 2 ? "0" + $0 : String($0) }
    return HStack(spacing: 18) {
      Text((time.count == 2 ? "00:" : "") + time.joined(separator: ":"))
        .font(.inter(22, weight: .medium)).tracking(-0.4).monospacedDigit()
        .frame(width: 96, alignment: .leading).lineLimit(1).minimumScaleFactor(0.75)
      HStack(spacing: 3) {
        ForEach(bars.indices, id: \.self) { i in
          Capsule().fill(p.accent.opacity(0.35 + Double(i) * 0.012)).frame(width: 2.5, height: bars[i])
        }
      }.accessibilityHidden(true)
    }.frame(height: 26)
  }

  private func steps(_ progress: LauncherProgressBlock) -> some View {
    ForEach(progress.steps) { step in
      let done = step.state == .done, current = step.state == .current
      HStack(spacing: 11) {
        KiteIcon(done ? "circle-check" : current ? "circle-dot" : "circle")
          .foregroundStyle(done ? p.good : current ? p.accent : p.textMuted)
        Text(step.title).font(.inter(14, weight: current ? .semibold : .medium))
          .foregroundStyle(current ? p.textPrimary : p.textMuted)
      }
      .accessibilityValue(done ? "Done" : current ? "Current" : "Pending")
    }
  }

  private func updateControls(_ offer: UpdateModel) -> some View {
    VStack(spacing: 8) {
      HStack(spacing: 20) {
        if let skip = offer.onSkip { Button("Skip This Version", action: skip) }
        Spacer()
        if let later = offer.onLater { Button("Later", action: later) }
      }
      .font(.inter(13, weight: .medium)).foregroundStyle(p.textMuted).frame(height: 34)
      Button { offer.onInstall?() } label: {
        HStack(spacing: 8) {
          if !offer.restart { KiteIcon("download", 17) }
          Text(offer.restart ? "RESTART NOW" : "UPDATE TO \(offer.update?.version ?? "")")
            .font(.barlow(19)).tracking(0.65).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, minHeight: 50)
        .background(Color(rgba: 0x181519BD), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.21))).clipShape(Capsule()).contentShape(Capsule())
      }
    }
  }

  private func actionBar(_ bar: LauncherActionBar, progress: LauncherProgressBlock?) -> some View {
    HStack(spacing: 10) {
      if let second = bar.secondary, !bar.hasRepair {
        Button(action: second.action) {
          Text(second.title).font(.inter(14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            .frame(width: second.width, height: 52).kiteSurface(radius: 26)
        }.disabled(!second.enabled).opacity(second.enabled ? 1 : 0.5)
      }
      switch bar.primary.kind {
      case .button(let title, let icon, _, let enabled, let action):
        Button(action: action) {
          HStack(spacing: 8) {
            if let icon {
              switch icon.symbolName {
              case "play.fill": KiteIcon("play-fill", 17)
              case "arrow.down.to.line": KiteIcon("download", 17)
              default: Image(systemName: icon.symbolName)
              }
            }
            Text(title.uppercased()).font(.barlow(20)).tracking(0.65).lineLimit(1).minimumScaleFactor(0.8)
          }
          .foregroundStyle(p.buttonText)
          .frame(maxWidth: .infinity, minHeight: 52)
          .background(LinearGradient(colors: [contrast == .increased ? p.buttonMid : p.buttonTop, p.buttonMid, p.buttonBottom],
                                     startPoint: .top, endPoint: .bottom), in: Capsule())
          .overlay(Capsule().strokeBorder(p.buttonStroke)).clipShape(Capsule()).contentShape(Capsule())
          .shadow(color: p.buttonShadow, radius: 25, y: 5)
        }
        .buttonStyle(KitePress(primary: true)).disabled(!enabled).opacity(enabled ? 1 : 0.5)
      case .busy(let label):
        VStack(alignment: .leading, spacing: 10) {
          HStack {
            Text(progress?.detail ?? label).font(.inter(13, weight: .medium)).foregroundStyle(p.textMuted)
              .lineLimit(2).minimumScaleFactor(0.85)
            Spacer(minLength: 4)
            if let f = progress?.fraction { Text("\(Int(f * 100))%").font(.inter(15, weight: .semibold)).monospacedDigit() }
          }
          if let f = progress?.fraction {
            GeometryReader { track in
              Capsule().fill(.white.opacity(0.14)).overlay(alignment: .leading) {
                Capsule().fill(LinearGradient(colors: [p.buttonMid, Color(rgba: 0xFF5846FF)],
                                              startPoint: .leading, endPoint: .trailing))
                  .frame(width: track.size.width * min(1, max(0, f)))
              }
            }.frame(height: 7).accessibilityHidden(true)
          }
        }.accessibilityElement(children: .combine)
      }
    }.frame(height: 52)
  }
}
