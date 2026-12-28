// The Play button, the window's primary action once everything is set up: gw2om.sh play starts
// Gw2-64.exe in the bottle with the settings of the Settings drawer. With a Steam account the game
// signs in through Steam for Mac, which gw2om.sh asks first (docs/adr/0057); Buy gems starts it with
// Steam's overlay for that one session. If the game already runs, the button brings it to the front
// instead. While the game starts and runs, the stage follows its session (Session.swift).
//
// Every Wine process of this engine runs as its loader: the engine's own (bundle id
// app.mach9.loader, as a player's own Mach9.app has it) or mine (cz.jandrly.gw2onmac.game,
// gw2om.sh's loader_switch, docs/adr/0033). The game is found by its pid, which gw2om.sh status
// and session-status print (game_pid).

import AppKit

extension Installer {
  nonisolated static let loaderBundleIDs: Set<String> = ["app.mach9.loader", "cz.jandrly.gw2onmac.game"]

  // The game's process, if it runs: the pid of the last session-status, else of the last status,
  // still the engine's loader (a pid the game no longer has is no app or another app)
  var gameApp: NSRunningApplication? {
    for value in [session?.values["game_pid"], status["game_pid"]] {
      guard let pid = value.flatMap({ pid_t($0) }), let app = NSRunningApplication(processIdentifier: pid),
            !app.isTerminated, Installer.loaderBundleIDs.contains(app.bundleIdentifier ?? "") else { continue }
      return app
    }
    return nil
  }

  // Starts the game (or brings it to the front); then: a message to show (an error, or a notice
  // when it started), or nil
  func play(buyGems: Bool = false, then: @escaping (_ message: String?, _ started: Bool) -> Void) {
    if let game = gameApp {
      game.activate()
      then(nil, true)
      return
    }
    guard ready else { then("Install Guild Wars 2 first.", false); return }
    if status["engine_installed"] == "old" {
      updateEngineThenPlay((buyGems, then))
      return
    }
    guard !launching else { return }
    launching = true
    // the stage shows the start's steps right away (Session.swift)
    followSession(fromPlay: true, buyGems: buyGems)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = [script.path, "play"] + (buyGems ? ["--buy-gems"] : [])
    process.standardInput = FileHandle.nullDevice
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    var output = ""
    let ended = { [self] in
      launching = false
      preparing = nil
      onIdle?()
      if !output.contains("@done ") { stopSession() }
      // an error, or a notice worth showing (the last session still runs with one of the engine's files)
      let notice = output.split(separator: "\n").first { $0.hasPrefix("@notice ") }.map { String($0.dropFirst(8)) }
      let error = output.contains("@done ") ? notice
        : output.split(separator: "\n").first { $0.hasPrefix("@error ") }.map { String($0.dropFirst(7)) }
          ?? "Couldn't start Guild Wars 2. Check ~/Library/Logs/\(appFolder) for details."
      // (a game the last status didn't know yet: up once status has its pid)
      refresh { if output.contains("already running") { self.gameApp?.activate() } }
      then(error, output.contains("@done "))
      if output.contains("@done "), UserDefaults.standard.bool(forKey: Installer.quitAfterLaunchKey) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { NSApp.terminate(nil) }
      }
    }
    do {
      try process.run()
      Installer.follow(process, pipe) { [self] line in
        output += line + "\n"
        followStart(line)
      } ended: { _ in ended() }
    } catch {
      ended()
    }
  }

  // A line of gw2om.sh play while it runs: whether it prepares shaders, and how far that is
  private func followStart(_ line: String) {
    if line == "@step Preparing shaders" {
      preparing = Preparing()
    } else if line.hasPrefix("@step "), preparing != nil {
      preparing = nil
      // (the start's own time, and the wait for its Wine, count from here)
      session?.started = Date()
      session?.values["elapsed"] = nil
    } else if preparing != nil, let progress = Installer.parseProgress(line), progress.label == "shaders" {
      preparing?.progress = progress
    }
  }

  // Skip: the start goes on into the game without the rest of the shaders
  func skipPreparing() {
    guard preparing?.skipping == false else { return }
    preparing?.skipping = true
    let script = script
    Task { _ = await Installer.capture(script: script, arguments: ["skip-prewarm"]) }
  }

  private func updateEngineThenPlay(_ play: PendingPlay) {
    guard !playAfterEngineUpdate else { return }
    if phase == .working(.repair) || phase == .waitingForEngine {
      setPendingPlay(play)
      return
    }
    guard !isBusy else { return }
    setPendingPlay(play)
    refresh { [weak self] in
      guard let self, self.playAfterEngineUpdate else { return }
      if self.phase == .working(.repair) || self.phase == .waitingForEngine { return }
      guard let resume = self.takePendingPlay() else { return }
      if self.ready && self.status["engine_installed"] != "old" {
        self.play(buyGems: resume.buyGems, then: resume.then)
      } else if !self.ready {
        resume.then("Install Guild Wars 2 first.", false)
      }
    }
  }

  // Settings › Game: "Quit GW2 on Mac after launch" (off by default)
  static let quitAfterLaunchKey = "quitAfterLaunch"
}
