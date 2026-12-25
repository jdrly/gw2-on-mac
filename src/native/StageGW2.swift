// The launcher kit's stage for GW2 on Mac: what its status, texts and buttons are for the state of
// Installer, its session, GameSettings and LogCollector. Every button is one of their own actions or
// PanelFlow's question before it. LauncherHostGW2.swift shows it.

import AppKit
import SwiftUI

@MainActor
struct GW2Stage {
  let flow: PanelFlow
  let settings: GameSettings
  let logs: LogCollector
  let navigation: LauncherNavigationState
  // where the app was opened from (AppPlace.verdict): only from a place it can stay in does it install
  var place = AppPlace.fine

  // Which update rows Settings has (nil: what this build and Sparkle can do)
  var updateRows: (check: Bool, automatic: Bool)?

  typealias Screen = (stage: LauncherStageState, actions: LauncherActionBar)
  private var installer: Installer { flow.installer }

  func snapshot(legal: LauncherLegalModel, releases: LauncherReleasesModel) -> LauncherSnapshot {
    let screen = screen
    return LauncherSnapshot(stage: screen.stage, actions: screen.actions, settings: settingsModel,
                            legal: legal, releases: releases, modal: modal, notice: notice)
  }

  var screen: Screen {
    if let reason = place.message(appName: appName) {
      return stopped("Move the app first", reason, .button("Quit") { NSApp.terminate(nil) })
    }
    guard installer.loaded else {
      return (LauncherStageState(status: .init(indicator: .spinner, label: "Checking this Mac"), header: .logo),
              LauncherActionBar(primary: .busy("Checking this Mac…")))
    }
    if installer.gated { return gate }
    if !installer.appleSilicon {
      return stopped("Not for this Mac", installer.installBlocker ?? "", .button("Install", enabled: false) {})
    }
    switch installer.panel {
    case .choose: return choose
    case .installing: return installing
    case .ready: return ready
    case .starting: return starting(installer.session ?? .init(fromPlay: false))
    case .playing: return playing(installer.session ?? .init(fromPlay: false))
    case .rolledBack: return rolledBack
    }
  }

  // MARK: This Mac can't

  private func stopped(_ title: String, _ reason: String, _ primary: LauncherPrimaryAction,
                       footnote: String? = nil, secondary: LauncherSecondaryAction? = nil) -> Screen {
    (LauncherStageState(status: .init(label: "Can't run here", tone: .danger), header: .heading(title),
                        bodyText: reason, footnoteText: footnote),
     LauncherActionBar(primary: primary, secondary: secondary))
  }

  // Below the engine's macOS: this macOS's fallback release or Quit, nothing else (docs/adr/0040)
  private var gate: Screen {
    let version = installer.fallbackVersion, dmg = installer.fallbackDMG
    let needs = installer.status["macos_min"] ?? "27.0"
    return stopped(
      "Needs macOS \(needs)",
      "\(appName) \(installer.appVersion) requires macOS \(needs) or later, and this Mac has macOS "
        + "\(installer.status["macos"] ?? "?"). Use \(appName) \(version) on this macOS instead, or update macOS "
        + "in System Settings › General › Software Update.",
      .button("Download \(version)", icon: .init("arrow.down.to.line"), enabled: dmg != nil) {
        if let dmg { NSWorkspace.shared.open(dmg) }
      },
      footnote: "Once it's downloaded: quit this app, open the file, drag \(appName) to Applications and choose Replace.",
      secondary: .init(title: "Quit") { NSApp.terminate(nil) })
  }

  // MARK: Install

