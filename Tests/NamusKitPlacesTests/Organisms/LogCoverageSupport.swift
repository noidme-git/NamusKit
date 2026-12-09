import Foundation
import NamusKitCore
import Testing

// What the log coverage tests share: entries as a test expects them, checks on what was written, and the public types
// read from the kit's files.

extension LogCoverageTests {
    /// One entry as a test expects it.
    struct Written: Equatable, CustomStringConvertible {
        let level: LogLevel
        let category: String
        let message: String

        init(_ level: LogLevel, _ category: String, _ message: String) {
            self.level = level
            self.category = category
            self.message = message
        }

        init(_ entry: LogEntry) {
            self.init(entry.level, entry.category, entry.message)
        }

        var description: String {
            "\(level) \(category) \(message)"
        }
    }

    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Expects the test to have logged, every entry to be under one of the kit's categories, and no message to show a
    /// coordinate, a geohash or a geofence's identifier.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        let categories = Set(LogCoverage.categories.values)
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        for entry in entries {
            #expect(categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            for text in personal {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}

/// The public types a kit declares at the top level of its sources, read from the files, so a new type can't go
/// unaccounted for. Nested types belong to the type they're declared in.
enum PublicTypes {
    /// The package's root, four folders up from this file.
    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // Organisms
        .deletingLastPathComponent() // NamusKitPlacesTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent()

    /// The names of the public types declared at the top level of `kit`'s Swift files.
    static func declared(inKit kit: String) throws -> Set<String> {
        let folder = root.appending(path: "Sources").appending(path: kit)
        let declaration = /^public (?:final )?(?:struct|enum|class|actor|protocol) (\w+)/.anchorsMatchLineEndings()
        var names: Set<String> = []
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false))
        where path.hasSuffix(".swift") {
            let text = try String(contentsOf: folder.appending(path: path), encoding: .utf8)
            for match in text.matches(of: declaration) {
                names.insert(String(match.output.1))
            }
        }
        return names
    }
}
