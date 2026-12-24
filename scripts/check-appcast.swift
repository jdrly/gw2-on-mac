// Checks an appcast against the files it points to and the app's public EdDSA key, the way
// Sparkle will: every enclosure (full update and deltas) must name a file in <dir> with that
// length and a valid sparkle:edSignature for SUPublicEDKey. Used by scripts/release.sh.
//
//   swift scripts/check-appcast.swift <appcast.xml> <dir> <SUPublicEDKey> <URL prefix>
//
// The feed has one item, this line's release, whose files are at <URL prefix>, or a second one after
// it, the 0.1.x release for macOS 26 (docs/adr/0052). With two, each macOS must get exactly one of
// them, and the versions must lead from 0.2.4 to 0.1.x and from there to this line.
import CryptoKit
import Foundation

let args = CommandLine.arguments
guard args.count == 5 else {
    FileHandle.standardError.write("usage: check-appcast.swift <appcast.xml> <dir> <SUPublicEDKey> <URL prefix>\n".data(using: .utf8)!)
    exit(2)
}
let dir = URL(fileURLWithPath: args[2], isDirectory: true)
guard let keyData = Data(base64Encoded: args[3]),
      let parsedKey = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData) else {
    print("check-appcast: SUPublicEDKey is not a valid Ed25519 public key")
    exit(1)
}
let key = parsedKey  // (a global, which a guard's own name isn't)
var failures = 0
func fail(_ message: String) {
    print("FAIL  \(message)")
    failures += 1
}

/// A dotted version as four numbers (a missing part is 0, as Sparkle compares them), so that
/// 27.0 is 27.0.0.
struct Version: Comparable {
    let parts: [Int]
    init?(_ text: String) {
        let fields = text.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = fields.compactMap { $0.allSatisfy { "0"..."9" ~= $0 } ? Int($0) : nil }
        guard numbers.count == fields.count, numbers.count <= 4 else { return nil }
        parts = numbers + Array(repeating: 0, count: 4 - numbers.count)
    }
    static func < (a: Version, b: Version) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
}
let last02 = Version("0.2.4")!, first03 = Version("0.3.0")!
/// Whether a bundle version is 0.1.x's: its own before 0.1.5, and 0.2.Z above 0.2.4 from there.
func isCompanionLine(_ v: Version) -> Bool { v < Version("0.2.0")! || (last02 < v && v < first03) }

func attribute(_ element: XMLElement, _ name: String) -> String? {
    element.attributes?.first { $0.name == name || $0.localName == name }?.stringValue
}

struct Item {
    let name: String
    let shortVersion: String
    let version, minimum: Version
    let maximum: Version?
    let full: XMLElement
    let deltas: [XMLElement]

    /// nil, with the reasons printed, for an item Sparkle couldn't use as this feed means it.
    init?(_ element: XMLElement, name: String) {
        self.name = name
        let before = failures
        // (by qualified name: macOS's XPath finds none of them by local-name() and namespace-uri())
        func children(_ parent: XMLElement, _ name: String) -> [XMLElement] {
            (parent.children ?? []).compactMap { $0 as? XMLElement }.filter { $0.name == name }
        }
        func values(_ tag: String) -> [String] { children(element, "sparkle:\(tag)").map { $0.stringValue ?? "" } }
        func one(_ tag: String) -> Version? {
            let found = values(tag)
            guard found.count == 1, let version = Version(found[0]) else {
                fail("\(name): needs one sparkle:\(tag) with a version, has \(found)")
                return nil
            }
            return version
        }
        let shortVersions = values("shortVersionString")
        if shortVersions.count != 1 { fail("\(name): needs one sparkle:shortVersionString, has \(shortVersions)") }
        let version = one("version"), minimum = one("minimumSystemVersion")
        maximum = values("maximumSystemVersion").isEmpty ? nil : one("maximumSystemVersion")
        let fulls = children(element, "enclosure")
        if fulls.count != 1 { fail("\(name): needs one full update, has \(fulls.count)") }
        deltas = children(element, "sparkle:deltas").flatMap { children($0, "enclosure") }
        guard failures == before, let version, let minimum else { return nil }
        shortVersion = shortVersions[0]
        self.version = version
        self.minimum = minimum
        full = fulls[0]
    }

