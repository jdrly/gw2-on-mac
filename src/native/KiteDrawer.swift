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
  var opacity = 0.086
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View { Color.white.opacity(contrast == .increased ? 0.22 : opacity).frame(height: 1) }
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
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.launcherMotion) private var motion
  @FocusState private var focusedTab: String?
  @FocusState private var focusedRow: String?
  // the row whose question is open
  @State private var askedFrom: String?
  @Namespace private var tabMark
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
    let shape = RoundedRectangle(cornerRadius: 28, style: .circular)
    let alpha = opaque ? 1.0 : 245.0 / 255
    let settings = kind == .settings
    VStack(spacing: 0) {
      header
      if settings { tabs }
      ScrollViewReader { reader in
        ScrollView {
          VStack(alignment: .leading, spacing: settings && tabID != SettingsTab.launcher.rawValue ? 16 : 20) {
            switch kind {
            case .settings:
              if let tab = snapshot.settings.tabs.first(where: { $0.id == tabID }) {
                KiteSettings(tab: tab, actions: snapshot.actions, focus: $focusedRow, askedFrom: $askedFrom)
              }
            case .legal: legal
            case .social: social
            case .patchNotes: notes
            }
          }
          .padding(.horizontal, 22).padding(.top, settings ? 19 : 23).padding(.bottom, 16)
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .modifier(KiteScrollIndicator())
        .id(settings ? tabID : navigation.selectedLicenseID ?? kind.rawValue)
        .onChange(of: navigation.selectedLicenseID) { _, selected in
          if selected != nil { focus.wrappedValue = .licenseBack }
          else if let id = navigation.legalReturnScrollID { reader.scrollTo(id) }
        }
      }
      .overlay(alignment: .top) { KiteDivider() }
      .overlay(alignment: .bottom) { KiteDivider() }
      footer
    }
    .background {
      if !opaque { Rectangle().fill(.regularMaterial) }
      LinearGradient(colors: [p.drawerTopRGB.color(alpha: alpha), p.drawerBottomRGB.color(alpha: alpha)],
                     startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    .clipShape(shape)
    .overlay(shape.strokeBorder(.white.opacity(contrast == .increased ? 0.4 : 0.13)))
    .shadow(color: .black.opacity(0.55), radius: 18, x: -12)
    .onChange(of: snapshot.modal?.id) { _, id in
      guard id == nil else { return }
      if let askedFrom, takesFocus(askedFrom) { focusedRow = askedFrom } else { focus.wrappedValue = .drawerClose }
      askedFrom = nil
    }
    // Most changes ask nothing
    .onChange(of: askedFrom) { if snapshot.modal == nil { askedFrom = nil } }
    .onChange(of: focusedRow.map(takesFocus) == false) { _, lost in if lost { focus.wrappedValue = .drawerClose } }
    .task(id: kind == .patchNotes ? "\(attempt)-\(model.offeredVersion ?? "")" : "") {
      guard kind == .patchNotes, model.state == .idle else { return }
      response = .loading(cached: response.entries)
      if let result = await LauncherReleaseClient.shared.load(profile: profile, offered: model.offeredVersion,
                                                               installed: model.installedVersion), !Task.isCancelled {
        response = result
      }
    }
  }

  // Whether a row of the open tab has a control the focus can go to
  private func takesFocus(_ row: String) -> Bool {
    let rows = snapshot.settings.tabs.first { $0.id == tabID }?.sections.flatMap(\.rows) ?? []
    return switch rows.first(where: { $0.id == row })?.kind {
    case .toggle(_, let enabled, _): enabled
    case .action(_, let phase, _): phase == .idle
    // (Repair and Uninstall aren't in the model)
    case nil: tabID == SettingsTab.help.rawValue && KiteSettings.upkeep(snapshot.actions).contains { $0.id == row && !$0.dimmed }
    default: false
    }
  }

  private var header: some View {
    HStack(spacing: 12) {
      Text(title).font(.barlow(30)).accessibilityAddTraits(.isHeader)
      Spacer()
      if kind == .legal || kind == .patchNotes {
        Text(kind == .legal ? profile.footerDomain : "GUILD WARS 2")
          .font(.inter(13, .medium)).foregroundStyle(p.textMuted)
      }
      KiteButton { focus.wrappedValue = navigation.closeDrawer() } label: {
        KiteIcon("x", 15).frame(width: 30, height: 30).kiteSurface(radius: 15, fill: 0.071, border: 0.161)
      }.accessibilityLabel("Close drawer").focused(focus, equals: .drawerClose)
    }.padding(.horizontal, 22).padding(.top, 3).frame(height: 65)
  }

  private var tabs: some View {
    HStack(spacing: 0) {
      ForEach(snapshot.settings.tabs) { tab in
        let selected = tab.id == tabID
        KiteButton {
          navigation.selectedSettingsTabID = tab.id
          focusedTab = tab.id
        } label: {
          VStack(spacing: 6) {
            KiteIcon(SettingsTab(rawValue: tab.id)?.glyph ?? "app-window", 19)
            Text(tab.title).font(.inter(12.5, selected ? .semibold : .medium)).tracking(-0.15)
          }
          .foregroundStyle(selected ? p.textPrimary : p.textMuted)
          .frame(maxWidth: .infinity, minHeight: 64)
          .background {
            if selected {
              LinearGradient(colors: [p.accent.opacity(0.05), p.accent.opacity(0.18)], startPoint: .top, endPoint: .bottom)
                .overlay(alignment: .bottom) { p.accent.frame(height: 2) }
                .matchedGeometryEffect(id: "tab", in: tabMark).transition(.identity)
            }
          }
          .contentShape(Rectangle())
          .kiteFocusMark(radius: 6, x: -3, y: -3)
        }
        .buttonStyle(KitePress(scales: false))
        .focused($focusedTab, equals: tab.id)
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
    .animation(motion ? .easeInOut(duration: 0.18) : nil, value: tabID)
    .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
      let tabs = snapshot.settings.tabs
      guard let i = tabs.firstIndex(where: { $0.id == focusedTab ?? tabID }) else { return .ignored }
      let next = tabs[(i + (press.key == .rightArrow ? 1 : -1) + tabs.count) % tabs.count].id
      focusedTab = next
      navigation.selectedSettingsTabID = next
      return .handled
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
        link("Settings", "sliders-horizontal") { navigation.openSettings(from: .topSettings) }
      case .patchNotes:
        Text("Installed version " + (model.installedVersion ?? ""))
        Spacer()
        link("View on GitHub", "arrow-up-right") { open(model.link(for: releases)) }
      }
    }.font(.inter(12.5)).tracking(-0.1).foregroundStyle(p.textMuted)
      .padding(.horizontal, 22).frame(maxWidth: .infinity, alignment: .leading).frame(height: 45)
  }

  private func link(_ title: String, _ icon: String, _ action: @escaping @MainActor () -> Void) -> some View {
    KiteButton(action: action) {
      HStack(spacing: 6) { KiteIcon(icon, 14); Text(title).font(.inter(13, .semibold)).tracking(-0.2) }
    }.buttonStyle(KiteLinkStyle())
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
      KiteIcon(icon, 20).foregroundStyle(p.accent)
      Text(title).font(.inter(15, .semibold)).tracking(-0.3)
      Spacer()
      KiteButton { open(url) } label: {
        HStack(spacing: 5) { Text(action); KiteIcon("arrow-up-right", 13) }
          .font(.inter(13, .semibold)).tracking(-0.2).frame(width: 92, height: 30)
          .kiteSurface(radius: 15, fill: 0.067, border: 0.141)
      }.accessibilityLabel(action + " " + title)
    }.frame(height: 54)
  }

  @ViewBuilder private var legal: some View {
    if let notice = snapshot.legal.notices.first(where: { $0.id == navigation.selectedLicenseID }) {
      KiteButton { focus.wrappedValue = navigation.closeLicense() } label: {
        Label("All notices", systemImage: "chevron.left").font(.inter(13, .semibold)).tracking(-0.2)
      }.buttonStyle(KiteLinkStyle()).focused(focus, equals: .licenseBack)
      Text(notice.title).font(.barlow(24))
      Text(notice.body).font(.inter(13)).kiteLine(20, of: 13).textSelection(.enabled).foregroundStyle(p.textMuted)
    } else {
      KiteSection("Disclaimer") {
        VStack(alignment: .leading, spacing: 6) {
          Text(profile.legalDisclaimerTitle).font(.inter(15, .semibold)).tracking(-0.25)
          Text(profile.legalDisclaimerBody).font(.inter(13)).tracking(-0.15).kiteLine(19, of: 13).foregroundStyle(p.textMuted)
        }.padding(.vertical, 14)
      }
      KiteSection("Open source licenses") {
        ForEach(snapshot.legal.notices) { notice in
          if notice.id != snapshot.legal.notices.first?.id { KiteDivider() }
          KiteButton { navigation.openLicense(notice.id) } label: {
            HStack {
              VStack(alignment: .leading, spacing: 3) {
                Text(notice.title).font(.inter(15, .semibold)).tracking(-0.3).frame(height: 18)
                Text(notice.subtitle).font(.inter(12.5)).tracking(-0.16).foregroundStyle(p.textMuted).frame(height: 16)
              }
              Spacer()
              KiteIcon("chevron-right", 16).foregroundStyle(p.accent)
            }.frame(height: 62).contentShape(Rectangle()).kiteFocusMark(radius: 8, x: 8, y: -3)
          }.buttonStyle(KitePress(scales: false)).id(notice.id).focused(focus, equals: .licenseRow(notice.id))
        }
      }
    }
  }

  @ViewBuilder private var notes: some View {
    switch releases {
    case .idle, .loading: KiteNote(.paragraph, Text("Loading release notes…"))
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
          KiteButton { open(entry.url) } label: { Text(entry.title).font(.barlow(24)).frame(minHeight: 30) }
            .buttonStyle(KiteLinkStyle())
          if let badge = entry.badge {
            Text(badge.title).font(.barlow(14)).tracking(1.3)
              .foregroundStyle(badge.isAccent ? p.accent : p.good)
          }
        }
        ForEach(entry.blocks) { block in
          switch block.kind {
          case .heading(let title): KiteNote(.heading, Text(title))
          case .bullet(let text): KiteNote(.bullet, Text(text))
          case .paragraph(let text): KiteNote(.paragraph, Text(text))
          }
        }
      }.textSelection(.enabled)
    }
  }

  private func retry(_ message: String) -> some View {
    HStack(alignment: .top) {
      KiteNote(.paragraph, Text(message))
      Spacer()
      KiteButton { if let retry = model.onRetry { retry() } else { attempt += 1 } } label: {
        Text("Try again").font(.inter(13, .semibold)).tracking(-0.2)
      }.buttonStyle(KiteLinkStyle())
    }
  }
}