  private var choose: Screen {
    let cards: [(Installer.Route, String, String)] = [
      (.steam, "Steam", "bag"), (.arenanet, "ArenaNet", "arrow.down.circle"), (.existing, "My files", "externaldrive"),
    ]
    let hint: String? = switch installer.route {
    case .steam: "Downloads Steam from Valve. Sign in there and install Guild Wars 2."
    case .arenanet:
      installer.downloadSetup ? "Downloads the whole game from ArenaNet. Sign in when you play."
        : "Opens ArenaNet's installer, which downloads the game."
    case .existing: nil
    }
    let free = Installer.gigabytes(installer.diskFree)
    let disk = installer.diskLow
      ? LauncherSummaryChip(id: "disk", symbolName: "exclamationmark.triangle",
                            text: "\(free) free, needs \(Installer.gigabytes(installer.diskNeeded))")
      : LauncherSummaryChip(id: "disk", symbolName: "internaldrive",
                            text: installer.diskFree > 0 ? "\(free) free" : "Disk space unknown")
    let failed = result?.failed == true
    let paused = installer.downloadPaused && installer.route == .arenanet && installer.downloadSetup
    let bytes = Int64(installer.status["game_bytes"] ?? "") ?? 0
    let soFar = "\(Installer.gigabytes(bytes)) downloaded so far. Resume picks it up where it stopped."
    let install: LauncherPrimaryAction = .button(paused ? "Resume" : "Install", icon: .init("arrow.down.to.line"),
                                                 enabled: !installer.isBusy, action: flow.askInstall)
    return (LauncherStageState(
              status: failed ? .init(label: "Stopped", tone: .danger)
                : paused ? .init(indicator: .dash, label: "Paused", tone: .warning, badge: "ArenaNet")
                : .init(indicator: .dash, label: "Not installed", tone: .muted),
              header: .heading("Install from"),
              bodyText: failed ? result?.text : paused ? soFar : installer.downloadPaused ? hint : result?.text ?? hint,
              bodyTone: failed ? .danger : .muted,
              summaryChips: [.init(id: "macos", symbolName: "checkmark", text: "macOS \(installer.status["macos"] ?? "?")"), disk],
              sourceCards: cards.map { route, title, symbol in
                LauncherSourceCard(id: route.rawValue, title: title, symbolName: symbol, selected: installer.route == route) {
                  installer.route = route
                }
              },
              customContent: extras(route: installer.route)),
            // (what is there of a paused install can be repaired or removed)
            installer.downloadPaused ? withSetup(install) : LauncherActionBar(primary: install))
  }

  private var installing: Screen {
    let phase = installer.phase, failed = result?.failed == true
    let waiting = phase == .waitingForOld || phase == .waitingForEngine
    let stalled = phase == .waitingForGame && installer.downloadNeedsSteam

    let title: String
    if installer.moving {
      title = "Moving from 0.1"
    } else {
      switch installer.operation {
      case .uninstall: title = "Uninstalling"
      case .repair: title = installer.updatingEngine ? "Updating engine" : "Repairing"
      default: title = "Installing"
      }
    }

    let status: LauncherStageStatus
    if failed {
      status = .init(label: "Stopped", tone: .danger)
    } else if stalled {
      status = .init(indicator: .dash, label: "Paused", tone: .warning, badge: routeName)
    } else {
      status = .init(indicator: .spinner, label: waiting ? "Waiting" : phase == .waitingForGame || installer.downloading ? "Downloading" : "Working",
                     badge: routeName)
    }

    let text: String? = switch phase {
    case .failed: result?.text
    case .waitingForGame: installer.waitingNote
    case .waitingForOld: installer.status["move_wait"]
    case .waitingForEngine: installer.engineWaitMessage
    default: installer.downloading ? "The whole game is a large download. Keep ArenaNet's window open. You can pause and go on later." : nil
    }
    let footnote: String? = stalled ? "Steam isn't running. Play opens it to finish the download."
      : installer.updatingEngine && installer.playAfterEngineUpdate ? "Guild Wars 2 starts once the update finishes." : nil

    let fraction = installer.progress.flatMap { $0.total > 0 ? min(1, Double($0.done) / Double($0.total)) : nil }
    let steps = installer.steps, current = installer.stepIndex
    // (nothing runs while it waits or after a failure: no bar then)
    let progress = waiting || failed ? nil : LauncherProgressBlock(
      fraction: fraction ?? (stalled ? 0 : nil),
      detail: current.flatMap { steps.indices.contains($0) ? installer.detail(of: steps[$0], at: $0) : nil },
      steps: steps.enumerated().map { index, step in
        .init(id: String(step.id), title: step.title,
              state: current.map { index < $0 ? .done : index == $0 ? .current : .pending } ?? .pending)
      })

    let startFresh = LauncherSecondaryAction(title: "Start fresh…") {
      navigation.openSettings(tabID: SettingsTab.help.rawValue, from: .topSettings)
    }
    let actions: LauncherActionBar
    switch phase {
    case .failed:
      actions = .init(primary: .button("Try again", icon: .init("arrow.clockwise")) { installer.start(.move) }, secondary: startFresh)
    case .waitingForOld:
      actions = .init(primary: .busy("Waiting…"), secondary: startFresh)
    case .waitingForEngine:
      actions = .init(primary: .busy("Waiting…"))
    case .waitingForGame:
      actions = .init(primary: stalled
                        ? .button("Play", icon: .init("play.fill"), enabled: !installer.launching, action: installer.resumeDownload)
                        : .busy("Downloading…"),
                      secondary: .init(title: "Stop waiting", action: installer.cancel))
    case _ where installer.downloading:
      actions = .init(primary: .busy("Downloading…"), secondary: .init(title: "Pause", action: installer.cancel))
    default:
      actions = .init(primary: .busy(title + "…"),
                      secondary: installer.operation == .uninstall ? nil : .init(title: "Cancel", action: installer.cancel))
    }
    return (LauncherStageState(status: status,
                               header: .heading(title, trailingMetric: fraction.map { "\(Int($0 * 100))%" }),
                               bodyText: text, bodyTone: failed ? .danger : .muted, footnoteText: footnote,
                               progress: progress, customContent: extras()),
            actions)
  }

