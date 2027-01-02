import Foundation

// What takes gw2om.sh's lock runs in the order it was asked for: the second of two at once would be refused.
@MainActor
final class GW2Queue {
  private var last: Task<Void, Never>?

  @discardableResult
  func add(_ work: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
    let before = last
    let task = Task {
      await before?.value
      await work()
    }
    last = task
    return task
  }

  func drain() async { await last?.value }
}

// The game's settings as gw2om.sh keeps them (settings, set <key> <value>, reshade import|use). A
// setting it refuses goes back by itself, and a read that fails changes nothing else in the window.
@MainActor
final class GW2GameSettings: ObservableObject {
  struct Failure: Equatable {
    // the setting or action it is about
    let row: String
    let message: String
  }

  struct AddonJob: Equatable {
    let key: String
    let on: Bool
    var progress: GW2Progress?
  }

  struct Report: Equatable {
    let text: String
    // the one preset that came in while the game was closed
    let preset: String?
  }

  private struct Change {
    let id = UUID()
    let key: String
    var value: String
    var started = false
  }

  @Published private(set) var values = [String: String]()
  @Published private(set) var unreadable: String?
  @Published private(set) var addon: AddonJob?
  @Published private(set) var importing = false
  @Published var failure: Failure?
  var report: (Report) -> Void = { _ in }
  var onRead: () -> Void = {}
  var onChange: () -> Void = {}

  private let backend: GW2BackendClient
  private let queue: GW2Queue
  private var saved = [String: String]()
  private var changes = [Change]()
  private var reads = 0

  init(backend: GW2BackendClient, queue: GW2Queue) {
    self.backend = backend
    self.queue = queue
  }

  var loaded: Bool { !values.isEmpty }
  var installed: Bool { values["installed"] == "yes" }
  var running: Bool { values["running"] == "yes" }
  var saving: Bool { !changes.isEmpty }
  var working: Bool { addon != nil || importing }
  func on(_ key: String) -> Bool { values[key] == "on" }

  func read() {
    reads += 1
    let read = reads
    Task {
      let reply = await backend.query(["settings"])
      // an older answer can come after a newer one
      guard read == reads else { return }
      receive(reply)
    }
  }

  // Keys I don't know stay in `values` and change nothing; one that is missing shows its default.
  func receive(_ reply: GW2Reply) {
    if reply.values["installed"] != nil {
      saved = reply.values
      unreadable = nil
    } else {
      unreadable = reply.failure("Couldn't read the settings")
    }
    layer()
    onRead()
  }

  private func layer() {
    let next = saved.merging(changes.map { ($0.key, $0.value) }) { $1 }
    if values != next { values = next }
  }

  func set(_ key: String, _ value: String) {
    guard values[key] != value else { return }
    failure = nil
    if let waiting = changes.firstIndex(where: { $0.key == key && !$0.started }) {
      changes[waiting].value = value
    } else {
      let id = add(key, value)
      queue.add { await self.save(id) }
    }
    layer()
  }

  private func add(_ key: String, _ value: String) -> UUID {
    let change = Change(key: key, value: value)
    changes.append(change)
    layer()
    return change.id
  }

  // The newest value of the change, and no later one joins it
  private func begin(_ id: UUID) -> String {
    guard let index = changes.firstIndex(where: { $0.id == id }) else { return "" }
    changes[index].started = true
    return changes[index].value
  }

  private func settle(_ id: UUID, taken: Bool) {
    guard let index = changes.firstIndex(where: { $0.id == id }) else { return }
    let change = changes.remove(at: index)
    if taken {
      saved[change.key] = change.value
      // (an earlier change of this row was refused while this one waited)
      if failure?.row == change.key { failure = nil }
    }
    layer()
    onChange()
    if changes.isEmpty { read() }
  }

  private func save(_ id: UUID) async {
    guard let key = changes.first(where: { $0.id == id })?.key else { return }
    let reply = await backend.run(["set", key, begin(id)])
    if !reply.succeeded {
      let reason = reply.failure("Couldn't save this setting")
      fail(key, key == "launchopts" && reason.hasPrefix("Unknown setting")
        ? "Use up to 200 letters, digits, spaces and - _ . : = , / + only." : reason)
    }
    settle(id, taken: reply.succeeded)
  }

  func fail(_ row: String, _ message: String) { failure = .init(row: row, message: message) }

  // arcdps and ReShade: on means downloads. Without its @done the switch goes back.
  func setAddon(_ key: String, name: String, _ on: Bool) {
    guard addon == nil else { return }
    failure = nil
    addon = .init(key: key, on: on)
    let id = add(key, on ? "on" : "off")
    queue.add {
      let reply = await self.backend.run(["set", key, self.begin(id)]) { line in
        if let progress = GW2Progress(line: line) { self.addon?.progress = progress }
      }
      if !reply.succeeded { self.fail(key, reply.failure("Couldn't turn \(name) \(on ? "on" : "off")")) }
      self.addon = nil
      self.settle(id, taken: reply.succeeded)
    }
  }

  func importReshade(_ urls: [URL]) {
    let paths = urls.filter(\.isFileURL).map(\.path)
    guard !working, !paths.isEmpty else { return }
    failure = nil
    importing = true
    queue.add {
      let reply = await self.backend.run(["reshade", "import"] + paths)
      self.importing = false
      if reply.succeeded {
        let presets = reply.lines.compactMap { GW2Reply.text(of: "@preset", in: $0) }
        self.report(.init(text: reply.done ?? "", preset: presets.count == 1 && !self.running ? presets[0] : nil))
      } else {
        self.fail("reshade-import", reply.failure("Couldn't add the presets or shaders"))
      }
      self.onChange()
      self.read()
    }
  }

  func usePreset(_ name: String) {
    queue.add {
      let reply = await self.backend.run(["reshade", "use", name])
      if let done = reply.done, reply.succeeded { self.report(.init(text: done, preset: nil)) }
      else { self.fail("reshade-import", reply.failure("Couldn't set \(name) as the active preset")) }
    }
  }

  // As gw2om.sh set takes them: off while the addon is there, on only into an empty place with the
  // game closed
  var arcdpsCanSwitch: Bool {
    guard !working, !running else { return false }
    return on("arcdps") || values["arcdps_state"] == "off"
  }

  var reshadeCanSwitch: Bool {
    guard !working, !running else { return false }
    let state = values["reshade_state"]
    return on("reshade") ? state != "nogame" : state == "off" || state == "on"
  }

  // The folder stays when ReShade is off. gw2om.sh names it always.
  var reshadeFolder: URL? {
    guard let path = values["reshade_folder"], !path.isEmpty else { return nil }
    var folder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &folder), folder.boolValue else { return nil }
    return URL(fileURLWithPath: path, isDirectory: true)
  }
}
