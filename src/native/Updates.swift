// App updates with Sparkle 2 (Contents/Frameworks/Sparkle.framework), wired as in SWTOR on Mac:
// the launcher stage in SwiftUI and the same signing setup (SUFeedURL and
// SUPublicEDKey in Info.plist; the feed is built by scripts/release.sh).
//
// Release builds carry the feed, the latest GitHub release's appcast.xml, and the EdDSA public key,
// which build.sh puts into Info.plist from GW2_ON_MAC_FEED_URL and GW2_ON_MAC_ED_PUBLIC_KEY. A build
// without them has an empty SUFeedURL and no SUPublicEDKey, and start() leaves Sparkle unstarted:
// Check for Updates… is disabled and Settings has no update rows (README.md, Releasing).
//
// Sparkle keeps its settings in the app's defaults (cz.jandrly.gw2onmac). Installing an update
// always takes a click. Only an operation in progress (an install, an addon's download) holds an update.
//
// For testing, `defaults write cz.jandrly.gw2onmac GW2UpdateFeedURL <url>` replaces the feed
// (Sparkle accepts http only on 127.0.0.1/localhost), which also starts Sparkle without a feed in
// Info.plist.
//
// Development builds and release candidates (compiled with GW2_DEV, GW2Channel dev in Info.plist,
// version X.Y.Z-dev.N or X.Y.Z-rc.N; build.sh) never check automatically, whatever the setting says.

import AppKit
import Sparkle
import SwiftUI

@MainActor
final class Updates: NSObject, SPUUpdaterDelegate {
  // 0.1.x's id, which 0.2 takes so that a 0.1.x install updates to it (ADR 0018; build.sh's APP_ID)
  static let appBundleID = "cz.jandrly.gw2onmac"
  static let pendingBuildKey = "GW2PendingUpdateBuild"
  static let feedOverrideKey = "GW2UpdateFeedURL"
  // build.sh compiles development builds with GW2_DEV; release binaries contain none
  // of the dev-only UI.
  #if GW2_DEV
  static let isDevBuild = true
  #else
  static let isDevBuild = false
  #endif

  // The version Sparkle's last check found, for the launcher's release notes (LauncherReleasesModel.gw2)
  @MainActor @Observable
  final class Offer {
    fileprivate(set) var version: String?
    fileprivate(set) var presentation: UpdateModel?
  }
  let offer = Offer()

  private(set) var updater: SPUUpdater?
  private var userDriver: UserDriver?
  private var heldInstall: (() -> Void)?
  // true while an operation of the installer's or of Settings' runs: an update waits for it. (The
  // window's questions are drawn inside it and hold nothing)
  var isBusy: () -> Bool = { false }

  // Starts Sparkle; without it (not the app bundle, Sparkle failed), no updates.
  func start() {
    let app = Bundle.main
    guard app.bundleIdentifier == Updates.appBundleID else {
      NSLog("\(appName): not running as %@; no update checks", Updates.appBundleID)
      return
    }
    // a build without a feed (Info.plist's SUFeedURL is empty) and no test feed: updates stay off
    let feed = (app.object(forInfoDictionaryKey: "SUFeedURL") as? String) ?? ""
    let override = UserDefaults.standard.string(forKey: Updates.feedOverrideKey) ?? ""
    guard !feed.isEmpty || !override.isEmpty else {
      NSLog("\(appName): this build has no update feed. Updates are off.")
      return
    }
    let driver = UserDriver(host: app, offer: offer)
    let updater = SPUUpdater(hostBundle: app, applicationBundle: app, userDriver: driver, delegate: self)
    do {
      try updater.start()
    } catch {
      NSLog("\(appName): Sparkle did not start: %@", error.localizedDescription)
      return
    }
    userDriver = driver
    self.updater = updater
    driver.window.checkInstalledBuild(app.object(forInfoDictionaryKey: "CFBundleVersion") as? String)
    // Sparkle keeps the setting in the defaults, which a release build may have turned on
    if Updates.isDevBuild { updater.automaticallyChecksForUpdates = false }
    NSLog("\(appName): update checks %@, feed %@",
          updater.automaticallyChecksForUpdates ? "automatic" : "manual", updater.feedURL?.absoluteString ?? "-")
  }

