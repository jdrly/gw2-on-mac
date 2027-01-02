import AppKit
import Combine
import SwiftUI

// What the app can't just quit under.
enum GW2Job: Equatable, Sendable {
  case operation(GW2Operation)
  case starting
  // Play still prepares the shaders, and nothing of the game runs yet
  case preparing
  case addon(String)
  case reshadeFiles
  case action(GW2LauncherModel.Action)
  case logs

  func quitAlert(keepsDownload: Bool) -> GW2QuitAlert {
    func wait(_ title: String) -> GW2QuitAlert {
      .init(messageText: title, informativeText: "Wait for it to finish before you quit.", canCancel: false)
    }
    return switch self {
    case .operation(let operation): operation.quitAlert(keepsDownload: keepsDownload)
    case .starting: wait("Guild Wars 2 is still starting")
    case .preparing:
      .init(messageText: "The shaders aren't ready yet",
            informativeText: "Wait for them to finish, or cancel and quit. The next Play goes on from there.", canCancel: true)
    case .addon(let name): wait("The change to \(name) isn't finished yet")
    case .reshadeFiles: wait("Your ReShade files are still being added")
    case .action(let action): wait(action.working)
    case .logs:
      .init(messageText: "Your logs are still being collected",
            informativeText: "Wait for the zip, or cancel and quit.", canCancel: true)
    }
  }
}

@MainActor
final class GW2LauncherModel: ObservableObject {
  // The Help tab's actions, by gw2om.sh's command
  enum Action: String, Sendable {
    case resetShaders = "reset-shaders"
    case reinstallEngine = "reinstall-engine"
    case rollback
    case startFresh = "start-fresh"

    var working: String {
      switch self {
      case .resetShaders: "The shader cache is still being cleared"
      case .reinstallEngine: "The engine is still being reinstalled"
      case .rollback: "Guild Wars 2 is still moving"
      case .startFresh: "Starting fresh isn't finished yet"
      }
    }

    var finished: String? {
      switch self {
      case .resetShaders: "Shader cache cleared"
      case .reinstallEngine: "Engine reinstalled"
      case .startFresh: "Ready for a fresh install"
      case .rollback: nil
      }
    }
  }

  enum SetupCheck: Equatable { case checking, ok(String), bad(String) }
  struct Preparing: Equatable { var progress: GW2Progress?; var skipping = false }
  struct SteamAnswer: Equatable { let status: String; let reason: String }

  static let startupCap: Duration = .milliseconds(500)
  static let routeKey = "route"
  static let animationsKey = "launcherAnimations"
  static let quitAfterLaunchKey = "quitAfterLaunch"

  let navigation = LauncherNavigationState()
  let preferences: UserDefaults
  let place: AppPlace
  let version: String
  let updater: GW2Updater
  let settings: GW2GameSettings
  private let backend: GW2BackendClient
  private let monitor: GW2SessionMonitor
  private let queue = GW2Queue()
  private let watchInterval: Duration
  private var observers = Set<AnyCancellable>()

  // MARK: The window

  @Published var windowVisible = false
  @Published var windowFocused = true
  @Published var animations: Bool {
    didSet { if oldValue != animations { preferences.set(animations, forKey: Self.animationsKey) } }
  }
  @Published private(set) var dockIcon: GW2DockIcon
  @Published var quitAfterLaunch: Bool {
    didSet { if oldValue != quitAfterLaunch { preferences.set(quitAfterLaunch, forKey: Self.quitAfterLaunchKey) } }
  }
  @Published private(set) var modal: LauncherModal?
  private var nextModals = [LauncherModal]()
  @Published private(set) var offeredVersion: String?
  @Published private(set) var waitingVersion: String?
  // .idle: the page loads them itself. Only the pictures bring their own.
  var releaseNotes = LauncherReleasesState.idle

  // MARK: This Mac and its install (gw2om.sh status)

  @Published private(set) var status = [String: String]()
  @Published private(set) var statusFailure: String?
  private var looked = false
  private var statusTask: Task<Void, Never>?
  private var readAgain = false
  private var watchTask: Task<Void, Never>?

  // MARK: The choices before an install

  @Published private(set) var route: GW2Route
  @Published var downloadSetup = true
  @Published private(set) var setupFile: URL?
  @Published private(set) var setupCheck: SetupCheck?
  @Published private(set) var gameFolders = [GW2GameFolder]()
  @Published private(set) var chosenGame: GW2GameFolder?
  @Published private(set) var folderProblem: String?
  private var askedFolder: URL?
  @Published private(set) var scanning = false
  private var scanned = false
  @Published var bringSettings = true
  @Published private(set) var steamAnswer: SteamAnswer?
  @Published private(set) var retryingSteam = false
  private var steamChecks = 0

  // MARK: What runs

