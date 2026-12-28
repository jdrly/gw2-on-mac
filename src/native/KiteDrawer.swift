import AppKit
import SwiftUI

struct KiteHeading: View {
  let title: String

  var body: some View {
    Text(title.uppercased()).font(.barlow(14)).tracking(1.3).frame(height: 17)
      .foregroundStyle(LauncherPalette.gw2.accent).accessibilityAddTraits(.isHeader)
  }
}

struct KiteSection<Content: View>: View {
  let title: String
  let content: Content

  init(_ title: String, @ViewBuilder content: () -> Content) {
    self.title = title
    self.content = content()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      KiteHeading(title: title)
      VStack(alignment: .leading, spacing: 0) { content }
        .padding(.horizontal, 16).padding(.vertical, 1)
        .frame(maxWidth: .infinity, alignment: .leading).kiteSurface()
    }
  }
}

struct KiteDivider: View {
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    Rectangle().fill(LauncherPalette.gw2.hairline(increasedContrast: contrast == .increased))
      .frame(height: 1).padding(.bottom, -1)
  }
}

extension SettingsTab {
  var glyph: String {
    switch self {
    case .game: "gamepad-2"
    case .display: "monitor"
    case .addons: "puzzle"
    case .help: "life-buoy"
    case .launcher: "app-window"
    }
  }
}

struct KiteDrawer: View {
  let kind: LauncherDrawerKind
  let snapshot: LauncherSnapshot
  @ObservedObject var navigation: LauncherNavigationState
  let focus: FocusState<LauncherFocusTarget?>.Binding
  @Environment(\.accessibilityReduceTransparency) private var opaque
  @FocusState private var focusedTab: String?
  @State private var response: LauncherReleasesState = .loading()
  @State private var attempt = 0

  private let p = LauncherPalette.gw2
  private let profile = LauncherProfile.gw2
  private var model: LauncherReleasesModel { snapshot.releases }
  private var releases: LauncherReleasesState { model.state == .idle ? response : model.state }
  private var tabID: String { navigation.selectedSettingsTabID ?? SettingsTab.game.rawValue }

  private var title: String {
    switch kind {
    case .settings: "Settings"
    case .social: "Social"
    case .legal: "Legal info"
    case .patchNotes: "Patch notes"
    }
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 28)
    let alpha = opaque ? 1.0 : 245.0 / 255
    VStack(spacing: 0) {
      header
      if kind == .settings { tabs }
      KiteDivider()
      ScrollViewReader { reader in
        ScrollView {
          VStack(alignment: .leading, spacing: 16) {
            switch kind {
            case .settings:
              if let tab = snapshot.settings.tabs.first(where: { $0.id == tabID }) {
                KiteSettings(tab: tab, actions: snapshot.actions).environmentObject(navigation)
              }
            case .legal: legal
            case .social: social
            case .patchNotes: notes
            }
          }
          .frame(width: 468, alignment: .leading)
          .padding(.leading, 22).padding(.vertical, 19)
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .id(kind == .settings ? tabID : navigation.selectedLicenseID ?? kind.rawValue)
        .scrollIndicators(.automatic)
        .scrollBounceBehavior(.basedOnSize)
        .onChange(of: navigation.selectedLicenseID) { _, selected in
          if selected != nil { focus.wrappedValue = .licenseBack }
          else if let id = navigation.legalReturnScrollID { reader.scrollTo(id) }
        }
      }
      KiteDivider()
      footer
    }
    .background(LinearGradient(colors: [p.drawerTopRGB.color(alpha: alpha), p.drawerBottomRGB.color(alpha: alpha)],
                               startPoint: .topLeading, endPoint: .bottomTrailing))
    .background { if !opaque { Rectangle().fill(.ultraThinMaterial) } }
    .clipShape(shape)
    .overlay(shape.strokeBorder(.white.opacity(0.13)))
    .shadow(color: .black.opacity(0.55), radius: 36, x: -12)
    .task(id: kind == .patchNotes ? "\(attempt)-\(model.offeredVersion ?? "")" : "") {
      guard kind == .patchNotes, model.state == .idle else { return }
      response = .loading(cached: response.entries)
      if let result = await LauncherReleaseClient.shared.load(profile: profile, offered: model.offeredVersion,
                                                               installed: model.installedVersion), !Task.isCancelled {
        response = result
      }
    }
  }

