// The app (SwiftUI). Its one window is the launcher kit's shell (LauncherHostGW2.swift), with what the
// app does next on its stage and Settings, Community, Legal and the release notes in its drawer. It runs
// Resources/gw2om.sh (status, install, finish, repair, uninstall, play), which does the actual work
// and streams its progress back as "@" lines (see the header of src/gw2om.sh). Also here: the menus
// (About, Check for Updates…, Settings…, Collect Logs…, Buy Gems…, Bring Game to Front), with
// Updates.swift (Sparkle, off until there is a feed).
//
// Unlike SWTOR on Mac, the app changes no existing install: it creates its own engine, bottle
// and graphics, and installs the game into them with ArenaNet's own client. With a Steam account the
// game signs in through Steam for Mac (docs/adr/0057).
//
// GW2_ON_MAC_ROOT and GW2_ON_MAC_DRY_RUN in the app's environment are passed on to gw2om.sh (and
// collect-logs.sh), so the window can be tried against a sandbox:
//   GW2_ON_MAC_ROOT=/tmp/gw2om-sandbox "<the app>.app/Contents/MacOS/GW2onMac"

import AppKit
import SwiftUI

// The app's name in its window, menus, About panel and texts and the .app's file name (gw2om.sh's
// APP_NAME, which Info.plist gets from build.sh), as 0.1.x's, and the name of the three folders
// gw2om.sh keeps in ~/Library (its APP_FOLDER), which stay 0.2's own (ADR 0018). A text that names
// a folder uses appFolder.
let appName = "GW2 on Mac"
let appFolder = "GW2 on Mac arm64"

// MARK: - Model

@MainActor @Observable
final class Installer {
  // existing: game files the Mac already has (another Wine app's install), brought into the bottle;
  // its own route (Steam or ArenaNet) comes from those files
  enum Route: String, CaseIterable { case steam, arenanet, existing }
  // A Guild Wars 2 install found by gw2om.sh scan (or chosen with Choose folder…, check-game)
  struct GameFolder: Identifiable, Equatable {
    var id: String { path }
    let source: String        // "CrossOver · Steam"
    let route: Route          // steam if Steam's record is there, else arenanet
    let bytes: Int64
    let sameDisk: Bool        // cloned (instant, no extra space), else copied
    let hasSettings: Bool     // its bottle has the game's settings (Local.dat, GFXSettings)
    let path: String

    // "game\t<source>\t<route>\t<bytes>\t<yes|no>\t<yes|no>\t<path>"
    init?(line: Substring) {
      let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
      guard f.count >= 7, f[0] == "game", let route = Route(rawValue: f[2]) else { return nil }
      self.init(source: f[1], route: route, bytes: Int64(f[3]) ?? 0, sameDisk: f[4] == "yes",
                hasSettings: f[5] == "yes", path: f[6...].joined(separator: "\t"))
    }
    init(source: String, route: Route, bytes: Int64, sameDisk: Bool, hasSettings: Bool, path: String) {
      self.source = source; self.route = route; self.bytes = bytes
      self.sameDisk = sameDisk; self.hasSettings = hasSettings; self.path = path
    }
  }
  // move: GW2 on Mac 0.1's install into this app (gw2om.sh install move), which the window starts by
  // itself at the first start; moveIn: the game moved in again after Rollback (gw2om.sh move-in)
  enum Operation: String { case install, finish, repair, uninstall, move, moveIn = "move-in" }
  enum Phase: Equatable {
    case idle
    case working(Operation)
    // ArenaNet's installer is downloading the game; the window follows it (status)
    case waitingForGame
    // the move waits while something of GW2 on Mac 0.1 runs (status: move_busy, move_wait)
    case waitingForOld
    case waitingForEngine
    case succeeded(Operation, String)
    case failed(Operation, String)
  }
  // A step of the timeline: gw2om.sh announces each with "@phase <id>"
  struct Step: Identifiable, Equatable {
    let id: Int
    let title: String
    let detail: String
  }
  struct Progress: Equatable {
    var label: String
    var done: Int64
    var total: Int64

    var fraction: Double? { total > 0 ? min(1, Double(done) / Double(total)) : nil }
    // "Gw2Setup-64.exe · 2.1 of 3.4 MB"; the label shaders counts them, every other one bytes
    var text: String? {
      if label == "shaders" { return total > 0 ? "\(Installer.count(done)) of \(Installer.count(total)) shaders" : nil }
      if total <= 0 { return done > 0 ? "\(label) · \(Installer.gigabytes(done)) so far" : nil }
      if total > 2_000_000_000 { return "\(label) · \(Installer.gigabytes(done)) of \(Installer.gigabytes(total))" }
      return "\(label) · \(Installer.megabytes(done)) of \(Installer.megabytes(total)) MB"
    }
  }

  // imported: the game's files come from the Mac (a clone or a copy) instead of a download;
  // downloaded: from ArenaNet with its client alone, without its installer (install steam, install
  // arenanet --download). A Steam account's import has no phase 3. repair: gw2om.sh repair and finish
  // end on phase 5, ArenaNet's import on 4
  static func installSteps(_ route: Route, interface: Bool, imported: Bool = false, downloaded: Bool = false,
                           repair: Bool = false) -> [Step] {
    let finishingDetail = interface ? "Interface scaling and shader cache" : "Shader cache and final setup"
    let finishing = Step(id: 5, title: "Finishing up", detail: finishingDetail)
    let common = [
      Step(id: 1, title: "Game engine", detail: "Downloading and setting up the engine"),
      Step(id: 2, title: "Game setup", detail: "Preparing the game environment"),
    ]
    let files = "Copying files while keeping your originals"
    if imported {
      return route == .steam
        ? common + [Step(id: 4, title: "Your game files", detail: files), finishing]
        : common + [
          Step(id: 3, title: "Your game files", detail: files),
          repair ? finishing : Step(id: 4, title: "Finishing up", detail: finishingDetail),
        ]
    }
    return common + (route != .arenanet || downloaded ? [
      Step(id: 3, title: "ArenaNet", detail: "Getting ArenaNet's download ready"),
      Step(id: 4, title: "Install Guild Wars 2", detail: "Downloading the whole game from ArenaNet"),
      finishing,
    ] : [
      Step(id: 3, title: "ArenaNet installer", detail: "Starting the installer you chose"),
      Step(id: 4, title: "Install Guild Wars 2", detail: "Download the game in ArenaNet's installer"),
      finishing,
    ])
  }
  // The move from GW2 on Mac 0.1 (gw2om.sh install move): as an import, its files from 0.1's install
  static func moveSteps(_ route: Route, interface: Bool) -> [Step] {
    let finishingDetail = interface ? "Addons, interface scaling, and shader cache" : "Addons and shader cache"
    let common = [
      Step(id: 1, title: "Game engine", detail: "Downloading and setting up the engine"),
      Step(id: 2, title: "Game setup", detail: "Preparing the environment and settings"),
    ]
    let first = route == .arenanet ? 3 : 4
    return common + [Step(id: first, title: "Move from GW2 on Mac 0.1", detail: "Moving the game, settings, and addons"),
                     Step(id: first + 1, title: "Finishing up", detail: finishingDetail)]
  }
  static let uninstallSteps = [
    Step(id: 1, title: "Stop the game", detail: "Closing Guild Wars 2"),
    Step(id: 2, title: "Remove game files", detail: "Deleting the installed game and setup"),
    Step(id: 3, title: "Remove engine and caches", detail: "Cleaning up app settings while keeping logs"),
  ]

