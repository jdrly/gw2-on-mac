import AppKit
import SwiftUI

// The drawer and its tabs as they move in a real window (GW2Camera)
extension GW2ModelTests {
  static var motionCases: [Case] { [("the drawer and its tabs slide in a real window", slides)] }

  private static func slides() async throws {
    for film in try await films() {
      // A change that only jumps has nothing between its ends.
      try check(film.between.count >= 4, "\(film.name) shows \(film.between.count) frames between its ends, of \(film.frames.count)")
      print("   \(film.name): \(film.between.count) frames between its ends")
    }
  }

  struct Film {
    let name: String
    let frames: [CGImage]
    let between: [CGImage]

    // part: where the change shows, in the window's points from its top left
    init(_ name: String, _ frames: [CGImage], part: CGRect) {
      self.name = name
      self.frames = frames
      let looks = frames.map { Self.look($0, part) }
      between = frames.indices.dropFirst().filter { i in
        Self.differ(looks[i], looks[0]) && Self.differ(looks[i], looks[looks.count - 1]) && Self.differ(looks[i], looks[i - 1])
      }.map { frames[$0] }
    }

    private static func look(_ image: CGImage, _ part: CGRect) -> [UInt8] {
      let width = Int(part.width / 4), height = Int(part.height / 4)
      var gray = [UInt8](repeating: 0, count: width * height)
      gray.withUnsafeMutableBytes { bytes in
        let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        if let cut = image.cropping(to: part) { context?.draw(cut, in: CGRect(x: 0, y: 0, width: width, height: height)) }
      }
      return gray
    }

    private static func differ(_ one: [UInt8], _ other: [UInt8]) -> Bool {
      zip(one, other).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) } > one.count / 4
    }
  }

  static func films() async throws -> [Film] {
    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { throw GW2Failure("Reduce Motion is on, so nothing slides") }
    let box = try GW2Sandbox()
    defer { box.remove() }
    let model = try await box.model()
    let app = GW2App(model: model), window = app.makeWindow()
    defer { withExtendedLifetime(app) { window.close() } }
    // (the app follows the window it has opened itself)
    window.delegate = nil
    let camera = try await GW2Camera(window), size = window.frame.size
    model.windowVisible = true

    func film(_ name: String, part: CGRect, _ change: () -> Void) async throws -> Film {
      try await Task.sleep(for: .milliseconds(600))
      var frames = [try await camera.photo()]
      change()
      let end = ContinuousClock.now + .milliseconds(900)
      while ContinuousClock.now < end { frames.append(try await camera.photo()) }
      return Film(name, frames, part: part)
    }
    // The drawer's page, below its tabs
    let drawer = CGRect(x: size.width - 12 - LauncherShellMetrics.drawerWidth, y: 12, width: LauncherShellMetrics.drawerWidth, height: size.height - 24)
    let page = CGRect(x: drawer.minX, y: drawer.minY + 135, width: drawer.width, height: drawer.height - 185)
    return [
      try await film("drawer", part: page) { model.openSettings(.game) },
      try await film("tab", part: page) { model.navigation.selectedSettingsTabID = GW2SettingsTab.display.rawValue },
      try await film("tabs", part: page) { model.navigation.selectedSettingsTabID = GW2SettingsTab.launcher.rawValue },
      try await film("close", part: page) { model.navigation.closeDrawer() },
    ]
  }
}
