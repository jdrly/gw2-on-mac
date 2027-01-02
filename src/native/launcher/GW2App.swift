import AppKit
import SwiftUI

@main
@MainActor
final class GW2App: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
  static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
  static let windowName: NSWindow.FrameAutosaveName = "GW2LauncherWindow"

  let model: GW2LauncherModel
  // How long Cancel & Quit waits for a script to put things back, and a quit for a setting to be saved
  private let cancelTime: Duration
  private let savingTime: Duration = .seconds(2)
  private let terminate: @MainActor () -> Void
  private let showAlert: (@MainActor (GW2QuitAlert) -> Void)?
  private let reveal: (@MainActor () -> Void)?
  var window: NSWindow?
  private var startup: Task<Void, Never>?
  private var presented = false
  private(set) var quitting = false
  private(set) var alertOpen = false
  private var savingWaited = false

  // The tests quit without ending their process, and see the alert instead of answering it.
  init(model: GW2LauncherModel, cancelTime: Duration = .seconds(10), terminate: @escaping @MainActor () -> Void = { NSApp.terminate(nil) },
       showAlert: (@MainActor (GW2QuitAlert) -> Void)? = nil, reveal: (@MainActor () -> Void)? = nil) {
    self.model = model
    self.cancelTime = cancelTime
    self.terminate = terminate
    self.showAlert = showAlert
    self.reveal = reveal
    super.init()
    model.onQuit = terminate
  }

  static func main() {
    let arguments = Array(CommandLine.arguments.dropFirst())
    if arguments == ["--version"] { return print(version) }
    #if GW2_MODEL_TESTS
    if GW2ModelTests.main(arguments) { return }
    #endif
    if arguments.contains(where: { $0.hasPrefix("--") }) { exit(2) }
    let model = GW2LauncherModel(
      resources: Kit.resources, version: version, channel: Bundle.main.object(forInfoDictionaryKey: "GW2Channel") as? String,
      place: AppPlace.verdict(for: Bundle.main.bundlePath), preferences: UserDefaults.standard)
    let delegate = GW2App(model: model)
    let app = NSApplication.shared
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { app.run() }
  }

  // MARK: Menus

  func makeMainMenu() -> (main: NSMenu, windows: NSMenu) {
    let bar = NSMenu()
    func menu(_ title: String) -> NSMenu {
      let menu = NSMenu(title: title)
      bar.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
      return menu
    }
    let app = menu("")
    app.addItem(withTitle: "About \(GW2.appName)", action: #selector(about), keyEquivalent: "").target = self
    app.addItem(withTitle: "Check for Updates…", action: #selector(check), keyEquivalent: "").target = self
    app.addItem(.separator())
    app.addItem(withTitle: "Settings…", action: #selector(settings), keyEquivalent: ",").target = self
    app.addItem(withTitle: "Collect Logs…", action: #selector(logs), keyEquivalent: "").target = self
    app.addItem(.separator())
    app.addItem(withTitle: "Hide \(GW2.appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
      .keyEquivalentModifierMask = [.command, .option]
    app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
    app.addItem(.separator())
    app.addItem(withTitle: "Quit \(GW2.appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

    let edit = menu("Edit")
    edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
    edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
    edit.addItem(.separator())
    edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

    let game = menu("Game")
    game.addItem(withTitle: "Buy Gems…", action: #selector(buyGems), keyEquivalent: "").target = self
    game.addItem(withTitle: "Bring Game to Front", action: #selector(showGame), keyEquivalent: "").target = self

    let windows = menu("Window")
    windows.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    windows.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    windows.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
    windows.addItem(.separator())
    windows.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")

    menu("Help").addItem(withTitle: "Get Help on Discord", action: #selector(help), keyEquivalent: "").target = self
    return (bar, windows)
  }

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    switch item.action {
    case #selector(check): model.updater.available && !quitting && !alertOpen
    case #selector(settings): model.modal == nil && !quitting && !alertOpen
    case #selector(logs): model.canCollectLogs && !quitting && !alertOpen
    case #selector(buyGems): model.canBuyGems && model.modal == nil && !quitting && !alertOpen
    case #selector(showGame): model.gameRunning || model.panel == .playing
    default: true
    }
  }

  @objc private func about() {
    NSApp.activate()
    NSApp.orderFrontStandardAboutPanel(options: GW2About.options(version: model.version))
  }

  @objc private func check() {
    bringToFront()
    model.checkForUpdates()
  }

  @objc private func settings() {
    bringToFront()
    model.openSettings()
  }

  @objc private func logs() {
    bringToFront()
    model.collectLogs()
  }

  @objc private func buyGems() {
    bringToFront()
    model.askBuyGems()
  }

  @objc private func showGame() { model.showGame() }
  @objc private func help() { NSWorkspace.shared.open(GW2.discord) }

  // MARK: The window

  func makeWindow() -> NSWindow {
    let minimum = NSSize(width: LauncherShellMetrics.minimumWidth, height: LauncherShellMetrics.minimumHeight)
    let visible = NSScreen.main?.visibleFrame.size
    let size = NSSize(width: max(minimum.width, min(LauncherShellMetrics.referenceWidth, visible?.width ?? .infinity)),
                      height: max(minimum.height, min(LauncherShellMetrics.referenceHeight, visible?.height ?? .infinity)))
    let window = NSWindow(contentRect: .init(origin: .zero, size: size),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.tabbingMode = .disallowed
    window.collectionBehavior = .fullScreenNone
    window.delegate = self
    window.title = GW2.appName
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.titlebarSeparatorStyle = .none
    window.appearance = NSAppearance(named: .darkAqua)
    window.backgroundColor = NSColor(LauncherPalette.gw2.base)
    // An empty unified toolbar makes the title bar tall enough to put the traffic lights 19 pt in.
    let toolbar = NSToolbar(identifier: "GW2MainToolbar")
    toolbar.allowsUserCustomization = false
    toolbar.allowsDisplayModeCustomization = false
    window.toolbar = toolbar
    window.toolbarStyle = .unified

    // AppKit owns the window's size. A hosting view as the content view itself, with its own sizing
    // and safe area, can send macOS 26 into an endless layout loop (#310, #429).
    let container = NSView(frame: NSRect(origin: .zero, size: size))
    let hosting = NSHostingView(rootView: GW2Window(model: model, navigation: model.navigation))
    hosting.sizingOptions = []
    hosting.safeAreaRegions = []
    hosting.frame = container.bounds
    hosting.autoresizingMask = [.width, .height]
    container.addSubview(hosting)
    window.contentView = container
    window.contentMinSize = minimum
    window.setContentSize(size)
    window.center()
    return window
  }

  // A frame saved on a display that is gone, or one whose title bar is out of reach, comes back onto a screen.
  static func onScreen(_ frame: NSRect, screens: [NSRect], main: NSRect?) -> NSRect {
    func visible(_ part: NSRect, in screen: NSRect, width: CGFloat, height: CGFloat) -> Bool {
      let overlap = part.intersection(screen)
      return !overlap.isNull && overlap.width >= min(part.width, width) && overlap.height >= min(part.height, height)
    }
    let titleBar = NSRect(x: frame.minX, y: frame.maxY - min(frame.height, 52), width: frame.width, height: min(frame.height, 52))
    let most = screens.max {
      let first = frame.intersection($0), second = frame.intersection($1)
      return first.width * first.height < second.width * second.height
    }
    let seen = most.map { visible(frame, in: $0, width: 100, height: 100) } ?? false
    if seen, screens.contains(where: { visible(titleBar, in: $0, width: 100, height: 20) }) { return frame }
    guard let screen = seen ? most : main ?? screens.first else { return frame }
    let size = NSSize(width: min(frame.width, screen.width), height: min(frame.height, screen.height))
    let origin = seen
      ? NSPoint(x: min(max(frame.minX, screen.minX), screen.maxX - size.width),
                y: min(max(frame.minY, screen.minY), screen.maxY - size.height))
      : NSPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2)
    return NSRect(origin: origin, size: size).integral
  }

  private func restoreFrame(of window: NSWindow) {
    _ = window.setFrameUsingName(Self.windowName)
    _ = window.setFrameAutosaveName(Self.windowName)
    keepOnScreen()
  }

  private func keepOnScreen() {
    guard let window else { return }
    let frame = Self.onScreen(window.frame, screens: NSScreen.screens.map(\.visibleFrame), main: NSScreen.main?.visibleFrame)
    if frame != window.frame { window.setFrame(frame, display: presented) }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    Kit.registerFonts()
    NSApp.appearance = NSAppearance(named: .darkAqua)
    model.dockIcon.apply()
    let menus = makeMainMenu()
    NSApp.mainMenu = menus.main
    NSApp.windowsMenu = menus.windows

    let window = makeWindow()
    self.window = window
    restoreFrame(of: window)
    for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
      NotificationCenter.default.addObserver(self, selector: #selector(keyWindowChanged), name: name, object: nil)
    }
    model.start()
    startup = Task {
      await model.firstLook()
      if !Task.isCancelled, !presented { present() }
    }
  }

  private func present() {
    guard let window else { return }
    presented = true
    startup?.cancel()
    window.layoutIfNeeded()
    window.makeKeyAndOrderFront(nil)
    NSApp.activate()
    model.windowVisible = window.isVisible
    updateFocus()
  }

  private func bringToFront() {
    if let reveal { return reveal() }
    if NSApp.isHidden { NSApp.unhide(nil) }
    guard presented, let window else { return present() }
    if window.isMiniaturized { window.deminiaturize(nil) }
    window.makeKeyAndOrderFront(nil)
    NSApp.activate()
  }

  private func updateFocus() {
    let focused = NSApp.isActive && window?.isMiniaturized == false
      && (window?.isKeyWindow == true || NSApp.keyWindow?.sheetParent === window)
    if model.windowFocused != focused { model.windowFocused = focused }
  }

  @objc private func keyWindowChanged() { updateFocus() }
  func applicationDidResignActive(_ notification: Notification) { updateFocus() }
  func windowDidMiniaturize(_ notification: Notification) { updateFocus() }
  func windowDidDeminiaturize(_ notification: Notification) { updateFocus() }
  func applicationDidChangeScreenParameters(_ notification: Notification) { keepOnScreen() }

  func windowDidChangeOcclusionState(_ notification: Notification) {
    model.windowVisible = window?.occlusionState.contains(.visible) == true
  }

  func applicationDidBecomeActive(_ notification: Notification) {
    updateFocus()
    if !quitting { model.becameActive() }
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    bringToFront()
    return true
  }

  // MARK: Quit

  // Closing the window quits, and asks as Quit does
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    guard model.quitAlert != nil || quitting || alertOpen else { return true }
    askToQuit()
    return false
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

  // AppKit's own way to answer later would stop the main actor, and the wait with it: the quit is
  // called off, and asked for again once nothing is in its way.
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if model.quitAlert != nil || quitting || alertOpen {
      askToQuit()
      return .terminateCancel
    }
    if model.settings.saving, !savingWaited {
      quitWhenSaved()
      return .terminateCancel
    }
    startup?.cancel()
    return .terminateNow
  }

  // A quit from the Dock or a logout can find another app in front, which macOS may leave there
  private func callAttention() {
    bringToFront()
    NSApp.requestUserAttention(.criticalRequest)
  }

  private func askToQuit() {
    callAttention()
    guard !quitting, !alertOpen, let info = model.quitAlert else { return }
    alertOpen = true
    if let showAlert { return showAlert(info) }
    guard let window else { return }
    let alert = NSAlert()
    alert.messageText = info.messageText
    alert.informativeText = info.informativeText
    alert.addButton(withTitle: "Keep Waiting")
    if info.canCancel { alert.addButton(withTitle: "Cancel & Quit") }
    alert.beginSheetModal(for: window) { [weak self] answer in
      MainActor.assumeIsolated { self?.answered(cancelAndQuit: answer == .alertSecondButtonReturn) }
    }
  }

  func answered(cancelAndQuit: Bool) {
    alertOpen = false
    guard cancelAndQuit else { return }
    quitting = true
    model.cancelEverything()
    Task {
      let ended = await wait(cancelTime) { self.model.job == nil }
      quitting = false
      // What doesn't stop in time keeps the window, and says so again
      if ended { terminate() } else { askToQuit() }
    }
  }

  private func quitWhenSaved() {
    quitting = true
    Task {
      _ = await wait(savingTime) { !self.model.settings.saving }
      quitting = false
      // A change that was refused is shown, not lost
      guard model.settings.failure == nil else { return callAttention() }
      // (gw2om.sh ends the change it has begun without the app)
      savingWaited = true
      terminate()
      savingWaited = false
    }
  }

  private func wait(_ time: Duration, until done: @MainActor () -> Bool) async -> Bool {
    let end = ContinuousClock.now + time
    while !done() {
      guard ContinuousClock.now < end else { return false }
      try? await Task.sleep(for: .milliseconds(50))
    }
    return true
  }
}

@MainActor
enum GW2About {
  static func options(version: String) -> [NSApplication.AboutPanelOptionKey: Any] {
    let centered = NSMutableParagraphStyle()
    centered.alignment = .center
    let body: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.labelColor, .paragraphStyle: centered,
    ]
    let credits = NSMutableAttributedString(string:
      "Play Guild Wars 2 on Apple silicon\nDeveloped by \(LauncherProfile.gw2.footerAttribution)\n\n"
        + "An unofficial fan project. \(GW2.disclaimer)\nGet help from Pharaphobia on Discord, not ArenaNet support.\n", attributes: body)
    for link in [GW2.discord, GW2.website, GW2.onmac] {
      credits.append(NSAttributedString(string: "\n", attributes: body))
      credits.append(NSAttributedString(string: link.absoluteString.replacingOccurrences(of: "https://", with: ""),
                                        attributes: body.merging([.link: link]) { $1 }))
    }
    let small: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: NSFont.labelFontSize - 1), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: centered,
    ]
    let versions = (try? String(contentsOf: Kit.resources.appendingPathComponent("VERSIONS"), encoding: .utf8)) ?? ""
    credits.append(NSAttributedString(string: "\n\n" + components(versions), attributes: small))
    let kind = version.contains("-rc.") ? " (release candidate)" : version.contains("-") ? " (development build)" : ""
    return [.applicationName: GW2.appName, .applicationVersion: version + kind, .version: "", .credits: credits]
  }

  // "Engine mach9-v0.8.1 · Mullion b0b401d · …" from Resources/VERSIONS, whose lines are "<name> <commit or version> …"
  static func components(_ versions: String) -> String {
    let names = ["engine": "Engine", "mullion": "Mullion", "ntdll": "ntdll", "macdrv": "winemac", "fex": "FEX", "sparkle": "Sparkle"]
    var parts = [String: String]()
    for line in versions.split(separator: "\n") {
      let words = line.split(separator: " ")
      guard words.count >= 2, let name = names[String(words[0])], words[1] != "none" else { continue }
      let whole = ["engine", "sparkle"].contains(words[0])
      parts[String(words[0])] = "\(name) \(whole ? words[1] : words[1].prefix(7))"
    }
    return ["engine", "mullion", "ntdll", "macdrv", "fex", "sparkle"].compactMap { parts[$0] }.joined(separator: " · ")
  }
}