  var status: [String: String] = [:]
  var phase: Phase = .idle
  var step = ""
  var progress: Progress?
  var log: [String] = []
  var warnings: [String] = []
  // the operation shown in the step list, and how far it got
  var operation: Operation = .install
  var stepIndex: Int?
  // The route chosen in the window (kept across launches), and the ArenaNet installer the user
  // dropped (checked by gw2om.sh check-setup)
  var route: Route = Route(rawValue: UserDefaults.standard.string(forKey: "route") ?? "") ?? .steam {
    didSet {
      // (kept only once status says this Mac runs the engine: nothing writes before that)
      if macosChecked { UserDefaults.standard.set(route.rawValue, forKey: "route") }
      if route == .existing && oldValue != .existing { scanGames() }
      if asksSteam, steamAnswer?.status != steamProblem { checkSteam() }
    }
  }
  var setupFile: URL?
  // ArenaNet's route: the app downloads the game itself, or runs the installer in setupFile
  var downloadSetup = true
  var setupCheck: SetupCheck?
  enum SetupCheck: Equatable { case checking, ok(String), bad(String) }
  // Existing game files: what gw2om.sh scan found (and folders chosen), the one chosen, and
  // whether the game's settings come along (on by default)
  var gameFolders: [GameFolder] = []
  var scanning = false
  var scanned = false
  var chosenGame: GameFolder?
  var folderProblem: String?
  var bringSettings = true
  let credits: [String: String]
  // the Play button is starting the game (Play.swift)
  var launching = false
  // that start is preparing the game's shaders first (gw2om.sh play, docs/adr/0061)
  struct Preparing: Equatable { var progress: Progress?, skipping = false }
  var preparing: Preparing?
  var updatingEngine = false
  var playAfterEngineUpdate = false
  private var engineUpdateAttempted = false
  typealias PendingPlay = (buyGems: Bool, then: (_ message: String?, _ started: Bool) -> Void)
  private var pendingPlay: PendingPlay?
  // What gw2om.sh steam-status said last: status has its word too, but not what to do about it
  struct SteamAnswer: Equatable { let status: String, reason: String }
  var steamAnswer: SteamAnswer?
  // Retry waits for the answer
  var retryingSteam = false
  // which check is current (an older one's late answer is dropped)
  private var steamChecks = 0
  // the game's session after Play: its stages, then Playing (Session.swift); nil when none runs
  var session: LaunchSession?
  var sessionTask: Task<Void, Never>?
  // which poller is current (a cancelled one's late result is dropped), and when a session ended
  var sessionGeneration = 0
  var sessionEnded = Date.distantPast
  // an operation has ended (a held app update may go ahead)
  var onIdle: (() -> Void)?
  // the first status, before the window and the menus read it (GW2onMacApp starts Sparkle there)
  // (with whether this Mac runs the engine, status macos_ok=yes)
  var onFirstStatus: ((Bool) -> Void)?

  private var process: Process?
  let script: URL

  // (another script only in scripts/ui-render.swift's checks of the handlers)
  init(script: URL? = nil) {
    self.script = script ?? Kit.resources.appendingPathComponent("gw2om.sh")
    credits = Installer.readProperties(Kit.resources.appendingPathComponent("app.properties"))
  }

  deinit {
    watch?.cancel()
  }

  // MARK: Derived state

