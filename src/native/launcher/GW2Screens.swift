import AppKit
import SwiftUI

// What the stage says and offers in each state of the model.
extension GW2LauncherModel {
  typealias Screen = (stage: LauncherStageState, actions: LauncherActionBar)

  static let steamDownload = URL(string: "https://store.steampowered.com/about/")!
  // The one gw2om.sh asks, and no other
  static let steamApp = URL(fileURLWithPath: "/Applications/Steam.app")

  var snapshot: LauncherSnapshot {
    let screen = screen
    return .init(stage: screen.stage, actions: screen.actions, settings: settingsModel, legal: .gw2,
                 releases: .init(state: releaseNotes, installedVersion: version, offeredVersion: offeredVersion,
                                 githubURL: LauncherProfile.gw2.releasesFallbackURL),
                 modal: modal, notice: notice)
  }

  var screen: Screen {
    if let reason = place.message(appName: GW2.appName) {
      return cannotRun("Move the app first", reason, .button("Quit") { NSApp.terminate(nil) })
    }
    guard loaded else {
      if let statusFailure {
        return (.init(status: .init(label: "Check failed", tone: .danger), header: .heading("Check installation"),
                      bodyText: statusFailure, customContent: links(log: false)),
                .init(primary: .button("Check Again", icon: .init("rotate-cw")) { self.refresh() }))
      }
      return (.init(status: .init(indicator: .spinner, label: "Checking this Mac"), header: .logo),
              .init(primary: .busy("Checking this Mac")))
    }
    if gated { return gate }
    if !appleSilicon {
      return cannotRun("Not for this Mac", "\(GW2.appName) requires a Mac with Apple silicon.",
                       .button("Install", icon: .init("download"), enabled: false) {})
    }
    return switch panel {
    case .choose: choose
    case .installing: installing
    case .ready: readyScreen
    case .starting: starting
    case .playing: playing
    case .rolledBack: rolledBackScreen
    }
  }

  // MARK: This Mac can't

  private func cannotRun(_ title: String, _ reason: String, _ primary: LauncherPrimaryAction,
                         footnote: String? = nil, secondary: LauncherSecondaryAction? = nil) -> Screen {
    (.init(status: .init(label: "Can't run here", tone: .danger), header: .heading(title), bodyText: reason, footnoteText: footnote),
     .init(primary: primary, secondary: secondary))
  }

  private var gate: Screen {
    let version = status["fallback_version"] ?? "", dmg = URL(string: status["fallback_dmg"] ?? "")
    let needs = status["macos_min"] ?? "27.0"
    return cannotRun(
      "macOS \(needs) required",
      "\(GW2.appName) \(self.version) requires macOS \(needs) or later, and this Mac has macOS \(status["macos"] ?? "?"). "
        + "Use \(GW2.appName) \(version) on this macOS instead, or update macOS in System Settings › General › Software Update.",
      .button("Download \(version)", icon: .init("download"), enabled: dmg != nil) { if let dmg { NSWorkspace.shared.open(dmg) } },
      footnote: "Once it's downloaded: quit this app, open the file, drag \(GW2.appName) to Applications and choose Replace.",
      secondary: .init(title: "Quit") { NSApp.terminate(nil) })
  }

  // MARK: Install

  private var choose: Screen {
    let hint: String? = switch route {
    case .steam: "Downloads the whole game from ArenaNet. It signs in through Steam for Mac."
    case .arenanet: downloadSetup ? "Downloads the whole game from ArenaNet." : "Opens ArenaNet's own installer."
    case .existing: nil
    }
    let free = GW2Progress.gigabytes(diskFree)
    let disk = diskLow
      ? LauncherSummaryChip(id: "disk", symbolName: "exclamationmark.triangle",
                            text: "\(free) free, needs \(GW2Progress.gigabytes(diskNeeded))")
      : LauncherSummaryChip(id: "disk", symbolName: "internaldrive", text: diskFree > 0 ? "\(free) free" : "Disk space unknown")
    let failed = failure != nil, steam = route == .steam && steamProblem != nil
    let paused = downloadPaused && downloadsGame && route == installedRoute
    let soFar = "\(GW2Progress.gigabytes(Int64(status["game_bytes"] ?? "") ?? 0)) downloaded so far."
    let stageStatus: LauncherStageStatus = failed ? .init(label: "Stopped", tone: .danger)
      : paused ? .init(indicator: .dash, label: "Paused", tone: .warning, badge: routeName)
      : .init(indicator: .dash, label: "Not installed", tone: .muted)
    let symbols: [GW2Route: String] = [.steam: "bag", .arenanet: "arrow.down.circle", .existing: "externaldrive"]
    return (.init(
              status: stageStatus,
              header: .heading("Install from"),
              bodyText: failure ?? (steam ? steamReason : paused ? soFar : downloadPaused ? hint : success ?? hint),
              bodyTone: !failed && steam ? .warning : .muted,
              summaryChips: [disk],
              sourceCards: GW2Route.allCases.map { route in
                .init(id: route.rawValue, title: route.title, symbolName: symbols[route] ?? "", selected: self.route == route) {
                  self.choose(route)
                }
              },
              customContent: extras(route)),
            steam ? askSteam
              : .init(primary: .button(paused ? "Resume" : "Install", icon: .init("download"), enabled: !busy) { self.askInstall() }))
  }

