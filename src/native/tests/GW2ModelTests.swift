import AppKit
import SwiftUI

// The launcher's own checks, in the app only with -D GW2_MODEL_TESTS. scripts/ui-render.sh and
// ./build.sh --test-model run them:
//
//   --test-model         every check, each with a gw2om.sh, a folder and preferences of its own
//   --render <folder>    a picture of every state (GW2Preview), and the slides frame by frame
//
// Nothing here starts the game, and no more than a sliver of a window is on screen (GW2Camera).
@MainActor
enum GW2ModelTests {
  typealias Case = (name: String, body: @MainActor () async throws -> Void)

  // The first run side by side, since most of their time is spent waiting for scripts. Those of the
  // window and the quit time what they do, and run alone.
  private static let cases: [Case] = processCases + replyCases + stageCases + settingsCases
  private static let alone: [Case] = windowCases + motionCases + quitCases
  private static var checks = 0

  static func main(_ arguments: [String]) -> Bool {
    switch arguments.first {
    case "--hold":
      // an app for GW2SessionMonitor to find, in another bundle than the loader's
      NSApplication.shared.setActivationPolicy(.accessory)
      DispatchQueue.main.asyncAfter(deadline: .now() + 20) { exit(0) }
      NSApp.run()
      exit(0)
    case "--test-model": run { await test() }
    case "--render" where arguments.count == 2: run { await render(URL(fileURLWithPath: arguments[1])) }
    default: return false
    }
  }

  private static func run(_ work: @escaping @MainActor () async -> Bool) -> Never {
    setvbuf(stdout, nil, _IOLBF, 0)
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    guard Kit.registerFonts() else {
      print("FAIL the fonts aren't in \(Kit.resources.path)")
      exit(1)
    }
    Task { exit(await work() ? 0 : 1) }
    app.run()
    exit(1)
  }

  private static func test() async -> Bool {
    let bundle = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
    let before = UserDefaults.standard.persistentDomain(forName: bundle) as NSDictionary?
    var failed = 0
    func run(_ test: Case) async {
      do {
        try await within(60, test.name, test.body)
        print("ok \(test.name)")
      } catch {
        failed += 1
        print("FAIL \(test.name): \(error.localizedDescription)")
      }
    }
    try? await together(cases) { await run($0) }
    for test in alone { await run(test) }
    await run(("the app's own preferences stay as they were", {
      try check(UserDefaults.standard.persistentDomain(forName: bundle) as NSDictionary? == before, "a check wrote to them")
    }))
    let count = cases.count + alone.count + 1
    print(failed == 0 ? "ok \(count) cases, \(checks) checks" : "FAIL \(failed) of \(count) cases")
    return failed == 0
  }

  private static func render(_ folder: URL) async -> Bool {
    do {
      try await GW2Preview.render(to: folder)
      for film in try await films() {
        for (number, frame) in film.between.enumerated() {
          try GW2Camera.png(frame).write(to: folder.appendingPathComponent(String(format: "slide-%@-%02d.png", film.name, number + 1)))
        }
      }
      print("ok \(GW2Preview.stage.count + GW2Preview.covered.count) states drawn to \(folder.path)")
      return true
    } catch {
      print("FAIL \(error.localizedDescription)")
      return false
    }
  }

  // MARK: Helpers

  static func check(_ passed: Bool, _ what: @autoclosure () -> String) throws {
    checks += 1
    if !passed { throw GW2Failure(what()) }
  }

  static func equal<T: Equatable>(_ got: T, _ want: T, _ what: @autoclosure () -> String) throws {
    try check(got == want, "\(what()): \(got), not \(want)")
  }