  var isBusy: Bool { if case .working = phase { true } else { false } }
  var loaded: Bool { !status.isEmpty }
  var macosOK: Bool { status["macos_ok"] != "no" }
  // Below the engine's macOS (status macos_ok=no) the app opens only to send the player to the
  // fallback release for this macOS (GW2Stage's gate): no move, no install,
  // no Sparkle, and the window calls nothing but status (docs/adr/0021, docs/adr/0040)
  var gated: Bool { status["macos_ok"] == "no" }
  // status has said this Mac runs the engine: what writes (Collect Logs) waits for it
  var macosChecked: Bool { status["macos_ok"] == "yes" }
  var appleSilicon: Bool { status["arch"].map { $0 == "arm64" } ?? true }
  // the setup (engine, bottle and graphics) is in place
  var installed: Bool { status["installed"] == "yes" }
  // (a finished install has its game during a session too, whatever status says then; Play itself
  // still checks for the game before it starts)
  var gameInstalled: Bool {
    status["game"] == "yes" || status["stage"] == "finished" && (status["busy"] == "game" || status["session"] == "live")
  }
  // everything is done: Play
  var ready: Bool { installed && gameInstalled && status["stage"] == "finished" }
  var installedRoute: Route? { Route(rawValue: status["route"] ?? "") }
  // after Rollback: installed, the game back in GW2 on Mac 0.1's folder (status move_game=01)
  var rolledBack: Bool { installed && status["move_game"] == "01" }
  // why GW2 on Mac 0.1 must not start while its game is here
  var moveWarning: String? { status["move_warning"].flatMap { $0.isEmpty ? nil : $0 } }
  // the 0.1.x release Rollback names, and its DMG (gw2om.sh's LAST_01)
  var rollbackVersion: String { status["rollback_version"] ?? "" }
  var rollbackDMG: URL? { URL(string: status["rollback_dmg"] ?? "") }
  // the release the macOS gate offers below MACOS_MIN, and its DMG (gw2om.sh's MACOS_FALLBACKS)
  var fallbackVersion: String { status["fallback_version"] ?? "" }
  var fallbackDMG: URL? { URL(string: status["fallback_dmg"] ?? "") }
  // the route chosen downloads the whole game with ArenaNet's client (gw2om.sh install steam, install
  // arenanet --download)
  var downloadsGame: Bool { route == .steam || route == .arenanet && downloadSetup }
  // that download was paused or cut short: Install picks it up
  var downloadPaused: Bool { status["stage"] == "image" }
  // it runs now
  var downloading: Bool { phase == .working(.install) && downloadsGame && stepIndex == 3 }
  // Steam for Mac can't sign the game in now: gw2om.sh's word for why (not_installed, not_setup,
  // not_running, not_signed_in, not_subscribed, untrusted, error)
  var steamProblem: String? { status["steam_status"].flatMap { $0 == "ok" || $0.isEmpty ? nil : $0 } }
  // Play waits for the player to solve it. (A Steam that only isn't running, gw2om.sh play starts itself)
  var steamStopsPlay: Bool { steamProblem != nil && steamProblem != "not_running" }
  var steamReason: String {
    if let answer = steamAnswer, answer.status == steamProblem { answer.reason } else { "Checking Steam…" }
  }
  // the stage shows that problem (GW2Stage, which knows the launch options too)
  private var asksSteam: Bool {
    steamProblem != nil && panel == .choose && route == .steam || steamStopsPlay && panel == .ready && status["account"] != "arenanet"
  }
  var appVersion: String { credits["version"] ?? "?" }
  var installedVersion: String { status["installed_version"] ?? appVersion }
  var installedOtherVersion: Bool { installed && installedVersion != appVersion }
  var diskFree: Int64 { Int64(status["disk_free"] ?? "") ?? 0 }
  // (a move from 0.1 or Move in renames the game: only the engine and the bottle need room)
  var diskNeeded: Int64 {
    let key = status["move"] == "yes" || status["move_game"] == "01" ? "move_disk_needed" : "disk_needed"
    return Int64(status[key] ?? "") ?? 75_000_000_000
  }
  var diskLow: Bool { loaded && !gameInstalled && diskFree > 0 && diskFree < diskNeeded }
  // What runs (gw2om.sh status "busy"): game, steam, installer (ArenaNet's), session (the
  // bottle's Wine), prewarm (a Play prepares shaders), leftovers, none
  var busy: String { status["busy"] ?? "none" }
  var gameRunning: Bool { busy == "game" }

  // The steps shown: the install's (of the route being installed), or the uninstall's
  var steps: [Step] {
    if operation == .uninstall { return Installer.uninstallSteps }
    let interface = status["uiscale"] == "on"
    if moving { return Installer.moveSteps(Route(rawValue: status["move_route"] ?? "") ?? installedRoute ?? .steam, interface: interface) }
    // an install that runs now follows the route chosen in the window (the status is from before)
    if case .working(.install) = phase {
      return route == .existing
        ? Installer.installSteps(chosenGame?.route ?? .steam, interface: interface, imported: true)
        : Installer.installSteps(route, interface: interface, downloaded: downloadsGame)
    }
    return Installer.installSteps(installedRoute ?? (route == .existing ? chosenGame?.route ?? .steam : route),
                                  interface: interface, imported: imported, repair: true)
  }
  // the game's files came from the Mac (gw2om.sh install import)
  var imported: Bool { status["origin"] == "import" }
  // the move from GW2 on Mac 0.1 runs, waits, or failed while it can still go ahead
  var moving: Bool {
    switch phase {
    case .working(.move), .waitingForOld: return true
    case .failed(.move, _): return status["move"] == "yes"
    default: return false
    }
  }

  // A step's detail; the current one's shows how far it is
  func detail(of step: Step, at index: Int) -> String {
    guard index == stepIndex, let text = progress?.text else { return step.detail }
    return text
  }

  // after an update of the app: an engine with this version's Mullion is this version's (Play
  // only brings the manifest along); anything else, an earlier version's driver too, takes
  // Repair (or the next Play) to update. An engine of another release takes Repair (docs/adr/0016).
  var versionNote: (warn: Bool, text: String) {
    if status["engine_installed"] == "old" || status["engine_installed"] == "other" {
      return (true, "\(installedVersion) · Repair to update")
    }
    guard installedOtherVersion else { return (false, "Installed · \(installedVersion)") }
    return status["graphics"] == "yes"
      ? (false, "Installed · \(appVersion)") : (true, "\(installedVersion) · Repair to update")
  }

  // What the stage shows (rolledBack: the game is in GW2 on Mac 0.1's folder after
  // Rollback, and Move in brings it back)
  enum Panel { case choose, installing, ready, starting, playing, rolledBack }
  var panel: Panel {
    switch phase {
    case .working(.uninstall): return .installing
    case .working(.moveIn): return .rolledBack
    case .working, .waitingForGame, .waitingForOld, .waitingForEngine: return .installing
    case .failed(.move, _) where moving: return .installing
    default:
      guard ready else { return rolledBack ? .rolledBack : .choose }
      switch sessionStage {
      case .playing: return .playing
      case .some: return .starting
      case nil: return .ready
      }
    }
  }

  // Why Install can't go ahead, or nil
  var installBlocker: String? {
    if !loaded { return "Checking this Mac…" }
    if !appleSilicon { return "\(appName) requires a Mac with Apple silicon." }
    if !macosOK {
      return "\(appName) requires macOS \(status["macos_min"] ?? "27.0") or later. This Mac is running macOS \(status["macos"] ?? "?")."
    }
    if route == .arenanet && !downloadSetup {
      switch setupCheck {
      case .ok: break
      case .checking: return "Checking Gw2Setup-64.exe…"
      case .bad(let why): return why
      case nil: return "Drop Gw2Setup-64.exe from ArenaNet's site first."
      }
    }
    if route == .existing && chosenGame == nil {
      return scanning ? "Looking for Guild Wars 2 on this Mac…"
        : "Select a Guild Wars 2 install, or use Choose folder… to locate it."
    }
    return nil
  }

  // MARK: Actions

  // Asks Steam for Mac again (gw2om.sh steam-status), and what to do about its answer
  func checkSteam(retry: Bool = false) {
    retryingSteam = retry
    steamChecks += 1
    let check = steamChecks
    Task {
      let values = Installer.parseStatus(await Installer.capture(script: script, arguments: ["steam-status"]))
      guard check == steamChecks else { return }
      retryingSteam = false
      let word = values["steam_status"] ?? "error"
      steamAnswer = SteamAnswer(status: word, reason: values["steam_reason"] ?? "Couldn't check Steam. Try again.")
      status["steam_status"] = word
    }
  }