  private var installing: Screen {
    let failed = failure != nil, waiting = phase == .waitingForOld || phase == .waitingForEngine
    let title = switch operation {
    case _ where moving: "Moving from 0.1"
    case .uninstall: "Uninstalling"
    case .repair: updatingEngine ? "Updating engine" : "Repairing"
    default: "Installing"
    }
    let heading = switch operation {
    case _ where moving: "Moving from 0.1"
    case .uninstall: "Uninstalling \(GW2.appName)"
    case .repair: updatingEngine ? "Updating the engine" : "Repairing Guild Wars 2"
    default: "Installing Guild Wars 2"
    }
    let label = stopping ? (downloading ? "Pausing" : "Cancelling") : waiting ? "Waiting"
      : phase == .waitingForGame || downloading ? "Downloading" : moving ? "Moving" : title
    let text: String? = switch phase {
    case .failed: failure
    case .waitingForGame:
      "Choose an install folder in ArenaNet's installer and let it download. This window tracks progress automatically."
    case .waitingForOld: status["move_wait"]
    case .waitingForEngine: engineWait
    default:
      downloading ? "The whole game is a large download. Keep ArenaNet's window open. You can pause and go on later." : nil
    }
    let block = waiting || failed ? nil : LauncherProgressBlock(
      fraction: progress?.fraction,
      detail: stopping ? "Putting things back…" : progress?.text ?? stepIndex.flatMap { steps.indices.contains($0) ? steps[$0].detail : nil },
      steps: steps.enumerated().map { index, step in
        .init(id: String(step.id), title: step.title, state: stepIndex.map { index < $0 ? .done : index == $0 ? .current : .pending } ?? .pending)
      })
    let stage = LauncherStageState(
      status: failed ? .init(label: "Stopped", tone: .danger) : .init(indicator: .spinner, label: label, badge: routeName),
      header: .heading(heading), bodyText: text,
      footnoteText: updatingEngine && pendingPlay != nil ? "Guild Wars 2 starts once the update finishes." : nil,
      progress: block, customContent: failed ? links() : nil)
    let startFresh = LauncherSecondaryAction(title: "Start fresh…") { self.openSettings(.help) }
    let actions: LauncherActionBar = switch phase {
    case .failed: .init(primary: .button("Try again", icon: .init("rotate-cw")) { self.start(.move) }, secondary: startFresh)
    case .waitingForOld: .init(primary: .busy("Waiting"), secondary: startFresh)
    case .waitingForEngine: .init(primary: .busy("Waiting"))
    case .waitingForGame: .init(primary: .busy("Downloading"), secondary: .init(title: "Stop waiting") { self.cancel() })
    default:
      .init(primary: .busy(label), secondary: operation.canCancel
        ? .init(title: downloading ? "Pause" : "Cancel", enabled: !stopping) { self.cancel() } : nil)
    }
    return (stage, actions)
  }

  private var engineWait: String {
    let detail = status["busy_detail"].map { $0.isEmpty ? "" : " (\($0))" } ?? ""
    return switch status["busy"] {
    case "game": "Guild Wars 2 is running. Quit it, and the engine update starts."
    case "steam":
      "The Windows Steam of an earlier version is still running. Quit it (Steam › Exit), and the engine update starts. "
        + "Your Steam for Mac can stay open."
    case "installer": "ArenaNet's installer is running. Let it finish or quit it, and the engine update starts."
    case "prewarm": "Guild Wars 2 is starting. Quit it, and the engine update starts."
    default: "The game engine is still shutting down\(detail). The engine update starts once it finishes."
    }
  }

