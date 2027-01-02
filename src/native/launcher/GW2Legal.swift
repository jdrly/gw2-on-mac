import SwiftUI

struct GW2LegalPage: View {
  let legal: LauncherLegalModel
  @ObservedObject var navigation: LauncherNavigationState
  let focus: FocusState<LauncherFocusTarget?>.Binding
  @State private var hoveredRow: String?
  private let palette = LauncherPalette.gw2

  var body: some View {
    let notice = legal.notices.first { $0.id == navigation.selectedLicenseID }
    ScrollViewReader { reader in
      GW2DrawerPage {
        if let notice { text(of: notice) } else { list }
      }
      .onAppear { if notice == nil, let id = navigation.legalReturnScrollID { reader.scrollTo(id, anchor: .center) } }
    }
    // (a page of its own, so each starts at its top)
    .id(notice?.id ?? "")
  }

  @ViewBuilder
  private func text(of notice: LauncherLicenseNotice) -> some View {
    GW2FocusableButton { focus.wrappedValue = navigation.closeLicense() } label: {
      Label("All notices", systemImage: "chevron.left").font(.inter(13, .medium))
    }
    .buttonStyle(GW2LinkStyle(focused: focus.wrappedValue == .licenseBack)).focused(focus, equals: .licenseBack)
    Text(notice.title).font(.custom(Kit.displayFont, fixedSize: 24)).accessibilityAddTraits(.isHeader)
    Text(verbatim: notice.body).font(.inter(13)).lineSpacing(4).foregroundStyle(palette.textMuted).textSelection(.enabled)
      .fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder
  private var list: some View {
    section(legal.sectionTitle) {
      VStack(alignment: .leading, spacing: 6) {
        Text(LauncherProfile.gw2.legalDisclaimerTitle).font(.inter(15, .medium))
        Text(LauncherProfile.gw2.legalDisclaimerBody).font(.inter(13)).lineSpacing(3).foregroundStyle(palette.textMuted)
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(16).frame(maxWidth: .infinity, alignment: .leading)
    }
    section("Open source licenses") {
      ForEach(legal.notices) { notice in
        let target = LauncherFocusTarget.licenseRow(notice.id)
        GW2FocusableButton { navigation.openLicense(notice.id) } label: {
          HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
              Text(notice.title).font(.inter(15, .medium))
              Text(notice.subtitle).font(.inter(12.5)).foregroundStyle(palette.textMuted)
            }
            Spacer(minLength: 0)
            GW2Icon("chevron-right", 16).foregroundStyle(hoveredRow == notice.id ? palette.textPrimary : palette.accent)
          }
          .padding(.horizontal, 16).frame(minHeight: 62)
          .gw2FocusRing(focus.wrappedValue == target, in: RoundedRectangle(cornerRadius: 12, style: .continuous), inset: 4)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain).pointerStyle(.link).focused(focus, equals: target).id(notice.id)
        .onHover { inside in
          if inside { hoveredRow = notice.id }
          else if hoveredRow == notice.id { hoveredRow = nil }
        }
      }
    }
  }

  private func section(_ title: String, @ViewBuilder _ content: @escaping () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 9) {
      LauncherDrawerSectionHeader(title: title)
      LauncherDrawerCard(content: content)
    }
  }
}