  func refresh(then: (() -> Void)? = nil) {
    guard !isBusy else { then?(); return }
    Task {
      let values = Installer.parseStatus(await Installer.capture(script: script, arguments: ["status"]))
      applyStatus(values)
      then?()
    }
  }

  private func applyStatus(_ values: [String: String]) {
    // (a status without macos_ok, from a backend that failed, waits for the next one)
    if let first = onFirstStatus, let ok = values["macos_ok"] { onFirstStatus = nil; first(ok == "yes") }
    status = values
    // (newer than the answer a check still waits for)
    steamChecks += 1
    let retried = retryingSteam
    retryingSteam = false
    guard values["macos_ok"] != "no" else { return }
    let engineNext = Installer.engineUpdateNext(values, phase: phase, attempted: engineUpdateAttempted,
                                                playPending: pendingPlay != nil)
    // a session runs (the window opened while the game starts or runs): follow it. (Not right after
    // a session ended.)
    if !isBusy, engineNext == .none, ready, session == nil, sessionTask == nil,
       values["busy"] == "game" || values["session"] == "live",
       Date().timeIntervalSince(sessionEnded) > 3 {
      followSession(fromPlay: false)
    }
    // A game install that waits for ArenaNet's installer picks up where it was after
    // the app restarts; once the game is there, the finishing touches run (once: a failed finish
    // waits for Install or Repair)
    guard !isBusy else { return }
    switch engineNext {
    case .start:
      stopSession()
      start(.repair)
      return
    case .wait:
      stopSession()
      operation = .repair
      updatingEngine = true
      stepIndex = nil
      progress = nil
      phase = .waitingForEngine
      scheduleGameWatch()
      return
    case .none:
      if phase == .waitingForEngine {
        phase = .idle
        updatingEngine = false
        cancelWatch()
        if let resume = takePendingPlay(), ready, values["engine_installed"] == "yes" {
          play(buyGems: resume.buyGems, then: resume.then)
        }
      }
    }
    // (after Rollback the game is in 0.1's folder: nothing to follow until Move in. A download that
    // 0.2's Windows Steam left unfinished is Install's to complete)
    if values["stage"] == "waiting_game" && values["move_game"] != "01" {
      if values["game"] == "yes" {
        if phase != .failed(.finish, lastFinishError) { start(.finish) }
      } else if values["route"] == "arenanet", !repairFailedOnOld(values) {
        operation = .install
        phase = .waitingForGame
        stepIndex = 3
        // (how much is there: ArenaNet's installer gives no total)
        let done = Int64(values["game_bytes"] ?? "") ?? 0
        progress = done > 0 ? Progress(label: "Guild Wars 2", done: done, total: 0) : nil
        scheduleGameWatch()
      }
    } else if phase == .waitingForGame {
      phase = .idle
      cancelWatch()
    }
    // GW2 on Mac 0.1's install moves by itself at the first start, once nothing of 0.1 runs
    switch Installer.moveNext(values, phase: phase) {
    case .start: start(.move)
    case .wait:
      phase = .waitingForOld
      scheduleGameWatch()
    case .none:
      if phase == .waitingForOld {
        phase = .idle
        cancelWatch()
      }
    }
    if asksSteam { checkSteam(retry: retried) }
  }

  enum EngineUpdateNext: Equatable { case start, wait, none }
  static func engineBusy(_ values: [String: String]) -> Bool {
    switch values["busy"] ?? "none" {
    case "game", "steam", "installer", "session", "prewarm": return true
    default: return values["session"] == "live"
    }
  }
  static func engineUpdateNext(_ values: [String: String], phase: Phase, attempted: Bool,
                               playPending: Bool = false) -> EngineUpdateNext {
    guard values["installed"] == "yes", values["engine_installed"] == "old",
          values["macos_ok"] != "no", (values["arch"] ?? "arm64") == "arm64" else { return .none }
    if attempted && !playPending && phase != .waitingForEngine { return .none }
    switch phase {
    case .working: return .none
    case .failed(.repair, _), .succeeded(.repair, _):
      if !playPending { return .none }
    default: break
    }
    if values["stage"] == "waiting_game", values["game"] != "yes", !playPending, engineBusy(values) {
      return .none
    }
    return engineBusy(values) ? .wait : .start
  }
  private func repairFailedOnOld(_ values: [String: String]) -> Bool {
    if case .failed(.repair, _) = phase, values["engine_installed"] == "old" { return true }
    return false
  }
  var engineWaitMessage: String {
    let detail = status["busy_detail"].map { $0.isEmpty ? "" : " (\($0))" } ?? ""
    switch busy {
    case "game":
      return "Guild Wars 2 is running. Quit it, and the engine update starts."
    case "steam":
      return "The Windows Steam of an earlier version is still running. Quit it (Steam › Exit), and the engine update starts. "
        + "Your Steam for Mac can stay open."
    case "installer":
      return "ArenaNet's installer is running. Let it finish or quit it, and the engine update starts."
    case "prewarm":
      return "Guild Wars 2 is starting. Quit it, and the engine update starts."
    default:
      return "The game engine is still shutting down\(detail). The engine update starts once it finishes."
    }
  }
  func setPendingPlay(_ play: PendingPlay) {
    pendingPlay = play
    playAfterEngineUpdate = true
  }
  func takePendingPlay() -> PendingPlay? {
    let play = pendingPlay
    clearPendingPlay()
    return play
  }
  func clearPendingPlay() {
    pendingPlay = nil
    playAfterEngineUpdate = false
  }

  // What the window does about the move from 0.1 with this status (not while an operation runs):
  // start it, wait for 0.1's Steam or game to quit, or nothing: no move to do, a Mac that can't run
  // the engine, or a move that failed or that I cancelled (Try again, or the next start of the
  // app, runs it again)
  enum MoveNext { case start, wait, none }
  static func moveNext(_ values: [String: String], phase: Phase) -> MoveNext {
    guard values["move"] == "yes", values["installed"] != "yes", values["macos_ok"] != "no",
          (values["arch"] ?? "arm64") == "arm64" else { return .none }
    // (a status from before a move ended says move=yes still: no second move after one)
    switch phase {
    case .failed(.move, _), .succeeded(.move, _): return .none
    default: break
    }
    if (values["move_busy"] ?? "none") != "none" { return .wait }
    return .start
  }
  private var lastFinishError: String {
    if case .failed(.finish, let m) = phase { return m }
    return ""
  }

