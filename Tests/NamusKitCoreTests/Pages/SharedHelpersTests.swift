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

    @Test("No kit but Core declares a copy of a helper Core shares")
    func oneOwner() throws {
        let sources = Self.root.appending(path: "Sources")
        var copies: [String] = []
        let kits = try FileManager.default.contentsOfDirectory(atPath: sources.path(percentEncoded: false))
        for kit in kits.sorted() where kit != "NamusKitCore" {
            let folder = sources.appending(path: kit)
            guard let paths = FileManager.default.subpaths(atPath: folder.path(percentEncoded: false)) else { continue }
            for path in paths.sorted() where path.hasSuffix(".swift") {
                let source = try String(contentsOf: folder.appending(path: path), encoding: .utf8)
                copies += SharedHelpers.copies(in: source).map { "\(kit)/\(path):\($0)" }
            }
        }
        #expect(copies == [])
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
}

/// What declares a copy of a helper NamusKitCore shares.
enum SharedHelpers {
    /// The names Core's shared helpers declare.
    static let names = ["StateBroadcast", "OwnedTasks"]

    /// A declaration of a type Core shares.
    static var declaration: Regex<Substring> {
        /\b(?:class|struct|enum|actor)\s+(?:StateBroadcast|OwnedTasks)\b/
    }

    /// The numbers of the lines in `source` that declare a copy, outside comments.
    static func copies(in source: String) -> [Int] {
        guard names.contains(where: source.contains) else { return [] }
        return source.split(separator: "\n", omittingEmptySubsequences: false).enumerated().compactMap { index, line in
            let code = line.split(separator: "//", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
            return code.contains(declaration) ? index + 1 : nil
        }
    }
}
