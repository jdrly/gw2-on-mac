// The game's session as the launcher's stage follows it: after Play the stage shows the start's
// stages (Starting), then Playing with Bring to front, and Ready again once the game has quit
// (with "Steam is closing…" while the watcher closes Steam). The window polls gw2om.sh
// session-status every second while a session runs, the same way it follows an install's
// progress, and stops when the session ends.

import AppKit

extension Installer {
  // A stage of the start (gw2om.sh session-status: stage=…)
  enum Stage: String, CaseIterable {
    case startingSteam = "starting_steam"
    case updatingSteam = "updating_steam"
    case signingIn = "signing_in"
    case checkingFiles = "checking_files"
    case startingGame = "starting_game"
    case loading
    case playing

    var title: String {
      switch self {
      case .startingSteam: "Starting Steam"
      case .updatingSteam: "Updating Steam"
      case .signingIn: "Signing in"
      case .checkingFiles: "Checking game files"
      case .startingGame: "Starting Guild Wars 2"
      case .loading: "Loading"
      case .playing: "Playing"
      }
    }
    // shown only when they happen
    var optional: Bool { self == .updatingSteam || self == .checkingFiles }
  }

  struct LaunchSession: Equatable {
    // the last session-status
    var values: [String: String] = [:]
    // when Play was pressed (or the window found the session running)
    var started = Date()
    var fromPlay: Bool
    var stage: Stage?
    var stageSince = Date()
    var seen: Set<Stage> = []
    var gameSeen = false
    // Show Steam brought Steam's window up, or why it didn't
    var steamShown = false
    var showSteamProblem: String?

    var arenanet: Bool { values["route"] == "arenanet" }
    var steamRunning: Bool { (values["steam"] ?? "none") != "none" }
    var steamWindow: Bool { steamShown || values["steam"] == "window" }
    var closing: Bool { values["closing"] == "yes" }
    // the watcher still follows the session (a restart's grace included): keep polling
    var watching: Bool { values["watching"] == "yes" }
    var quitsSteam: Bool { values["quit_steam"] == "yes" }

    // The stages the window lists: Steam's (the optional ones once they happened) and the game's
    var stages: [Stage] {
      let all: [Stage] = arenanet ? [.startingGame, .loading] : Stage.allCases.filter { $0 != .playing }
      return all.filter { !$0.optional || seen.contains($0) || stage == $0 }
    }

    // seconds since the start, and since the game started (Playing)
    var elapsed: Int { Int(values["elapsed"] ?? "") ?? Int(Date().timeIntervalSince(started)) }
    var gameElapsed: Int { Int(values["game_elapsed"] ?? "") ?? 0 }
    var progress: Double? { Double(values["progress"] ?? "").map { min(1, max(0, $0 / 100)) } }
    var detail: String { values["detail"] ?? "" }

    // No sign-in after 2 minutes with Steam in the background: it may be asking in its window
    private var signInSlow: Bool {
      stage == .signingIn && !steamWindow && Date().timeIntervalSince(stageSince) > 120
    }
    var tipWarns: Bool { signInSlow || showSteamProblem != nil }
    var tip: String {
      if let problem = showSteamProblem { return problem }
      if arenanet { return "Log in and press Play in ArenaNet's launcher. Your login stays inside the launcher." }
      if signInSlow { return "Steam is taking a while to sign in. Click Show Steam in case it needs your login." }
      if steamWindow { return "Sign in to Steam if prompted. This window tracks the launch." }
      return quitsSteam
        ? "Steam runs in the background and closes when you quit the game."
        : "Steam runs in the background while you play."
    }
  }

  // "0:42", "1:12:05"
  nonisolated static func clock(_ seconds: Int) -> String {
    let s = max(0, seconds)
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
  }

  // A start under way, the game running, or Steam closing after it
  var sessionStage: Stage? { session?.stage }