  private var header: some View {
    HStack(spacing: 12) {
      Text(title).font(.barlow(30)).accessibilityAddTraits(.isHeader)
      Spacer()
      if kind == .legal || kind == .patchNotes {
        Text(kind == .legal ? profile.footerDomain : "GUILD WARS 2")
          .font(.inter(13, weight: .medium)).foregroundStyle(p.textMuted)
      }
      Button { focus.wrappedValue = navigation.closeDrawer() } label: {
        KiteIcon("x", 16).frame(width: 30, height: 30).kiteSurface(radius: 15)
      }.accessibilityLabel("Close drawer").focused(focus, equals: .drawerClose)
    }.padding(.horizontal, 22).padding(.top, 3).frame(height: 65)
  }

  private var tabs: some View {
    HStack(spacing: 0) {
      ForEach(snapshot.settings.tabs) { tab in
        let selected = tab.id == tabID
        Button { navigation.selectedSettingsTabID = tab.id } label: {
          VStack(spacing: 6) {
            KiteIcon(SettingsTab(rawValue: tab.id)?.glyph ?? "app-window", 19)
            Text(tab.title).font(.inter(12.5, weight: selected ? .semibold : .medium)).tracking(-0.15)
          }
          .foregroundStyle(selected ? p.textPrimary : p.textMuted)
          .frame(maxWidth: .infinity, minHeight: 64)
          .background {
            if selected {
              LinearGradient(colors: [p.accent.opacity(0.05), p.accent.opacity(0.18)], startPoint: .top, endPoint: .bottom)
            }
          }
          .overlay(alignment: .bottom) { if selected { p.accent.frame(height: 2) } }
          .contentShape(Rectangle())
        }
        .focused($focusedTab, equals: tab.id)
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
    .onMoveCommand { direction in
      let tabs = snapshot.settings.tabs
      guard let i = tabs.firstIndex(where: { $0.id == focusedTab }), direction == .left || direction == .right else { return }
      let next = tabs[(i + (direction == .right ? 1 : -1) + tabs.count) % tabs.count].id
      focusedTab = next
      navigation.selectedSettingsTabID = next
    }
    .padding(.horizontal, 10)
  }

  private var footer: some View {
    HStack {
      switch kind {
      case .settings: Text(snapshot.settings.footerCaption)
      case .social: Text("Links open in your browser")
      case .legal:
        Text("Jan Drlý")
        Spacer()
        Button("Settings") { navigation.openSettings(from: .topSettings) }.foregroundStyle(p.textPrimary)
      case .patchNotes:
        Text("Installed version " + (model.installedVersion ?? ""))
        Spacer()
        Button { open(model.link(for: releases)) } label: {
          HStack(spacing: 5) { Text("View on GitHub"); KiteIcon("arrow-up-right", 14) }.foregroundStyle(p.textPrimary)
        }
      }
    }.font(.inter(12.5)).tracking(-0.1).foregroundStyle(p.textMuted)
      .padding(.horizontal, 22).frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
  }

  private func open(_ url: URL) {
    if let action = snapshot.onOpenURL { action(url) } else { NSWorkspace.shared.open(url) }
  }

  @ViewBuilder private var social: some View {
    KiteSection("Discord") {
      ForEach(profile.discordLinks) { link in site(link.title, "messages-square", link.url, link.actionLabel) }
    }
    KiteSection("Websites") {
      site(profile.footerDomain, "globe", URL(string: "https://" + profile.footerDomain)!, "Visit")
      KiteDivider()
      site("onmac.io", "globe", URL(string: "https://onmac.io")!, "Visit")
      ForEach(profile.websiteLinks) { link in
        KiteDivider()
        site(link.title, "code-xml", link.url, link.actionLabel)
      }
    }
  }

  private func site(_ title: String, _ icon: String, _ url: URL, _ action: String) -> some View {
    HStack(spacing: 12) {
      KiteIcon(icon, 19).foregroundStyle(p.textMuted)
      Text(title).font(.inter(15, weight: .semibold)).tracking(-0.3)
      Spacer()
      Button { open(url) } label: {
        HStack(spacing: 5) { Text(action); KiteIcon("arrow-up-right", 14) }
          .font(.inter(13, weight: .semibold)).frame(width: 92, height: 30).kiteSurface(radius: 15)
      }.accessibilityLabel(action + " " + title)
    }.frame(height: 54)
  }

  @ViewBuilder private var legal: some View {
    if let notice = snapshot.legal.notices.first(where: { $0.id == navigation.selectedLicenseID }) {
      Button { focus.wrappedValue = navigation.closeLicense() } label: {
        Label("All notices", systemImage: "chevron.left")
      }.focused(focus, equals: .licenseBack)
      Text(notice.title).font(.barlow(24))
      Text(notice.body).font(.inter(13)).lineSpacing(4).textSelection(.enabled).foregroundStyle(p.textMuted)
    } else {
      KiteSection("Disclaimer") {
        VStack(alignment: .leading, spacing: 6) {
          Text(profile.legalDisclaimerTitle).font(.inter(15, weight: .semibold))
          Text(profile.legalDisclaimerBody).font(.inter(13)).lineSpacing(3).foregroundStyle(p.textMuted)
        }.padding(.vertical, 14)
      }
      KiteSection("Open source licenses") {
        ForEach(snapshot.legal.notices) { notice in
          if notice.id != snapshot.legal.notices.first?.id { KiteDivider() }
          Button { navigation.openLicense(notice.id) } label: {
            HStack {
              VStack(alignment: .leading, spacing: 3) {
                Text(notice.title).font(.inter(15, weight: .semibold)).tracking(-0.3)
                Text(notice.subtitle).font(.inter(12.5)).foregroundStyle(p.textMuted)
              }
              Spacer()
              KiteIcon("chevron-right", 16).foregroundStyle(p.textMuted)
            }.frame(height: 56).contentShape(Rectangle())
          }.id(notice.id).focused(focus, equals: .licenseRow(notice.id))
        }
      }
    }
  }

  @ViewBuilder private var notes: some View {
    switch releases {
    case .idle, .loading: Text("Loading release notes…")
    case .failed(let reason, _): retry(reason)
    case .empty: retry("No release notes available.")
    case .loaded(let entries, let stale):
      if stale { retry("Showing cached release notes.") }
      else if entries.isEmpty { retry("No release notes available.") }
      else if !model.missingVersions(in: entries).isEmpty {
        retry("No release found for " + model.missingVersions(in: entries).joined(separator: ", "))
      }
    }
    ForEach(releases.entries) { entry in
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Button { open(entry.url) } label: { Text(entry.title).font(.barlow(24)) }
          if let badge = entry.badge {
            Text(badge.title).font(.barlow(14)).tracking(1)
              .foregroundStyle(badge.isAccent ? p.accent : p.good)
          }
        }
        ForEach(entry.blocks) { block in
          switch block.kind {
          case .heading(let title): Text(title).font(.inter(14, weight: .semibold))
          case .bullet(let text): HStack(alignment: .firstTextBaseline) { Text("•"); Text(text) }.foregroundStyle(p.textMuted)
          case .paragraph(let text): Text(text).foregroundStyle(p.textMuted)
          }
        }
      }.lineSpacing(4).textSelection(.enabled)
    }
  }

  private func retry(_ message: String) -> some View {
    HStack {
      Text(message).foregroundStyle(p.textMuted)
      Spacer()
      Button("Try again") { if let retry = model.onRetry { retry() } else { attempt += 1 } }
    }
  }
}
