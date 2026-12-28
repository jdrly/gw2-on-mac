// What GW2 on Mac gives the launcher kit (onmac-kit.lock): its profile with the palette and the
// artwork (src/art/ART.md), the licences of the Legal drawer and the release notes.

import Foundation
import SwiftUI

extension LauncherPalette {
  // Kite onmac-io-v2, in sRGB.
  static let gw2 = LauncherPalette(
    baseRGB: LauncherRGB(hex: 0x09080B),
    drawerTopRGB: LauncherRGB(hex: 0x161217),
    drawerBottomRGB: LauncherRGB(hex: 0x0B090D),
    textPrimary: Color(rgba: 0xF4F1EEFF),
    textMuted: Color(rgba: 0xBDB6B2FF),
    accent: Color(rgba: 0xFF3D2EFF),
    buttonTop: Color(rgba: 0xE34030FF),
    buttonMid: Color(rgba: 0xC42A1EFF),
    buttonBottom: Color(rgba: 0x9F1F16FF),
    buttonText: Color(rgba: 0xFFFFFFFF),
    buttonStroke: Color(rgba: 0xFF907D90),
    buttonShadow: Color(rgba: 0x991E143D),
    toggleOn: Color(rgba: 0xC42A1EFF),
    good: Color(rgba: 0x76D698FF),
    warning: Color(rgba: 0xF0A040FF),
    danger: Color(rgba: 0xFF6B5EFF),
    horizontalOverlay: [
      .init(color: Color(rgba: 0x09080BF2), location: 0),
      .init(color: Color(rgba: 0x09080BD9), location: 0.25),
      .init(color: Color(rgba: 0x09080BB3), location: 0.39),
      .init(color: Color(rgba: 0x09080B00), location: 0.60),
    ],
    verticalOverlay: [
      .init(color: Color(rgba: 0x09080B50), location: 0),
      .init(color: Color(rgba: 0x09080B00), location: 0.20),
      .init(color: Color(rgba: 0x09080B00), location: 0.86),
      .init(color: Color(rgba: 0x09080BA0), location: 1),
    ]
  )
}

extension LauncherProfile {
  static let gw2 = LauncherProfile(
    key: "gw2",
    gameID: nil,
    displayName: appName,
    releasePrefix: "v",
    repository: "jdrly/gw2-on-mac",
    footerDomain: "gw2onmac.com",
    footerAttribution: "Unofficial fan project",
    legalDisclaimerTitle: "Unofficial fan project",
    legalDisclaimerBody: disclaimer,
    artwork: LauncherArtwork(
      backgroundResource: "gw2-background.jpg",
      logoResource: "gw2-logo.png",
      backgroundRect: CGRect(x: -20, y: 0, width: 1120, height: 700),
      logoBox: CGSize(width: 364, height: 175),
      logoCropRect: nil
    ),
    palette: .gw2,
    discordLinks: [
      LauncherSocialLink(id: "gw2-discord", title: "\(appName) support", url: Support.discord,
                         symbolName: "lifepreserver", actionLabel: "Join"),
    ],
    websiteLinks: [
      LauncherSocialLink(id: "gw2-issues", title: "Report a problem", url: Support.issues,
                         symbolName: "exclamationmark.bubble", actionLabel: "Open"),
      LauncherSocialLink(id: "gw2-project", title: "\(appName) on GitHub", url: Support.project,
                         symbolName: "chevron.left.forwardslash.chevron.right", actionLabel: "Open"),
    ]
  )
}

