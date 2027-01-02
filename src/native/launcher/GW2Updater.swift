import Foundation
import Sparkle

@MainActor
final class GW2Updater: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
  // 0.1's id, which this app keeps so that a 0.1 install updates to it (docs/adr/0018)
  static let appBundleID = "cz.jandrly.gw2onmac"
  static let feedKey = "GW2UpdateFeedURL"

  private let defaults: UserDefaults
  private var controller: SPUStandardUpdaterController?
  private var pending: (() -> Void)?
  private(set) var waitingVersion: String? {
    didSet { if oldValue != waitingVersion { onWaitingVersionChanged(waitingVersion) } }
  }
  // Whether a relaunch into the update has to wait now
  var mustWait: () -> Bool = { false }
  var offer: (String?) -> Void = { _ in }
  var onWaitingVersionChanged: (String?) -> Void = { _ in }
  // Development builds and release candidates check only on Check for Updates…
  let prerelease: Bool

  init(version: String, channel: String?, defaults: UserDefaults) {
    prerelease = Self.isPrerelease(version: version, channel: channel)
    self.defaults = defaults
  }

  static func isPrerelease(version: String, channel: String?) -> Bool {
    version.contains("-") || channel == "dev"
  }

  var available: Bool { controller != nil }

  private var feedOverride: String? {
    defaults.string(forKey: Self.feedKey).flatMap { $0.isEmpty ? nil : $0 }
  }

  // A build without a feed (src/Info.plist) never starts Sparkle
  func start() {
    let app = Bundle.main
    let feed = app.object(forInfoDictionaryKey: "SUFeedURL") as? String ?? ""
    guard controller == nil, app.bundleIdentifier == Self.appBundleID, !feed.isEmpty || feedOverride != nil else { return }
    if prerelease {
      // Sparkle keeps its own setter's value in the preferences a release build shares.
      var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
      arguments["SUEnableAutomaticChecks"] = false
      defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    }
    let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
    do {
      try controller.updater.start()
      self.controller = controller
    } catch {
      NSLog("%@: Sparkle did not start: %@", GW2.appName, error.localizedDescription)
    }
  }

  var automatic: Bool {
    get { !prerelease && controller?.updater.automaticallyChecksForUpdates == true }
    set { if !prerelease { controller?.updater.automaticallyChecksForUpdates = newValue } }
  }

  func check() { controller?.checkForUpdates(nil) }

  func feedURLString(for updater: SPUUpdater) -> String? { feedOverride }

  nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

  nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
    _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
  ) -> Bool { false }

  func handleShowingUpdate(_ handleShowingUpdate: Bool, version: String) {
    guard !handleShowingUpdate else { return }
    offer(version)
  }

  nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate item: SUAppcastItem,
                                                           state: SPUUserUpdateState) {
    let version = item.displayVersionString
    MainActor.assumeIsolated { self.handleShowingUpdate(handleShowingUpdate, version: version) }
  }

  nonisolated func standardUserDriverWillFinishUpdateSession() { MainActor.assumeIsolated { offer(nil) } }

  func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
               untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
    postpone(version: item.displayVersionString, installHandler)
  }

  func postpone(version: String? = nil, _ resume: @escaping () -> Void) -> Bool {
    guard mustWait() else { return false }
    waitingVersion = version
    pending = resume
    return true
  }

  // Something that could hold a relaunch has ended.
  func relaunchIfWaiting() {
    guard let resume = pending, !mustWait() else { return }
    pending = nil
    waitingVersion = nil
    resume()
  }
}
