import Foundation
import Testing

/// KITS.md's rule that a shared type name has one owner, checked on every test run: no two kits declare one public
/// type name, and none takes a name Swift, Swift Testing or Apple's frameworks declare where the kits are used, so an
/// app or a test that imports them never meets two types with one name.
///
/// The check reads every kit's sources, so it sits with the highest level.
struct PublicNameTests {
    /// Clashes whose rename hasn't merged yet, with the kits that declare each name. Delete one as its rename merges:
    /// a test below fails once a listed clash is gone, so the list can't outlive the rename.
    static let renamesInProgress: [String: Set<String>] = [
        // The app kit's capability and the language's: the language's gets a role name of its own, held with the
        // language.
        "Capability": ["NamusKitApp", "NamusKitLanguage"],
        // Listings' own decision, which moves onto Moderation's, the one for any app, and is deleted there.
        "ModerationDecision": ["NamusKitListings", "NamusKitModeration"]
    ]

    /// Every kit's public types, read from the package's sources.
    static func declared() throws -> [String: Set<String>] {
        try PublicNames.declared(in: PackageLayoutTests.root.appending(path: "Sources"))
    }

    // MARK: The package

    @Test("No two kits declare one public type name, and none takes a name the platform declares")
    func oneOwnerPerName() throws {
        let clashes = PublicNames.clashes(in: try Self.declared())
        for (name, kits) in clashes.sorted(by: { $0.key < $1.key }) where Self.renamesInProgress[name] != kits {
            Issue.record("\(name) is declared by \(kits.sorted().joined(separator: " and "))")
        }
    }

    @Test("A clash listed as being renamed is still there")
    func renamesInProgressAreUnfinished() throws {
        let clashes = PublicNames.clashes(in: try Self.declared())
        for (name, kits) in Self.renamesInProgress.sorted(by: { $0.key < $1.key }) {
            #expect(clashes[name] == kits, "\(name) clashes no more as listed: remove it from renamesInProgress")
        }
    }

    // MARK: The check

    @Test("Names each declared by one kit, none the platform's, don't clash")
    func distinctNames() {
        let declared: [String: Set<String>] = ["KitA": ["Route", "Theme"], "KitB": ["NetworkRoute"]]
        #expect(PublicNames.clashes(in: declared).isEmpty)
    }

    @Test("A name two kits declare clashes, with both kits named")
    func sharedName() {
        let declared: [String: Set<String>] = ["KitA": ["AudioRoute"], "KitB": ["AudioRoute", "Other"], "KitC": []]
        #expect(PublicNames.clashes(in: declared) == ["AudioRoute": ["KitA", "KitB"]])
    }

    @Test("A name the platform declares clashes, even in one kit")
    func platformName() {
        let declared: [String: Set<String>] = ["KitA": ["Attachment", "Task"], "KitB": ["Message"]]
        #expect(PublicNames.clashes(in: declared) == ["Attachment": ["KitA"], "Task": ["KitA"]])
    }

    @Test("Public types are read at the top level of a kit's files; nested and internal ones aren't")
    func readsDeclarations() {
        let source = """
            public struct Value: Sendable {
                public enum Kind { case one }
            }
            public final class Service {}
            public indirect enum Tree {}
            public protocol Store {}
            public actor Queue {}
            struct Hidden {}
            """
        #expect(PublicNames.declarations(in: source) == ["Value", "Service", "Tree", "Store", "Queue"])
    }
}

/// The public type names each kit declares, and where two owners meet.
enum PublicNames {
    /// Names Swift, Swift Testing, SwiftUI and Foundation declare that a file importing a kit beside them would meet:
    /// a kit's type of the same name makes each use there ambiguous.
    static let platformNames: Set<String> = [
        // Swift Testing
        "Attachment", "Bug", "Comment", "Confirmation", "Expectation", "Issue", "SourceLocation", "Tag", "Test",
        "Trait",
        // SwiftUI
        "Animation", "Button", "Color", "Font", "Form", "Gradient", "Group", "Image", "Label", "Layout", "Link",
        "List", "Menu", "Picker", "Section", "Shape", "Text", "Toggle", "Transaction", "View",
        // Swift, Foundation and the system's logging
        "Clock", "Data", "Date", "Duration", "Logger", "Notification", "Result", "Task", "Timer", "URL"
    ]

    /// The public types declared at the top level of each kit's Swift files, by kit, for the kits in `sources`.
    static func declared(in sources: URL) throws -> [String: Set<String>] {
        var declared: [String: Set<String>] = [:]
        for kit in try PackageLayout.folders(in: sources) {
            let folder = sources.appending(path: kit)
            let paths = try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false))
            var names: Set<String> = []
            for path in paths where path.hasSuffix(".swift") {
                let text = try String(contentsOf: folder.appending(path: path), encoding: .utf8)
                names.formUnion(declarations(in: text))
            }
            declared[kit] = names
        }
        return declared
    }

    /// The public types `source` declares at the top level, in order.
    static func declarations(in source: String) -> [String] {
        let declaration = /^public (?:(?:final|indirect) )*(?:struct|enum|class|actor|protocol|typealias) (\w+)/
        return source.matches(of: declaration.anchorsMatchLineEndings()).map { String($0.output.1) }
    }

    /// The names that clash in `declared`, with the kits that declare each: a name more than one kit declares, or one
    /// the platform declares.
    static func clashes(in declared: [String: Set<String>]) -> [String: Set<String>] {
        var owners: [String: Set<String>] = [:]
        for (kit, names) in declared {
            for name in names {
                owners[name, default: []].insert(kit)
            }
        }
        return owners.filter { name, kits in kits.count > 1 || platformNames.contains(name) }
    }
}
