import Foundation

enum GW2Route: String, CaseIterable, Sendable {
  // existing: game files the Mac already has, brought into this app's own install
  case steam, arenanet, existing

  var title: String {
    switch self {
    case .steam: "Steam"
    case .arenanet: "ArenaNet"
    case .existing: "My files"
    }
  }
}

// A Guild Wars 2 install that gw2om.sh scan or check-game named:
// "game\t<source>\t<route>\t<bytes>\t<same disk>\t<has settings>\t<path>"
struct GW2GameFolder: Identifiable, Equatable, Sendable {
  var id: String { path }
  let source: String
  let route: GW2Route
  let bytes: Int64
  let sameDisk: Bool
  let hasSettings: Bool
  let path: String

  init(source: String, route: GW2Route, bytes: Int64, sameDisk: Bool, hasSettings: Bool, path: String) {
    self.source = source
    self.route = route
    self.bytes = bytes
    self.sameDisk = sameDisk
    self.hasSettings = hasSettings
    self.path = path
  }

  init?(line: String) {
    let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
    guard fields.count >= 7, fields[0] == "game", let route = GW2Route(rawValue: fields[2]) else { return nil }
    self.init(source: fields[1], route: route, bytes: Int64(fields[3]) ?? 0, sameDisk: fields[4] == "yes",
              hasSettings: fields[5] == "yes", path: fields[6...].joined(separator: "\t"))
  }

  // In a bottle the game's Windows path, elsewhere the folder with ~ for the home folder
  var shownPath: String {
    if let bottle = path.range(of: "/drive_c/") {
      return "C:\\" + path[bottle.upperBound...].replacingOccurrences(of: "/", with: "\\")
    }
    let home = NSHomeDirectory()
    return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
  }
}

struct GW2QuitAlert: Equatable, Sendable {
  let messageText: String
  let informativeText: String
  let canCancel: Bool
}

enum GW2Operation: String, Sendable {
  // move: GW2 on Mac 0.1's install into this app, at the first start. moveIn: the game again, after Go back.
  case install, finish, repair, uninstall, move
  case moveIn = "move-in"

  var canCancel: Bool { self != .uninstall && self != .moveIn }

  func quitAlert(keepsDownload: Bool) -> GW2QuitAlert {
    let title: String
    switch self {
    case .install, .finish: title = "Guild Wars 2 is still installing"
    case .repair: title = "Guild Wars 2 is still being repaired"
    case .uninstall: title = "Guild Wars 2 is still being uninstalled"
    case .move, .moveIn: title = "Guild Wars 2 is still moving"
    }
    let text = !canCancel ? "Wait for it to finish before you quit."
      : keepsDownload ? "Wait for it to finish, or cancel and quit. What you have downloaded stays, and Resume goes on from there."
      : "Wait for it to finish, or cancel and quit. Cancelling puts back what this step changed."
    return .init(messageText: title, informativeText: text, canCancel: canCancel)
  }
}

enum GW2Phase: Equatable, Sendable {
  case idle
  case working(GW2Operation)
  // ArenaNet's own installer downloads the game, and the window follows it
  case waitingForGame
  // the move waits for GW2 on Mac 0.1's game or Steam to quit
  case waitingForOld
  // the engine update waits for the game's Wine to end
  case waitingForEngine
  case succeeded(GW2Operation, String)
  case failed(GW2Operation, String)

  var isWaiting: Bool { self == .waitingForGame || self == .waitingForOld || self == .waitingForEngine }
}

struct GW2Progress: Equatable, Sendable {
  let label: String
  let done: Int64
  let total: Int64

  init(label: String, done: Int64, total: Int64) {
    self.label = label
    self.done = done
    self.total = total
  }

  // "@progress <label> <done> <total>"; a label can have spaces
  init?(line: String) {
    let parts = line.split(separator: " ")
    guard parts.count >= 4, parts[0] == "@progress",
          let done = Int64(parts[parts.count - 2]), let total = Int64(parts[parts.count - 1]), done >= 0 else { return nil }
    self.init(label: parts[1..<(parts.count - 2)].joined(separator: " "), done: done, total: total)
  }

  var fraction: Double? { total > 0 ? min(1, Double(done) / Double(total)) : nil }

  // The label "shaders" counts them, every other one bytes
  var text: String? {
    if label == "shaders" { return total > 0 ? "\(Self.count(done)) of \(Self.count(total)) shaders" : nil }
    if total <= 0 { return done > 0 ? "\(label) · \(Self.gigabytes(done)) so far" : nil }
    if total > 2_000_000_000 { return "\(label) · \(Self.gigabytes(done)) of \(Self.gigabytes(total))" }
    return "\(label) · \(Self.megabytes(done)) of \(Self.megabytes(total)) MB"
  }