  // While ArenaNet's installer downloads the game: a look every few seconds (status reads the game
  // folder; nothing else runs)
  @ObservationIgnored private nonisolated(unsafe) var watch: DispatchWorkItem?
  func cancelWatch() {
    watch?.cancel()
    watch = nil
  }
  private func scheduleGameWatch() {
    cancelWatch()
    guard ProcessInfo.processInfo.environment["GW2OM_RENDER"] == nil else { return }
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.watch = nil
        if self.phase == .waitingForGame || self.phase == .waitingForOld || self.phase == .waitingForEngine {
          self.refresh()
        }
      }
    }
    watch = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
  }

  // Stop waiting for the game: the engine and the bottle stay (Install picks up from there)
  func stopWaiting() {
    guard phase == .waitingForGame else { return }
    cancelWatch()
    Task {
      _ = await Installer.capture(script: script, arguments: ["stop-waiting"])
      phase = .idle
      refresh()
    }
  }

  // Checks a dropped installer (PE x86_64, signed by ArenaNet) with gw2om.sh check-setup
  func choose(setup url: URL) {
    route = .arenanet
    downloadSetup = false
    setupFile = url
    setupCheck = .checking
    Task {
      let output = await Installer.capture(script: script, arguments: ["check-setup", url.path])
      guard setupFile == url else { return }
      if let ok = output.split(separator: "\n").first(where: { $0.hasPrefix("@done ") }) {
        setupCheck = .ok(String(ok.dropFirst(6)))
      } else {
        setupCheck = .bad(output.split(separator: "\n").first { $0.hasPrefix("@error ") }.map { String($0.dropFirst(7)) }
                          ?? "This file isn't ArenaNet's Gw2Setup-64.exe.")
      }
    }
  }

  // Looks for Guild Wars 2 in other Wine apps' bottles (gw2om.sh scan; it only reads); the folders
  // chosen by hand stay in the list
  func scanGames() {
    // (the headless renders show made-up installs)
    guard !scanning, ProcessInfo.processInfo.environment["GW2OM_RENDER"] == nil else { return }
    scanning = true
    Task {
      let output = await Installer.capture(script: script, arguments: ["scan"])
      let found = output.split(separator: "\n").compactMap(GameFolder.init(line:))
      let chosenByHand = gameFolders.filter { g in !found.contains { $0.path == g.path } && g.source.hasPrefix("Folder") }
      gameFolders = found + chosenByHand
      scanning = false
      scanned = true
      if let chosen = chosenGame, !gameFolders.contains(where: { $0.path == chosen.path }) { chosenGame = nil }
      if chosenGame == nil { chosenGame = gameFolders.first }
    }
  }

  // Choose folder…: a Guild Wars 2 folder, or a bottle or app with one in it (gw2om.sh check-game)
  func choose(gameFolder url: URL) {
    route = .existing
    folderProblem = nil
    Task {
      let output = await Installer.capture(script: script, arguments: ["check-game", url.path])
      if let game = output.split(separator: "\n").compactMap(GameFolder.init(line:)).first {
        if let i = gameFolders.firstIndex(where: { $0.path == game.path }) { gameFolders[i] = game } else { gameFolders.append(game) }
        chosenGame = game
      } else {
        folderProblem = output.split(separator: "\n").first { $0.hasPrefix("@error ") }.map { String($0.dropFirst(7)) }
          ?? "No Guild Wars 2 install found in that folder."
      }
    }
  }

  // copying: the game folder I said yes to (My files), as the question showed it
  func start(_ operation: Operation, copying: GameFolder? = nil) {
    guard !isBusy else { return }
    if operation == .repair {
      updatingEngine = status["engine_installed"] == "old"
      if updatingEngine { engineUpdateAttempted = true }
    } else {
      updatingEngine = false
      clearPendingPlay()
    }
    phase = .working(operation)
    self.operation = operation
    stepIndex = operation == .finish ? steps.count - 1 : nil
    step = operation == .uninstall ? "Removing…" : "Starting…"
    progress = nil
    log = []
    warnings = []
    lastError = nil
    doneMessage = nil
    cancelWatch()

    var arguments = [script.path, operation == .move ? "install" : operation.rawValue]
    if operation == .move { arguments.append("move") }
    if operation == .install {
      if route == .existing, let game = copying {
        arguments += ["import", game.path, "--copy", "--confirm-path", game.path, "--confirm-bytes", String(game.bytes)]
        if !bringSettings || !game.hasSettings { arguments.append("--no-settings") }
      } else {
        arguments.append(route == .existing ? Route.steam.rawValue : route.rawValue)
        if route == .arenanet {
          if downloadSetup { arguments.append("--download") } else if let setupFile { arguments.append(setupFile.path) }
        }
      }
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = arguments
    process.environment = ProcessInfo.processInfo.environment
    process.standardInput = FileHandle.nullDevice
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    do {
      try process.run()
      self.process = process
      Installer.follow(process, pipe) { [weak self] in self?.handle($0) } ended: { [weak self] in
        self?.finished(operation, $0)
      }
    } catch {
      updatingEngine = false
      clearPendingPlay()
      phase = .failed(operation, "Couldn't start the installer. \(error.localizedDescription)")
      onIdle?()
    }
  }

  // Cancel: the script stops and rolls back what this run created (SIGTERM, its trap). Pause, while
  // ArenaNet's download runs, is the same signal: there the script keeps everything
  func cancel() {
    if phase == .waitingForGame { stopWaiting() } else { process?.terminate() }
  }

  private var lastError: String?
  private var doneMessage: String?

  private func handle(_ line: String) {
    if line.hasPrefix("@step ") {
      step = String(line.dropFirst(6))
      progress = nil
      log.append("▸ " + step)
    } else if line.hasPrefix("@phase ") {
      if let n = Int(line.dropFirst(7)), let i = steps.firstIndex(where: { $0.id == n }) { stepIndex = i; progress = nil }
    } else if line.hasPrefix("@progress ") {
      if let parsed = Installer.parseProgress(line) { progress = parsed }
    } else if line.hasPrefix("@warn ") {
      let text = String(line.dropFirst(6))
      warnings.append(text)
      log.append("⚠︎ " + text)
    } else if line.hasPrefix("@error ") {
      lastError = String(line.dropFirst(7))
      log.append("✕ " + lastError!)
    } else if line.hasPrefix("@done ") {
      doneMessage = String(line.dropFirst(6))
    } else {
      log.append(line)
    }
  }

  private func finished(_ operation: Operation, _ status: Int32) {
    process = nil
    progress = nil
    updatingEngine = false
    if status == 0 {
      phase = .succeeded(operation, doneMessage ?? "Done.")
    } else if status == 143 || status == 15 {
      // (a paused download says so itself)
      phase = doneMessage.map { .succeeded(operation, $0) } ?? .failed(operation, "Cancelled. Partial files were removed.")
    } else {
      phase = .failed(operation, lastError ?? "Something went wrong (code \(status)). Check the log for details.")
    }
    lastError = nil
    doneMessage = nil
    let resumePlay: PendingPlay?
    if operation == .repair && status == 0, let play = pendingPlay {
      pendingPlay = nil
      resumePlay = play
    } else {
      if operation == .repair { clearPendingPlay() }
      resumePlay = nil
    }
    refresh { [weak self] in
      guard let self, let resumePlay else { return }
      self.playAfterEngineUpdate = false
      if !self.isBusy, self.ready, self.status["engine_installed"] == "yes" {
        self.play(buyGems: resumePlay.buyGems, then: resumePlay.then)
      } else if !self.isBusy {
        resumePlay.then("The game engine could not be updated. Choose Repair in Settings › Help to try again.", false)
      }
    }
    onIdle?()
  }

  // MARK: Helpers

  // Each line a started process writes to the pipe, in order, then its exit status once the pipe has
  // ended. Everything goes through the main queue, first in, first out, so `ended` follows the last line
  nonisolated static func follow(_ process: Process, _ pipe: Pipe, line: @escaping @MainActor (String) -> Void,
                                 ended: @escaping @MainActor (Int32) -> Void) {
    DispatchQueue.global().async {
      let reader = GW2LineReader { text in
        DispatchQueue.main.async { MainActor.assumeIsolated { line(text) } }
      }
      while case let data = pipe.fileHandleForReading.availableData, !data.isEmpty { reader.feed(data) }
      reader.finish()
      process.waitUntilExit()
      let status = process.terminationStatus
      DispatchQueue.main.async { MainActor.assumeIsolated { ended(status) } }
    }
  }

  static func capture(script: URL, arguments: [String]) async -> String {
    await withCheckedContinuation { continuation in
      let process = Process()
      process.executableURL = URL(fileURLWithPath: "/bin/bash")
      process.arguments = [script.path] + arguments
      process.standardInput = FileHandle.nullDevice
      let pipe = Pipe()
      process.standardOutput = pipe
      process.standardError = FileHandle.nullDevice
      do {
        try process.run()
      } catch {
        continuation.resume(returning: "")
        return
      }
      DispatchQueue.global().async {
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        continuation.resume(returning: String(decoding: data, as: UTF8.self))
      }
    }
  }

  // "@progress <label> <done> <total>"; a label may have spaces
  nonisolated static func parseProgress(_ line: String) -> Progress? {
    let parts = line.split(separator: " ")
    guard parts.count >= 4, parts[0] == "@progress",
          let done = Int64(parts[parts.count - 2]), let total = Int64(parts[parts.count - 1]) else { return nil }
    return Progress(label: parts[1..<(parts.count - 2)].joined(separator: " "), done: done, total: total)
  }

  // KEY=VALUE lines
  nonisolated static func parseStatus(_ output: String) -> [String: String] {
    var values: [String: String] = [:]
    for line in output.split(separator: "\n") {
      guard let eq = line.firstIndex(of: "="), !line.hasPrefix("@") else { continue }
      values[String(line[..<eq])] = String(line[line.index(after: eq)...])
    }
    return values
  }

  // Resources/app.properties (written by build.sh): version, author, github, repo, feed
  static func readProperties(_ url: URL) -> [String: String] {
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
    return parseStatus(text)
  }

  // "1,204"
  nonisolated static func count(_ n: Int64) -> String { n.formatted(.number.locale(Locale(identifier: "en_US"))) }

  // "412 GB" (decimal, as Finder counts)
  nonisolated static func gigabytes(_ bytes: Int64) -> String {
    "\(Int((Double(bytes) / 1e9).rounded())) GB"
  }

  nonisolated static func megabytes(_ bytes: Int64) -> String {
    let mb = Double(bytes) / 1e6
    return mb < 10 ? String(format: "%.1f", mb) : String(Int(mb.rounded()))
  }
}

