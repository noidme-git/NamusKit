import Foundation
import Testing
@testable import NamusKitChatsUI

// MARK: - What logs, and what doesn't

extension LogCoverageTests {
    @Test("Every category is the kit's, or a part of it")
    func categoriesAreTheKits() {
        for category in LogCoverage.categories.values.flatMap(\.self) {
            #expect(category.wholeMatch(of: /chats-ui(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }

    @Test("Every type that logs sets, in its sources, the categories the table gives it")
    func everyCategoryIsTheOneItsSourcesSet() throws {
        for (file, categories) in LogCoverage.categories {
            let source = try PublicTypes.sourceText(ofFile: file, inKit: "NamusKitChatsUI")
            for category in categories {
                #expect(source.contains(".category = \"\(category)\""), "\(file) doesn't write under \(category)")
            }
        }
    }

    @Test("Atoms and molecules are value code, which doesn't log")
    func valueCodeDoesntLog() throws {
        for file in try PublicTypes.sourceFiles(inKit: "NamusKitChatsUI", level: "Atoms")
            + PublicTypes.sourceFiles(inKit: "NamusKitChatsUI", level: "Molecules") {
            let source = try PublicTypes.sourceText(ofFile: file, inKit: "NamusKitChatsUI")
            let logs = source.contains(/\bLog\b|\blog\.(debug|info|notice|warning|error|write)\(/)
            #expect(!logs, "\(file) logs")
        }
    }

    @Test("Every organism either logs or is listed with the reason it doesn't")
    func everyOrganismIsAccountedFor() throws {
        for file in try PublicTypes.sourceFiles(inKit: "NamusKitChatsUI", level: "Organisms") {
            let source = try PublicTypes.sourceText(ofFile: file, inKit: "NamusKitChatsUI")
            let logs = source.contains(/\b(?:log|[a-z]+Log)\.(debug|info|notice|warning|error|write)\(/)
            #expect(logs != (LogCoverage.silentOrganisms[file] != nil), "\(file)")
        }
    }

    @Test("Every public type either logs or is listed with the reason it doesn't")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitChatsUI")
        let logging: Set = ["InboxModel"]
        #expect(declared == logging.union(LogCoverage.silentTypes.keys))
    }
}

/// What this kit's logging covers: the files of the types that log, with the categories each writes under, and the
/// public types that don't, each with its reason.
enum LogCoverage {
    /// The source files, relative to the kit's sources, of the types that log, and the categories each writes under.
    static let categories: [String: [String]] = [
        "Organisms/InboxModel.swift": ["chats-ui", "chats-ui.search"],
        "Organisms/PreferenceStore.swift": ["chats-ui.preferences"]
    ]

    /// The organisms, by their files, that don't log, and why.
    static let silentOrganisms: [String: String] = [
        "Organisms/IndexMessageSearch.swift": "Passes each search to NamusKitSearch's index, which logs it."
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "InboxRow": "A value the model makes; the model logs a conversation by its ID, redacted.",
        "InboxFilter": "A value: the model logs the filter shown by its name, never a folder's.",
        "InboxFolder": "A value whose name is the person's: the model logs a folder by its ID, redacted.",
        "InboxPolicy": "A value of the app's choices, read by the model, which logs what they decide.",
        "InboxError": "A value: the error the model throws, after logging the refusal or the failure.",
        "MessagePreview": "Pure value code from a message, whose words are personal: never logged.",
        "InboxSearchResults": "A value: the model logs how many conversations and messages a search found.",
        "ConversationMatch": "A value of what a search found, whose name is personal.",
        "MessageMatch": "A value of what a search found, whose words are personal.",
        "InboxService": "The app's seam: the app's service logs its own work; the model logs each call's failure.",
        "InboxDirectory": "The app's seam, read as the rows are made, whose names are personal: never logged.",
        "InboxPerson": "A value of how a person shows, whose name is personal: never logged.",
        "InboxGroup": "A value of how a group shows, whose name and members are personal: never logged.",
        "MessageSearch": "The app's seam: the app's search logs its own work; the model logs a failed search.",
        "MessageSearchResult": "A value of what a search found, whose words are personal.",
        "MessageDocument": "Pure value code from a message, whose words are personal: never logged.",
        "IndexMessageSearch": "Passes each search to NamusKitSearch's index, which logs it."
    ]
}