  // Ends the whole run when the body doesn't: a main thread that hangs never gets to say so itself.
  static func within(_ seconds: Double, _ what: String, _ body: () async throws -> Void) async throws {
    let hang = DispatchWorkItem {
      print("FAIL \(what): still not done after \(seconds) s")
      exit(1)
    }
    DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: hang)
    defer { hang.cancel() }
    try await body()
  }

  static func together<Item: Sendable>(_ items: [Item], lanes: Int = 6, _ work: @escaping @MainActor (Item) async throws -> Void) async throws {
    let tasks = (0..<lanes).map { lane in
      Task { @MainActor in
        for index in stride(from: lane, to: items.count, by: lanes) { try await work(items[index]) }
      }
    }
    for task in tasks { try await task.value }
  }

  // MARK: - Which process is the game

  private static var processCases: [Case] { [("a process is the game only by its own name and prefix", processes),
                                             ("the same from the kernel", liveProcesses)] }

  // KERN_PROCARGS2 as the kernel packs it: argc, the program's path, padding, the arguments, the environment
  private static func packed(_ arguments: [String], _ environment: [String]) -> [UInt8] {
    withUnsafeBytes(of: Int32(arguments.count)) { Array($0) } + Array("/engine/bin/wine".utf8) + [0, 0, 0, 0]
      + (arguments + environment).flatMap { Array($0.utf8) + [0] }
  }

  private static func processes() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("gw2-model-tests.\(UUID().uuidString)")
    let prefix = folder.appendingPathComponent("bottle"), link = folder.appendingPathComponent("link")
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: prefix, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: prefix)

    let mine = ["HOME=/Users/you", "WINEPREFIX=" + prefix.path, "WINESERVER=/engine/bin/wineserver"]
    let other = ["WINEPREFIX=" + folder.appendingPathComponent("other").path]
    let game = #"C:\Program Files\Guild Wars 2\Gw2-64.exe"#, wine = folder.path + "/GW2 on Mac.app/engine/bin/wine"
    let corpus: [(what: String, arguments: [String], environment: [String], game: Bool)] = [
      ("the game, named by Wine", [game, "-provider", "Steam"], mine, true),
      ("the game, with arguments Wine has emptied", [game, "", ""], mine, true),
      ("the game through the loader", [wine, "/g/Gw2-64.exe"], mine, true),
      ("the game through the preloader", ["wine64-preloader", wine, "/g/gw2-64.exe"], mine, true),
      ("the game through start /unix", [wine, "start", "/unix", "/g/GW2-64.EXE"], mine, true),
      ("the game through start.exe", [wine, "start.exe", "/wait", "/exec", game], mine, true),
      ("the game through start in a folder", [wine, "start", "/d", "/g", "/unix", "/g/gw2-64.exe"], mine, true),
      ("the game in a linked prefix", [game], ["WINEPREFIX=" + link.path], true),
      ("the game in another prefix", [game], other, false),
      ("the game in a relative prefix", [game], ["WINEPREFIX=bottle"], false),
      ("the game in no prefix", [game], ["WINEPREFIX="], false),
      ("a helper that reads the game", ["/app/prewarm.exe", "--progress", "--input", "/g/gw2-64.exe"], mine, false),
      ("a helper, named by Wine", [#"Z:\app\prewarm.exe"#, "--input", "/g/shaders.bin", "--input", "/g/gw2-64.exe"], mine, false),
      ("a helper through the loader", [wine, "/app/prewarm.exe", "--input", "/g/gw2-64.exe"], mine, false),
      ("a helper through the preloader", ["wine64-preloader", wine, "/app/prewarm.exe", "--input", "/g/gw2-64.exe"], mine, false),
      ("an option before the game", [wine, "--input", "/g/gw2-64.exe"], mine, false),
      ("a helper in a folder named as the game", [wine, "start", "/d", "/g/gw2-64.exe", "/unix", "/app/prewarm.exe"], mine, false),
      ("a helper in such a folder on C:", [wine, "start", "/b", "/d", #"C:\gw2-64.exe"#, #"C:\prewarm.exe"#, "gw2-64.exe"], mine, false),
      ("ArenaNet's installer", [#"C:\Gw2Setup-64.exe"#], mine, false),
      ("a program whose name ends the same", [#"C:\notgw2-64.exe"#], mine, false),
      ("the loader alone", [wine], mine, false),
    ]
    for row in corpus {
      let info = GW2SessionMonitor.parseProcArgs2(packed(row.arguments, row.environment))
      for known in [false, true] { try equal(GW2SessionMonitor.isGame(info, known: known, prefix: prefix), row.game, row.what) }
    }

    // macOS can keep the environment to itself: then only the pid gw2om.sh named is the game
    let bare = GW2SessionMonitor.parseProcArgs2(packed([game, "WINEPREFIX=" + prefix.path], ["HOME=/Users/you"]))
    try equal(bare, .init(guest: game, prefix: nil), "a prefix among the arguments")
    try check(!GW2SessionMonitor.isGame(bare, known: false, prefix: prefix) && GW2SessionMonitor.isGame(bare, known: true, prefix: prefix),
              "a game whose environment can't be read")

    let whole = packed([game], mine)
    let cut: [[UInt8]] = [[], [1, 0, 0, 0], [0, 0, 0, 0, 0x2F, 0, 0x61, 0], [0xFF, 0xFF, 0xFF, 0xFF, 0x2F, 0, 0x61, 0],
                          [99, 0, 0, 0, 0x2F, 0, 0x61, 0], [0xFF, 0xFF, 0xFF, 0x7F, 0x2F, 0, 0x61, 0], Array(whole.prefix(40))]
    for buffer in cut { try check(GW2SessionMonitor.parseProcArgs2(buffer) == nil, "a cut buffer of \(buffer.count) bytes") }

    func info(_ row: Int) -> GW2SessionMonitor.ProcInfo? { GW2SessionMonitor.parseProcArgs2(packed(corpus[row].arguments, corpus[row].environment)) }
    let helper = corpus.firstIndex { $0.what.hasPrefix("a helper") } ?? 0, foreign = corpus.firstIndex { !$0.game } ?? 0
    let read: (pid_t) -> GW2SessionMonitor.ProcInfo? = { [310: info(helper), 311: info(foreign), 312: info(0), 313: info(2)][$0] ?? nil }
    func find(_ pids: [pid_t], known: pid_t? = nil) -> pid_t? {
      GW2SessionMonitor.findGame(pids, known: known, prefix: prefix, read: read)
    }
    try equal(find([310, 311, 313]), 313, "the game among helpers and another app's game")
    try equal(find([312, 313], known: 313), 313, "the game gw2om.sh named")
    try equal(find([310, 312], known: 310), 312, "a pid that is a helper now")
    try equal(find([310, 311, 314]), nil, "no game of mine")
  }

  // Two apps of this program: a helper that names the game among its arguments, and one that runs
  // under the game's name, as the guest's does once Wine has renamed it. macOS has the same bundle
  // for both, and it isn't the loader's.
  private static func liveProcesses() async throws {
    guard let program = Bundle.main.executablePath else { throw GW2Failure("this program has no path") }
    let prefix = URL(fileURLWithPath: "/private/tmp/gw2-model-tests/bottle")
    let game = #"C:\Program Files\Guild Wars 2\Gw2-64.exe"#
    for (name, want) in [("/app/prewarm.exe", false), (game, true)] {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: "/bin/bash")
      process.arguments = ["-c", #"exec -a "$1" "$0" --hold --input "/Games/Guild Wars 2/gw2-64.exe""#, program, name]
      process.environment = ["WINEPREFIX": prefix.path]
      try process.run()
      defer { process.terminate() }
      let pid = process.processIdentifier
      var info: GW2SessionMonitor.ProcInfo?
      for _ in 0..<500 where info?.guest != name || !NSWorkspace.shared.runningApplications.contains(where: { $0.processIdentifier == pid }) {
        try await Task.sleep(for: .milliseconds(20))
        info = GW2SessionMonitor.arguments(pid)
      }
      try equal(info, .init(guest: name, prefix: prefix.path), "what the kernel has of \(name)")
      for known in [nil, pid] {
        try equal(GW2SessionMonitor().game(known: known, prefix: prefix)?.processIdentifier, want ? pid : nil, "the game while \(name) runs")
      }
      try equal(GW2SessionMonitor.isGame(info, known: false, prefix: prefix), want, name)
      try check(!GW2SessionMonitor.isGame(info, known: true, prefix: URL(fileURLWithPath: "/private/tmp/other")), "\(name) in another prefix")
    }
    try check(GW2SessionMonitor.arguments(0) == nil && GW2SessionMonitor.arguments(-1) == nil, "no process")
  }

  // MARK: - What gw2om.sh says

  private static var replyCases: [Case] { [("gw2om.sh's lines and reasons", replies), ("a script that doesn't answer or end", timeLimits),
                                                  ("what starts by itself", nextSteps)] }

  private static func replies() throws {
    // cut inside a word, inside a character and at the end
    let text = "@phase 2\n\n@progress Žluťoučký 1 2\n@done All set"
    for size in [1, 2, 3, 7, 1000] {
      var reader = GW2LineReader(), lines = [String]()
      let bytes = Array(text.utf8)
      for start in stride(from: 0, to: bytes.count, by: size) { lines += reader.feed(Data(bytes[start..<min(start + size, bytes.count)])) }
      try equal(lines + [reader.finish(), reader.finish()].compactMap { $0 }, text.components(separatedBy: "\n"), "lines of \(size) bytes")
    }

    let mixed = GW2Reply("fpscap=60\nbad key=1\n=2\nno value\npath=/a=b\n@error First.\n@error Second.\n@donez no\n@done  Done. ")
    try equal(mixed.values, ["fpscap": "60", "path": "/a=b"], "the values")
    try check(mixed.error == "First." && mixed.done == "Done." && !mixed.succeeded, "an @error next to a @done")

    let failures: [(String, GW2Reply.End, String, String)] = [
      ("@error Steam isn't running.", .exited(1), "noise", "Steam isn't running."),
      ("", .exited(0), "", "It failed."),
      ("", .exited(127), "gw2om.sh: line 4: /Users/else/x: No such file\n\n", "It failed (code 127). gw2om.sh: line 4: /Users/USER/x: No such file"),
      ("", .signalled(9), "", "It failed (signal 9)."),
      ("", .timedOut, "", "It failed (no answer in time)."),
      ("", .unstarted, "by someone@example.com", "It failed (it did not start). by EMAIL"),
    ]
    for (output, end, errors, want) in failures {
      var reply = GW2Reply(output, end: end)
      reply.errorOutput = errors
      try equal(reply.failure("It failed"), want, "the reason after \(end)")
    }
    try equal(GW2Reply.sanitize("\(NSHomeDirectory())/Library/x"), "~/Library/x", "my home folder in a reason")
    try equal(GW2Reply.sanitize(String(repeating: "x", count: 300))?.count, 160, "a long reason")

    let progress: [(String, String?, Double?)] = [
      ("@progress Guild Wars 2 21400000000 0", "Guild Wars 2 · 21 GB so far", nil),
      ("@progress Guild Wars 2 31200000000 72400000000", "Guild Wars 2 · 31 GB of 72 GB", 312.0 / 724),
      ("@progress Gw2Setup-64.exe 1700000 3400000", "Gw2Setup-64.exe · 1.7 of 3.4 MB", 0.5),
      ("@progress shaders 1204 6432", "1,204 of 6,432 shaders", 1204.0 / 6432),
      ("@progress Guild Wars 2 5 4", "Guild Wars 2 · 0.0 of 0.0 MB", 1),
    ]
    for (line, text, fraction) in progress {
      let got = GW2Progress(line: line)
      try check(got?.text == text && got?.fraction == fraction, "\(line): \(got?.text ?? "nothing"), \(got?.fraction ?? -1)")
    }
    for line in ["@progress x 1", "@progress x -1 2", "@progress x 1 y", "progress x 1 2"] { try check(GW2Progress(line: line) == nil, line) }
  }

  private static func timeLimits() async throws {
    let box = try GW2Sandbox(GW2Sandbox.ready, [
      "slow": "echo a=1; exec sleep 30", "deaf": "trap '' TERM; echo a=1; while :; do sleep 0.1; done", "child": "echo a=1; sleep 6 & exit 0",
    ])
    defer { box.remove() }
    let backend = GW2BackendClient(resources: box.folder)
    // the KILL comes 2 s after the TERM, and a child that keeps the pipe open gets 1 s
    for (command, limit, end, times) in [("slow", 0.3, .timedOut, 0.3...2), ("deaf", 0.3, .timedOut, 2.3...4), ("child", nil, .exited(0), 1...3)]
      as [(String, TimeInterval?, GW2Reply.End, ClosedRange<Double>)] {
      var reply = GW2Reply()
      let took = await ContinuousClock().measure { reply = await backend.run([command], timeout: limit) } / .seconds(1)
      try check(reply.end == end && reply.values == ["a": "1"] && times.contains(took), "\(command) after \(took) s: \(reply.end), \(reply.values)")
    }
  }

  private static func nextSteps() throws {
    let move = ["installed": "no", "move": "yes", "move_busy": "none", "macos_ok": "yes", "arch": "arm64"]
    let noMove = GW2Phase.failed(.move, "x")
    let moves: [([String: String], GW2Phase, GW2Next)] = [
      ([:], .idle, .start), (["move_busy": "steam"], .idle, .wait), (["move_busy": "game"], .waitingForOld, .wait),
      ([:], .waitingForOld, .start), ([:], noMove, .none), (["move_busy": "steam"], noMove, .none),
      ([:], .succeeded(.move, "x"), .none), ([:], .working(.move), .none),
      (["installed": "yes"], .idle, .none), (["move": "no"], .idle, .none), (["macos_ok": "no"], .idle, .none),
      (["arch": "x86_64"], .idle, .none),
    ]
    for (extra, phase, want) in moves {
      try equal(GW2Next.move(move.merging(extra) { $1 }, phase: phase), want, "the move, \(extra) \(phase)")
    }

    let old = ["installed": "yes", "engine_installed": "old", "busy": "none", "session": "none", "macos_ok": "yes", "arch": "arm64"]
    let noRepair = GW2Phase.failed(.repair, "x")
    let engines: [([String: String], GW2Phase, Bool, Bool, GW2Next)] = [
      ([:], .idle, false, false, .start), (["busy": "leftovers"], .idle, false, false, .start),
      (["busy": "steam"], .idle, false, false, .wait), (["busy": "installer"], .idle, false, false, .wait),
      (["busy": "session"], .idle, false, false, .wait), (["session": "live"], .idle, false, false, .wait),
      (["busy": "game"], .waitingForEngine, false, false, .wait), ([:], .waitingForEngine, false, false, .start),
      ([:], .idle, true, false, .none), ([:], noRepair, true, false, .none), (["busy": "steam"], noRepair, true, false, .none),
      ([:], .succeeded(.repair, "x"), true, false, .none), ([:], .working(.repair), true, true, .none),
      // Play takes a failed update up again
      ([:], noRepair, true, true, .start), (["busy": "steam"], noRepair, true, true, .wait), ([:], .waitingForEngine, true, true, .start),
      (["engine_installed": "other"], .idle, false, true, .none), (["engine_installed": "yes"], .idle, false, false, .none),
      (["stage": "waiting_game", "game": "no", "busy": "steam"], .idle, false, false, .none),
      (["stage": "waiting_game", "game": "no"], .idle, false, false, .start),
      (["installed": "no"], .idle, false, false, .none), (["macos_ok": "no"], .idle, false, false, .none), (["arch": "x86_64"], .idle, false, false, .none),
    ]
    for (extra, phase, attempted, play, want) in engines {
      try equal(GW2Next.engineUpdate(old.merging(extra) { $1 }, phase: phase, attempted: attempted, playPending: play), want,
                "the engine update, \(extra) \(phase) attempted \(attempted) play \(play)")
    }

    // The session: a restart's gap keeps it, its watcher's end ends it, and a Play counts from its own start
    var session = GW2Session(fromPlay: false)
    try equal(session.statusArguments, ["session-status"], "a session the app found")
    let steps: [([String: String], Bool, GW2Session.Stage?)] = [
      (["stage": "starting_game", "game": "no", "watching": "yes"], true, .starting),
      (["stage": "playing", "game": "yes", "watching": "yes", "game_elapsed": "65"], true, .playing),
      (["stage": "none", "game": "no", "watching": "yes"], true, nil),
      ([:], true, nil),
      (["stage": "playing", "game": "yes", "watching": "yes"], true, .playing),
      (["stage": "none", "game": "no", "watching": "no"], false, nil),
    ]
    for (number, (values, goesOn, stage)) in steps.enumerated() {
      let went = session.apply(values, launching: false)
      try check(went == goesOn && session.stage == stage, "the session, step \(number + 1): \(went), \(String(describing: session.stage))")
    }
    let start = Date(timeIntervalSince1970: 1_000)
    session = GW2Session(fromPlay: true, started: start)
    try equal(session.statusArguments, ["session-status", "--since", "1000"], "a session of Play")
    let none = ["stage": "none"]
    try check(session.apply(none, launching: true, now: start + 300) && session.apply(none, launching: false, now: start + 19)
                && !session.apply(none, launching: false, now: start + 21), "a game that takes its time to show up")
    _ = session.apply(["stage": "playing", "game": "yes", "game_elapsed": "65"], launching: false, now: start + 100)
    try equal(session.gameStart, start + 35, "when the game started")
    _ = session.apply(["stage": "playing", "game": "yes", "game_elapsed": "66"], launching: false, now: start + 102)
    try equal(session.gameStart, start + 35, "the clock after a second's drift")
  }
}
