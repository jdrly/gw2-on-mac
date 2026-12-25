// What GW2 on Mac gives the launcher kit (onmac-kit.lock): its profile with the palette and the
// artwork (src/art/ART.md), the licences of the Legal drawer and the release notes. Only
// scripts/ui-render.swift draws the kit's shell so far; the app's windows are still MainWindow's
// and Settings'.

import Foundation
import SwiftUI

extension LauncherPalette {
  // Brand's dark tokens: the kit's shell is dark only. The buttons are CrimsonButtonStyle's crimson
  // with a gold rim.
  static let gw2 = LauncherPalette(
    baseRGB: LauncherRGB(hex: 0x14110E),
    drawerTopRGB: LauncherRGB(hex: 0x1C1814),
    drawerBottomRGB: LauncherRGB(hex: 0x14110E),
    textPrimary: Color(rgba: 0xF1E9DAFF),
    textMuted: Color(rgba: 0xC2B6A0FF),
    accent: Color(rgba: 0xD2402FFF),
    buttonTop: Color(rgba: 0xB8291FFF),
    buttonMid: Color(rgba: 0x9E1F18FF),
    buttonBottom: Color(rgba: 0x7A1510FF),
    buttonText: Color(rgba: 0xFFF8EEFF),
    buttonStroke: Color(rgba: 0xE0B24E90),
    buttonShadow: Color(rgba: 0x6E140F55),
    toggleOn: Color(rgba: 0xD2402FFF),
    good: Color(rgba: 0x6CC468FF),
    warning: Color(rgba: 0xF0A040FF),
    danger: Color(rgba: 0xFF6B5EFF)
  )
}

extension LauncherProfile {
  static let gw2 = LauncherProfile(
    key: "gw2",
    gameID: nil,
    displayName: appName,
    releasePrefix: "v",
    repository: "jdrly/gw2-on-mac",
    footerDomain: "github.com/jdrly/gw2-on-mac",
    footerAttribution: "Unofficial fan project",
    legalDisclaimerTitle: "Unofficial fan project",
    legalDisclaimerBody: disclaimer,
    artwork: LauncherArtwork(
      backgroundResource: "gw2-background.webp",
      logoResource: "gw2-logo.png",
      backgroundRect: CGRect(x: 0, y: 0, width: 1100, height: 700),
      logoBox: CGSize(width: 216, height: 92),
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
      LauncherLicenseSpec(id: "barlow-condensed", title: "Barlow Condensed", subtitle: "SIL Open Font License 1.1",
                          filenames: ["fonts/BarlowCondensed-OFL.txt"]),
      LauncherLicenseSpec(id: "cinzel", title: "Cinzel", subtitle: "SIL Open Font License 1.1", filenames: ["fonts/Cinzel-OFL.txt"]),
      LauncherLicenseSpec(id: "marcellus", title: "Marcellus", subtitle: "SIL Open Font License 1.1",
                          filenames: ["fonts/Marcellus-OFL.txt"]),
      LauncherLicenseSpec(id: "alegreya-sans", title: "Alegreya Sans", subtitle: "SIL Open Font License 1.1",
                          filenames: ["fonts/AlegreyaSans-OFL.txt"]),
      LauncherLicenseSpec(id: "lucide", title: "Lucide", subtitle: "ISC License", filenames: ["lucide/LICENSE.txt"]),
    ]
    // (listed when the build has them: prebuilt/'s components)
    let licenses = Kit.resources.appendingPathComponent("Licenses")
    let components = [
      LauncherLicenseSpec(id: "mullion", title: "Mullion", subtitle: "LGPL 2.1 or later", filenames: ["mullion/LICENSE"]),
      LauncherLicenseSpec(id: "mullion-notices", title: "Mullion notices", subtitle: "Code Mullion includes",
                          filenames: ["mullion/NOTICES"]),
      LauncherLicenseSpec(id: "wine", title: "Wine ntdll", subtitle: "LGPL 2.1 or later", filenames: ["wine/COPYING.LIB"]),
      LauncherLicenseSpec(id: "macdrv", title: "Wine Mac driver", subtitle: "LGPL 2.1 or later", filenames: ["macdrv/COPYING.LIB"]),
      LauncherLicenseSpec(id: "mmdevapi", title: "Wine mmdevapi", subtitle: "LGPL 2.1 or later", filenames: ["mmdevapi/COPYING.LIB"]),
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
