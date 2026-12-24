import Foundation
import Testing

/// The helpers kits share, checked on every test run: NamusKitCore owns each one, and no other kit declares a copy of
/// its own, so a fix made once reaches every kit and no two copies drift apart.
///
/// The check reads every kit's sources, so it sits with the highest level.
struct SharedHelpersTests {
    /// The package's root, four folders up from this file.
    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // Pages
        .deletingLastPathComponent() // NamusKitCoreTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent()

    /// Kits that still hold a copy, each to lose it with the next change to the kit: a test below fails once a listed
    /// kit holds none, so the list can't outlive the copy.
    static let copiesLeft: Set<String> = ["NamusKitLanguage"]

    @Test("No kit but Core declares a copy of a helper Core shares")
    func oneOwner() throws {
        let copies = try Self.copies().filter { !Self.copiesLeft.contains($0.kit) }.map(\.place)
        #expect(copies == [])
    }

    @Test("A kit listed as still holding a copy does hold one")
    func copiesLeftAreThere() throws {
        let kits = Set(try Self.copies().map(\.kit))
        for kit in Self.copiesLeft.sorted() {
            #expect(kits.contains(kit), "\(kit) holds no copy now: remove it from copiesLeft")
        }
    }

    @Test("The check finds a copy's declaration, and neither a use nor a mention in a comment")
    func findsDeclarationsOnly() {
        let source = """
            final class StateBroadcast<State: Sendable & Equatable>: Sendable {
            /// Hands the state to a StateBroadcast's streams.
            let broadcast = StateBroadcast<State>(.ready)
            """
        #expect(SharedHelpers.copies(in: source) == [1])
    }

    @Test("The check finds a copy of the latest-version reducer, and not a type built on it")
    func findsLatestVersionsCopies() {
        let source = """
            struct LatestVersions<Version: Versioned>: Sendable {
            struct CurrentItems {
                var latest: LatestVersions<Item>
            }
            """
        #expect(SharedHelpers.copies(in: source) == [1])
    }

    @Test("The check finds a conversion of a duration to a number, and not a number another type keeps")
    func findsDurationConversions() {
        let source = """
            extension Duration {
                // var hours: Double, in a comment
                var inSeconds: Double {
                    Double(components.seconds)
                }
            }

            struct Timer {
                var seconds: Double
            }
            """
        #expect(SharedHelpers.copies(in: source) == [3])
    }

    /// Every copy in a kit but Core, as the kit and the place it's declared.
    static func copies() throws -> [(kit: String, place: String)] {
        let sources = root.appending(path: "Sources")
        var copies: [(kit: String, place: String)] = []
        let kits = try FileManager.default.contentsOfDirectory(atPath: sources.path(percentEncoded: false))
        for kit in kits.sorted() where kit != "NamusKitCore" {
            let folder = sources.appending(path: kit)
            guard let paths = FileManager.default.subpaths(atPath: folder.path(percentEncoded: false)) else { continue }
            for path in paths.sorted() where path.hasSuffix(".swift") {
                let source = try String(contentsOf: folder.appending(path: path), encoding: .utf8)
                copies += SharedHelpers.copies(in: source).map { (kit, "\(kit)/\(path):\($0)") }
            }
        }
        return copies
    }
}

/// What declares a copy of a helper NamusKitCore shares: a type of its own, or a conversion of a `Duration` to a
/// number in an extension of `Duration`.
enum SharedHelpers {
    /// What a file holding a copy says, to skip the files that can't.
    static let names = ["StateBroadcast", "OwnedTasks", "LatestVersions", "extension Duration"]

    /// A declaration of a type Core shares.
    static var typeDeclaration: Regex<Substring> {
        /\b(?:class|struct|enum|actor)\s+(?:StateBroadcast|OwnedTasks|LatestVersions)\b/
    }

    /// A property that's a number, which in an extension of `Duration` converts it.
    static var numberProperty: Regex<(Substring, Substring)> {
        /\bvar\s+\w+\s*:\s*(Double|TimeInterval|Float|Int|Int64|UInt64)\b/
    }

    /// The numbers of the lines in `source` that declare a copy, outside comments.
    static func copies(in source: String) -> [Int] {
        guard names.contains(where: source.contains) else { return [] }
        var copies: [Int] = []
        var inDurationExtension = false
        for (index, line) in source.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let code = line.split(separator: "//", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
            if code.hasPrefix("extension Duration") {
                inDurationExtension = true
            } else if code.hasPrefix("}") {
                inDurationExtension = false
            }
            if code.contains(typeDeclaration) || (inDurationExtension && code.contains(numberProperty)) {
                copies.append(index + 1)
            }
        }
        return copies
    }
}