// Splits a byte stream into lines (the pipe hands over arbitrary chunks).
final class GW2LineReader: @unchecked Sendable {
  private var buffer = Data()
  private let lock = NSLock()
  private let emit: (String) -> Void

  init(emit: @escaping (String) -> Void) { self.emit = emit }

  func feed(_ data: Data) {
    lock.lock()
    buffer.append(data)
    var lines: [String] = []
    while let nl = buffer.firstIndex(of: 0x0A) {
      lines.append(String(decoding: buffer[buffer.startIndex..<nl], as: UTF8.self))
      buffer.removeSubrange(buffer.startIndex...nl)
    }
    lock.unlock()
    lines.forEach(emit)
  }

  func finish() {
    lock.lock()
    let rest = buffer.isEmpty ? nil : String(decoding: buffer, as: UTF8.self)
    buffer.removeAll()
    lock.unlock()
    if let rest { emit(rest) }
  }
}

// MARK: - App menu actions

// Where to get help: the Discord server SWTOR on Mac and gw2onmac.com use, and GitHub issues; and the
// project's page
enum Support {
  static let discord = URL(string: "https://discord.gg/AnV3fZWz2b")!
  static let issues = URL(string: "https://github.com/jdrly/gw2-on-mac/issues")!
  static let project = URL(string: "https://github.com/jdrly/gw2-on-mac")!
}

// The disclaimer (the Legal drawer, About)
let disclaimer = "Not made, endorsed or supported by ArenaNet or NCSOFT. Guild Wars 2 is a "
  + "trademark of NCSOFT Corporation."

@MainActor
enum AppActions {
  static func showAbout(credits: [String: String]) {
    NSApp.activate()
    NSApp.orderFrontStandardAboutPanel(options: aboutOptions(credits: credits))
  }

