import SwiftUI

enum GW2 {
  // gw2om.sh's APP_NAME and APP_FOLDER (docs/adr/0018)
  static let appName = "GW2 on Mac"
  static let appFolder = "GW2 on Mac arm64"
  static let logFolder = "~/Library/Logs/" + appFolder
  static let discord = URL(string: "https://discord.gg/AnV3fZWz2b")!
  static let website = URL(string: "https://gw2onmac.com")!
  static let onmac = URL(string: "https://onmac.io")!
  static let disclaimer = "Not made, endorsed or supported by ArenaNet or NCSOFT. Guild Wars 2 is a trademark of NCSOFT Corporation."
}

extension LauncherPalette {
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
    buttonText: .white,
    buttonStroke: Color(rgba: 0xFF907D90),
    buttonShadow: Color(rgba: 0x991E143D),
    toggleOn: Color(rgba: 0xC42A1EFF),
    good: Color(rgba: 0x76D698FF),
    warning: Color(rgba: 0xFFBE69FF),
    danger: Color(rgba: 0xFF6556FF),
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
  // repository: where the release notes come from. Nothing in the window links to it.
  static let gw2 = LauncherProfile(
    key: "gw2", gameID: nil, displayName: GW2.appName, releasePrefix: "v",
    repository: "jdrly/gw2-on-mac", footerDomain: "gw2onmac.com", footerAttribution: "Jan Drlý",
    legalDisclaimerTitle: "Unofficial fan project", legalDisclaimerBody: GW2.disclaimer,
    artwork: LauncherArtwork(
      backgroundResource: "gw2-background.jpg", logoResource: "gw2-logo.png",
      backgroundRect: CGRect(x: -20, y: 0, width: 1120, height: 700),
      logoBox: CGSize(width: 364, height: 175), logoCropRect: nil
    ),
    palette: .gw2,
    discordLinks: [
      .init(id: "discord", title: "Discord", url: GW2.discord, symbolName: "messages-square", actionLabel: "Join"),
    ],
    websiteLinks: [
      .init(id: "website", title: "gw2onmac.com", url: GW2.website, symbolName: "globe", actionLabel: "Visit"),
      .init(id: "onmac", title: "onmac.io", url: GW2.onmac, symbolName: "globe", actionLabel: "Visit"),
    ]
  )
}

extension LauncherLegalModel {
  @MainActor static let gw2: LauncherLegalModel = {
    let bundled: [LauncherLicenseSpec] = [
      .init(id: "gw2-on-mac", title: GW2.appName, subtitle: "zlib License", filenames: ["GW2-on-Mac-LICENSE.txt"]),
      .init(id: "third-party", title: "Third-party notices", subtitle: "What the app bundles and downloads",
            filenames: ["THIRD_PARTY_NOTICES.md"]),
      .init(id: "onmac-kit", title: "Launcher kit", subtitle: "MIT License", filenames: ["onmac-kit/LICENSE"]),
      .init(id: "sparkle", title: "Sparkle", subtitle: "MIT License", filenames: ["sparkle/LICENSE"]),
      .init(id: "barlow-condensed", title: "Barlow Condensed", subtitle: "SIL Open Font License 1.1",
            filenames: ["fonts/BarlowCondensed-OFL.txt"]),
      .init(id: "inter", title: "Inter", subtitle: "SIL Open Font License 1.1", filenames: ["fonts/Inter-OFL.txt"]),
      .init(id: "lucide", title: "Lucide", subtitle: "ISC and MIT licenses", filenames: ["icons/Lucide-LICENSE.txt"]),
      .init(id: "tabler", title: "Tabler Icons", subtitle: "MIT License", filenames: ["icons/Tabler-LICENSE.txt"]),
      .init(id: "phosphor", title: "Phosphor Icons", subtitle: "MIT License", filenames: ["icons/Phosphor-LICENSE.txt"]),
    ]
    // prebuilt/'s components: listed when the build has them
    let components: [LauncherLicenseSpec] = [
      .init(id: "mullion", title: "Mullion", subtitle: "LGPL 2.1 or later", filenames: ["mullion/LICENSE"]),
      .init(id: "mullion-notices", title: "Mullion notices", subtitle: "Code Mullion includes", filenames: ["mullion/NOTICES"]),
      .init(id: "wine", title: "Wine ntdll", subtitle: "LGPL 2.1 or later", filenames: ["wine/COPYING.LIB"]),
      .init(id: "macdrv", title: "Wine Mac driver", subtitle: "LGPL 2.1 or later", filenames: ["macdrv/COPYING.LIB"]),
      .init(id: "dwrite", title: "Wine DirectWrite", subtitle: "LGPL 2.1 or later", filenames: ["dwrite/COPYING.LIB"]),
      .init(id: "gw2steamclient", title: "Wine gw2steamclient", subtitle: "LGPL 2.1 or later",
            filenames: ["gw2steamclient/COPYING.LIB"]),
      .init(id: "fex", title: "FEX", subtitle: "MIT License", filenames: ["fex/LICENSE"]),
      .init(id: "fex-notices", title: "FEX notices", subtitle: "Code FEX includes", filenames: ["fex/NOTICES"]),
      .init(id: "kosmickrisp", title: "KosmicKrisp", subtitle: "MIT and other licenses", filenames: ["kosmickrisp/LICENSE.rst"]),
    ]
    let folder = Kit.resources.appendingPathComponent("Licenses")
    let present = components.filter { spec in
      spec.filenames.contains { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
    }
    return .init(sectionTitle: "Disclaimer", notices: LauncherLicenseLoader.loadNotices(specs: bundled + present))
  }()
}