  // After Go back: the game is in GW2 on Mac 0.1's folder
  private var rolledBackScreen: Screen {
    let movingIn = phase == .working(.moveIn), version = status["rollback_version"] ?? ""
    return (.init(
              status: movingIn ? .init(indicator: .spinner, label: "Moving in")
                : failure != nil ? .init(label: "Stopped", tone: .danger) : .init(indicator: .dash, label: "Rolled back", tone: .muted),
              header: .heading("The game is in 0.1"),
              bodyText: failure ?? "Move Guild Wars 2 back here with no download, or install \(GW2.appName) \(version) to play there.",
              inlinePill: .init(title: "Download \(version)", symbolName: "arrow.down.to.line",
                                enabled: !(status["rollback_dmg"] ?? "").isEmpty) { self.showRollback() },
              customContent: failure == nil ? nil : links()),
            .init(primary: movingIn ? .busy("Moving in")
                    : .button("Move it back", icon: .init("arrow.uturn.backward"), enabled: !busy) { self.start(.moveIn) }))
  }

  // MARK: Play

  private var readyScreen: Screen {
    let starting = launching || pendingPlay != nil
    let show = LauncherPrimaryAction.button("Show Game") { self.showGame() }
    let play = LauncherPrimaryAction.button("Play", icon: .init("play-fill"), enabled: !busy) { self.play() }
    if starting {
      return (.init(status: .init(indicator: .spinner, label: "Starting"), header: .heading("Starting the game")),
              .init(primary: .busy("Starting")))
    }
    if gameRunning { return (.init(status: .init(label: "Running", tone: .good), header: .logo), .init(primary: show)) }
    func task(_ label: String, _ heading: String, _ text: String, _ primary: LauncherPrimaryAction,
              tone: LauncherTone = .danger, log: Bool = true, secondary: LauncherSecondaryAction? = nil) -> Screen {
      (.init(status: .init(label: label, tone: tone), header: .heading(heading), bodyText: text, customContent: links(log: log)),
       .init(primary: primary, secondary: secondary))
    }
    let help = LauncherSecondaryAction(title: "Help") { self.openSettings(.help) }
    if case .failed(.repair, let reason) = phase {
      return task("Repair failed", "Couldn't repair the engine", reason.replacingOccurrences(of: " Click Repair to try again.", with: ""),
                  .button("Try Again", icon: .init("rotate-cw"), enabled: !busy) { self.askRepair() },
                  secondary: has("engine_sync", "needs_repair") ? help : .init(title: "Play", enabled: !busy) { self.play() })
    }
    // A component that only waits for the next Play is no reason to stop here (needs_sync)
    if has("engine_sync", "needs_repair") {
      return task("Engine repair required", "Repair the engine",
                  "The game engine is damaged or incomplete. Repair it before you play. Guild Wars 2 and your settings stay as they are.",
                  .button("Repair Engine", icon: .init("wrench.and.screwdriver"), enabled: !busy) { self.askRepair() },
                  tone: .warning, log: false, secondary: help)
    }
    if steamStopsPlay, let steamProblem, signsInWithSteam {
      let title = switch steamProblem {
      case "not_installed": "Get Steam for Mac"
      case "not_setup": "Open Steam"
      case "not_signed_in": "Sign in to Steam"
      case "not_subscribed": "Not on this account"
      case "untrusted": "Reinstall Steam"
      default: "Steam isn't ready"
      }
      return (.init(status: .init(indicator: .dash, label: "Can't play yet", tone: .warning), header: .heading(title),
                    bodyText: steamReason, footnoteText: moveWarning),
              askSteam)
    }
    if let launchFailure {
      return task("Launch failed", "Couldn't start the game", launchFailure,
                  .button("Try Again", icon: .init("rotate-cw"), enabled: !busy) { self.play() }, log: false, secondary: help)
    }
    let update = offeredVersion.map { version in
      LauncherSecondaryAction(title: "Update to \(version)", enabled: !busy) { self.checkForUpdates() }
    }
    let heading: LauncherStageHeader = switch phase {
    case .succeeded(.repair, _): .heading("Repair complete")
    case .succeeded(.move, _): .heading("Guild Wars 2")
    default: .logo
    }
    return (.init(status: .init(label: offeredVersion == nil ? "Ready" : "Update available", tone: offeredVersion == nil ? .good : .warning),
                  header: heading, bodyText: failure ?? success, footnoteText: moveWarning,
                  customContent: failure == nil ? nil : links()),
            .init(primary: play, secondary: update))
  }

