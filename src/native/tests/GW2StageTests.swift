import AppKit
import SwiftUI

// What the stage shows and does, each case against a gw2om.sh of its own.
extension GW2ModelTests {
  static var stageCases: [Case] {
    [
      ("every state: its status, buttons and words", states),
      ("the window waits for the first status, but not long", firstLook),
      ("an install: progress, log and end", install),
      ("Cancel lets the script put things back", cancel),
      ("the steps of a repair, whatever came before it", repairSteps),
      ("a download pauses and resumes, and takes a dropped installer", downloads),
      ("ArenaNet's own installer is followed, and left", waitingForInstaller),
      ("a folder chosen by hand outlasts the search", chosenFolder),
      ("a copy of my files and an uninstall only after a yes", questions),
      ("Steam's reasons, Retry and a late answer", steam),
      ("who signs in", signIn),
      ("Play starts the game once, and keeps the reason of a failure", play),
      ("Play takes an engine update with it, once", playAfterUpdate),
      ("Play goes on into the game after Skip", skipShaders),
      ("Buy gems is for one start", buyGems),
      ("a game already running is followed to its end", followed),
      ("the next Play follows its own game", playedAgain),
      ("Show Game never starts a game", showGame),
      ("an update of the app waits for the job and the game", appUpdate),
      ("the engine: what Play settles and what needs Repair", engineSync),
      ("the app on its disk image asks nothing and changes nothing", diskImage),
    ]
  }

  private static func with(_ base: [String: String], _ extra: [String: String]) -> [String: String] { base.merging(extra) { $1 } }

  private static func states() async throws {
    let names = (GW2Preview.stage + GW2Preview.covered).map(\.name)
    try equal(Set(names).count, names.count, "names of states")
    let jargon = /DXMT|Mullion|Metal|Vsync|Kosmic|FEX|Wine|GitHub/.ignoresCase()
    try await together(GW2Preview.stage + GW2Preview.covered) { preview in
      let (model, box) = try await preview.open()
      defer { box.remove() }
      try equal(model.screen.stage.status.label, preview.label, "\(preview.name)'s status")
      try equal(model.titles, preview.titles, "\(preview.name)'s buttons")
      let texts = model.texts
      if let named = texts.first(where: { $0.contains(jargon) }) { throw GW2Failure("\(preview.name) says: \(named)") }
      if let long = texts.first(where: { $0.contains("\u{2014}") }) { throw GW2Failure("\(preview.name) has a long dash: \(long)") }
      // Return plays only where Play is the main button and there is something to play
      let plays = GW2Window.playOnReturn(model.screen.actions) != nil
      try equal(plays, preview.titles.first == "Play" && !model.busy, "\(preview.name)'s Return")
    }
  }

  private static func firstLook() async throws {
    let box = try GW2Sandbox(GW2Sandbox.ready, ["status": "hold"])
    defer { box.remove() }
    let clock = ContinuousClock()
    let model = try await box.model(looks: false)
    let capped = await clock.measure { await model.firstLook(cap: .milliseconds(100)) }
    try check(capped >= .milliseconds(100) && capped < .milliseconds(1500) && !model.loaded, "the cap took \(capped)")
    box.go()
    try await box.until("the status") { model.loaded }
    let known = await clock.measure { await model.firstLook(cap: .seconds(5)) }
    try check(known < .seconds(1) && model.titles == ["Play"], "a known status took \(known)")
  }