  // What the About panel shows (scripts/ui-render.swift draws the same)
  static func aboutOptions(credits: [String: String]) -> [NSApplication.AboutPanelOptionKey: Any] {
    let centered = NSMutableParagraphStyle()
    centered.alignment = .center
    let body: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
      .foregroundColor: NSColor.labelColor, .paragraphStyle: centered]
    let text = NSMutableAttributedString(string:
      "Play Guild Wars 2 on Apple silicon\n"
      + "Developed by \(credits["author"] ?? "Jan Drlý")\n\n"
      + "An unofficial fan project. " + disclaimer + "\n"
      + "Get help from Pharaphobia on Discord or on GitHub, not ArenaNet support.\n", attributes: body)
    let pages = ["repo", "github"].compactMap { credits[$0].flatMap(URL.init(string:)) }
    for link in [Support.discord, Support.issues] + pages {
      var attributes = body
      attributes[.link] = link
      text.append(NSAttributedString(string: "\n", attributes: body))
      text.append(NSAttributedString(string: link.absoluteString.replacingOccurrences(of: "https://", with: ""), attributes: attributes))
    }
    #if GW2_DEV
    let devSuffix = (credits["version"] ?? "").contains("-rc.") ? " (release candidate)" : " (development build)"
    #else
    let devSuffix = ""
    #endif
    var small = body
    small[.font] = NSFont.systemFont(ofSize: NSFont.labelFontSize - 1)
    small[.foregroundColor] = NSColor.secondaryLabelColor
    text.append(NSAttributedString(string: "\n\n" + componentVersions(), attributes: small))
    return [
      .applicationName: appName,
      .applicationVersion: (credits["version"] ?? "?") + devSuffix,
      .version: "",
      .credits: text,
    ]
  }

  // "Engine mach9-v0.8.1 · Mullion b0b401d · ntdll 0a1b2c3 · winemac 4d5e6f7 · FEX bff3f7c ·
  // Sparkle 2.10.0" from Resources/VERSIONS (its lines "mullion <commit> <version>", the build in
  // the app, "ntdll <commit> <sha256>", "macdrv <commit> <sha256>" and "fex <commit> <sha256>", or
  // "none", my ntdll.so, winemac.so and FEX, and "engine <name> wine <commit> ...")
  static func componentVersions() -> String {
    let url = Kit.resources.appendingPathComponent("VERSIONS")
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
    var parts: [String] = []
    for line in text.split(separator: "\n") {
      let f = line.split(separator: " ")
      guard f.count >= 2 else { continue }
      if f[0] == "engine" { parts.insert("Engine \(f[1])", at: 0) }
      if f[0] == "mullion" { parts.append("Mullion \(f[1].prefix(7))") }
      if f[0] == "ntdll", f[1] != "none" { parts.append("ntdll \(f[1].prefix(7))") }
      if f[0] == "macdrv", f[1] != "none" { parts.append("winemac \(f[1].prefix(7))") }
      if f[0] == "fex", f[1] != "none" { parts.append("FEX \(f[1].prefix(7))") }
      if f[0] == "sparkle" { parts.append("Sparkle \(f[1])") }
    }
    return parts.joined(separator: " · ")
  }
}

// Collect Logs…: Resources/collect-logs.sh zips the logs for a bug report (off the main thread;
// the menu item says "Collecting Logs…" meanwhile) and prints the zip's path; then say where it
// is and show it in Finder.
@MainActor @Observable
final class LogCollector {
  var busy = false

  func collect() {
    guard !busy else { return }
    busy = true
    let script = Kit.resources.appendingPathComponent("collect-logs.sh")
    DispatchQueue.global(qos: .userInitiated).async {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: "/bin/bash")
      process.arguments = [script.path]
      process.standardInput = FileHandle.nullDevice
      let output = Pipe(), errors = Pipe()
      process.standardOutput = output
      process.standardError = errors
      var zip: String?, problem: String?
      do {
        try process.run()
        // (both at once: a script that fills one pipe waits, and never ends the other)
        nonisolated(unsafe) var errorData = Data()
        let errorsRead = DispatchGroup()
        DispatchQueue.global(qos: .userInitiated).async(group: errorsRead) {
          errorData = errors.fileHandleForReading.readDataToEndOfFile()
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        errorsRead.wait()
        process.waitUntilExit()
        let path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
          .components(separatedBy: "\n").last ?? ""
        if process.terminationStatus == 0, !path.isEmpty, FileManager.default.fileExists(atPath: path) {
          zip = path
        } else {
          problem = String(decoding: errorData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
      } catch {
        problem = error.localizedDescription
      }
      DispatchQueue.main.async { [zip, problem] in
        MainActor.assumeIsolated { self.finished(zip: zip, problem: problem) }
      }
    }
  }

  private func finished(zip: String?, problem: String?) {
    busy = false
    let alert = NSAlert()
    if let zip {
      let folder = FileManager.default.displayName(atPath: (zip as NSString).deletingLastPathComponent)
      alert.messageText = "Logs collected"
      alert.informativeText = "Saved \((zip as NSString).lastPathComponent) to your \(folder) folder. Share it with "
        + "Pharaphobia on Discord or attach it to a GitHub issue (not ArenaNet support). Includes recent "
        + "crash reports, with no account names or passwords."
      alert.addButton(withTitle: "Show in Finder")
    } else {
      alert.alertStyle = .warning
      alert.messageText = "Couldn't collect logs"
      alert.informativeText = "\(problem?.isEmpty == false ? problem! : "Log collection failed.")\n\n"
        + "You can find the logs manually in ~/Library/Logs/\(appFolder)."
    }
    NSApp.activate()
    alert.runModal()
    if let zip { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: zip)]) }
  }
}

struct AppCommands: Commands {
  let installer: Installer
  let updates: Updates
  let logs: LogCollector
  let stage: GW2Stage
  let checkUpdates: () -> Void
  let openSettings: () -> Void
  let buyGems: () -> Void

  var body: some Commands {
    CommandGroup(replacing: .appInfo) {
      Button("About \(appName)") { AppActions.showAbout(credits: installer.credits) }
      Button("Check for Updates…", action: checkUpdates)
        .disabled(!updates.available)
    }
    CommandGroup(replacing: .appSettings) {
      Button("Settings…") { openSettings() }
      .keyboardShortcut(",")
      // (before an install too while 0.1 has one: Help's Start fresh; never below the engine's macOS)
      .disabled(installer.gated || !installer.installed && installer.status["old_install"] != "yes")
      Button(logs.busy ? "Collecting Logs…" : "Collect Logs…") { logs.collect() }
        .disabled(logs.busy || !installer.macosChecked)
    }
    CommandGroup(replacing: .newItem) {}
    // The stage's own buttons, each while the stage has it
    CommandMenu("Game") {
      Button("Buy Gems…") { buyGems() }
        .disabled(!stage.canBuyGems)
      Button("Bring Game to Front") { installer.bringGameToFront() }
        .disabled(!installer.gameRunning && installer.panel != .playing)
    }
    CommandGroup(replacing: .help) {
      Link("Get Help on Discord", destination: Support.discord)
      Link("Report a Problem on GitHub", destination: Support.issues)
    }
  }
}