  var available: Bool { updater != nil }

  func checkForUpdates() { updater?.checkForUpdates() }

  var automaticChecks: Bool {
    get { updater?.automaticallyChecksForUpdates ?? true }
    set { if !Updates.isDevBuild { updater?.automaticallyChecksForUpdates = newValue } }
  }

  // An operation has finished: a held update goes ahead once none runs.
  func installerIdle() {
    guard !isBusy(), let install = heldInstall else { return }
    heldInstall = nil
    NSLog("\(appName): the task has finished; installing the update")
    install()
  }

  // MARK: SPUUpdaterDelegate

  func feedURLString(for updater: SPUUpdater) -> String? {
    let feed = UserDefaults.standard.string(forKey: Updates.feedOverrideKey)
    return (feed?.isEmpty ?? true) ? nil : feed
  }

  // Self-updates usually terminate this process before Sparkle acknowledges
  // installation. The replacement app checks its own build on first launch.
  func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
    UserDefaults.standard.set(item.versionString, forKey: Updates.pendingBuildKey)
  }

  func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
               untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
    guard isBusy() else { return false }
    NSLog("\(appName): holding the update to %@ until the current task has finished", item.displayVersionString)
    heldInstall = installHandler
    userDriver?.window.showHeld()
    return true
  }

  func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
    offer.version = item.displayVersionString
  }

  func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
    offer.version = nil
  }

  func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
    UserDefaults.standard.removeObject(forKey: Updates.pendingBuildKey)
    NSLog("\(appName): update aborted: %@", error.localizedDescription)
  }
}

// MARK: - User driver

// Sparkle's user driver presents updates on the launcher stage. Choosing Later
// for a prepared install cancels it without skipping that version.
@MainActor
final class UserDriver: NSObject, SPUUserDriver {
  let window: UpdateWindow
  private let host: Bundle

  init(host: Bundle, offer: Updates.Offer) {
    self.host = host
    let version = host.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    window = UpdateWindow(currentVersion: version, offer: offer)
    super.init()
  }

  private static func choice(_ value: Int) -> SPUUserUpdateChoice {
    value == 0 ? .install : value == 2 ? .skip : .dismiss
  }

  // Skip cancels a prepared install, but also marks the version as skipped: put the skipped
  // versions back once Sparkle has handled the reply.
  private func cancelPreparedInstall(_ reply: @escaping (SPUUserUpdateChoice) -> Void) {
    let defaults = UserDefaults.standard
    let keys = ["SUSkippedVersion", "SUSkippedMajorVersion", "SUSkippedMajorSubreleaseVersion"]
    let before = keys.map { defaults.object(forKey: $0) }
    reply(.skip)
    DispatchQueue.main.async {
      for (key, value) in zip(keys, before) {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
      }
    }
  }