  // Follows the session: session-status every second until it has ended. fromPlay: Play was just
  // pressed (Wine takes a few seconds before Steam or the game shows up)
  func followSession(fromPlay: Bool) {
    if fromPlay || session == nil {
      var s = LaunchSession(fromPlay: fromPlay)
      if fromPlay {
        s.values["route"] = installedRoute == .arenanet ? "arenanet" : "steam"
        s.stage = installedRoute == .arenanet ? .startingGame : .startingSteam
      }
      session = s
    }
    // (a new Play replaces a running poller: a result it still waits for belongs to the old launch)
    if fromPlay, sessionTask != nil { stopPolling() }
    guard sessionTask == nil, ProcessInfo.processInfo.environment["GW2OM_RENDER"] == nil else { return }
    sessionGeneration += 1
    let generation = sessionGeneration
    let script = script
    sessionTask = Task { [weak self] in
      while !Task.isCancelled {
        guard let arguments = self?.sessionStatusArguments else { break }
        let values = Installer.parseStatus(await Installer.capture(script: script, arguments: arguments))
        // (a poller stopped meanwhile, e.g. by a failed Play, leaves the next one's session alone)
        guard let self, !Task.isCancelled, self.sessionGeneration == generation, self.applySession(values) else { break }
        try? await Task.sleep(for: .seconds(1))
      }
      if let self, self.sessionGeneration == generation { self.sessionTask = nil }
    }
  }

  // session-status for the current session: a Play's own time, so its stages count from it, also
  // when it joined a running session (its Steam log lines, Mullion's log, the elapsed time)
  var sessionStatusArguments: [String] {
    guard let s = session, s.fromPlay else { return ["session-status"] }
    return ["session-status", "--since", String(Int(s.started.timeIntervalSince1970))]
  }

  // Stops the poller; a result it still waits for is dropped (its generation is gone)
  func stopPolling() {
    sessionTask?.cancel()
    sessionTask = nil
    sessionGeneration += 1
  }

  // Stops following (a Play that failed)
  func stopSession() {
    stopPolling()
    session = nil
  }

  // The latest session-status; false once the session has ended (the stage is Ready again)
  @discardableResult
  func applySession(_ values: [String: String]) -> Bool {
    guard var s = session, !values.isEmpty else { return session != nil }
    s.values = values
    var stage = Stage(rawValue: values["stage"] ?? "")
    if values["game"] == "yes" { s.gameSeen = true }
    // (just after Play: Wine is still starting Steam or the game)
    if stage == nil, s.fromPlay, !s.gameSeen, Date().timeIntervalSince(s.started) < 20 {
      stage = s.arenanet ? .startingGame : .startingSteam
    }
    if stage != s.stage { s.stageSince = Date() }
    s.stage = stage
    if let stage { s.seen.insert(stage) }
    if !s.steamRunning { s.steamShown = false }
    if stage == nil && !s.closing && !s.watching {
      session = nil
      sessionEnded = Date()
      // (the headless renders run no gw2om.sh)
      if ProcessInfo.processInfo.environment["GW2OM_RENDER"] == nil { refresh() }
      return false
    }
    session = s
    return true
  }

  // Bring to front: the game's process (Play.swift, gameApp)
  func bringGameToFront() {
    gameApp?.activate()
  }

  // Show Steam: its window comes up (gw2om.sh show-steam: steam://open/main through the engine)
  func showSteam() {
    session?.showSteamProblem = nil
    let script = script
    Task {
      let output = await Installer.capture(script: script, arguments: ["show-steam"])
      if output.contains("@done ") {
        session?.steamShown = true
      } else {
        // (it waits for the watcher's answer: Steam stays shut while it may still quit Steam)
        session?.showSteamProblem = output.split(separator: "\n").first { $0.hasPrefix("@error ") }.map { String($0.dropFirst(7)) }
          ?? "Couldn't open the Steam window."
      }
    }
  }
}