// MARK: - App

// Hosts a SwiftUI root view in a hidden-titlebar NSWindow whose minimum size AppKit owns directly
// (#429, #310). Wrapping the NSHostingView in a plain NSView container with empty sizingOptions
// and safeAreaRegions keeps SwiftUI out of the NSWindow constraint-resize and safe-area
// corner-inset display-cycle loop on macOS 26 without clearing window.contentMinSize. (The kit's
// launcherWindow() needs that safe area to put its content under the title bar, so its size and its
// limit, the screen's visible part, are here.)
@MainActor
func makeAppWindow<V: View>(rootView: V) -> (NSHostingView<V>, NSWindow) {
  let visible = NSScreen.main?.visibleFrame.size
  let size = CGSize(width: min(LauncherShellMetrics.referenceWidth, visible?.width ?? .infinity),
                    height: min(LauncherShellMetrics.referenceHeight, visible?.height ?? .infinity))
  let window = NSWindow(
    contentRect: NSRect(origin: .zero, size: size),
    styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
    backing: .buffered,
    defer: false
  )
  window.title = appName
  window.titlebarAppearsTransparent = true
  window.titleVisibility = .hidden
  window.isReleasedWhenClosed = false
  window.isRestorable = false
  window.tabbingMode = .disallowed
  // (the shell is dark only)
  window.appearance = NSAppearance(named: .darkAqua)
  window.backgroundColor = NSColor(LauncherPalette.gw2.base)

  let container = NSView(frame: NSRect(origin: .zero, size: size))
  let hosting = NSHostingView(rootView: rootView)
  hosting.sizingOptions = []
  hosting.safeAreaRegions = []
  hosting.frame = container.bounds
  hosting.autoresizingMask = [.width, .height]
  container.addSubview(hosting)
  window.contentView = container
  window.contentMinSize = CGSize(width: LauncherShellMetrics.minimumWidth, height: LauncherShellMetrics.minimumHeight)
  window.setContentSize(size)
  return (hosting, window)
}

// Whether any of the window can be seen: its animations stop while it's hidden, covered or in the Dock
@MainActor @Observable
final class WindowActivity { var visible = true }

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let installer: Installer
  let updates = Updates()
  let settings = GameSettings()
  let logs = LogCollector()
  let stage: GW2Stage
  private var window: NSWindow?
  private let activity = WindowActivity()

  override init() {
    Kit.registerFonts()
    installer = Installer()
    stage = GW2Stage(flow: PanelFlow(installer: installer), settings: settings, logs: logs,
                     navigation: LauncherNavigationState(), place: AppPlace.verdict(for: Bundle.main.bundlePath))
    super.init()
  }

  // An operation of the installer's or of Settings' runs: the script finishes or rolls back first
  private var isBusy: Bool { installer.isBusy || installer.launching || settings.working }

  func applicationDidFinishLaunching(_ notification: Notification) {
    (DockArtwork(rawValue: UserDefaults.standard.string(forKey: "dockArtwork") ?? "") ?? .dragon).apply()
    settings.updates = updates
    updates.isBusy = { [unowned self] in self.isBusy }
    installer.onIdle = { [updates] in updates.installerIdle() }
    settings.onIdle = { [updates] in updates.installerIdle() }
    // (Sparkle once the first status says this Mac runs the engine: below its macOS, no update
    // check, and Check for Updates… stays disabled; the settings after it, since they set its
    // automatic checks)
    installer.onFirstStatus = { [updates, settings] runs in
      if runs { updates.start() }
      settings.reload()
    }
    let (_, window) = makeAppWindow(rootView: LauncherHostGW2(stage: stage, offer: updates.offer, legal: .gw2(), window: activity))
    window.center()
    window.delegate = self
    self.window = window
    refresh()
    showWindow()
  }

  func windowDidChangeOcclusionState(_ notification: Notification) {
    activity.visible = window?.occlusionState.contains(.visible) == true
  }

  func applicationDidBecomeActive(_ notification: Notification) { refresh() }

  // (from its disk image or a temporary folder the app only says to move it: a status could start the
  // move from 0.1 or an engine update there)
  private func refresh() {
    if stage.place == .fine { installer.refresh() }
  }

  private func showWindow() {
    if window?.isMiniaturized == true { window?.deminiaturize(nil) }
    window?.makeKeyAndOrderFront(nil)
    NSApp.activate()
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if window?.isVisible != true { showWindow() }
    return true
  }

  // The drawer, at its last tab. An open question stays in front and is answered first
  func showSettings() {
    showWindow()
    if stage.modal == nil { stage.navigation.openSettings(from: .topSettings) }
  }

  func checkUpdates() {
    showWindow()
    stage.navigation.closeDrawer()
    updates.checkForUpdates()
  }

  func buyGems() {
    showWindow()
    if stage.modal == nil { stage.askBuyGems() }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

  func applicationWillTerminate(_ notification: Notification) {
    installer.cancelWatch()
  }

  // Not while something runs. (Waiting for ArenaNet's installer to download the game doesn't
  // hold it: the next start picks up.)
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard isBusy else { return .terminateNow }
    let alert = NSAlert()
    alert.messageText = "\(appName) is still working"
    alert.informativeText = installer.isBusy ? "Wait for the current task to finish, or stop it in the window first."
      : "Wait for the current task to finish."
    alert.runModal()
    // (closing the window asks to quit too)
    showWindow()
    return .terminateCancel
  }
}

// (scripts/ui-render.swift brings its own entry point)
#if !GW2_RENDER
@main
#endif
struct GW2onMacApp: App {
  @NSApplicationDelegateAdaptor private var delegate: AppDelegate

  var body: some Scene {
    // The window is an AppKit NSWindow that AppDelegate makes with makeAppWindow, so NSHostingView keeps
    // empty sizingOptions and safeAreaRegions (#429, #310). An app needs a scene: this one is empty, and
    // the menu's Settings… opens the drawer instead.
    Settings { EmptyView() }
      .commands {
        AppCommands(installer: delegate.installer, updates: delegate.updates,
                    logs: delegate.logs, stage: delegate.stage, checkUpdates: { delegate.checkUpdates() },
                    openSettings: { delegate.showSettings() },
                    buyGems: { delegate.buyGems() })
      }
  }
}