  func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
    // Info.plist settles automatic checks (on), so Sparkle doesn't ask; answer like that if it does.
    reply(SUUpdatePermissionResponse(automaticUpdateChecks: true, sendSystemProfile: false))
  }

  func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
    window.showChecking(cancel: cancellation)
  }

  func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState,
                       reply: @escaping (SPUUserUpdateChoice) -> Void) {
    let ready = state.stage == .installing
    window.showFound(version: appcastItem.displayVersionString, notes: appcastItem.itemDescription ?? "",
                     notesFormat: appcastItem.itemDescriptionFormat ?? "html", readyToInstall: ready) { [weak self] choice in
      if ready && choice == 1 {
        self?.cancelPreparedInstall(reply)
      } else {
        reply(UserDriver.choice(choice))
      }
    }
  }

  func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {
    let text = String(decoding: downloadData.data, as: UTF8.self)
    let type = downloadData.mimeType ?? ""
    let format = type.contains("html") ? "html"
      : type.contains("markdown") || downloadData.url.pathExtension == "md" ? "markdown" : "plain"
    window.showNotes(text, format: format)
  }

  func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {
    window.showNotes("Couldn't load the release notes.", format: "plain")
  }

  func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
    let version = host.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    window.showUpToDate("\(appName) \(version) is the latest version.", acknowledge: acknowledgement)
  }

  func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
    window.showError(error.localizedDescription, acknowledge: acknowledgement)
  }

  func showDownloadInitiated(cancellation: @escaping () -> Void) {
    window.showDownloading(cancel: cancellation)
  }

  func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
    window.setExpectedLength(expectedContentLength)
  }

  func showDownloadDidReceiveData(ofLength length: UInt64) {
    window.addReceived(length)
  }

  func showDownloadDidStartExtractingUpdate() {
    window.showExtracting(0)
  }

  func showExtractionReceivedProgress(_ progress: Double) {
    window.showExtracting(progress)
  }

  func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
    window.showReadyToInstall { [weak self] choice in
      if choice == 1 { self?.cancelPreparedInstall(reply) } else { reply(UserDriver.choice(choice)) }
    }
  }

  func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool,
                            retryTerminatingApplication: @escaping () -> Void) {
    window.showInstalling()
  }

  func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
    window.close()
    acknowledgement()
  }

  func showUpdateInFocus() {
    window.bringToFront()
  }

  func dismissUpdateInstallation() {
    window.close()
  }
}

// MARK: - Update presentation

@MainActor @Observable
final class UpdateModel {
  enum Phase: Equatable {
    case complete
    case checking
    case found
    case downloading(received: UInt64, expected: UInt64)
    case extracting(Double)
    case ready
    case installing
    case held
    case upToDate(String)
    case failed(String)
  }

  struct Update: Equatable {
    var version: String
    var notes: String
    var notesFormat: String  // "markdown", "html" or "plain"
    var readyToInstall: Bool
  }

  let currentVersion: String
  var phase: Phase = .checking
  var update: Update?

  // The pending Sparkle reply or acknowledgement for the buttons on screen.
  var onInstall: (() -> Void)?
  var onLater: (() -> Void)?
  var onSkip: (() -> Void)?
  var onCancel: (() -> Void)?
  var onAcknowledge: (() -> Void)?

  init(currentVersion: String) { self.currentVersion = currentVersion }

  func clearActions() {
    onInstall = nil; onLater = nil; onSkip = nil; onCancel = nil; onAcknowledge = nil
  }
}

@MainActor
final class UpdateWindow {
  private let model: UpdateModel
  private let offer: Updates.Offer

  init(currentVersion: String, offer: Updates.Offer) {
    self.offer = offer
    model = UpdateModel(currentVersion: currentVersion)
  }

  // Sparkle's choices as plain values: install 0, later 1, skip 2.
  func showChecking(cancel: @escaping () -> Void) {
    model.clearActions()
    model.update = nil
    model.onCancel = { [weak self] in self?.close(); cancel() }
    show(.checking)
  }

  func showFound(version: String, notes: String, notesFormat: String, readyToInstall: Bool,
                 reply: @escaping (Int) -> Void) {
    model.clearActions()
    model.update = .init(version: version, notes: notes, notesFormat: notesFormat, readyToInstall: readyToInstall)
    var replied = false
    let once: (Int) -> Void = { [weak self] choice in
      guard !replied else { return }
      replied = true
      if choice != 0 { self?.close() }
      reply(choice)
    }
    model.onInstall = { once(0) }
    model.onLater = { once(1) }
    model.onSkip = { once(2) }
    show(.found)
  }

  func showNotes(_ notes: String, format: String) {
    model.update?.notes = notes
    model.update?.notesFormat = format
  }

  func showDownloading(cancel: @escaping () -> Void) {
    model.clearActions()
    model.onCancel = { [weak self] in self?.close(); cancel() }
    show(.downloading(received: 0, expected: 0))
  }

  func setExpectedLength(_ expected: UInt64) {
    if case .downloading(let received, _) = model.phase { model.phase = .downloading(received: received, expected: expected) }
  }