  static func count(_ value: Int64) -> String { value.formatted(.number.locale(Locale(identifier: "en_US"))) }
  static func gigabytes(_ bytes: Int64) -> String { "\(Int((Double(bytes) / 1e9).rounded())) GB" }
  static func megabytes(_ bytes: Int64) -> String {
    let value = Double(bytes) / 1e6
    return value < 10 ? String(format: "%.1f", value) : String(Int(value.rounded()))
  }
}

// A step of the timeline: gw2om.sh announces each with "@phase <id>"
struct GW2Step: Identifiable, Equatable, Sendable {
  let id: Int
  let title: String
  let detail: String

  private static let setup = [
    GW2Step(id: 1, title: "Game engine", detail: "Downloading and setting up the engine"),
    GW2Step(id: 2, title: "Game setup", detail: "Preparing the game environment"),
  ]

  private static func finishing(_ id: Int) -> GW2Step {
    .init(id: id, title: "Finishing up", detail: "Interface and final setup")
  }

  // imported: the files come from this Mac; downloaded: with ArenaNet's client alone, without its
  // installer. An import with a Steam account has no phase 3, and ArenaNet's ends on 4, but on 5 in a repair.
  static func install(_ route: GW2Route, imported: Bool = false, downloaded: Bool = false, repair: Bool = false) -> [GW2Step] {
    let files = "Copying files while keeping your originals"
    if imported {
      return route == .steam
        ? setup + [.init(id: 4, title: "Your game files", detail: files), finishing(5)]
        : setup + [.init(id: 3, title: "Your game files", detail: files), finishing(repair ? 5 : 4)]
    }
    return setup + (route != .arenanet || downloaded ? [
      .init(id: 3, title: "ArenaNet", detail: "Getting ArenaNet's download ready"),
      .init(id: 4, title: "Install Guild Wars 2", detail: "Downloading the whole game from ArenaNet"),
    ] : [
      .init(id: 3, title: "ArenaNet installer", detail: "Starting the installer you chose"),
      .init(id: 4, title: "Install Guild Wars 2", detail: "Download the game in ArenaNet's installer"),
    ]) + [finishing(5)]
  }

  static func move(_ route: GW2Route) -> [GW2Step] {
    let first = route == .arenanet ? 3 : 4
    return setup + [.init(id: first, title: "Move from GW2 on Mac 0.1", detail: "Moving the game, settings, and addons"),
                    finishing(first + 1)]
  }

  static let uninstall = [
    GW2Step(id: 1, title: "Stop the game", detail: "Closing Guild Wars 2"),
    GW2Step(id: 2, title: "Remove game files", detail: "Deleting the installed game and setup"),
    GW2Step(id: 3, title: "Remove engine and caches", detail: "Cleaning up app settings while keeping logs"),
  ]
}

// What the window starts by itself after a status
enum GW2Next: Equatable, Sendable {
  case start, wait, none

  static func sessionRuns(_ status: [String: String]) -> Bool {
    switch status["busy"] ?? "none" {
    case "game", "steam", "installer", "session", "prewarm": true
    default: status["session"] == "live"
    }
  }

  // An update of the app can bring another engine. It goes in once, as soon as nothing of the game runs.
  static func engineUpdate(_ status: [String: String], phase: GW2Phase, attempted: Bool, playPending: Bool = false) -> GW2Next {
    guard status["installed"] == "yes", status["engine_installed"] == "old",
          status["macos_ok"] != "no", (status["arch"] ?? "arm64") == "arm64" else { return .none }
    if attempted && !playPending && phase != .waitingForEngine { return .none }
    switch phase {
    case .working: return .none
    case .failed(.repair, _), .succeeded(.repair, _):
      if !playPending { return .none }
    default: break
    }
    if status["stage"] == "waiting_game", status["game"] != "yes", !playPending, sessionRuns(status) { return .none }
    return sessionRuns(status) ? .wait : .start
  }

  // GW2 on Mac 0.1's install moves once. One that failed or that I cancelled waits for Try again.
  static func move(_ status: [String: String], phase: GW2Phase) -> GW2Next {
    guard status["move"] == "yes", status["installed"] != "yes", status["macos_ok"] != "no",
          (status["arch"] ?? "arm64") == "arm64" else { return .none }
    switch phase {
    case .working, .failed(.move, _), .succeeded(.move, _): return .none
    default: return (status["move_busy"] ?? "none") == "none" ? .start : .wait
    }
  }
}
