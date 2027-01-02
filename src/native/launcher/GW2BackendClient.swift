import Foundation

struct GW2Failure: LocalizedError, Equatable {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

// What one run of gw2om.sh printed: "@" lines and KEY=VALUE lines (the header of src/gw2om.sh).
struct GW2Reply: Equatable, Sendable {
  enum End: Equatable, Sendable {
    case exited(Int32)
    case signalled(Int32)
    case timedOut
    case unstarted
  }

  private(set) var values = [String: String]()
  private(set) var lines = [String]()
  private(set) var done: String?
  private(set) var error: String?
  private(set) var notice: String?
  var end = End.exited(0)
  var errorOutput = ""

  // gw2om.sh ends with 143 when it was told to stop and has put back what it changed.
  var stopped: Bool { end == .exited(143) || end == .signalled(SIGTERM) }
  var succeeded: Bool { done != nil && error == nil }

  init() {}

  init(_ output: String, end: End = .exited(0)) {
    output.split(separator: "\n", omittingEmptySubsequences: false).forEach { receive(String($0)) }
    self.end = end
  }

  mutating func receive(_ line: String) {
    guard !line.isEmpty else { return }
    lines.append(line)
    if line.hasPrefix("@") {
      if let text = Self.text(of: "@done", in: line) { done = text }
      else if let text = Self.text(of: "@error", in: line) { error = error ?? text }
      else if let text = Self.text(of: "@notice", in: line) { notice = notice ?? text }
    } else if let equals = line.firstIndex(of: "=") {
      let key = line[..<equals]
      guard !key.isEmpty, key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) else { return }
      values[String(key)] = String(line[line.index(after: equals)...])
    }
  }

  static func text(of tag: String, in line: String) -> String? {
    guard line == tag || line.hasPrefix(tag + " ") else { return nil }
    let text = line.dropFirst(tag.count).unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
    return String(String.UnicodeScalarView(text)).trimmingCharacters(in: .whitespaces)
  }

  // Why it failed: the script's own words, else how it ended with the end of its error output.
  func failure(_ summary: String) -> String {
    if let error, !error.isEmpty { return error }
    let how: String
    switch end {
    case .exited(0): how = ""
    case .exited(let code): how = " (code \(code))"
    case .signalled(let signal): how = " (signal \(signal))"
    case .timedOut: how = " (no answer in time)"
    case .unstarted: how = " (it did not start)"
    }
    if let detail = Self.sanitize(errorOutput) { return "\(summary)\(how). \(detail)" }
    return "\(summary)\(how)."
  }

  static func sanitize(_ text: String, home: String = NSHomeDirectory()) -> String? {
    let last = text.split(whereSeparator: \.isNewline).last { $0.contains { !$0.isWhitespace } } ?? ""
    var clean = String(String.UnicodeScalarView(last.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
    if !home.isEmpty, home != "/" { clean = clean.replacingOccurrences(of: home, with: "~") }
    clean = clean.replacingOccurrences(of: "/Users/[^/\\s:\"'<>]+", with: "/Users/USER", options: .regularExpression)
    clean = clean.replacingOccurrences(of: "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}", with: "EMAIL",
                                       options: .regularExpression)
    clean = clean.trimmingCharacters(in: .whitespaces)
    guard !clean.isEmpty else { return nil }
    return clean.count <= 160 ? clean : String(clean.prefix(159)) + "…"
  }
}

// Splits what a pipe hands over into lines, also where a chunk ends inside a character.
struct GW2LineReader {
  private var buffer = Data()

  mutating func feed(_ data: Data) -> [String] {
    buffer.append(data)
    var lines = [String]()
    while let end = buffer.firstIndex(of: 0x0A) {
      lines.append(String(decoding: buffer[buffer.startIndex..<end], as: UTF8.self))
      buffer.removeSubrange(buffer.startIndex...end)
    }
    return lines
  }

  mutating func finish() -> String? {
    defer { buffer.removeAll() }
    return buffer.isEmpty ? nil : String(decoding: buffer, as: UTF8.self)
  }
}

// Asks a running script to stop, once: a second signal could cut its clean-up short.
final class GW2Stop: @unchecked Sendable {
  private let lock = NSLock()
  private var process: Process?
  private var requested = false

  var isRequested: Bool { lock.withLock { requested } }

  func stop() {
    lock.withLock {
      guard !requested else { return }
      requested = true
      process?.terminate()
    }
  }

  fileprivate func start(_ process: Process) throws -> Bool {
    try lock.withLock {
      guard !requested else { return false }
      try process.run()
      self.process = process
      return true
    }
  }
}

struct GW2BackendClient: Sendable {
  static let queryTimeout: TimeInterval = 60

  let resources: URL
  var environment: [String: String]?

  init(resources: URL, environment: [String: String]? = nil) {
    self.resources = resources
    self.environment = environment
  }

  func query(_ arguments: [String]) async -> GW2Reply {
    await run(arguments, timeout: Self.queryTimeout)
  }

  // Each line goes to `line` in order, and the reply comes after the last one. The task's own
  // cancellation stops nothing: a script that has begun a change ends it, or GW2Stop asks it to.
  func run(_ arguments: [String], script: String = "gw2om.sh", stop: GW2Stop = GW2Stop(), timeout: TimeInterval? = nil,
           line: @escaping @MainActor @Sendable (String) -> Void = { _ in }) async -> GW2Reply {
    let path = resources.appendingPathComponent(script).path
    let environment = environment
    return await withCheckedContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        let reply = Self.follow([path] + arguments, environment: environment, stop: stop, timeout: timeout) { text in
          DispatchQueue.main.async { MainActor.assumeIsolated { line(text) } }
        }
        DispatchQueue.main.async { continuation.resume(returning: reply) }
      }
    }
  }

