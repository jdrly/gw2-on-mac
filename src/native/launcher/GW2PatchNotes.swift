import SwiftUI

struct GW2PatchNotesPage: View {
  let releases: LauncherReleasesModel
  @State private var loaded = LauncherReleasesState.loading()
  @State private var attempt = 0
  @FocusState private var retryFocused: Bool
  private let palette = LauncherPalette.gw2

  private var state: LauncherReleasesState { releases.state == .idle ? loaded : releases.state }

  var body: some View {
    GW2DrawerPage {
      if case .loading(let cached) = state, cached.isEmpty {
        HStack(spacing: 10) {
          GW2Spinner(size: 14)
          Text("Loading patch notes…")
        }
        .font(.inter(13.5)).foregroundStyle(palette.textMuted)
      }
      if let message = Self.message(for: state, missing: releases.missingVersions(in: state.entries)) {
        LauncherDrawerCard {
          HStack(spacing: 12) {
            Text(message).font(.inter(13)).lineSpacing(2).foregroundStyle(palette.textMuted)
              .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            GW2FocusableButton { attempt += 1 } label: { Text("Try again") }
              .buttonStyle(GW2PillStyle(focused: retryFocused)).focused($retryFocused)
          }
          .padding(16)
        }
      }
      ForEach(state.entries) { entry in
        VStack(alignment: .leading, spacing: 10) {
          HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(entry.title).font(.custom(Kit.displayFont, fixedSize: 24)).accessibilityAddTraits(.isHeader)
            if let badge = entry.badge {
              Text(badge.title).font(.custom(Kit.displayFont, fixedSize: 13)).tracking(1.1)
                .foregroundStyle(badge.isAccent ? palette.accent : palette.good)
            }
          }
          ForEach(entry.blocks) { block in line(block.kind) }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .task(id: "\(attempt) \(releases.offeredVersion ?? "")") {
      guard releases.state == .idle else { return }
      loaded = .loading(cached: loaded.entries)
      if let result = await LauncherReleaseClient.shared.load(
        profile: .gw2, offered: releases.offeredVersion, installed: releases.installedVersion
      ), !Task.isCancelled { loaded = result }
    }
  }

  // In the window's own words: the release client's name the site the notes come from.
  static func message(for state: LauncherReleasesState, missing: [String]) -> String? {
    switch state {
    case .idle, .loading: nil
    case .empty: "There are no patch notes yet."
    case .failed(let reason, let cached):
      (reason.contains("offline") ? "You're offline. Reconnect to load the patch notes." : "The patch notes didn't load. Try again later.")
        + (cached.isEmpty ? "" : " These are the last ones that did.")
    case .loaded(let entries, let stale):
      if entries.isEmpty { "There are no patch notes yet." }
      else if stale { "These are the last patch notes that loaded." }
      else if missing.isEmpty { nil }
      else { "There are no patch notes for \(missing.joined(separator: " and ")) yet." }
    }
  }

  // A link's words without its address, which the release client leaves in
  static func words(_ text: String) -> String { text.replacing(/\[([^\]]*)\]\([^)]*\)/) { $0.output.1 } }

  @ViewBuilder
  private func line(_ kind: LauncherReleaseNoteBlock.Kind) -> some View {
    switch kind {
    case .heading(let text): Text(Self.words(text)).font(.inter(13.5, .semibold)).padding(.top, 4)
    case .paragraph(let text): note(text)
    case .bullet(let text):
      HStack(alignment: .top, spacing: 10) {
        Circle().fill(palette.accent).frame(width: 4.5, height: 4.5).padding(.top, 7).accessibilityHidden(true)
        note(text)
      }
    }
  }

  private func note(_ text: String) -> some View {
    Text(Self.words(text)).font(.inter(13.5)).lineSpacing(3).foregroundStyle(palette.textMuted)
      .fixedSize(horizontal: false, vertical: true)
  }
}