  func addReceived(_ length: UInt64) {
    if case .downloading(let received, let expected) = model.phase {
      model.phase = .downloading(received: received + length, expected: expected)
    }
  }

  func showExtracting(_ progress: Double) {
    model.clearActions()
    show(.extracting(progress))
  }

  func showReadyToInstall(reply: @escaping (Int) -> Void) {
    model.clearActions()
    var replied = false
    model.onInstall = { if !replied { replied = true; reply(0) } }
    model.onLater = { [weak self] in if !replied { replied = true; self?.close(); reply(1) } }
    show(.ready)
  }

  // Install was chosen while an operation runs (Updates holds it until it ends).
  func showHeld() {
    model.clearActions()
    model.onAcknowledge = { [weak self] in self?.close() }
    show(.held)
  }

  func showInstalling() {
    model.clearActions()
    show(.installing)
  }

  func showUpToDate(_ message: String, acknowledge: @escaping () -> Void) {
    model.clearActions()
    model.onAcknowledge = { [weak self] in acknowledge(); self?.close() }
    show(.upToDate(message))
  }

  func showError(_ message: String, acknowledge: @escaping () -> Void) {
    model.clearActions()
    model.onAcknowledge = { [weak self] in acknowledge(); self?.close() }
    show(.failed(message))
  }

  func checkInstalledBuild(_ build: String?, defaults: UserDefaults = .standard) {
    guard let expected = defaults.string(forKey: Updates.pendingBuildKey) else { return }
    defaults.removeObject(forKey: Updates.pendingBuildKey)
    guard build == expected, offer.presentation == nil else { return }
    model.clearActions()
    model.onAcknowledge = { [weak self] in self?.close() }
    show(.complete)
  }

  func bringToFront() {
    guard offer.presentation != nil else { return }
    NSApp.activate()
    NSApp.windows.first { $0.title == appName }?.makeKeyAndOrderFront(nil)
  }

  func close() {
    model.clearActions()
    offer.presentation = nil
  }

  private func show(_ phase: UpdateModel.Phase) {
    model.phase = phase
    offer.presentation = model
  }
}

// The notes as release.sh embeds them (Markdown from release-notes/<version>.md): headings,
// bullet lists and paragraphs with inline formatting and links. HTML and plain text too.
private struct ReleaseNotes: View {
  let text: String
  let format: String

  var body: some View {
    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      Text("No release notes for this version.").foregroundStyle(.secondary)
    } else if format == "html" {
      Text(html)
    } else if format == "markdown" {
      VStack(alignment: .leading, spacing: 8) {
        ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
          switch block {
          case .heading(let level, let text):
            Text(inline(text))
              .font(level <= 2 ? .headline : .subheadline.weight(.semibold))
              .padding(.top, 4)
          case .bullet(let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
              Text("•").foregroundStyle(.secondary)
              Text(inline(text))
            }
          case .paragraph(let text):
            Text(inline(text))
          }
        }
      }
      .textSelection(.enabled)
    } else {
      Text(text).textSelection(.enabled)
    }
  }

  private enum Block { case heading(Int, String), bullet(String), paragraph(String) }

  private var blocks: [Block] {
    var blocks: [Block] = []
    var paragraph: [String] = []
    func flush() {
      if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: " "))) }
      paragraph = []
    }
    for raw in text.components(separatedBy: .newlines) {
      let line = raw.trimmingCharacters(in: .whitespaces)
      if line.isEmpty {
        flush()
      } else if line.hasPrefix("#") {
        flush()
        let level = line.prefix { $0 == "#" }.count
        blocks.append(.heading(level, line.dropFirst(level).trimmingCharacters(in: .whitespaces)))
      } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
        flush()
        blocks.append(.bullet(String(line.dropFirst(2))))
      } else if raw.hasPrefix("  "), case .bullet(let previous)? = blocks.last, paragraph.isEmpty {
        blocks[blocks.count - 1] = .bullet(previous + " " + line)  // a wrapped list item
      } else {
        paragraph.append(line)
      }
    }
    flush()
    return blocks
  }

  private func inline(_ text: String) -> AttributedString {
    (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
      ?? AttributedString(text)
  }

  private var html: AttributedString {
    guard let data = text.data(using: .utf8),
          let string = try? NSAttributedString(data: data, options: [
            .documentType: NSAttributedString.DocumentType.html,
            .characterEncoding: String.Encoding.utf8.rawValue], documentAttributes: nil)
    else { return AttributedString(text) }
    return AttributedString(string.string)
  }
}

