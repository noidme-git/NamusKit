import Foundation
import Testing
@testable import NamusKitPlacesUI

// MARK: - What logs, and what doesn't

extension LogCoverageTests {
    @Test("Every category is the kit's, or a part of it")
    func categoriesAreTheKits() {
        for category in LogCoverage.categories.values.flatMap(\.self) {
            #expect(category.wholeMatch(of: /places-ui(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }

    @Test("Every model sets, in its sources, the category the table gives it")
    func everyCategoryIsTheOneItsSourcesSet() throws {
        for (file, categories) in LogCoverage.categories {
            let source = try PublicTypes.sourceText(ofFile: file)
            for category in categories {
                #expect(source.contains(".category = \"\(category)\""), "\(file) doesn't write under \(category)")
            }
        }
    }

    @Test("Only the models set a category; the parts they own write under their owner's")
    func onlyModelsSetCategories() throws {
        for file in try PublicTypes.sourceFiles() where LogCoverage.categories[file] == nil {
            let source = try PublicTypes.sourceText(ofFile: file)
            #expect(source.contains(".category =") == false, "\(file) sets a category of its own")
        }
        for file in LogCoverage.ownersCategory.keys {
            #expect(try PublicTypes.sourceFiles(level: "Organisms").contains(file), "\(file) isn't an organism")
        }
    }

    @Test("Atoms and molecules are value code, which doesn't log")
    func valueCodeDoesntLog() throws {
        for file in try PublicTypes.sourceFiles(level: "Atoms") + PublicTypes.sourceFiles(level: "Molecules") {
            let source = try PublicTypes.sourceText(ofFile: file)
            let logs = source.contains(/\bLog\b|\blog\.(debug|info|notice|warning|error|write)\(/)
            #expect(!logs, "\(file) logs")
        }
    }

    @Test("Every organism logs")
    func everyOrganismLogs() throws {
        for file in try PublicTypes.sourceFiles(level: "Organisms") {
            let source = try PublicTypes.sourceText(ofFile: file)
            let logs = source.contains(/\blog\.(debug|info|notice|warning|error|write)\(/)
            #expect(logs, "\(file) doesn't log")
            #expect(
                LogCoverage.categories[file] != nil || LogCoverage.ownersCategory[file] != nil,
                "\(file) isn't in the table"
            )
        }
    }

    @Test("Every public type either logs or is listed with the reason it doesn't")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared()
        let logging: Set = ["PlacePickerModel", "LiveLocationModel", "NearbyChannelsModel"]
        #expect(declared == logging.union(LogCoverage.silentTypes.keys))
    }
}

/// What this kit's logging covers: the models' files with the category each writes under, the organisms that write
/// under their owner's, and the public types that don't log, each with its reason.
enum LogCoverage {
    /// The source files of the models, relative to the kit's sources, and the categories each writes under.
    static let categories: [String: [String]] = [
        "Organisms/PlacePickerModel.swift": ["places-ui.picker"],
        "Organisms/LiveLocationModel.swift": ["places-ui.sharing"],
        "Organisms/NearbyChannelsModel.swift": ["places-ui.channels"]
    ]

    /// The categories of NamusKitPlaces' services the models run with their log.
    static let placesCategories: Set = ["places", "places.sharing"]

    /// The organisms that write under the category of the model that owns them, and why.
    static let ownersCategory: [String: String] = [
        "Organisms/PlacePickerModel+Searching.swift": "The picker's searches, with its log.",
        "Organisms/LiveLocationModel+Sharing.swift": "The sharing model's starts, relaunches and views, with its log.",
        "Organisms/LiveLocationModel+Stopping.swift": "The sharing model's stops and Low Power Mode, with its log.",
        "Organisms/LiveLocationModel+Extending.swift": "The sharing model's extensions, with its log.",
        "Organisms/ShareRelay.swift": "Each share's relay to the sender, made with the sharing model's log.",
        "Organisms/ShareJournal.swift": "The sharing model's saved shares, made with its log."
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "Place": "A value the app's search gives: the picker logs picking one, by its identifier, redacted.",
        "PlaceChoice": "A value: the picker logs what was picked.",
        "PlaceSearch": "The app's seam: the picker logs each search, its results and its failures.",
        "LiveShareSender": "The app's seam: the sharing model's relays log each update handed over and failures.",
        "PlacesUIError": "A value: the error the models throw, after logging the refusal or the failure.",
        "ApproximateDistance": "Pure rounding: a distance is never logged.",
        "LiveShare": "A value the sharing model makes; it logs each change of phase, by the share's identifier.",
        "NearbyChannel": "A value naming a place: the channels model logs only how many and their length.",
        "SharingDurations": "A policy value: the sharing model logs the choices and refusals it decides.",
        "SharingRecipientPolicy": "A policy value: the sharing model logs the recipients it refuses.",
        "SharingStopPolicy": "A policy value: the sharing model logs the stops and removals it decides."
    ]
}

/// The kit's source files, read from the package, so a new public type or a file that starts logging can't go
/// unaccounted for. Nested types belong to the type they're declared in.
enum PublicTypes {
    /// The kit whose sources these are.
    static let kit = "NamusKitPlacesUI"

    /// The package's root, four folders up from this file.
    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // Organisms
        .deletingLastPathComponent() // NamusKitPlacesUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent()

    /// The names of the public types declared at the top level of the kit's Swift files.
    static func declared() throws -> Set<String> {
        let declaration = /^public (?:final )?(?:struct|enum|class|actor|protocol) (\w+)/.anchorsMatchLineEndings()
        var names: Set<String> = []
        for file in try sourceFiles() {
            let text = try sourceText(ofFile: file)
            names.formUnion(text.matches(of: declaration).map { String($0.output.1) })
        }
        return names
    }

    /// The Swift files of the kit's sources, relative to its folder, in `level` or in every level when nil.
    static func sourceFiles(level: String? = nil) throws -> [String] {
        let folder = root.appending(path: "Sources").appending(path: kit)
        return try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false))
            .filter { path in path.hasSuffix(".swift") && (level.map { path.hasPrefix("\($0)/") } ?? true) }
            .sorted()
    }

    /// The text of one of the kit's source files, by its path relative to the kit's folder, without its comments.
    static func sourceText(ofFile file: String) throws -> String {
        let url = root.appending(path: "Sources").appending(path: kit).appending(path: file)
        let text = try String(contentsOf: url, encoding: .utf8)
        return text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in line.firstRange(of: "//").map { line[..<$0.lowerBound] } ?? line }
            .joined(separator: "\n")
    }
}
