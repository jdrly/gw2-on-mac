import Foundation

// The game's session as gw2om.sh session-status tells it: Play shows the start, then the running
// game, and Ready again once the game and a restart's grace are over.
struct GW2Session: Equatable, Sendable {
  enum Stage: String, Sendable {
    case starting = "starting_game"
    case playing
  }

  let fromPlay: Bool
  let buyGems: Bool
  private(set) var started: Date
  private(set) var stage: Stage?
  private(set) var gameStart: Date?
  private(set) var gamePID: pid_t?
  private(set) var watching = false
  private var gameSeen = false

  init(fromPlay: Bool, buyGems: Bool = false, started: Date = Date()) {
    self.fromPlay = fromPlay
    self.buyGems = buyGems
    self.started = started
    stage = fromPlay ? .starting : nil
  }

  // A Play that joined a running session counts from its own start
  var statusArguments: [String] {
    fromPlay ? ["session-status", "--since", String(Int(started.timeIntervalSince1970))] : ["session-status"]
  }

  var pollInterval: Duration { stage == .playing ? .seconds(5) : .seconds(1) }

  mutating func restart(at date: Date = Date()) { started = date }

  // False once the session has ended. After Play the game takes a while to show up: Steam is asked first.
  mutating func apply(_ values: [String: String], launching: Bool, now: Date = Date()) -> Bool {
    guard let word = values["stage"] else { return true }
    watching = values["watching"] == "yes"
    gamePID = values["game_pid"].flatMap { pid_t($0) }.flatMap { $0 > 0 ? $0 : nil }
    if values["game"] == "yes" { gameSeen = true }
    var next = Stage(rawValue: word)
    if next == nil, fromPlay, !gameSeen, launching || now.timeIntervalSince(started) < 20 { next = .starting }
    stage = next
    if next == .playing {
      let start = now.addingTimeInterval(-Double(Int(values["game_elapsed"] ?? "") ?? 0))
      if gameStart.map({ abs($0.timeIntervalSince(start)) > 2 }) ?? true { gameStart = start }
    } else {
      gameStart = nil
    }
    return next != nil || watching
  }
}