extension UpdateModel {
  var isOffer: Bool { phase == .found || phase == .ready }
  var restart: Bool { phase == .ready || update?.readyToInstall == true }

  // An offer adds a button above the game's own controls. Only replace the
  // idle logo stage with notes. Keep the timer, errors and setup tasks intact.
  func screen(over snapshot: LauncherSnapshot) -> GW2Stage.Screen {
    let version = update?.version ?? ""
    let title = version.isEmpty ? appName : "\(appName) \(version)"
    let cancel = onCancel.map { LauncherSecondaryAction(title: "Cancel", action: $0) }
    let done = LauncherActionBar(primary: .button("Done") { self.onAcknowledge?() })

    func screen(_ status: String, _ heading: String, _ actions: LauncherActionBar, text: String? = nil,
                tone: LauncherTone = .accent, progress: LauncherProgressBlock? = nil, notes: AnyView? = nil) -> GW2Stage.Screen {
      let busy: Bool = if case .busy = actions.primary.kind { true } else { false }
      return (LauncherStageState(status: .init(indicator: busy ? .spinner : .dot, label: status, tone: tone),
                                 header: .heading(heading), bodyText: text, progress: progress, customContent: notes), actions)
    }
    switch phase {
    case .checking:
      return screen("Checking for updates", appName, .init(primary: .busy("Checking for updates…"), secondary: cancel))
    case .found, .ready:
      let stage = snapshot.stage
      guard case .logo = stage.header, stage.session == nil, stage.bodyText == nil,
            stage.customContent == nil, stage.footnoteText == nil,
            case .button(_, let icon, _, _, _) = snapshot.actions.primary.kind, icon?.symbolName == "play.fill",
            !stage.summaryChips.contains(where: { $0.symbolName == "exclamationmark.triangle" }) else {
        return (stage, snapshot.actions)
      }
      let notes = update.map { AnyView(ReleaseNotes(text: $0.notes, format: $0.notesFormat)) }
      return screen(restart ? "Update ready" : "Update available", title, snapshot.actions, notes: notes)
    case .downloading(let received, let expected):
      let fraction = expected > 0 ? min(1, Double(received) / Double(expected)) : nil
      let size = ByteCountFormatter.string(fromByteCount: Int64(clamping: received), countStyle: .file)
      return screen("Updating", title, .init(primary: .busy("Downloading…"), secondary: cancel),
                    progress: progress(0, fraction, size + " downloaded"))
    case .extracting(let value):
      return screen("Updating", title, .init(primary: .busy("Preparing…")),
                    progress: progress(1, min(1, max(0, value)), "Preparing update"))
    case .installing: return screen("Updating", title, .init(primary: .busy("Installing…")), progress: progress(2, nil, "Installing update"))
    case .held: return screen("Restart pending", title, done, text: "The launcher will restart when the current task finishes.")
    case .complete: return screen("Update complete", "\(appName) \(currentVersion)", done, tone: .good)
    case .upToDate(let text): return screen("Up to date", appName, done, text: text, tone: .good)
    case .failed(let reason): return screen("Update failed", appName, done, text: reason, tone: .danger)
    }
  }

  private func progress(_ index: Int, _ fraction: Double?, _ detail: String) -> LauncherProgressBlock {
    let steps = ["Download update", "Verify and extract", "Install and restart"]
    return .init(fraction: fraction, detail: detail, steps: steps.enumerated().map { i, label in
      .init(id: String(i), title: label, state: i < index ? .done : i == index ? .current : .pending)
    })
  }
}