    func check(enclosuresAt prefix: String) {
        check(full, at: prefix + "GW2-on-Mac-\(shortVersion).dmg")
        for delta in deltas {
            let file = attribute(delta, "url").flatMap(URL.init(string:))?.lastPathComponent ?? ""
            // (<dir> has the other release's files too)
            if !file.hasPrefix("GW2-on-Mac-\(shortVersion)-from-") { fail("\(name): \(file) isn't a delta of \(shortVersion)") }
            check(delta, at: prefix + file)
        }
    }

    /// A delta only within a line: across the two, everybody downloads the DMG.
    func checkDeltas(fromCompanionLine: Bool) {
        for delta in deltas {
            let from = attribute(delta, "sparkle:deltaFrom") ?? ""
            if Version(from).map(isCompanionLine) != fromCompanionLine {
                fail("\(name): has a delta from \(from), which is the other line's")
            }
        }
    }

    private func check(_ enclosure: XMLElement, at expected: String) {
        guard let address = attribute(enclosure, "url"), let url = URL(string: address),
              let length = attribute(enclosure, "length").flatMap(Int.init),
              let signature = attribute(enclosure, "sparkle:edSignature").flatMap({ Data(base64Encoded: $0) }) else {
            fail("\(name): enclosure without url, length or sparkle:edSignature: \(enclosure.xmlString)")
            return
        }
        let file = url.lastPathComponent
        if address != expected {
            fail("\(name): \(address) should be \(expected)")
        } else if let data = try? Data(contentsOf: dir.appendingPathComponent(file), options: .mappedIfSafe) {
            if data.count != length {
                fail("\(file): \(data.count) bytes, the appcast says \(length)")
            } else if !key.isValidSignature(signature, for: data) {
                fail("\(file): sparkle:edSignature does not verify with SUPublicEDKey")
            } else {
                print("ok    \(file) (\(length) bytes, signature valid) <- \(address)")
            }
        } else {
            fail("\(file): not in \(dir.path)")
        }
    }
}

let doc = try XMLDocument(contentsOf: URL(fileURLWithPath: args[1]), options: [])
let elements = try doc.nodes(forXPath: "/rss/channel/item").compactMap { $0 as? XMLElement }
guard elements.count == 1 || elements.count == 2 else {
    print("FAIL  the appcast needs one or two items, has \(elements.count)")
    exit(1)
}
let primary = Item(elements[0], name: "item 1")
primary?.check(enclosuresAt: args[4])
if let primary {
    if primary.maximum != nil { fail("item 1: has a sparkle:maximumSystemVersion, so a newer macOS would get no update") }
    if Version(primary.shortVersion) != primary.version { fail("item 1: \(primary.shortVersion) has another sparkle:version") }
    if primary.version >= first03 { primary.checkDeltas(fromCompanionLine: false) }
}
if elements.count == 2 {
    let companion = Item(elements[1], name: "item 2")
    if let companion {
        companion.check(enclosuresAt: "https://github.com/jdrly/gw2-on-mac/releases/download/v\(companion.shortVersion)/")
        companion.checkDeltas(fromCompanionLine: true)
        // 0.1.Z has the bundle version 0.2.Z (main's docs/adr/0048)
        if !companion.shortVersion.hasPrefix("0.1.") ||
            Version("0.2." + companion.shortVersion.dropFirst(4)) != companion.version {
            fail("item 2: \(companion.shortVersion) isn't a 0.1.Z with the sparkle:version 0.2.Z")
        }
        if companion.version <= last02 { fail("item 2: its sparkle:version isn't above 0.2.4, so no 0.2.4 would take it") }
        if companion.minimum != Version("26.0.0")! || companion.maximum != Version("26.99.99")! {
            fail("item 2: needs sparkle:minimumSystemVersion 26.0.0 and sparkle:maximumSystemVersion 26.99.99")
        }
    }
    if let primary {
        if primary.version < first03 { fail("item 1: its sparkle:version is below 0.3.0") }
        if primary.minimum < Version("27.0.0")! { fail("item 1: its sparkle:minimumSystemVersion is below 27.0.0") }
    }
    if let primary, let companion {
        if companion.version >= primary.version { fail("item 2's sparkle:version isn't below item 1's") }
        if companion.maximum.map({ $0 >= primary.minimum }) ?? true { fail("the two items' macOS ranges overlap") }
    }
}
exit(failures == 0 ? 0 : 1)