  @Published private(set) var phase = GW2Phase.idle
  @Published private(set) var operation = GW2Operation.install
  @Published private(set) var stepIndex: Int?
  @Published private(set) var progress: GW2Progress?
  @Published private(set) var log = [String]()
  @Published private(set) var updatingEngine = false
  private var engineUpdateAttempted = false
  // A Play that waits for the engine update, with whether it is to buy gems
  @Published private(set) var pendingPlay: Bool?
  @Published private(set) var launching = false
  @Published private(set) var preparing: Preparing?
  @Published private(set) var launchFailure: String?
  @Published private(set) var session: GW2Session?
  @Published private(set) var action: Action?
  @Published private(set) var finished: Action?
  @Published private(set) var collectingLogs = false
  @Published private(set) var stopping = false
  private var jobStop: GW2Stop?
  private var logStop: GW2Stop?
  private var sessionEnded = Date.distantPast
  private var pollTask: Task<Void, Never>?
  private var nap: Task<Void, Never>?
  private var napSkipped = false
  private var showTask: Task<Void, Never>?

  // onQuit: Quit GW2 on Mac after launch
  var onQuit: () -> Void = {}

  init(resources: URL, version: String, channel: String?, place: AppPlace, preferences: UserDefaults,
       environment: [String: String]? = nil, monitor: GW2SessionMonitor = GW2SessionMonitor(),
       watchInterval: Duration = .seconds(4)) {
    self.preferences = preferences
    self.place = place
    self.version = version
    self.monitor = monitor
    self.watchInterval = watchInterval
    backend = GW2BackendClient(resources: resources, environment: environment)
    settings = GW2GameSettings(backend: backend, queue: queue)
    updater = GW2Updater(version: version, channel: channel, defaults: preferences)
    route = GW2Route(rawValue: preferences.string(forKey: Self.routeKey) ?? "") ?? .steam
    animations = preferences.object(forKey: Self.animationsKey) as? Bool ?? true
    quitAfterLaunch = preferences.bool(forKey: Self.quitAfterLaunchKey)
    dockIcon = GW2DockIcon(rawValue: preferences.string(forKey: GW2DockIcon.key) ?? "") ?? .dragon
    navigation.selectedSettingsTabID = GW2SettingsTab.last(in: preferences).rawValue

    navigation.$selectedSettingsTabID.dropFirst().sink { preferences.set($0, forKey: GW2SettingsTab.key) }.store(in: &observers)
    settings.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &observers)
    settings.onChange = { [weak self] in
      self?.refresh()
      self?.updater.relaunchIfWaiting()
    }
    settings.onRead = { [weak self] in
      guard let self, settings.installed, let value = settings.values["updates"] else { return }
      updater.automatic = value == "on"
    }
    settings.report = { [weak self] in self?.show(report: $0) }
    updater.mustWait = { [weak self] in
      guard let self else { return false }
      return job != nil || session != nil || settings.saving
    }
    updater.offer = { [weak self] in self?.offeredVersion = $0 }
    updater.onWaitingVersionChanged = { [weak self] in self?.waitingVersion = $0 }
  }

  // MARK: At the start

  func start() {
    // From its disk image or a temporary folder the app only says to move it: a status there could
    // start the move from 0.1 or an engine update.
    guard place == .fine else { looked = true; return }
    monitor.onChange = { [weak self] in self?.gameProcessChanged() }
    monitor.observe()
    refresh()
    settings.read()
  }

  // The window waits for the first status, but never long
  func firstLook(cap: Duration = startupCap) async {
    let end = ContinuousClock.now + cap
    while !looked, ContinuousClock.now < end, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(10)) }
  }

  func becameActive() {
    guard place == .fine, looked, statusTask == nil else { return }
    refresh()
    settings.read()
  }

  // MARK: What the status says

  func has(_ key: String, _ value: String = "yes") -> Bool { status[key] == value }

  var loaded: Bool { !status.isEmpty }
  // Below the engine's macOS the app only sends the player to that macOS's fallback release
  // (docs/adr/0021, docs/adr/0040)
  var gated: Bool { has("macos_ok", "no") }
  var macosChecked: Bool { has("macos_ok") }
  var appleSilicon: Bool { (status["arch"] ?? "arm64") == "arm64" }
  var installed: Bool { has("installed") }
  // A finished install has its game during a session too, whatever status says then
  var gameInstalled: Bool { has("game") || has("stage", "finished") && (has("busy", "game") || has("session", "live")) }
  var ready: Bool { installed && gameInstalled && has("stage", "finished") }
  var installedRoute: GW2Route? { GW2Route(rawValue: status["route"] ?? "") }
  // After Go back: the game is in 0.1's folder again
  var rolledBack: Bool { installed && has("move_game", "01") }
  var gameRunning: Bool { has("busy", "game") }
  var diskFree: Int64 { Int64(status["disk_free"] ?? "") ?? 0 }
  // A move from 0.1 renames the game: only the engine and the bottle need room
  var diskNeeded: Int64 {
    Int64(status[has("move") || has("move_game", "01") ? "move_disk_needed" : "disk_needed"] ?? "") ?? 75_000_000_000
  }
  var diskLow: Bool { loaded && !gameInstalled && diskFree > 0 && diskFree < diskNeeded }
  // ArenaNet's client downloads the whole game by itself
  var downloadsGame: Bool { route == .steam || route == .arenanet && downloadSetup }
  // That download was paused or cut short, and Install goes on from there
  var downloadPaused: Bool { has("stage", "image") }
  var downloading: Bool { phase == .working(.install) && downloadsGame && stepIndex == 3 }
  var prefix: URL? { status["app_dir"].map { URL(fileURLWithPath: $0).appendingPathComponent("bottle", isDirectory: true) } }

  // Play waits until the player has solved this in Steam for Mac. A Steam that only isn't running,
  // gw2om.sh play starts itself.
  var steamProblem: String? { status["steam_status"].flatMap { $0 == "ok" || $0.isEmpty ? nil : $0 } }
  var steamStopsPlay: Bool { steamProblem != nil && steamProblem != "not_running" }
  var steamReason: String {
    if let answer = steamAnswer, answer.status == steamProblem { answer.reason } else { "Checking Steam…" }
  }
  // As gw2om.sh's sign_in_into: the setting, and ArenaNet while the launch options have -provider Portal
  var signsInWithSteam: Bool {
    let options = (settings.values["launchopts"] ?? "").lowercased().split(whereSeparator: \.isWhitespace)
    if zip(options, options.dropFirst()).contains(where: { $0 == "-provider" && $1 == "portal" }) { return false }
    return (settings.values["account"] ?? status["account"]) != "arenanet"
  }

  enum Panel { case choose, installing, ready, starting, playing, rolledBack }
  var panel: Panel {
    switch phase {
    case .working(.uninstall): return .installing
    case .working(.moveIn): return .rolledBack
    case .working, .waitingForGame, .waitingForOld, .waitingForEngine: return .installing
    case .failed(.move, _) where moving: return .installing
    default:
      guard ready else { return rolledBack ? .rolledBack : .choose }
      switch session?.stage {
      case .playing: return .playing
      case .starting: return .starting
      case nil: return .ready
      }
    }
  }

  // The move from 0.1 runs, waits, or failed while it can still go ahead
  var moving: Bool {
    switch phase {
    case .working(.move), .waitingForOld: true
    case .failed(.move, _): has("move")
    default: false
    }
  }

  private var asksSteam: Bool {
    steamProblem != nil && panel == .choose && route == .steam || steamStopsPlay && panel == .ready && !has("account", "arenanet")
  }

  // Back to 0.1, and over to a new install. These come from the status, so settings that can't be
  // read take neither away.
  var canStartFresh: Bool {
    installed ? ["move", "moved"].contains(status["origin"] ?? "") : has("old_install") && (status["move_record"] ?? "").isEmpty
  }
  var canGoBack: Bool { installed && canStartFresh && has("move_game", "here") && !(status["rollback_version"] ?? "").isEmpty }

  // MARK: Jobs

  private var isWorking: Bool { if case .working = phase { true } else { false } }
  // gw2om.sh would refuse anything else now
  var busy: Bool { isWorking || launching || action != nil || settings.working }
  var idle: Bool { !busy && place == .fine && loaded && !gated }

  var job: GW2Job? {
    if case .working(let operation) = phase { return .operation(operation) }
    if launching { return preparing == nil ? .starting : .preparing }
    if let action { return .action(action) }
    if let addon = settings.addon { return .addon(addon.key == "reshade" ? "ReShade" : addon.key) }
    if settings.importing { return .reshadeFiles }
    return collectingLogs ? .logs : nil
  }

  var quitAlert: GW2QuitAlert? { job?.quitAlert(keepsDownload: downloading) }

  // The stage's Cancel and Pause
  func cancel() {
    if phase == .waitingForGame { stopWaiting() } else { stopJob() }
  }

  // Cancel & Quit
  func cancelEverything() {
    logStop?.stop()
    stopJob()
  }

  // gw2om.sh puts back what it has changed, and then it ends.
  private func stopJob() {
    guard let jobStop, quitAlert?.canCancel == true else { return }
    stopping = true
    jobStop.stop()
  }

  // MARK: Status

  // One look at a time. One that was asked for while another ran starts after it, and the older
  // answer is dropped: it can be from before a change.
  @discardableResult
  func refresh() -> Task<Void, Never> {
    if let statusTask {
      readAgain = true
      return statusTask
    }
    let task = Task {
      repeat {
        readAgain = false
        guard place == .fine, !isWorking else { break }
        let reply = await backend.query(["status"])
        if !readAgain, !isWorking { apply(reply) }
      } while readAgain
      statusTask = nil
    }
    statusTask = task
    return task
  }

  private func watch() {
    watchTask?.cancel()
    guard phase.isWaiting else { return }
    watchTask = Task {
      try? await Task.sleep(for: watchInterval)
      if !Task.isCancelled, phase.isWaiting { refresh() }
    }
  }

  func apply(_ reply: GW2Reply) {
    defer { looked = true }
    guard let runs = reply.values["macos_ok"] else {
      if !loaded { statusFailure = reply.failure("Couldn't check this Mac") }
      watch()
      return
    }
    statusFailure = nil
    status = reply.values
    if runs == "yes", !updater.available { updater.start() }
    // Newer than the answer a check of Steam still waits for
    steamChecks += 1
    let retried = retryingSteam
    retryingSteam = false
    guard runs != "no" else { return }

    let engine = GW2Next.engineUpdate(status, phase: phase, attempted: engineUpdateAttempted, playPending: pendingPlay != nil)
    // The window opened while the game starts or runs
    if engine == .none, !isWorking, ready, session == nil, has("busy", "game") || has("session", "live"),
       Date().timeIntervalSince(sessionEnded) > 3 {
      follow(.init(fromPlay: false))
    }
    guard !isWorking else { return }
    switch engine {
    case .start:
      endSession()
      start(.repair)
      return
    case .wait:
      endSession()
      operation = .repair
      updatingEngine = true
      stepIndex = nil
      progress = nil
      phase = .waitingForEngine
      watch()
      return
    case .none:
      if phase == .waitingForEngine {
        phase = .idle
        updatingEngine = false
        if let buyGems = takePendingPlay(), ready, has("engine_installed") { play(buyGems: buyGems) }
      }
    }
    followInstaller()
    switch GW2Next.move(status, phase: phase) {
    case .start: start(.move)
    case .wait: phase = .waitingForOld
    case .none: if phase == .waitingForOld { phase = .idle }
    }
    watch()
    if route == .existing, panel == .choose, !scanned { scanGames() }
    if asksSteam { checkSteam(retry: retried) }
  }

  // ArenaNet's own installer downloads the game: the window picks it up again after a restart, and
  // once the game is there the setup finishes (once: a failed finish waits for Install or Repair)
  private func followInstaller() {
    guard has("stage", "waiting_game"), status["move_game"] != "01" else {
      if phase == .waitingForGame { phase = .idle }
      return
    }
    if has("game") {
      if case .failed(.finish, _) = phase { return }
      start(.finish)
    } else if has("route", "arenanet") {
      if case .failed(.repair, _) = phase, has("engine_installed", "old") { return }
      operation = .install
      phase = .waitingForGame
      stepIndex = 3
      let bytes = Int64(status["game_bytes"] ?? "") ?? 0
      progress = bytes > 0 ? .init(label: "Guild Wars 2", done: bytes, total: 0) : nil
    }
  }

  // MARK: Before an install

  func choose(_ next: GW2Route) {
    route = next
    // Nothing is written on a Mac the engine doesn't run on
    if macosChecked { preferences.set(next.rawValue, forKey: Self.routeKey) }
    if next == .existing, !scanned { scanGames() }
    if asksSteam, steamAnswer?.status != steamProblem { checkSteam() }
  }

  func choose(setup url: URL) {
    choose(.arenanet)
    downloadSetup = false
    setupFile = url
    setupCheck = .checking
    Task {
      let reply = await backend.query(["check-setup", url.path])
      guard setupFile == url else { return }
      setupCheck = reply.succeeded ? .ok(reply.done ?? "")
        : .bad(reply.error ?? "This file isn't ArenaNet's Gw2Setup-64.exe.")
    }
  }

  // Looks in other Wine apps' bottles, once. It only reads. What the list has by then was chosen by
  // hand, and stays; so does the reason why a folder was refused.
  func scanGames() {
    guard !scanning, idle else { return }
    scanning = true
    Task {
      let found = await backend.query(["scan"]).lines.compactMap(GW2GameFolder.init(line:))
      gameFolders = found + gameFolders.filter { game in !found.contains { $0.path == game.path } }
      scanning = false
      scanned = true
      if chosenGame == nil { chosenGame = gameFolders.first }
    }
  }

  func choose(_ game: GW2GameFolder) {
    askedFolder = nil
    folderProblem = nil
    chosenGame = game
  }

  func choose(gameFolder url: URL) {
    choose(.existing)
    folderProblem = nil
    askedFolder = url
    Task {
      let reply = await backend.query(["check-game", url.path])
      guard askedFolder == url else { return }
      guard let game = reply.lines.compactMap(GW2GameFolder.init(line:)).first else {
        folderProblem = reply.error ?? "No Guild Wars 2 install found in that folder."
        return
      }
      if let index = gameFolders.firstIndex(where: { $0.path == game.path }) { gameFolders[index] = game }
      else { gameFolders.append(game) }
      chosenGame = game
    }
  }

  func checkSteam(retry: Bool = false) {
    retryingSteam = retry
    steamChecks += 1
    let check = steamChecks
    Task {
      let reply = await backend.query(["steam-status"])
      guard check == steamChecks else { return }
      retryingSteam = false
      let word = reply.values["steam_status"] ?? "error"
      steamAnswer = .init(status: word, reason: reply.values["steam_reason"] ?? "Couldn't check Steam. Try again.")
      status["steam_status"] = word
    }
  }

  // Why Install can't go ahead
  var installBlocker: String? {
    switch route {
    case .steam: return nil
    case .arenanet:
      guard !downloadSetup else { return nil }
      switch setupCheck {
      case .ok: return nil
      case .checking: return "Checking Gw2Setup-64.exe…"
      case .bad(let why): return why
      case nil: return "Drop Gw2Setup-64.exe from ArenaNet's site first."
      }
    case .existing:
      guard chosenGame == nil else { return nil }
      return scanning ? "Looking for Guild Wars 2 on this Mac…"
        : "Select a Guild Wars 2 install, or use Choose folder… to locate it."
    }
  }

  // Install, Repair and Uninstall wait until the game and its Wine have quit
  private var busyReason: String? {
    let detail = status["busy_detail"].map { $0.isEmpty ? "" : " (\($0))" } ?? ""
    return switch status["busy"] {
    case "game": "Guild Wars 2 is running. Quit it first."
    case "steam": "The Windows Steam of an earlier version is still running. Quit it first (Steam › Exit). Your Steam for Mac can stay open."
    case "installer": "ArenaNet's installer is running. Let it finish or quit it first."
    case "prewarm": "Guild Wars 2 is starting. Quit it first."
    case "session": "The game engine is still shutting down\(detail). Wait a few seconds and try again."
    default: nil
    }
  }

  // MARK: Questions before a change

  func ask(_ id: String, _ title: String, _ message: String, yes: String, destructive: Bool = false,
           enabled: Bool = true, no: String = "Cancel", _ action: @escaping @MainActor () -> Void) {
    present(.init(id: id, title: title, body: .message(message),
                  primaryAction: .init(title: yes, role: destructive ? .destructive : .primary, enabled: enabled) { [weak self] in
                    self?.dismissModal()
                    action()
                  },
                  secondaryAction: .init(title: no, role: .secondary) { [weak self] in self?.dismissModal() },
                  onDismiss: { [weak self] in self?.dismissModal() }))
  }

  func tell(_ id: String, _ title: String, _ body: LauncherModal.Body, done: String = "OK") {
    present(.init(id: id, title: title, body: body,
                  primaryAction: .init(title: done) { [weak self] in self?.dismissModal() },
                  onDismiss: { [weak self] in self?.dismissModal() }))
  }

  private func present(_ next: LauncherModal) {
    if modal == nil { modal = next } else { nextModals.append(next) }
  }

  func dismissModal() { modal = nextModals.isEmpty ? nil : nextModals.removeFirst() }

  func askInstall() {
    Task {
      await refresh().value
      guard idle, panel == .choose else { return }
      if let reason = installBlocker {
        tell("blocked", "Can't install yet", .message(reason))
      } else if let reason = busyReason {
        tell("blocked", "Can't install now", .message(reason))
      } else if route == .existing, let game = chosenGame {
        let size = GW2Progress.gigabytes(game.bytes)
        ask("copy", "Copy Guild Wars 2 into \(GW2.appName)?",
            "Copies \(game.path) into \(GW2.appName). This may take up to \(size) on this disk "
              + "(\(GW2Progress.gigabytes(diskFree)) free). Your original files stay untouched.",
            yes: "Copy \(size)") { self.start(.install, copying: game) }
      } else if route != .steam || steamProblem == nil {
        start(.install)
      }
    }
  }

  func askRepair() {
    Task {
      await refresh().value
      guard idle else { return }
      if let reason = busyReason { tell("blocked", "Can't repair now", .message(reason)) } else { start(.repair) }
    }
  }

  func askUninstall() {
    Task {
      await refresh().value
      guard idle else { return }
      if let reason = busyReason {
        tell("blocked", "Can't uninstall now", .message(reason))
      } else if has("move_game", "here") {
        // gw2om.sh uninstall refuses too
        tell("blocked", "Can't uninstall yet",
             .message("This is your only copy of Guild Wars 2, moved from \(GW2.appName) 0.1. Go back to "
                        + "\(status["rollback_version"] ?? "0.1") in Settings › Help first, then uninstall."))
      } else {
        ask("uninstall", "Uninstall \(GW2.appName)?",
            "Removes \(GW2.appName)'s game files, engine, and caches. You will need to download Guild Wars 2 again if you "
              + "reinstall later. Your account, characters, and logs stay untouched.",
            yes: "Uninstall", destructive: true) { self.start(.uninstall) }
      }
    }
  }

  func showRollback() {
    let version = status["rollback_version"] ?? "", dmg = URL(string: status["rollback_dmg"] ?? "")
    ask("rollback-download", "Play on \(GW2.appName) \(version)",
        "Download it and open the file. Then quit this app and drag \(GW2.appName) to Applications over it. "
          + "Your game files stay as they are, and this app can move them back in later.",
        yes: "Download", enabled: dmg != nil, no: "Close") { if let dmg { NSWorkspace.shared.open(dmg) } }
  }

  func showLog() { tell("log", "Log", .log(log), done: "Done") }

  private func show(report: GW2GameSettings.Report) {
    guard let preset = report.preset else { return tell("reshade-report", "ReShade", .message(report.text)) }
    ask("preset", "Use this preset now?", "\(report.text)\n\n\(preset) loads the next time you start the game.",
        yes: "Use preset", no: "Not now") { self.settings.usePreset(preset) }
  }

  // MARK: Operations

  // copying: the game folder the player said yes to, as the question showed it
  func start(_ operation: GW2Operation, copying: GW2GameFolder? = nil) {
    guard !busy, place == .fine else { return }
    updatingEngine = operation == .repair && has("engine_installed", "old")
    if updatingEngine { engineUpdateAttempted = true }
    if operation != .repair { pendingPlay = nil }
    self.operation = operation
    phase = .working(operation)
    stepIndex = operation == .finish ? steps.count - 1 : nil
    progress = nil
    log = []
    launchFailure = nil
    navigation.closeDrawer()
    run(arguments(operation, copying: copying)) { self.receive($0) } ended: { self.ended(operation, $0) }
  }

  private func arguments(_ operation: GW2Operation, copying: GW2GameFolder?) -> [String] {
    switch operation {
    case .move: return ["install", "move"]
    case .install:
      if route == .existing, let game = copying {
        return ["install", "import", game.path, "--copy", "--confirm-path", game.path, "--confirm-bytes", String(game.bytes)]
          + (bringSettings && game.hasSettings ? [] : ["--no-settings"])
      }
      guard route == .arenanet else { return ["install", "steam"] }
      return ["install", "arenanet"] + (downloadSetup ? ["--download"] : setupFile.map { [$0.path] } ?? [])
    default: return [operation.rawValue]
    }
  }

  // Runs gw2om.sh as the job that Cancel stops, after the settings that are still being saved
  private func run(_ arguments: [String], line: @escaping @MainActor @Sendable (String) -> Void,
                   ended: @escaping @MainActor (GW2Reply) -> Void) {
    let stop = GW2Stop()
    jobStop = stop
    queue.add {
      let reply = await self.backend.run(arguments, stop: stop, line: line)
      self.jobStop = nil
      self.stopping = false
      ended(reply)
      self.updater.relaunchIfWaiting()
    }
  }

  private func receive(_ line: String) {
    if let step = GW2Reply.text(of: "@step", in: line) {
      progress = nil
      log.append("▸ " + step)
    } else if let id = GW2Reply.text(of: "@phase", in: line) {
      if let index = steps.firstIndex(where: { String($0.id) == id }) { (stepIndex, progress) = (index, nil) }
    } else if line.hasPrefix("@progress ") {
      if let next = GW2Progress(line: line) { progress = next }
    } else if let warning = GW2Reply.text(of: "@warn", in: line) {
      log.append("⚠︎ " + warning)
    } else if let error = GW2Reply.text(of: "@error", in: line) {
      log.append("✕ " + error)
    } else if !line.hasPrefix("@done") {
      log.append(line)
    }
  }

  private func ended(_ operation: GW2Operation, _ reply: GW2Reply) {
    progress = nil
    updatingEngine = false
    log += reply.errorOutput.split(whereSeparator: \.isNewline).map(String.init)
    let succeeded = reply.end == .exited(0) && reply.error == nil
    if succeeded {
      phase = .succeeded(operation, reply.done ?? "Done.")
    } else if reply.stopped {
      // A paused download says so itself
      phase = reply.done.map { .succeeded(operation, $0) } ?? .failed(operation, "Cancelled. Partial files were removed.")
    } else {
      phase = .failed(operation, reply.failure("It stopped unexpectedly"))
    }
    let play = operation == .repair ? takePendingPlay() : nil
    settings.read()
    Task {
      await refresh().value
      guard let play, succeeded, !busy else { return }
      if ready, has("engine_installed") { self.play(buyGems: play) }
      else { launchFailure = "The game engine could not be updated. Choose Repair in Settings › Help to try again." }
    }
  }

  // The engine and the bottle stay, and Install goes on from there
  private func stopWaiting() {
    watchTask?.cancel()
    queue.add {
      _ = await self.backend.run(["stop-waiting"])
      if self.phase == .waitingForGame { self.phase = .idle }
      self.refresh()
    }
  }

  // The steps of the operation that runs, or of the last one
  var steps: [GW2Step] {
    if operation == .uninstall { return GW2Step.uninstall }
    if moving { return GW2Step.move(GW2Route(rawValue: status["move_route"] ?? "") ?? installedRoute ?? .steam) }
    // The status is from before an install that runs now
    if phase == .working(.install) {
      return route == .existing ? GW2Step.install(chosenGame?.route ?? .steam, imported: true)
        : GW2Step.install(route, downloaded: downloadsGame)
    }
    return GW2Step.install(installedRoute ?? (route == .existing ? chosenGame?.route ?? .steam : route),
                           imported: has("origin", "import"), repair: true)
  }

  // MARK: Settings › Help

  func run(_ action: Action) {
    guard idle else { return }
    self.action = action
    finished = nil
    settings.failure = nil
    let arguments = [action.rawValue] + (action == .startFresh ? [installed ? "--moved" : "--before-move"] : [])
    queue.add {
      let reply = await self.backend.run(arguments)
      self.action = nil
      if reply.succeeded {
        self.finished = action
        if action == .rollback { self.showRollback() }
        Task {
          try? await Task.sleep(for: .seconds(5))
          if self.finished == action { self.finished = nil }
        }
      } else {
        self.settings.fail(action.rawValue, reply.failure("That didn't finish"))
      }
      self.updater.relaunchIfWaiting()
      self.settings.read()
      self.refresh()
    }
  }

  // Nothing is written on a Mac the engine doesn't run on. A first status that failed leaves the logs.
  var canCollectLogs: Bool { !collectingLogs && place == .fine && (macosChecked || statusFailure != nil) }

  func collectLogs() {
    guard canCollectLogs else { return }
    let stop = GW2Stop()
    logStop = stop
    collectingLogs = true
    Task {
      defer {
        logStop = nil
        collectingLogs = false
        updater.relaunchIfWaiting()
      }
      do {
        let zip = try await backend.collectLogs(stop: stop)
        let folder = FileManager.default.displayName(atPath: zip.deletingLastPathComponent().path)
        ask("logs", "Logs collected",
            "Saved \(zip.lastPathComponent) to your \(folder) folder. Share it with Pharaphobia on Discord, not with ArenaNet "
              + "support. It includes recent crash reports, with no account names or passwords.",
            yes: "Show in Finder", no: "Done") { NSWorkspace.shared.activateFileViewerSelecting([zip]) }
      } catch is CancellationError {
      } catch {
        tell("logs", "Couldn't collect logs",
             .message("\(error.localizedDescription)\n\nYou can find the logs in \(GW2.logFolder)."))
      }
    }
  }

  func choose(_ icon: GW2DockIcon) {
    dockIcon = icon
    preferences.set(icon.rawValue, forKey: GW2DockIcon.key)
    icon.apply()
  }

  func checkForUpdates() {
    guard updater.available else { return }
    navigation.closeDrawer()
    updater.check()
  }

  func openSettings(_ tab: GW2SettingsTab? = nil) {
    guard modal == nil else { return }
    settings.failure = nil
    if place == .fine { settings.read() }
    navigation.openSettings(tabID: tab?.rawValue, from: .topSettings)
  }

  // MARK: Play

  private func takePendingPlay() -> Bool? {
    defer { pendingPlay = nil }
    return pendingPlay
  }

  func play(buyGems: Bool = false) {
    guard place == .fine, loaded, !gated, pendingPlay == nil, !launching else { return }
    // Play while the game runs only brings it to the front
    if monitor.show(known: gamePID, prefix: prefix) { return }
    guard ready else { launchFailure = "Install Guild Wars 2 first."; return }
    if has("engine_installed", "old") { return updateEngineThenPlay(buyGems) }
    guard !busy else { return }
    launching = true
    launchFailure = nil
    navigation.closeDrawer()
    follow(.init(fromPlay: true, buyGems: buyGems))
    run(["play"] + (buyGems ? ["--buy-gems"] : [])) { self.followStart($0) } ended: { self.launched($0) }
  }

  private func followStart(_ line: String) {
    if let step = GW2Reply.text(of: "@step", in: line) {
      if step == "Preparing shaders" {
        preparing = .init()
      } else if preparing != nil {
        preparing = nil
        // The start's own time, and the wait for its Wine, count from here
        session?.restart()
      }
    } else if preparing != nil, let progress = GW2Progress(line: line), progress.label == "shaders" {
      preparing?.progress = progress
    }
  }

  private func launched(_ reply: GW2Reply) {
    launching = false
    preparing = nil
    guard reply.succeeded else {
      endSession()
      if !reply.stopped { launchFailure = reply.failure("Couldn't start Guild Wars 2") }
      refresh()
      return
    }
    if let notice = reply.notice { tell("play-notice", "Starting Guild Wars 2", .message(notice)) }
    let running = reply.done?.contains("already running") == true
    Task {
      await refresh().value
      // A game the last status didn't know yet
      if running { _ = monitor.show(known: gamePID, prefix: prefix) }
    }
    guard quitAfterLaunch else { return }
    Task {
      try? await Task.sleep(for: .seconds(2))
      onQuit()
    }
  }

  // The start goes on into the game without the rest of the shaders
  func skipPreparing() {
    guard preparing?.skipping == false else { return }
    preparing?.skipping = true
    Task { _ = await backend.query(["skip-prewarm"]) }
  }

  private func updateEngineThenPlay(_ buyGems: Bool) {
    pendingPlay = buyGems
    Task {
      await refresh().value
      // The update runs or waits, and takes this Play with it
      if phase == .working(.repair) || phase == .waitingForEngine { return }
      guard let buyGems = takePendingPlay() else { return }
      if ready, status["engine_installed"] != "old" { play(buyGems: buyGems) }
      else { launchFailure = ready ? "The game engine isn't up to date yet. Try Play again." : "Install Guild Wars 2 first." }
    }
  }

  var canBuyGems: Bool {
    place == .fine && panel == .ready && signsInWithSteam && !steamStopsPlay && !gameRunning && !busy && pendingPlay == nil
  }

  func askBuyGems() {
    guard canBuyGems else { return }
    ask("buy-gems", "Start the game to buy gems?",
        "Turns on Steam's overlay for this one session, so Steam can open its purchase window over the Gem Store. "
          + "The next Play starts without it.",
        yes: "Start game") { self.play(buyGems: true) }
  }

  // MARK: The session

  private var gamePID: pid_t? { session?.gamePID ?? status["game_pid"].flatMap { pid_t($0) } }

  private func follow(_ next: GW2Session) {
    session = next
    // A new Play takes over from the loop before it, whose answer belongs to the old launch
    stopPolling()
    pollTask = Task { [weak self] in
      while !Task.isCancelled, let self, let session {
        let reply = await backend.query(session.statusArguments)
        guard !Task.isCancelled else { return }
        receive(session: reply)
        if let interval = self.session?.pollInterval { await rest(interval) }
      }
    }
  }

  private func rest(_ interval: Duration) async {
    guard !napSkipped else {
      napSkipped = false
      return
    }
    let task = Task { _ = try? await Task.sleep(for: interval) }
    nap = task
    await task.value
    // (the loop that took over has a nap of its own)
    if nap == task { nap = nil }
  }

  private func stopPolling() {
    pollTask?.cancel()
    pollTask = nil
    nap?.cancel()
    nap = nil
    napSkipped = false
  }

  private func receive(session reply: GW2Reply) {
    guard var next = session else { return }
    if next.apply(reply.values, launching: launching) {
      if next != session { session = next }
      if next.stage == .playing { launchFailure = nil }
    } else {
      endSession()
      refresh()
    }
  }

  private func endSession() {
    stopPolling()
    if session != nil { sessionEnded = Date() }
    session = nil
    updater.relaunchIfWaiting()
  }

  // One of the engine's processes came or went: a look now instead of at the next turn
  private func gameProcessChanged() {
    if session == nil {
      if ready, !busy { refresh() }
    } else if let nap {
      nap.cancel()
    } else {
      napSkipped = true
    }
  }

  // Only ever brings the game to the front. One that is gone is said to be gone.
  func showGame() {
    guard showTask == nil, !monitor.show(known: gamePID, prefix: prefix) else { return }
    showTask = Task {
      defer { showTask = nil }
      let reply = await backend.query(session?.statusArguments ?? ["session-status"])
      let pid = reply.values["game_pid"].flatMap { pid_t($0) }
      if monitor.show(known: pid, prefix: prefix) { return }
      if reply.values["game"] == "yes" {
        tell("game-hidden", "Guild Wars 2 is running", .message("Click it in the Dock to bring it to the front."))
      } else {
        tell("game-closed", "Game closed", .message("The game is no longer running."))
      }
      if session == nil { refresh() } else { receive(session: reply) }
    }
  }
}