  private static func install() async throws {
    let box = try GW2Sandbox(GW2Sandbox.empty, ["install": #"""
      printf '@pha'; sleep 0.1; printf 'se 3\n@progress Gw2Setup-64.exe 1700000 34'; sleep 0.1; printf '00000\n'
      hold
      echo "@step Finishing"; echo "@warn Little room is left"
      printf 'plain \303'; sleep 0.1; printf '\251\n@done All set'
      """#])
    defer { box.remove() }
    let model = try await box.model()
    try model.press("Install")
    try await box.until("the progress") { model.progress?.total == 3_400_000 }
    let shown = model.screen.stage
    try equal(shown.header, .heading("Installing Guild Wars 2"), "the heading")
    try equal(shown.progress?.fraction, 0.5, "the progress")
    try equal(shown.progress?.steps.map(\.state), [.done, .done, .current, .pending, .pending], "the steps")
    box.go()
    try await box.until("the end") { model.phase == .succeeded(.install, "All set") }
    try equal(model.log, ["▸ Finishing", "⚠︎ Little room is left", "plain é"], "the log")
    try equal(box.calls("install"), ["install steam"], "what ran")
  }

  private static func cancel() async throws {
    let box = try GW2Sandbox(GW2Sandbox.empty, ["install": #"""
      trap 'sleep 0.2; touch "$d/cleaned"; exit 143' TERM
      echo "@phase 1"
      hold
      """#])
    defer { box.remove() }
    let model = try await box.model()
    try model.press("Install")
    try await box.until("the install") { model.stepIndex == 0 }
    try model.press("Cancel")
    try check(model.stopping && model.buttons.last?.press == nil, "Cancel can be pressed twice")
    try await box.until("the end") { model.phase == .failed(.install, "Cancelled. Partial files were removed.") }
    try check(box.has("cleaned") && box.calls("stop-waiting").isEmpty, "the script was cut short")
    try equal(model.titles, ["Install"], "the buttons after it")
  }

  private static func repairSteps() async throws {
    for (route, origin) in [("steam", "download"), ("steam", "import"), ("arenanet", "download"), ("arenanet", "import")] {
      let box = try GW2Sandbox(with(GW2Sandbox.ready, ["route": route, "account": route, "origin": origin]), ["repair": #"""
        echo "@phase 1"; echo "@phase 2"; echo "@phase 5"
        hold
        echo "@done Repaired."
        """#])
      defer { box.remove() }
      let model = try await box.model()
      try check(model.change("repair"), "Repair can't be pressed")
      try await box.until("the last step") { model.stepIndex == model.steps.count - 1 }
      let steps = model.screen.stage.progress?.steps ?? []
      try check(steps.last?.title == "Finishing up" && steps.dropLast().allSatisfy { $0.state == .done }, "\(route) \(origin): \(steps)")
      box.go()
      try await box.until("the end") { !model.busy }
    }
  }

  private static func downloads() async throws {
    for route in [GW2Route.steam, .arenanet] {
      let word = route.rawValue, source = route == .steam ? "install steam" : "install arenanet --download"
      let box = try GW2Sandbox(GW2Sandbox.empty, [
        "install": #"""
          trap 'cp "$d/after" "$d/status"; echo "@done The download is paused."; exit 143' TERM
          echo "@phase 4"; echo "@progress Guild Wars 2 21400000000 0"
          hold
          """#,
        "check-setup": "echo '@done Gw2Setup-64.exe · signed by ArenaNet LLC'",
      ])
      defer { box.remove() }
      try box.set(with(GW2Sandbox.paused, ["route": word, "account": word]), file: "after")
      let model = try await box.model(route: route)
      for start in ["Install", "Resume"] {
        try model.press(start)
        try await box.until("the download") { model.downloading && model.progress != nil }
        try equal(model.screen.stage.progress?.detail, "Guild Wars 2 · 21 GB so far", "the download")
        try model.press("Pause")
        try await box.until("the pause") { model.downloadPaused && !model.busy }
        try equal(model.screen.stage.status.label, "Paused", "the paused download")
        try equal(model.screen.stage.status.badge, route.title, "its source")
      }
      try equal(box.calls("install"), [source, source], "what ran")
      guard route == .arenanet else { continue }
      model.choose(setup: URL(fileURLWithPath: "/x/Gw2Setup-64.exe"))
      try await box.until("the file's check") { model.setupCheck == .ok("Gw2Setup-64.exe · signed by ArenaNet LLC") }
      try model.press("Install")
      try await box.until("the installer") { box.calls("install").last == "install arenanet /x/Gw2Setup-64.exe" }
      try await box.until("its progress") { model.progress != nil }
      try model.press("Cancel")
      try await box.until("the end") { !model.busy }
    }
  }

  private static func waitingForInstaller() async throws {
    let waiting = with(GW2Sandbox.ready, ["route": "arenanet", "game": "no", "stage": "waiting_game", "busy": "installer"])
    let box = try GW2Sandbox(waiting, ["stop-waiting": #"cp "$d/after" "$d/status"; echo "@done Stopped.""#, "finish": "echo '@done Ready.'"])
    defer { box.remove() }
    try box.set(with(waiting, ["stage": "none"]), file: "after")
    let model = try await box.model(route: .arenanet)
    try equal(model.phase, .waitingForGame, "the installer's download")
    try box.set(with(waiting, ["game_bytes": "3000000000"]))
    try await box.until("its progress") { model.screen.stage.progress?.detail == "Guild Wars 2 · 3 GB so far" }
    model.cancelEverything()
    try await Task.sleep(for: .milliseconds(200))
    try check(model.phase == .waitingForGame && box.calls("stop-waiting").isEmpty, "Cancel & Quit stopped ArenaNet's installer")
    try model.press("Stop waiting")
    try await box.until("the end of the wait") { model.phase == .idle && model.status["stage"] == "none" }
    try equal(model.titles, ["Install"], "the buttons after it")
    try check(box.calls("stop-waiting").count == 1 && box.calls("finish").isEmpty, "Stop waiting ran \(box.calls("stop-waiting"))")

    // Once the game is there the setup finishes by itself, and a failure of that waits for me
    try box.write("finish.sh", "echo '@error No room.'")
    try box.set(with(waiting, ["game": "yes", "busy": "none"]))
    model.refresh()
    try await box.until("the failed end") { model.phase == .failed(.finish, "No room.") }
    await model.refresh().value
    try await Task.sleep(for: .milliseconds(300))
    try equal(box.calls("finish").count, 1, "tries to finish")
  }

  // The search can end after the answer about a folder chosen by hand
  private static func chosenFolder() async throws {
    func game(_ source: String, _ path: String) -> String { "printf 'game\\t\(source)\\tsteam\\t5000000000\\tyes\\tno\\t\(path)\\n'" }
    for (answer, chosen) in [(game("Wrapper · Mine", "/Mine"), "/Mine"), ("echo '@error Not this one.'", "/Bottle")] {
      let box = try GW2Sandbox(GW2Sandbox.empty, ["scan": "hold; " + game("CrossOver · Steam", "/Bottle"), "check-game": answer])
      defer { box.remove() }
      let model = try await box.model(route: .existing)
      model.choose(gameFolder: URL(fileURLWithPath: "/Mine"))
      try await box.until("the folder's answer") { model.chosenGame != nil || model.folderProblem != nil }
      let problem = model.folderProblem
      box.go()
      try await box.until("the end of the search") { !model.scanning }
      try equal(model.chosenGame?.path, chosen, "the game after the search")
      try equal(model.folderProblem, problem, "the folder's refusal after the search")
    }
    // A row clicked before the folder's answer is the newer choice
    let box = try GW2Sandbox(GW2Sandbox.empty, ["scan": game("CrossOver · Steam", "/Bottle"),
                                                "check-game": "hold; " + game("Wrapper · Mine", "/Mine") + #"; touch "$d/answered""#])
    defer { box.remove() }
    let model = try await box.model(route: .existing)
    try await box.until("the search") { model.chosenGame != nil }
    model.choose(gameFolder: URL(fileURLWithPath: "/Mine"))
    model.choose(model.gameFolders[0])
    box.go()
    try await box.until("the folder's answer") { box.has("answered") }
    await model.refresh().value
    try equal(model.chosenGame?.path, "/Bottle", "the game after the folder's late answer")
  }

  private static func questions() async throws {
    let game = #"printf 'game\tFolder · Games\tsteam\t5000000000\tno\tno\t/Games/GW2\n'"#
    let box = try GW2Sandbox(GW2Sandbox.empty, ["scan": game, "install": "echo '@done Copied'", "uninstall": "echo '@done Removed'"])
    defer { box.remove() }
    let model = try await box.model(route: .existing)
    try await box.until("the folders") { model.chosenGame != nil }
    try model.press("Install")
    try await box.until("the copy's question") { model.modal != nil }
    try check(model.modal?.secondaryAction?.title == "Cancel" && box.calls("install").isEmpty, "the copy starts without a yes")
    model.modal?.primaryAction.action()
    try await box.until("the copy") { model.phase == .succeeded(.install, "Copied") }
    try equal(box.calls("install"), ["install import /Games/GW2 --copy --confirm-path /Games/GW2 --confirm-bytes 5000000000 --no-settings"], "the copy")

    try box.set(GW2Sandbox.ready)
    await model.refresh().value
    for answer in ["Cancel", "Uninstall"] {
      model.change("uninstall")
      try await box.until("the uninstall's question") { model.modal != nil }
      try check(box.calls("uninstall").isEmpty, "the uninstall starts without a yes")
      if answer == "Cancel" { model.modal?.secondaryAction?.action() } else { model.modal?.primaryAction.action() }
      try check(model.modal == nil, "the question stays after \(answer)")
    }
    try await box.until("the uninstall") { model.phase == .succeeded(.uninstall, "Removed") }

    // Not while the game runs, nor the only copy of a moved game
    for (status, title) in [(with(GW2Sandbox.ready, ["busy": "game"]), "Can't uninstall now"), (GW2Sandbox.moved, "Can't uninstall yet")] {
      try box.set(status)
      model.askUninstall()
      try await box.until(title) { model.modal?.title == title }
      model.dismissModal()
    }
    try equal(box.calls("uninstall").count, 1, "uninstalls")
  }

  private static func steam() async throws {
    let box = try GW2Sandbox(with(GW2Sandbox.empty, ["steam_status": "not_running"]), ["steam-status": #"cat "$d/steam""#, "install": "echo '@done In.'"])
    defer { box.remove() }
    try box.set(["steam_status": "not_running", "steam_reason": "Open Steam first."], file: "steam")
    let model = try await box.model()
    try await box.until("Steam's reason") { model.screen.stage.bodyText == "Open Steam first." }
    model.askInstall()
    try await Task.sleep(for: .milliseconds(300))
    try check(box.calls("install").isEmpty && model.modal == nil, "an install without Steam")
    model.choose(.arenanet)
    try equal(model.titles, ["Install"], "ArenaNet's buttons")
    model.choose(.steam)
    try box.set(["steam_status": "ok", "steam_reason": "Steam is ready."], file: "steam")
    try box.set(GW2Sandbox.empty)
    try model.press("Retry")
    try equal(model.titles, ["Checking Steam"], "Retry")
    try await box.until("Steam") { model.titles == ["Install"] }

    // A slow answer never replaces a newer status, and Retry asks again while one is out
    let slow = try GW2Sandbox(with(GW2Sandbox.ready, ["steam_status": "error"]), [
      "steam-status": #"if mkdir "$d/first" 2>/dev/null; then hold; echo steam_status=not_running; touch "$d/late"; else cat "$d/steam"; fi"#,
    ])
    defer { slow.remove() }
    try slow.set(["steam_status": "not_signed_in", "steam_reason": "Sign in first."], file: "steam")
    let other = try await slow.model()
    try await slow.until("the slow check") { slow.has("first") }
    try other.press("Retry")
    try await slow.until("Retry's own answer") { other.screen.stage.bodyText == "Sign in first." }
    try slow.set(GW2Sandbox.ready)
    other.refresh()
    try await slow.until("Steam") { other.titles == ["Play"] }
    slow.go()
    try await slow.until("the late answer") { slow.has("late") }
    try await Task.sleep(for: .milliseconds(200))
    try check(other.steamProblem == nil && !other.retryingSteam, "a late answer counted: \(other.steamProblem ?? "")")
  }

  // As gw2om.sh's sign_in_into: the setting, and ArenaNet while the launch options have -provider Portal
  private static func signIn() async throws {
    let rows: [([String: String], Bool)] = [
      ([:], true), (["account": "arenanet"], false), (["launchopts": "-maploadinfo -Provider PORTAL"], false),
      (["launchopts": "-provider Steam portal"], true), (["launchopts": "-provider"], true),
    ]
    for (extra, steam) in rows {
      let box = try GW2Sandbox(with(GW2Sandbox.ready, ["steam_status": "not_signed_in"]), settings: with(GW2Sandbox.settings, extra),
                               ["steam-status": "echo steam_status=not_signed_in"])
      defer { box.remove() }
      let model = try await box.model()
      try check(model.signsInWithSteam == steam && model.titles.first == (steam ? "Open Steam" : "Play") && !model.canBuyGems,
                "signing in with \(extra): \(model.titles)")
    }
  }

  private static func play() async throws {
    let box = try GW2Sandbox(GW2Sandbox.ready, ["play": "echo '@error The engine is busy.'; exit 1", "session-status": "echo stage=none"])
    defer { box.remove() }
    let model = try await box.model()
    try model.press("Play")
    model.play()
    try await box.until("the reason") { model.launchFailure != nil }
    try check(box.calls("play").count == 1 && model.session == nil && model.modal == nil, "a failed Play: \(box.calls("play"))")
    try equal(model.screen.stage.bodyText, "The engine is busy.", "its reason")
    // it stays through later looks at the status, until the next Play
    await model.refresh().value
    try equal(model.screen.stage.bodyText, "The engine is busy.", "the reason after a look at the status")
    for (script, want) in [("exit 3", "Couldn't start Guild Wars 2 (code 3)."), ("echo 'dyld: no library' >&2; kill -9 $$", "Couldn't start Guild Wars 2 (signal 9). dyld: no library")] {
      try box.write("play.sh", script)
      try model.press("Try Again")
      try check(model.launchFailure == nil, "the old reason stays")
      try await box.until("the reason") { model.launchFailure != nil }
      try equal(model.launchFailure, want, "the reason after \(script)")
    }

    // Nobody is signed in to Steam: what it needs comes before the reason
    try box.write("play.sh", #"cp "$d/after" "$d/status"; echo "@error Sign in first.""#)
    try box.write("steam-status.sh", "echo steam_status=not_signed_in; echo 'steam_reason=Sign in first.'")
    try box.set(with(GW2Sandbox.ready, ["steam_status": "not_signed_in"]), file: "after")
    try model.press("Try Again")
    try await box.until("what Steam needs") { model.titles == ["Open Steam", "Retry"] && model.screen.stage.bodyText == "Sign in first." }

    // Quit GW2 on Mac after launch: only once the game starts
    let quits = try GW2Sandbox(GW2Sandbox.ready, ["play": "echo '@error No.'", "session-status": "echo stage=none"])
    defer { quits.remove() }
    let other = try await quits.model()
    var quit = 0
    other.onQuit = { quit += 1 }
    other.change("quitAfterLaunch")
    try other.press("Play")
    try await quits.until("the reason") { other.launchFailure != nil }
    try quits.write("play.sh", "echo '@done Starting Guild Wars 2.'")
    try other.press("Try Again")
    try await quits.until("the quit") { quit > 0 }
    try check(quit == 1 && quits.preferences.bool(forKey: GW2LauncherModel.quitAfterLaunchKey), "the app quit \(quit) times")
  }

  private static func playAfterUpdate() async throws {
    let old = with(GW2Sandbox.ready, ["engine_installed": "old"])
    let box = try GW2Sandbox(with(old, ["busy": "steam"]), [
      "repair": #"echo "@phase 1"; hold; cp "$d/after" "$d/status"; echo "@done Repaired.""#,
      "play": "echo '@done Starting Guild Wars 2.'", "session-status": "echo stage=none",
    ])
    defer { box.remove() }
    try box.set(GW2Sandbox.ready, file: "after")
    let model = try await box.model()
    try await box.until("the wait for the old Steam") { model.phase == .waitingForEngine }
    model.play()
    model.play()
    try equal(model.screen.stage.footnoteText, "Guild Wars 2 starts once the update finishes.", "what Play will do")
    try box.set(old)
    try await box.until("the update") { model.phase == .working(.repair) }
    model.play()
    box.go()
    try await box.until("the game") { model.session != nil && !model.launching }
    try await Task.sleep(for: .milliseconds(300))
    try check(box.calls("repair").count == 1 && box.calls("play") == ["play"], "\(box.calls("repair")), \(box.calls("play"))")

    // An update that fails tells why, and Play is there to try again
    let broken = try GW2Sandbox(old, ["repair": "echo '@error No network.'"])
    defer { broken.remove() }
    let other = try await broken.model()
    try await broken.until("the failure") { other.phase == .failed(.repair, "No network.") && !other.busy }
    try other.press("Play")
    try await broken.until("the second try") { broken.calls("repair").count == 2 && other.pendingPlay == nil && !other.busy }
    try check(broken.calls("play").isEmpty && other.titles == ["Try Again", "Play"], "after a failed update: \(other.titles)")
  }

  private static func skipShaders() async throws {
    let box = try GW2Sandbox(GW2Sandbox.ready, [
      "play": #"echo "@step Preparing shaders"; echo "@progress shaders 1204 6432"; hold; echo "@step Starting Guild Wars 2"; sleep 0.3; echo "@done Starting Guild Wars 2.""#,
      "skip-prewarm": #"touch "$d/go"; echo "@done Skipped.""#, "session-status": "echo stage=none",
    ])
    defer { box.remove() }
    let model = try await box.model()
    try model.press("Play")
    try await box.until("the count") { model.preparing?.progress != nil }
    let shown = model.screen.stage
    try check(shown.progress?.detail == "1,204 of 6,432 shaders" && shown.progress?.fraction == 1204.0 / 6432, "\(shown.progress?.detail ?? "no count")")
    let started = model.session?.started ?? .distantPast
    try model.press("Skip")
    model.skipPreparing()
    try await box.until("the game's start") { model.launching && model.preparing == nil }
    try check((model.session?.started ?? .distantPast) > started, "the start counts from the shaders")
    try await box.until("the game") { !model.launching }
    try check(box.calls("skip-prewarm").count == 1 && box.calls("play").count == 1 && model.launchFailure == nil && model.session != nil,
              "after Skip: \(box.calls("skip-prewarm")), \(box.calls("play")), \(model.launchFailure ?? "")")
  }

  private static func buyGems() async throws {
    let box = try GW2Sandbox(GW2Sandbox.ready, ["play": "echo '@done Starting Guild Wars 2.'", "session-status": "echo stage=none"])
    defer { box.remove() }
    let model = try await box.model()
    model.askBuyGems()
    try check(model.modal?.secondaryAction?.title == "Cancel" && box.calls("play").isEmpty, "Buy gems starts without a yes")
    model.modal?.primaryAction.action()
    try await box.until("the game") { model.session != nil && !model.launching }
    try check(box.calls("play") == ["play --buy-gems"] && model.session?.buyGems == true && !model.canBuyGems, "Buy gems ran \(box.calls("play"))")
    try box.write("session-status.sh", "echo stage=none; echo game=yes; echo watching=no")
    try await box.until("the end of the session") { model.session == nil }
    try box.write("session-status.sh", "echo stage=none")
    try model.press("Play")
    try await box.until("the next Play") { box.calls("play").count == 2 && !model.launching }
    try check(box.calls("play").last == "play" && model.session?.buyGems == false, "the next Play ran \(box.calls("play"))")
  }

  private static func followed() async throws {
    let running = with(GW2Sandbox.ready, ["session": "live", "busy": "game", "game": "no"])
    let box = try GW2Sandbox(running, ["session-status": "echo stage=starting_game; echo game=yes; echo watching=yes"])
    defer { box.remove() }
    let model = try await box.model()
    try await box.until("the start") { model.titles == ["Starting"] }
    try box.write("session-status.sh", "echo stage=playing; echo game=yes; echo watching=yes; echo game_elapsed=65")
    try await box.until("the game") { model.titles == ["Show Game"] }
    let start = model.session?.gameStart ?? .distantPast
    try check(abs(Date().timeIntervalSince(start) - 65) < 3, "the time played: \(Date().timeIntervalSince(start)) s")
    try equal(GW2Stage.sessionElapsedText(fallback: "x", start: start, at: start + 3725), "01:02:05", "the clock")
    model.change("repair")
    try await box.until("why not") { model.modal?.title == "Can't repair now" }
    model.dismissModal()
    try box.set(GW2Sandbox.ready)
    try box.write("session-status.sh", "echo stage=none; echo game=no; echo watching=no")
    try await box.until("the end") { model.session == nil && model.titles == ["Play"] }
  }

  // The loop of the last game still rests when Play starts the next one, and ends without its rest
  private static func playedAgain() async throws {
    let box = try GW2Sandbox(with(GW2Sandbox.ready, ["session": "live"]), [
      "play": "echo '@done Starting Guild Wars 2.'", "session-status": "echo stage=none; echo game=no; echo watching=yes",
    ])
    defer { box.remove() }
    let monitor = GW2SessionMonitor(find: { _, _ in nil })
    let model = try await box.model(monitor: monitor)
    try await box.until("the wait for a restart") { model.session?.watching == true }
    try box.write("session-status.sh", "echo stage=playing; echo game=yes; echo watching=yes")
    try model.press("Play")
    try await box.until("the game") { model.panel == .playing }
    // (the old loop rests 1 s, the new one 5 s)
    try await Task.sleep(for: .milliseconds(1200))
    let looks = box.calls("session-status").count
    monitor.onChange()
    try await box.until("a look at once", seconds: 2) { box.calls("session-status").count > looks }
  }

  private static func showGame() async throws {
    let box = try GW2Sandbox(with(GW2Sandbox.ready, ["busy": "game"]), ["session-status": "echo stage=playing; echo game=yes; echo watching=yes; echo game_pid=77"])
    defer { box.remove() }
    var asked = [String]()
    let model = try await box.model(monitor: GW2SessionMonitor(find: { pid, prefix in
      asked.append("\(pid ?? 0) \(prefix?.lastPathComponent ?? "")")
      return nil
    }))
    try await box.until("the game") { model.panel == .playing }
    // one that runs but can't be found
    try model.press("Show Game")
    try await box.until("the answer") { model.modal?.title == "Guild Wars 2 is running" }
    try check(asked.contains("77 bottle"), "it looked for \(asked)")
    model.dismissModal()
    // one that has just closed
    try box.set(GW2Sandbox.ready)
    try box.write("session-status.sh", "echo stage=none; echo game=no; echo watching=no")
    model.showGame()
    try await box.until("the answer") { model.modal?.title == "Game closed" }
    try await box.until("the buttons") { model.titles == ["Play"] }
    try check(box.calls("play").isEmpty && !model.launching && model.session == nil, "Show Game started the game")
  }

  private static func appUpdate() async throws {
    let box = try GW2Sandbox(GW2Sandbox.ready, ["repair": "hold; echo '@done Repaired.'", "set": "sleep 0.2; echo '@done Saved.'", "session-status": "echo stage=playing; echo game=yes; echo watching=yes"])
    defer { box.remove() }
    let model = try await box.model()
    var relaunches = 0
    func offer() -> Bool { model.updater.postpone(version: "1.0.1") { relaunches += 1 } }
    try check(!offer(), "an update waits for nothing")
    model.change("repair")
    try await box.until("the repair's start") { model.busy }
    try check(offer() && model.waitingVersion == "1.0.1", "an update in a repair")
    box.go()
    try await box.until("the repair") { !model.busy }
    try check(relaunches == 1 && model.waitingVersion == nil, "the update after the repair: \(relaunches)")
    model.settings.set("retina", "off")
    try check(offer(), "an update while a setting is saved")
    try await box.until("the setting") { relaunches == 2 && !model.settings.saving }
    try box.set(with(GW2Sandbox.ready, ["busy": "game", "session": "live"]))
    model.refresh()
    try await box.until("the game") { model.panel == .playing }
    relaunches = 0
    try check(offer() && model.titles == ["Show Game"], "an update while the game runs")
    try equal(model.screen.stage.status.label, "Restart pending", "the status")
    try box.set(GW2Sandbox.ready)
    try box.write("session-status.sh", "echo stage=none; echo game=no; echo watching=no")
    try await box.until("the relaunch") { relaunches == 1 }
  }

  private static func engineSync() async throws {
    // What Play settles by itself stops nothing. A word a later gw2om.sh may use doesn't either.
    for word in ["ok", "needs_sync", "later", nil] {
      var status = GW2Sandbox.ready
      status["engine_sync"] = word
      let box = try GW2Sandbox(status, ["play": "echo '@done Starting Guild Wars 2.'", "session-status": "echo stage=none"])
      defer { box.remove() }
      let model = try await box.model()
      try equal(model.titles, ["Play"], "the buttons with \(word ?? "no word")")
      try model.press("Play")
      try await box.until("the game") { model.session != nil && !model.launching }
      try check(box.calls("play") == ["play"] && box.calls("repair").isEmpty, "Play with \(word ?? "no word")")
    }
    let box = try GW2Sandbox(with(GW2Sandbox.ready, ["engine_sync": "needs_repair"]), ["repair": #"cp "$d/after" "$d/status"; echo "@done Repaired.""#])
    defer { box.remove() }
    try box.set(GW2Sandbox.ready, file: "after")
    let model = try await box.model()
    try check(box.calls("repair").isEmpty, "a repair without a press")
    try model.press("Help")
    try check(model.navigation.activeDrawer == .settings && model.navigation.selectedSettingsTabID == GW2SettingsTab.help.rawValue, "Help opens \(model.navigation.selectedSettingsTabID ?? "")")
    try model.press("Repair Engine")
    try await box.until("the repair") { model.titles == ["Play"] && !model.busy }
    try equal(model.screen.stage.header, .heading("Repair complete"), "the heading")
  }

  private static func diskImage() async throws {
    let box = try GW2Sandbox()
    defer { box.remove() }
    let model = try await box.model(place: .diskImage)
    model.refresh()
    model.play()
    model.openSettings()
    for id in ["retina", "arcdps", "repair", "reinstall-engine", "collect-logs"] { try check(!model.change(id), "\(id) from the disk image") }
    try await Task.sleep(for: .milliseconds(200))
    try check(!box.has("calls"), "the disk image ran a script")
  }
}