  // Why GW2 on Mac 0.1 must not start while its game is here
  private var moveWarning: String? { status["move_warning"].flatMap { $0.isEmpty ? nil : $0 } }

  private var askSteam: LauncherActionBar {
    if retryingSteam { return .init(primary: .busy("Checking Steam")) }
    // Never opens a Steam that isn't as Valve signed it
    let missing = ["not_installed", "untrusted"].contains(steamProblem)
    return .init(
      primary: .button(missing ? "Get Steam" : "Open Steam", icon: .init(missing ? "download" : "arrow-up-right")) {
        NSWorkspace.shared.open(missing ? Self.steamDownload : Self.steamApp)
      },
      secondary: .init(title: "Retry") { self.checkSteam(retry: true) })
  }

  private var starting: Screen {
    if let preparing {
      return (.init(
                status: .init(indicator: .spinner, label: stopping ? "Cancelling" : "Preparing shaders"),
                header: .heading("Preparing shaders"),
                bodyText: "The game stutters less with its shaders ready. This runs again only after an update of the game, macOS "
                  + "or this app. Skip it to play now.",
                progress: .init(fraction: preparing.progress?.fraction, detail: preparing.progress?.text)),
              .init(primary: .busy("Preparing shaders"),
                    secondary: .init(title: preparing.skipping ? "Skipping…" : "Skip", enabled: !preparing.skipping && !stopping) {
                      self.skipPreparing()
                    }))
    }
    return (.init(
              status: .init(indicator: .spinner, label: "Starting"), header: .heading("Starting the game"),
              bodyText: session?.buyGems == true ? "Steam's overlay is on for this session only. Buy your gems in the Gem Store."
                : signsInWithSteam ? "The game signs in through Steam. Keep Steam open while you play."
                : "Log in and press Play in ArenaNet's launcher. Your login stays inside the launcher.",
              progress: .init()),
            .init(primary: .busy("Starting")))
  }

  private var playing: Screen {
    let show = LauncherPrimaryAction.button("Show Game") { self.showGame() }
    if let waitingVersion {
      return (.init(status: .init(label: "Restart pending", tone: .warning), header: .heading("Waiting for the game to close"),
                    bodyText: "\(GW2.appName) will install version \(waitingVersion) after you quit the game."),
              .init(primary: show))
    }
    return (.init(status: .init(label: "Running", tone: .good), header: .logo, session: .init(elapsedText: GW2Motion.elapsed(0))),
            .init(primary: show))
  }

  // MARK: Parts

  private var failure: String? { if case .failed(_, let message) = phase { message } else { nil } }

  private var success: String? {
    switch phase {
    case .succeeded(.finish, _): nil
    // (the script's own words name the graphics driver)
    case .succeeded(.repair, _): "The engine is ready. Guild Wars 2 and your settings stay as they were."
    case .succeeded(_, let message): message
    default: nil
    }
  }

  private var routeName: String? {
    if moving { return nil }
    return (phase == .working(.install) ? route : installedRoute)?.title
  }

  private func extras(_ route: GW2Route) -> AnyView? {
    let failed = failure != nil
    guard failed || route != .steam else { return nil }
    return AnyView(GW2StageExtras(model: self, route: route, showLog: failed, collectLogs: failed))
  }

  private func links(log: Bool = true) -> AnyView {
    AnyView(GW2StageExtras(model: self, route: nil, showLog: log && !self.log.isEmpty, collectLogs: true))
  }

  private var notice: LauncherNotice? {
    // With the drawer open its row says it
    if let failure = settings.failure, navigation.activeDrawer != .settings {
      return .init(id: "settings", message: failure.message, symbolName: "exclamationmark.triangle", tone: .danger)
    }
    if collectingLogs { return .init(id: "logs", message: "Collecting logs…", symbolName: "doc.zipper") }
    if action != nil || settings.working { return .init(id: "action", message: "Working on it…", symbolName: "hourglass") }
    return finished?.finished.map { .init(id: "finished", message: $0, tone: .good) }
  }
}