  // After Rollback: the game is in GW2 on Mac 0.1's folder
  private var rolledBack: Screen {
    let movingIn = installer.phase == .working(.moveIn), failed = result?.failed == true
    let text = "Move Guild Wars 2 back here with no download, or install \(appName) \(installer.rollbackVersion) to play there."
    let primary: LauncherPrimaryAction = movingIn ? .busy("Moving in…")
      : .button("Move it back", icon: .init("arrow.uturn.backward"), enabled: !installer.isBusy) { installer.start(.moveIn) }
    return (LauncherStageState(
              status: movingIn ? .init(indicator: .spinner, label: "Moving in")
                : failed ? .init(label: "Stopped", tone: .danger) : .init(indicator: .dash, label: "Rolled back", tone: .muted),
              header: .heading("The game is in 0.1"),
              bodyText: failed ? result?.text : text, bodyTone: failed ? .danger : .muted,
              inlinePill: .init(title: "Download \(installer.rollbackVersion)", symbolName: "arrow.down.to.line",
                                enabled: installer.rollbackDMG != nil) { flow.showRollback = true },
              customContent: extras()),
            withSetup(primary))
  }

  // MARK: Play

  private var ready: Screen {
    let closing = installer.session?.closing ?? false
    let starting = installer.launching || installer.playAfterEngineUpdate
    let failed = result?.failed == true
    let note = installer.versionNote
    // (the kit sets the text beside this pill larger, and the move's summary doesn't fit then)
    let moved = if case .succeeded(.move, _) = installer.phase { true } else { false }
    let primary: LauncherPrimaryAction = closing ? .busy("Steam is closing…")
      : starting ? .busy("Starting…")
      : installer.gameRunning ? .button("Bring to front", icon: .init("macwindow"), action: flow.play)
      : .button("Play", icon: .init("play.fill"), action: flow.play)
    return (LauncherStageState(
              status: closing || starting ? .init(indicator: .spinner, label: closing ? "Steam is closing" : "Starting", badge: routeName)
                : installer.gameRunning ? .init(label: "Running", tone: .good, badge: routeName)
                : .init(label: "Ready to play", tone: .good, badge: routeName),
              header: .logo,
              bodyText: result?.text, bodyTone: failed ? .danger : .muted,
              summaryChips: [.init(id: "version", symbolName: note.warn ? "exclamationmark.triangle" : "checkmark", text: note.text)],
              inlinePill: moved ? nil : .init(title: "Release notes", symbolName: "doc.text", kind: .patchNotes),
              customContent: extras()),
            withSetup(primary))
  }

  private func starting(_ session: Installer.LaunchSession) -> Screen {
    let stages = session.stages, current = session.stage.flatMap { stages.firstIndex(of: $0) }
    let title = session.stage?.title ?? "Starting"
    return (LauncherStageState(
              status: .init(indicator: .spinner, label: title,
                            badge: session.arenanet ? "ArenaNet" : session.steamWindow ? "Steam window" : "Steam"),
              header: .heading("Starting", trailingMetric: Installer.clock(session.elapsed)),
              bodyText: session.tip, bodyTone: session.tipWarns ? .warning : .muted,
              progress: .init(fraction: session.progress, detail: session.detail, steps: stages.enumerated().map { index, stage in
                .init(id: stage.rawValue, title: stage.title,
                      state: current.map { index < $0 ? .done : index == $0 ? .current : .pending } ?? .pending)
              })),
            LauncherActionBar(primary: .busy(title + "…"),
                              secondary: session.arenanet ? nil
                                : .init(title: "Show Steam", enabled: session.steamRunning, action: installer.showSteam)))
  }

  private func playing(_ session: Installer.LaunchSession) -> Screen {
    (LauncherStageState(
       status: .init(label: "Playing", tone: .good, badge: routeName),
       header: .heading("Guild Wars 2"),
       bodyText: session.quitsSteam ? "Steam closes when you quit the game." : nil,
       session: .init(elapsedText: Installer.clock(session.gameElapsed))),
     withSetup(.button("Bring to front", icon: .init("macwindow"), action: installer.bringGameToFront)))
  }

  // MARK: Parts

  private func withSetup(_ primary: LauncherPrimaryAction) -> LauncherActionBar {
    LauncherActionBar(
      primary: primary,
      auxiliaryIcon: .init(symbolName: "trash", accessibilityLabel: "Uninstall…", enabled: !installer.isBusy, action: flow.askUninstall),
      secondary: .init(title: "Repair", enabled: !installer.isBusy, action: flow.askRepair))
  }