  private static func follow(_ arguments: [String], environment: [String: String]?, stop: GW2Stop, timeout: TimeInterval?,
                             line: (String) -> Void) -> GW2Reply {
    var reply = GW2Reply()
    let process = Process(), output = Pipe(), errors = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = arguments
    if let environment { process.environment = environment }
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = output
    process.standardError = errors
    do {
      guard try stop.start(process) else {
        reply.end = .exited(143)
        return reply
      }
    } catch {
      reply.end = .unstarted
      reply.errorOutput = error.localizedDescription
      return reply
    }

    var reader = GW2LineReader()
    var errorTail = Data()
    var pipes = [output, errors].map { pollfd(fd: $0.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0) }
    var chunk = [UInt8](repeating: 0, count: 65536)
    // (a script that slept with the Mac isn't late)
    let clock = SuspendingClock()
    let deadline = timeout.map { clock.now + .seconds($0) }
    var killAt: SuspendingClock.Instant?
    var exitedAt: SuspendingClock.Instant?
    func receive(_ text: String) {
      reply.receive(text)
      line(text)
    }
    while pipes.contains(where: { $0.fd >= 0 }) {
      if poll(&pipes, nfds_t(pipes.count), 250) > 0 {
        for index in pipes.indices where pipes[index].fd >= 0 && pipes[index].revents != 0 {
          let count = read(pipes[index].fd, &chunk, chunk.count)
          if count < 0, errno == EINTR { continue }
          if count <= 0 { pipes[index].fd = -1; continue }
          if index == 0 {
            reader.feed(Data(chunk[..<count])).forEach(receive)
          } else {
            errorTail.append(contentsOf: chunk[..<count])
            if errorTail.count > 16384 { errorTail.removeFirst(errorTail.count - 16384) }
          }
        }
      }
      let now = clock.now
      if let limit = killAt ?? deadline, now >= limit, process.isRunning {
        // (a question that gets no answer: nothing to put back)
        if killAt == nil {
          killAt = now + .seconds(2)
          process.terminate()
        } else {
          kill(process.processIdentifier, SIGKILL)
        }
      }
      // Something the script started can hold the pipe open after it has ended.
      if !process.isRunning {
        if let exitedAt, now - exitedAt > .seconds(1) { break }
        exitedAt = exitedAt ?? now
      }
    }
    process.waitUntilExit()
    if let rest = reader.finish() { receive(rest) }
    reply.errorOutput = String(decoding: errorTail, as: UTF8.self)
    if killAt != nil { reply.end = .timedOut }
    else if process.terminationReason == .exit { reply.end = .exited(process.terminationStatus) }
    else { reply.end = .signalled(process.terminationStatus) }
    return reply
  }

  // Resources/collect-logs.sh prints the path of the zip it has made.
  func collectLogs(stop: GW2Stop = GW2Stop()) async throws -> URL {
    let reply = await run([], script: "collect-logs.sh", stop: stop, timeout: 300)
    if reply.stopped { throw CancellationError() }
    guard reply.end == .exited(0), let path = reply.lines.last, path.hasPrefix("/"),
          FileManager.default.fileExists(atPath: path) else {
      throw GW2Failure(reply.failure("Log collection failed"))
    }
    return URL(fileURLWithPath: path)
  }
}
