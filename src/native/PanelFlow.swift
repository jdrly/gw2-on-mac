// What a launch panel's buttons ask before they act: why not now, and yes to a copy or an uninstall.
// Both windows' panels use it: MainWindow's, and the launcher kit's stage (StageGW2.swift).

import SwiftUI

@MainActor @Observable
final class PanelFlow {
  struct Blocked: Identifiable {
    let id = UUID()
    let title: String
    let message: String
  }

  // One of Settings' own, before it changes something
  struct Question {
    let id: String
    let title: String
    let message: String
    let yes: String
    var destructive = false
    let action: @MainActor () -> Void
  }

  let installer: Installer
  var confirmUninstall = false
  // Game files I already have: the copy only after a yes to this folder at this size (gw2om.sh
  // install import --copy --confirm-path --confirm-bytes, with the folder the alert showed)
  var confirmCopy: Installer.GameFolder?
  var showLog = false
  // after Rollback: how to install GW2 on Mac 0.1.x (RolledBackPanel)
  var showRollback = false
  var blocked: Blocked?
  var question: Question?

  init(installer: Installer) { self.installer = installer }

  var isOpen: Bool { showLog || showRollback || confirmUninstall || confirmCopy != nil || blocked != nil || question != nil }

  func close() {
    showLog = false
    showRollback = false
    confirmUninstall = false
    confirmCopy = nil
    blocked = nil
    question = nil
  }

  func askInstall() {
    installer.refresh { [self] in
      if let reason = installer.installBlocker {
        blocked = Blocked(title: "Can't install yet", message: reason)
      } else if let reason = busyReason {
        blocked = Blocked(title: "Can't install now", message: reason)
      } else if installer.route == .existing, let game = installer.chosenGame {
        confirmCopy = game
      } else {
        installer.start(.install)
      }
    }
  }

  func askRepair() {
    installer.refresh { [self] in
      if let reason = busyReason {
        blocked = Blocked(title: "Can't repair now", message: reason)
      } else {
        installer.start(.repair)
      }
    }
  }

  func askUninstall() {
    installer.refresh { [self] in
      if let reason = busyReason {
        blocked = Blocked(title: "Can't uninstall now", message: reason)
      } else if installer.status["move_game"] == "here" {
        // (gw2om.sh uninstall refuses too: the game moved from 0.1 is its only copy)
        blocked = Blocked(title: "Can't uninstall yet",
                          message: "This is your only copy of Guild Wars 2, moved from GW2 on Mac 0.1. "
                            + "Use Rollback to \(installer.rollbackVersion) in Settings › Troubleshooting first, then uninstall.")
      } else {
        confirmUninstall = true
      }
    }
  }

  func play() {
    installer.play { [self] message, started in
      if let message {
        blocked = Blocked(title: started ? "Starting Guild Wars 2" : "Can't start Guild Wars 2", message: message)
      }
    }
  }

  // Install, Repair and Uninstall wait for the game, Steam and the bottle's Wine to quit
  private var busyReason: String? {
    let detail = installer.status["busy_detail"].map { $0.isEmpty ? "" : " (\($0))" } ?? ""
    switch installer.busy {
    case "game": return "Guild Wars 2 is running. Quit it first."
    case "steam": return "Steam is running. Quit Steam first (Steam › Exit)."
    case "installer": return "ArenaNet's installer is running. Let it finish or quit it first."
    case "blishhud": return "Blish HUD is running. Quit it first."
    case "session": return "The game engine is still shutting down\(detail). Wait a few seconds and try again."
    default: return nil
    }
  }

  // The questions' texts
  static let uninstallTitle = "Uninstall \(appName)?"
  static let uninstallText = "Removes \(appName)'s game files, engine, and caches. You will need to download Guild Wars 2 again if "
    + "you reinstall later. Your account, characters, and logs stay untouched."
  static let copyTitle = "Copy Guild Wars 2 into \(appName)?"
  func copyText(_ game: Installer.GameFolder) -> String {
    "Copies \(game.path) into \(appName). This may take up to \(Installer.gigabytes(game.bytes)) "
      + "on this disk (\(Installer.gigabytes(installer.diskFree)) free). Your original files stay untouched."
  }
}

extension View {
  // The window around the panel: an app update waits for its open questions and closes them
  // (Updates), and a saved setting or one of Settings' actions reads the status again
  func follows(_ flow: PanelFlow, settings: GameSettings) -> some View {
    let installer = flow.installer
    return self
      .onChange(of: installer.closeSheets) { _, _ in flow.close() }
      .onChange(of: flow.isOpen) { _, open in installer.sheetOpen = open }
      // (a setting saved in the Settings window: the checks read it again, the Metal row's in Graphics)
      .onChange(of: settings.saving) { _, saving in
        if !saving { installer.refresh() }
      }
      // (after Troubleshooting's actions: Start fresh changes what this window shows)
      .onChange(of: settings.action) { _, action in
        if action == nil { installer.refresh() }
      }
  }
}
