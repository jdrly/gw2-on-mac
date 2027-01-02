import AppKit
import SwiftUI

// The window itself, offscreen, with its menus, its motion and its art, and the quit.
extension GW2ModelTests {
  static var windowCases: [Case] {
    [
      ("the traffic lights are 19 pt in, and the content fills every size", chrome),
      ("the menus", menus),
      ("a saved frame comes back onto a screen", frames),
      ("motion, the tab strip, the clock and the scroll thumb", motion),
      ("Escape closes the front layer and gives the focus back", escape),
      ("the art, the icons, the font and the licenses", art),
      ("text is readable on the drawer and the button", contrast),
      ("patch notes without drafts, and offline", patchNotes),
      ("About names the parts of this build", about),
    ]
  }

  private static func chrome() async throws {
    let box = try GW2Sandbox()
    defer { box.remove() }
    let model = try await box.model()
    let app = GW2App(model: model), window = app.makeWindow()
    defer { withExtendedLifetime(app) { window.close() } }
    window.layoutIfNeeded()
    try check(!window.isVisible && !window.isRestorable && window.tabbingMode == .disallowed && window.collectionBehavior.contains(.fullScreenNone),
              "the window is restorable, goes full screen or has tabs")
    try check(window.toolbar?.items.isEmpty == true && window.toolbarStyle == .unified && window.titlebarSeparatorStyle == .none
                && window.titlebarAppearsTransparent && window.titleVisibility == .hidden && window.styleMask.contains(.fullSizeContentView),
              "the title bar")
    guard let hosting = window.contentView?.subviews.first as? NSHostingView<GW2Window> else { throw GW2Failure("no content") }
    try check(hosting.sizingOptions.isEmpty && hosting.safeAreaRegions.isEmpty && window.contentMinSize == NSSize(width: 760, height: 540),
              "AppKit alone sizes the window")
    for size in [NSSize(width: 1100, height: 700), NSSize(width: 760, height: 540), NSSize(width: 1400, height: 900)] {
      if size.width == 760 { model.openSettings(.display) }
      window.setContentSize(size)
      for _ in 0..<3 {
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(30))
      }
      try equal(hosting.frame.size, size, "the content")
      guard let close = window.standardWindowButton(.closeButton), let zoom = window.standardWindowButton(.zoomButton) else { throw GW2Failure("no buttons") }
      let first = close.convert(close.bounds, to: nil), last = zoom.convert(zoom.bounds, to: nil)
      let inset = (x: first.minX, y: window.frame.height - first.maxY)
      try check(abs(inset.x - 19) <= 1.5 && abs(inset.y - 19) <= 1.5, "the close button is \(inset) in, not 19")
      // (the window's own row starts after 96 pt)
      try check(last.maxX <= 96, "the buttons reach \(last.maxX)")
      if size.width == 1100 { print("   the close button is \(inset.x), \(inset.y) pt in") }
    }
  }

  private static func menus() async throws {
    let box = try GW2Sandbox()
    defer { box.remove() }
    let model = try await box.model(), app = GW2App(model: model), bar = app.makeMainMenu()
    func item(_ menu: String, _ title: String) throws -> NSMenuItem {
      guard let item = bar.main.items.first(where: { $0.submenu?.title == menu })?.submenu?.items.first(where: { $0.title == title }) else {
        throw GW2Failure("no \(title) in the menu \(menu)")
      }
      return item
    }
    let command = NSEvent.ModifierFlags.command
    let items: [(String, String, Selector, String, NSEvent.ModifierFlags)] = [
      ("", "Hide GW2 on Mac", #selector(NSApplication.hide(_:)), "h", command),
      ("", "Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
      ("", "Show All", #selector(NSApplication.unhideAllApplications(_:)), "", command),
      ("", "Quit GW2 on Mac", #selector(NSApplication.terminate(_:)), "q", command),
      ("Edit", "Undo", Selector(("undo:")), "z", command), ("Edit", "Redo", Selector(("redo:")), "Z", command),
      ("Edit", "Cut", #selector(NSText.cut(_:)), "x", command), ("Edit", "Copy", #selector(NSText.copy(_:)), "c", command),
      ("Edit", "Paste", #selector(NSText.paste(_:)), "v", command), ("Edit", "Select All", #selector(NSText.selectAll(_:)), "a", command),
      ("Window", "Close", #selector(NSWindow.performClose(_:)), "w", command),
      ("Window", "Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", command),
      ("Window", "Zoom", #selector(NSWindow.performZoom(_:)), "", command),
    ]
    for (menu, title, action, key, modifiers) in items {
      let got = try item(menu, title)
      try check(got.action == action && got.target == nil && got.keyEquivalent == key && got.keyEquivalentModifierMask == modifiers, "\(menu) \(title)")
    }
    try check(bar.windows.title == "Window" && bar.main.items.contains { $0.submenu === bar.windows }, "the Window menu")

    func enabled(_ menu: String, _ title: String) throws -> Bool { app.validateMenuItem(try item(menu, title)) }
    try check(try enabled("", "Settings…") && enabled("Game", "Buy Gems…") && !enabled("Game", "Bring Game to Front") && !enabled("", "Check for Updates…"),
              "the items of a ready game")
    model.askBuyGems()
    try check(try !enabled("", "Settings…") && !enabled("Game", "Buy Gems…"), "the items behind a question")
  }

  private static func frames() throws {
    let main = NSRect(x: 0, y: 0, width: 1440, height: 870), side = NSRect(x: 1440, y: 100, width: 1920, height: 1050)
    let rows: [(String, NSRect, [NSRect], NSRect)] = [
      ("on the main screen", NSRect(x: 100, y: 80, width: 1100, height: 700), [main], NSRect(x: 100, y: 80, width: 1100, height: 700)),
      ("across two screens", NSRect(x: 900, y: 120, width: 1100, height: 700), [main, side], NSRect(x: 900, y: 120, width: 1100, height: 700)),
      ("on a screen that is gone", NSRect(x: 1800, y: 300, width: 1100, height: 700), [main], NSRect(x: 170, y: 85, width: 1100, height: 700)),
      ("with its title bar above the screen", NSRect(x: 100, y: 400, width: 1100, height: 700), [main], NSRect(x: 100, y: 170, width: 1100, height: 700)),
      ("with a corner left on the screen", NSRect(x: 1400, y: 840, width: 1100, height: 700), [main], NSRect(x: 170, y: 85, width: 1100, height: 700)),
      ("larger than the screen that is left", NSRect(x: 5000, y: 0, width: 2000, height: 1200), [main], main),
      ("without a screen", NSRect(x: 5000, y: 0, width: 1100, height: 700), [], NSRect(x: 5000, y: 0, width: 1100, height: 700)),
    ]
    for (what, frame, screens, want) in rows { try equal(GW2App.onScreen(frame, screens: screens, main: screens.first), want, "a window \(what)") }
  }

  private static func motion() throws {
    for bits in 0..<16 {
      let visible = bits & 1 > 0, focused = bits & 2 > 0, enabled = bits & 4 > 0, reduced = bits & 8 > 0
      let moves = visible && enabled && !reduced
      try equal(GW2Motion.active(visible: visible, enabled: enabled, reduceMotion: reduced), moves, "motion \(bits)")
      try equal(GW2Motion.decorativeActive(visible: visible, focused: focused, enabled: enabled, reduceMotion: reduced), moves && focused, "decoration \(bits)")
      // (here: in front, a window that moves, covered, Reduce Motion)
      try equal(GW2Spinner.turns(active: visible, moving: focused, blocked: enabled, reducedMotion: reduced), visible && focused && !enabled && !reduced, "a spinner \(bits)")
    }
    let tabs = GW2SettingsTab.allCases.map(\.rawValue)
    try equal(tabs.map { GW2Drawer.tabStripOffset(selection: $0, in: tabs, width: 512) }, [0, -512, -1024, -1536, -2048], "the tabs side by side")
    try equal(GW2Drawer.tabStripOffset(selection: "gone", in: tabs, width: 512), 0, "a tab that is gone")
    try equal(GW2Drawer.tabStripOffset(selection: "help", in: tabs, width: 0), 0, "before the layout")
    try equal([-1, 0, 65, 5076, 360_000].map(GW2Motion.elapsed), ["00:00:00", "00:00:00", "00:01:05", "01:24:36", "100:00:00"], "the clock")
    try check(GW2ScrollThumb(viewport: 100, content: 100, offset: 0) == nil && GW2ScrollThumb(viewport: 0, content: 9, offset: 0) == nil, "a thumb with nothing to scroll")
    for (content, offset, height, top) in [(200, 50, 50, 25), (200, -30, 50, 0), (200, 400, 50, 50), (1000, 900, 24, 76)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
      let thumb = GW2ScrollThumb(viewport: 100, content: content, offset: offset)
      try check(thumb?.height == height && thumb?.top == top, "the thumb at \(offset) of \(content): \(String(describing: thumb))")
    }
  }

  private static func escape() throws {
    func front(_ navigation: LauncherNavigationState) -> LauncherFocusTarget? { navigation.dismissForemostLayer(hasModal: false, dismissModal: {}) }
    for (kind, opener) in [(LauncherDrawerKind.social, LauncherFocusTarget.topSocial), (.patchNotes, .stagePatchNotes), (.settings, .topSettings)] {
      let navigation = LauncherNavigationState()
      navigation.openDrawer(kind, from: opener)
      if kind == .settings {
        navigation.settingsMenuID = "fpscap"
        _ = front(navigation)
        try check(navigation.settingsMenuID == nil && navigation.activeDrawer == .settings, "Escape in a menu")
      }
      try check(front(navigation) == opener && navigation.activeDrawer == nil, "Escape in \(kind)")
    }
    let legal = LauncherNavigationState()
    legal.openDrawer(.legal, from: .footerLegal)
    legal.openLicense("inter")
    try check(front(legal) == .licenseRow("inter") && legal.activeDrawer == .legal && legal.selectedLicenseID == nil, "Escape in a license")
    try check(front(legal) == .footerLegal && legal.activeDrawer == nil, "Escape in Legal info")
  }

  private static func art() throws {
    func bitmap(_ name: String) throws -> NSBitmapImageRep {
      guard let data = Kit.art(name)?.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data) else { throw GW2Failure("\(name) doesn't open") }
      return bitmap
    }
    let artwork = LauncherProfile.gw2.artwork
    let background = try bitmap(artwork.backgroundResource), logo = try bitmap(artwork.logoResource)
    try check(background.pixelsWide == 2240 && background.pixelsHigh == 1400, "the background is \(background.pixelsWide)x\(background.pixelsHigh)")
    try check(logo.pixelsWide == Int(artwork.logoBox.width * 4) && logo.pixelsHigh == Int(artwork.logoBox.height * 4) && logo.colorAt(x: 0, y: 0)?.alphaComponent == 0,
              "the logo is \(logo.pixelsWide)x\(logo.pixelsHigh)")
    for name in GW2SettingsTab.allCases.map(\.symbolName) + ["play-fill", "download", "rotate-cw", "arrow-up-right", "sliders-horizontal", "info",
                                                             "brand-discord-filled", "messages-square", "globe", "chevron-right", "loader-circle", "check"] {
      _ = try bitmap(name + ".svg")
    }
    let url = Kit.resources.appendingPathComponent("Fonts/Inter.ttf")
    try check((CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])?.isEmpty == false, "Inter doesn't open")

    // 256 px is the Dock's largest tile (128 pt) on a Retina screen. macOS's own icon grid leaves a
    // clear border of 25 px around an opaque face with round corners.
    let side = 256
    for icon in GW2DockIcon.allCases {
      guard let image = icon.image, let big = image.representations.max(by: { $0.pixelsWide < $1.pixelsWide }),
            let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                           isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
        throw GW2Failure("no Dock icon for \(icon.title)")
      }
      try equal(big.pixelsWide, side, "the size of \(icon.title)")
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
      big.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
      NSGraphicsContext.restoreGraphicsState()
      func alpha(_ x: Int, _ y: Int) -> CGFloat { picture.colorAt(x: x, y: y)?.alphaComponent ?? -1 }
      for (near, far) in [(0, 1), (side - 1, -1)] {
        func at(_ inset: Int) -> Int { near + far * inset }
        let edges = [alpha(at(10), side / 2), alpha(side / 2, at(10)), alpha(at(27), side / 2), alpha(side / 2, at(27)),
                     alpha(at(28), at(28)), alpha(at(50), at(50))]
        try check(edges[0] < 0.1 && edges[1] < 0.1 && edges[2] > 0.95 && edges[3] > 0.95 && edges[4] < 0.5 && edges[5] > 0.95, "the face of \(icon.title): \(edges)")
      }
    }

    let legal = LauncherLegalModel.gw2
    if let missing = legal.notices.first(where: { $0.body.contains("is not available in this build") }) { throw GW2Failure("no text for \(missing.title)") }
    for (id, text) in [("onmac-kit", "MIT License"), ("barlow-condensed", "The Barlow Project Authors"), ("inter", "The Inter Project Authors")] {
      try check(legal.notices.contains { $0.id == id && $0.body.contains(text) }, "the license of \(id)")
    }
  }

  // WCAG: 4.5 for text, 3 for large text and for the accent, which headings and icons have
  private static func contrast() throws {
    func parts(_ color: Color) -> [Double] {
      let c = NSColor(color).usingColorSpace(.sRGB) ?? .black
      return [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent].map { Double($0) }
    }
    func luminance(_ parts: [Double]) -> Double {
      let light = parts.prefix(3).map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
      return 0.2126 * light[0] + 0.7152 * light[1] + 0.0722 * light[2]
    }
    let palette = LauncherPalette.gw2, drawer = parts(palette.drawerTopRGB.color())
    let card = parts(palette.cardFill(increasedContrast: true))
    let onCard = (0..<3).map { card[$0] * card[3] + drawer[$0] * (1 - card[3]) }
    let pairs: [(String, Color, [Double], Double)] = [
      ("text on a card", palette.textPrimary, onCard, 4.5), ("muted text on a card", palette.textMuted, onCard, 4.5),
      ("a refusal on a card", palette.danger, onCard, 4.5), ("the accent on the drawer", palette.accent, drawer, 3),
      ("the main button's title at its lightest", palette.buttonText, parts(palette.buttonTop), 3),
      ("the main button's title", palette.buttonText, parts(palette.buttonMid), 4.5),
    ]
    for (what, color, ground, least) in pairs {
      let pair = [luminance(parts(color)), luminance(ground)].sorted()
      let ratio = (pair[1] + 0.05) / (pair[0] + 0.05)
      try check(ratio >= least, "\(what) has a contrast of \(ratio), not \(least)")
    }
  }

  private static func patchNotes() async throws {
    func release(_ version: String, draft: Bool = false, pre: Bool = false, _ body: String = "") -> String {
      """
      {"tag_name": "v\(version)", "draft": \(draft), "prerelease": \(pre), "published_at": "2027-01-10T10:00:00Z", \
      "html_url": "https://github.com/example/v\(version)", "body": "\(body)"}
      """
    }
    let json = Data(("[" + [release("1.0.2", draft: true), release("1.0.2-dev.1", pre: true),
                            release("1.0.1", #"## Changes\n- The launcher keeps its place after an update."#), release("1.0.0", "The new launcher.")]
      .joined(separator: ",") + "]").utf8)
    let cache = FileManager.default.temporaryDirectory.appendingPathComponent("gw2-model-tests.\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: cache) }
    let online = LauncherReleaseClient(directory: cache) { request in
      guard let url = request.url, let answer = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else { throw URLError(.badURL) }
      return (json, answer)
    }
    let offline = LauncherReleaseClient(directory: cache) { _ in throw URLError(.notConnectedToInternet) }
    guard let now = await online.load(profile: .gw2, offered: nil, installed: "1.0.0"), case .loaded = now else { throw GW2Failure("no patch notes") }
    try equal(now.entries.map(\.tagName), ["v1.0.1", "v1.0.0"], "the releases")
    try equal(now.entries.map(\.badge), [nil, .installed], "their badges without an offer")
    try equal(now.entries[0].blocks.map(\.kind), [.heading("Changes"), .bullet("The launcher keeps its place after an update.")], "the notes")
    try equal(GW2PatchNotesPage.words("Ask on [Discord](https://example.com/a) or [here](https://github.com/a/b/issues), [not] (a link)."),
              "Ask on Discord or here, [not] (a link).", "a link in the notes")
    guard let then = await offline.load(profile: .gw2, offered: "1.0.1", installed: "1.0.0"), case .failed = then else { throw GW2Failure("patch notes offline") }
    try equal(then.entries.map(\.badge), [.available, .installed], "the badges of an offer")
    try equal(GW2PatchNotesPage.message(for: now, missing: []), nil, "a message over current notes")
    let messages: [(LauncherReleasesState, [String], String)] = [
      (then, [], "You're offline. Reconnect to load the patch notes. These are the last ones that did."),
      (.failed(message: "GitHub returned 500."), [], "The patch notes didn't load. Try again later."),
      (.empty, [], "There are no patch notes yet."), (now, ["1.0.3"], "There are no patch notes for 1.0.3 yet."),
    ]
    for (state, missing, want) in messages { try equal(GW2PatchNotesPage.message(for: state, missing: missing), want, "the message") }
  }

  private static func about() throws {
    try equal(GW2About.components("""
      engine mach9-v0.8.1 sha256
      sparkle 2.10.0 c2bf58aa
      mullion b0b401d402806d0b 2026-12-20
      fex none
      unknown 123
      macdrv
      """), "Engine mach9-v0.8.1 · Mullion b0b401d · Sparkle 2.10.0", "the parts")
    for (version, want) in [("1.0.0", "1.0.0"), ("1.0.1-rc.1", "1.0.1-rc.1 (release candidate)"), ("1.0.1-dev.3", "1.0.1-dev.3 (development build)")] {
      let options = GW2About.options(version: version)
      try equal(options[.applicationVersion] as? String, want, "the version")
      guard let credits = options[.credits] as? NSAttributedString else { throw GW2Failure("no credits") }
      try check(credits.string.contains("onmac.io") && !credits.string.localizedCaseInsensitiveContains("github"), "the credits: \(credits.string)")
    }
  }

  // MARK: - Quit

  static var quitCases: [Case] {
    [
      ("Cmd+Q quits at once when nothing runs", quitIdle),
      ("Cmd+Q waits for a change being saved, and shows a refused one", quitSaving),
      ("Cmd+Q asks before it stops a job, within 3 s of a 10 s one", quitWorking),
      ("Cmd+Q never leaves a job that can't stop halfway", quitHolding),
      ("a quit shows the window of a hidden app", quitHidden),
    ]
  }

  // The app's own quit, with what it would have done to the process and to the screen
  @MainActor private final class Quit {
    private(set) var ends = 0
    private(set) var reveals = 0
    private(set) var alerts = [GW2QuitAlert]()
    private var app: GW2App!

    init(_ model: GW2LauncherModel, cancelTime: Duration = .seconds(10)) {
      app = GW2App(model: model, cancelTime: cancelTime, terminate: { [weak self] in self?.ends += 1 },
                   showAlert: { [weak self] in self?.alerts.append($0) }, reveal: { [weak self] in self?.reveals += 1 })
    }

    func press() -> NSApplication.TerminateReply { app.applicationShouldTerminate(NSApp) }
    func closeWindow() -> Bool { app.windowShouldClose(NSWindow()) }
    func answer(cancelAndQuit: Bool) { app.answered(cancelAndQuit: cancelAndQuit) }
  }

  private static func quitIdle() async throws {
    // (a look at the status is no reason to wait)
    let box = try GW2Sandbox(GW2Sandbox.ready, ["status": #"[ ! -e "$d/slow" ] || hold"#])
    defer { box.remove() }
    let model = try await box.model(), quit = Quit(model)
    try box.write("slow", "")
    model.refresh()
    try await within(3, "Cmd+Q with nothing at work") {
      try check(quit.press() == .terminateNow && quit.closeWindow() && quit.alerts.isEmpty && quit.reveals == 0, "the quit is held")
    }
  }

  private static func quitSaving() async throws {
    let box = try GW2Sandbox(GW2Sandbox.ready, ["set": #"sleep 0.3; if [ "$2" = hud ]; then echo "@error No room."; else echo "@done Saved."; fi"#])
    defer { box.remove() }
    let model = try await box.model(), quit = Quit(model)
    try await within(3, "Cmd+Q while a setting is saved") {
      model.settings.set("fpscap", "60")
      try check(quit.press() == .terminateCancel && quit.press() == .terminateCancel && quit.ends == 0, "the quit doesn't wait for the setting")
      try await box.until("the quit") { quit.ends > 0 }
      try check(quit.ends == 1 && box.calls("set") == ["set fpscap 60"] && !model.settings.saving && quit.alerts.isEmpty, "the setting isn't saved")
    }
    try await within(3, "Cmd+Q while a setting is refused") {
      let reveals = quit.reveals
      model.settings.set("hud", "on")
      try check(quit.press() == .terminateCancel, "the quit doesn't wait for the setting")
      try await box.until("the refusal") { quit.reveals > reveals }
      try check(quit.ends == 1 && model.snapshot.notice?.message == "No room.", "the refusal is lost")
      try check(quit.press() == .terminateNow, "the next Cmd+Q is held")
    }
  }

  private static func quitWorking() async throws {
    let box = try GW2Sandbox(GW2Sandbox.ready, ["repair": "echo '@phase 1'; sleep 10; echo '@done Repaired.'"])
    defer { box.remove() }
    let model = try await box.model(), quit = Quit(model)
    model.change("repair")
    try await box.until("the repair") { model.stepIndex == 0 }
    try await within(3, "Cmd+Q in a 10 s job") {
      try check(quit.press() == .terminateCancel && quit.reveals == 1 && quit.alerts.count == 1, "no question")
      try equal(quit.alerts[0].canCancel, true, "a repair can be cancelled")
      try check(quit.press() == .terminateCancel && !quit.closeWindow() && quit.alerts.count == 1, "a second question over the first")
      quit.answer(cancelAndQuit: false)
      try check(model.busy && quit.ends == 0, "Keep Waiting stops the job")
      try check(quit.press() == .terminateCancel && quit.alerts.count == 2, "no question after Keep Waiting")
      let start = ContinuousClock.now
      quit.answer(cancelAndQuit: true)
      try check(quit.press() == .terminateCancel && quit.ends == 0, "the quit goes ahead of the job")
      try await box.until("the quit") { quit.ends > 0 }
      try check(quit.ends == 1 && !model.busy, "the job goes on after the quit")
      print("   Cancel & Quit ended a 10 s job after \(ContinuousClock.now - start)")
    }
  }

  private static func quitHolding() async throws {
    // an uninstall has to end by itself
    let box = try GW2Sandbox(GW2Sandbox.ready, ["uninstall": "echo '@phase 1'; hold; echo '@done Removed.'"])
    defer { box.remove() }
    let model = try await box.model(), quit = Quit(model)
    model.start(.uninstall)
    try await box.until("the uninstall") { model.stepIndex == 0 }
    try await within(3, "Cmd+Q in an uninstall") {
      try check(quit.press() == .terminateCancel && quit.reveals == 1 && quit.alerts.map(\.canCancel) == [false], "the question in an uninstall")
      quit.answer(cancelAndQuit: false)
      box.go()
      try await box.until("its end") { !model.busy }
      try check(quit.ends == 0 && quit.press() == .terminateNow, "the quit after it")
    }

    // a job that doesn't stop keeps the window, and the question comes back
    let deaf = try GW2Sandbox(GW2Sandbox.ready, ["repair": "trap '' TERM; echo '@phase 1'; hold; echo '@done Repaired.'"])
    defer { deaf.remove() }
    let other = try await deaf.model(), second = Quit(other, cancelTime: .milliseconds(300))
    other.change("repair")
    try await deaf.until("the repair") { other.stepIndex == 0 }
    try await within(3, "Cmd+Q in a job that doesn't stop") {
      _ = second.press()
      second.answer(cancelAndQuit: true)
      try await deaf.until("the second question") { second.alerts.count == 2 }
      try check(second.ends == 0 && other.busy, "the quit leaves the job halfway")
    }
  }

  // The other quits stand in for the window. This one has the app's own.
  private static func quitHidden() async throws {
    let box = try GW2Sandbox(GW2Sandbox.ready, ["repair": "echo '@phase 1'; hold; echo '@done Repaired.'"])
    defer { box.remove() }
    let model = try await box.model()
    var asked = 0
    let app = GW2App(model: model, terminate: {}, showAlert: { _ in asked += 1 }), window = app.makeWindow()
    defer { window.close() }
    app.window = window
    _ = try await GW2Camera(window)
    model.change("repair")
    try await box.until("the repair") { model.stepIndex == 0 }
    NSApp.hide(nil)
    try await box.until("the app to hide") { NSApp.isHidden && !window.isVisible }
    try check(app.applicationShouldTerminate(NSApp) == .terminateCancel && asked == 1, "no question")
    try await box.until("the window", seconds: 3) { !NSApp.isHidden && window.isVisible }
  }
}
