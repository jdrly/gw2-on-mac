import AppKit

// Finds the game's app and brings it to the front. It never starts anything.
@MainActor
final class GW2SessionMonitor: NSObject {
  struct ProcInfo: Equatable, Sendable {
    let guest: String?
    let prefix: String?
  }

  // The bundles macOS can name for a Wine process: its loader's, the engine's own or mine
  // (docs/adr/0033), or the one my Mac driver gives the game (docs/adr/0045). They say when to look
  // again, and never which process is the game.
  nonisolated static let bundleIDs: Set<String> = ["app.mach9.loader", "cz.jandrly.gw2onmac.game", "cz.jandrly.gw2onmac.gw2"]
  nonisolated static let gameExecutable = "gw2-64.exe"

  var onChange: () -> Void = {}
  private let find: ((pid_t?, URL?) -> NSRunningApplication?)?
  private var observing = false

  // find: the tests' own game
  init(find: ((pid_t?, URL?) -> NSRunningApplication?)? = nil) {
    self.find = find
    super.init()
  }

  func observe() {
    guard !observing else { return }
    observing = true
    let center = NSWorkspace.shared.notificationCenter
    for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
      center.addObserver(self, selector: #selector(applicationsChanged(_:)), name: name, object: nil)
    }
  }

  deinit { NSWorkspace.shared.notificationCenter.removeObserver(self) }

  @objc private func applicationsChanged(_ note: Notification) {
    let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    guard Self.bundleIDs.contains(app?.bundleIdentifier ?? "") else { return }
    onChange()
  }

  // known: the pid gw2om.sh named, which it told by the engine's folder
  func game(known: pid_t?, prefix: URL?) -> NSRunningApplication? {
    if let find { return find(known, prefix) }
    let running = NSWorkspace.shared.runningApplications
    guard let pid = Self.findGame(running.map(\.processIdentifier), known: known, prefix: prefix) else { return nil }
    return running.first { $0.processIdentifier == pid && !$0.isTerminated }
  }

  func show(known: pid_t?, prefix: URL?) -> Bool {
    guard let app = game(known: known, prefix: prefix) else { return false }
    app.unhide()
    if NSApp.isActive { NSApp.yieldActivation(to: app) }
    return app.activate() || !app.isTerminated
  }

  nonisolated static func findGame(_ running: [pid_t], known: pid_t?, prefix: URL?, read: (pid_t) -> ProcInfo? = arguments) -> pid_t? {
    running.sorted { ($0 == known ? 0 : 1, $0) < ($1 == known ? 0 : 1, $1) }
      .first { isGame(read($0), known: $0 == known, prefix: prefix) }
  }

  // The guest program itself is the game, in this app's prefix. A helper that only names
  // Gw2-64.exe among its arguments isn't, nor is another app's game. macOS can keep a process's
  // environment to itself: then only the pid gw2om.sh named counts.
  nonisolated static func isGame(_ info: ProcInfo?, known: Bool, prefix: URL?) -> Bool {
    guard let info, let guest = info.guest, baseName(guest) == gameExecutable else { return false }
    guard let found = info.prefix else { return known }
    guard let prefix else { return false }
    return matchesPrefix(found, expected: prefix)
  }

  nonisolated static func matchesPrefix(_ path: String, expected: URL) -> Bool {
    path.hasPrefix("/") && URL(fileURLWithPath: path).resolvingSymlinksInPath().path == expected.resolvingSymlinksInPath().path
  }

  nonisolated private static func baseName(_ path: String) -> String {
    String(path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last ?? "").lowercased()
  }

  nonisolated private static func isWineLoader(_ path: String) -> Bool {
    ["wine", "wine64", "wine-preloader", "wine64-preloader"].contains(baseName(path))
  }

  nonisolated private static func isStartExe(_ path: String) -> Bool {
    ["start", "start.exe"].contains(baseName(path))
  }

  nonisolated private static let startFlags: Set<String> = [
    "/unix", "/exec", "/wait", "/w", "/b", "/i", "/min", "/max", "/low", "/normal", "/high", "/realtime",
    "/abovenormal", "/belownormal", "/separate", "/shared", "/progidopen", "/?", "/help",
  ]
  nonisolated private static let startValueFlags: Set<String> = ["/d", "/node", "/affinity", "/machine"]

  // KERN_PROCARGS2 packs argc, a padded executable path, argv and the environment. Wine moves argv
  // over its own argv[0] once it runs, so the guest comes first or after the loader, and the last of
  // argc's strings can be empty.
  nonisolated static func parseProcArgs2(_ buffer: [UInt8]) -> ProcInfo? {
    enum State { case first, afterLoader, afterDashes, afterStart, startValue, done }
    let size = buffer.count
    guard size > MemoryLayout<Int32>.size else { return nil }
    let argc = Int(buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
    var i = MemoryLayout<Int32>.size
    while i < size, buffer[i] != 0 { i += 1 }
    while i < size, buffer[i] == 0 { i += 1 }
    guard argc > 0, argc <= size - i else { return nil }
    var state = State.first
    var guest: String?
    for _ in 0..<argc {
      let start = i
      while i < size, buffer[i] != 0 { i += 1 }
      guard i < size else { return nil }
      let argument = String(decoding: buffer[start..<i], as: UTF8.self)
      i += 1
      func isGuest(_ next: String) {
        guest = next
        state = .done
      }
      switch state {
      case .done: break
      case .startValue: state = .afterStart
      case .first:
        if isWineLoader(argument) { state = .afterLoader }
        else if isStartExe(argument) { state = .afterStart }
        else { isGuest(argument) }
      case .afterLoader:
        if isWineLoader(argument) { break }
        if argument == "--" { state = .afterDashes }
        else if argument.hasPrefix("-") { state = .done }
        else if isStartExe(argument) { state = .afterStart }
        else { isGuest(argument) }
      case .afterDashes:
        if isStartExe(argument) { state = .afterStart } else { isGuest(argument) }
      case .afterStart:
        let flag = argument.lowercased()
        if startValueFlags.contains(flag) { state = .startValue }
        else if !startFlags.contains(flag) { isGuest(argument) }
      }
    }
    let key = "WINEPREFIX=".utf8
    let prefix = buffer[i..<size].split(separator: 0).first { $0.starts(with: key) }
      .map { String(decoding: $0.dropFirst(key.count), as: UTF8.self) }
    return ProcInfo(guest: guest, prefix: prefix)
  }

  nonisolated static func arguments(_ pid: pid_t) -> ProcInfo? {
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
    var size = 0
    guard pid > 0, sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
    var buffer = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return nil }
    return parseProcArgs2(size == buffer.count ? buffer : Array(buffer.prefix(size)))
  }
}
