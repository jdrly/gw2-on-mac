// The game's session as the launcher's stage follows it: after Play the stage shows the start
// (Starting), then Playing with Bring to front, and Ready again once the game has quit. The window
// polls gw2om.sh session-status every second while a session runs, the same way it follows an
// install's progress, and stops when the session ends.

import AppKit

extension Installer {
  // A stage of the start (gw2om.sh session-status: stage=…)
  enum Stage: String {
    case startingGame = "starting_game"
    case playing
  }

  struct LaunchSession: Equatable {
    // the last session-status
    var values: [String: String] = [:]
    // when Play was pressed (or the window found the session running)
    var started = Date()
    var fromPlay: Bool
    // Play was Buy gems (not known of a session the window found running)
    var buyGems = false
    var stage: Stage?
    var gameSeen = false

    // the watcher still follows the session (a restart's grace included): keep polling
    var watching: Bool { values["watching"] == "yes" }

    // seconds since the start, and since the game started (Playing)
    var elapsed: Int { Int(values["elapsed"] ?? "") ?? Int(Date().timeIntervalSince(started)) }
    var gameElapsed: Int { Int(values["game_elapsed"] ?? "") ?? 0 }
  }

  // "0:42", "1:12:05"
  nonisolated static func clock(_ seconds: Int) -> String {
    let s = max(0, seconds)
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
  }

  // A start under way, or the game running
  var sessionStage: Stage? { session?.stage }

  // Follows the session: session-status every second until it has ended. fromPlay: Play was just
  // pressed (Wine takes a few seconds before the game shows up)
  func followSession(fromPlay: Bool, buyGems: Bool = false) {
    if fromPlay || session == nil {
      session = LaunchSession(fromPlay: fromPlay, buyGems: buyGems, stage: fromPlay ? .startingGame : nil)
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
  // when it joined a running session (Mullion's log, the elapsed time)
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
    // (just after Play: it still asks Steam, or Wine is still starting the game)
    if stage == nil, s.fromPlay, !s.gameSeen, launching || Date().timeIntervalSince(s.started) < 20 {
      stage = .startingGame
    }
    s.stage = stage
    if stage == nil && !s.watching {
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
}