  // How the last operation ended. (Repair's own answer names the graphics driver)
  private var result: (text: String, failed: Bool)? {
    switch installer.phase {
    case .failed(_, let message): (message, true)
    case .succeeded(.finish, _): nil
    case .succeeded(.repair, _): ("Repair finished.", false)
    case .succeeded(_, let message): (message, false)
    default: nil
    }
  }

  private var routeName: String? {
    if installer.moving { return nil }
    var route = installer.installedRoute
    if case .working(.install) = installer.phase { route = installer.route }
    return switch route {
    case .steam: "Steam"
    case .arenanet: "ArenaNet"
    case .existing: "My files"
    case nil: nil
    }
  }

  private func extras(route: Installer.Route? = nil) -> AnyView? {
    let failed = result?.failed == true
    guard failed || route == .arenanet || route == .existing else { return nil }
    return AnyView(StageExtras(installer: installer, logs: logs, route: route, showLog: failed ? { flow.showLog = true } : nil))
  }

  private var notice: LauncherNotice? {
    // (with the drawer open its row says it)
    if let error = settings.error, navigation.activeDrawer != .settings {
      return .init(id: "settings-error", message: error, symbolName: "exclamationmark.triangle", tone: .danger)
    }
    if logs.busy { return .init(id: "logs", message: "Collecting logs…", symbolName: "doc.zipper") }
    if settings.action != nil { return .init(id: "action", message: "Working on it…", symbolName: "hourglass") }
    let finished: String? = switch settings.finished {
    case "reset-shaders": "Shader cache cleared"
    case "reinstall-engine": "Engine reinstalled"
    case "start-fresh": "Ready for a fresh install"
    default: nil
    }
    if let finished { return .init(id: "finished", message: finished, tone: .good) }
    return nil
  }

  // PanelFlow's open question. The kit gives a dialog's first action the focus: Cancel,
  // where a yes copies or deletes the game.
  var modal: LauncherModal? {
    func close() {
      flow.close()
      settings.rolledBack = false
      settings.importedPreset = nil
      settings.reshadeReport = nil
    }
    func button(_ title: String, _ role: LauncherModalButton.Role, enabled: Bool = true,
                _ action: @escaping @MainActor () -> Void = {}) -> LauncherModalButton {
      LauncherModalButton(title: title, role: role, enabled: enabled) { close(); action() }
    }
    func dialog(_ id: String, _ title: String, _ body: LauncherModal.Body, _ primary: LauncherModalButton,
                _ secondary: LauncherModalButton? = nil) -> LauncherModal {
      LauncherModal(id: id, title: title, body: body, primaryAction: primary, secondaryAction: secondary, onDismiss: close)
    }
    if let blocked = flow.blocked {
      return dialog("blocked", blocked.title, .message(blocked.message), button("OK", .primary))
    }
    if let game = flow.confirmCopy {
      return dialog("copy", PanelFlow.copyTitle, .message(flow.copyText(game)), button("Cancel", .secondary),
                    button("Copy \(Installer.gigabytes(game.bytes))", .primary) { installer.start(.install, copying: game) })
    }
    if flow.confirmUninstall {
      return dialog("uninstall", PanelFlow.uninstallTitle, .message(PanelFlow.uninstallText), button("Cancel", .secondary),
                    button("Uninstall", .destructive) { installer.start(.uninstall) })
    }
    if let question = flow.question {
      return dialog(question.id, question.title, .message(question.message), button("Cancel", .secondary),
                    button(question.yes, question.destructive ? .destructive : .primary, question.action))
    }
    if flow.showRollback || settings.rolledBack {
      let version = installer.rollbackVersion, dmg = installer.rollbackDMG
      return dialog("rollback", "Play on \(appName) \(version)",
                    .message("Download it and open the file. Then quit this app and drag \(appName) to Applications over it. "
                             + "Your game files stay as they are, and this app can move them back in later."),
                    button("Download", .primary, enabled: dmg != nil) { if let dmg { NSWorkspace.shared.open(dmg) } },
                    button("Close", .secondary))
    }
    if let preset = settings.importedPreset {
      return dialog("preset", "Use this preset now?",
                    .message([settings.reshadeReport, "\(preset) loads the next time you start the game."].compactMap { $0 }.joined(separator: "\n\n")),
                    button("Not now", .secondary), button("Use preset", .primary) { settings.usePreset(preset) })
    }
    if let report = settings.reshadeReport {
      return dialog("reshade-report", "ReShade", .message(report), button("OK", .primary))
    }
    if flow.showLog {
      return dialog("log", "Log", .log(installer.log), button("Done", .primary))
    }
    return nil
  }
}