extension LauncherLegalModel {
  // The files are Resources/Licenses', as build.sh lays them out
  @MainActor static func gw2() -> LauncherLegalModel {
    let bundled = [
      LauncherLicenseSpec(id: "gw2-on-mac", title: appName, subtitle: "zlib License", filenames: ["GW2-on-Mac-LICENSE.txt"]),
      LauncherLicenseSpec(id: "third-party", title: "Third-party notices", subtitle: "What the app bundles and downloads",
                          filenames: ["THIRD_PARTY_NOTICES.md"]),
      LauncherLicenseSpec(id: "onmac-kit", title: "Launcher kit", subtitle: "MIT License", filenames: ["onmac-kit/LICENSE"]),
      LauncherLicenseSpec(id: "sparkle", title: "Sparkle", subtitle: "MIT License", filenames: ["sparkle/LICENSE"]),
      LauncherLicenseSpec(id: "inter", title: "Inter", subtitle: "SIL Open Font License 1.1", filenames: ["fonts/Inter-OFL.txt"]),
      LauncherLicenseSpec(id: "lucide", title: "Lucide", subtitle: "ISC and MIT licenses", filenames: ["icons/Lucide-LICENSE.txt"]),
      LauncherLicenseSpec(id: "tabler", title: "Tabler Icons", subtitle: "MIT License", filenames: ["icons/Tabler-LICENSE.txt"]),
      LauncherLicenseSpec(id: "phosphor", title: "Phosphor Icons", subtitle: "MIT License", filenames: ["icons/Phosphor-LICENSE.txt"]),
      LauncherLicenseSpec(id: "barlow-condensed", title: "Barlow Condensed", subtitle: "SIL Open Font License 1.1",
                          filenames: ["fonts/BarlowCondensed-OFL.txt"]),
    ]
    // (listed when the build has them: prebuilt/'s components)
    let licenses = Kit.resources.appendingPathComponent("Licenses")
    let components = [
      LauncherLicenseSpec(id: "mullion", title: "Mullion", subtitle: "LGPL 2.1 or later", filenames: ["mullion/LICENSE"]),
      LauncherLicenseSpec(id: "mullion-notices", title: "Mullion notices", subtitle: "Code Mullion includes",
                          filenames: ["mullion/NOTICES"]),
      LauncherLicenseSpec(id: "wine", title: "Wine ntdll", subtitle: "LGPL 2.1 or later", filenames: ["wine/COPYING.LIB"]),
      LauncherLicenseSpec(id: "macdrv", title: "Wine Mac driver", subtitle: "LGPL 2.1 or later", filenames: ["macdrv/COPYING.LIB"]),
      LauncherLicenseSpec(id: "dwrite", title: "Wine DirectWrite", subtitle: "LGPL 2.1 or later", filenames: ["dwrite/COPYING.LIB"]),
      LauncherLicenseSpec(id: "gw2steamclient", title: "Wine gw2steamclient", subtitle: "LGPL 2.1 or later",
                          filenames: ["gw2steamclient/COPYING.LIB"]),
      LauncherLicenseSpec(id: "fex", title: "FEX", subtitle: "MIT License", filenames: ["fex/LICENSE"]),
      LauncherLicenseSpec(id: "fex-notices", title: "FEX notices", subtitle: "Code FEX includes", filenames: ["fex/NOTICES"]),
      LauncherLicenseSpec(id: "kosmickrisp", title: "KosmicKrisp", subtitle: "MIT and other licenses",
                          filenames: ["kosmickrisp/LICENSE.rst"]),
    ].filter { spec in
      spec.filenames.contains { FileManager.default.fileExists(atPath: licenses.appendingPathComponent($0).path) }
    }
    return LauncherLegalModel(sectionTitle: appName, notices: LauncherLicenseLoader.loadNotices(specs: bundled + components))
  }
}

extension LauncherReleasesModel {
  // offered: only the version Sparkle offers right now, which is what gets the AVAILABLE badge.
  // The kit's history leaves out prereleases, so a development build's own tag is its link.
  static func gw2(installed: String, offered: String?, state: LauncherReleasesState = .idle) -> LauncherReleasesModel {
    let profile = LauncherProfile.gw2
    let trimmed = offered?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let offered = trimmed.isEmpty ? nil : trimmed
    var url = profile.releasesFallbackURL
    if offered == nil, installed.contains("-") {
      url = url.appendingPathComponent("tag").appendingPathComponent(profile.releasePrefix + installed)
    }
    return LauncherReleasesModel(state: state, installedVersion: installed, offeredVersion: offered, githubURL: url)
  }
}
