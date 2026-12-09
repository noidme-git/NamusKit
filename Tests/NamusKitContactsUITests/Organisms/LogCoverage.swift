import Foundation
import Testing
@testable import NamusKitContactsUI

// MARK: - What logs, and what doesn't

extension LogCoverageTests {
    @Test("Every category is the kit's, or a part of it")
    func categoriesAreTheKits() {
        for category in LogCoverage.categories.values.flatMap(\.self) {
            #expect(category.wholeMatch(of: /contacts-ui(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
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

    @Test("Only the models set a category; the parts they share write under their owner's")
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

    @Test("Every organism logs, or is listed with the reason it doesn't")
    func everyOrganismIsAccountedFor() throws {
        for file in try PublicTypes.sourceFiles(level: "Organisms") {
            let source = try PublicTypes.sourceText(ofFile: file)
            let logs = source.contains(/\b(?:log|[a-z]+Log)\.(debug|info|notice|warning|error|write)\(|\bwrite\(/)
            #expect(logs != (LogCoverage.silentOrganisms[file] != nil), "\(file)")
        }
    }

    @Test("Every public type either logs or is listed with the reason it doesn't")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared()
        let logging: Set = ["ContactListModel", "ContactProfileModel", "InviteModel"]
        #expect(declared == logging.union(LogCoverage.silentTypes.keys))
    }
}

/// What this kit's logging covers: the files of the models, with the category each writes under; the organisms that
/// write under their owner's; and the public types that don't log, each with its reason.
enum LogCoverage {
    /// The source files, relative to the kit's sources, of the models, and the categories each writes under. Their
    /// extensions write under the same.
    static let categories: [String: [String]] = [
        "Organisms/ContactListModel.swift": ["contacts-ui.list"],
        "Organisms/ContactProfileModel.swift": ["contacts-ui.profile"],
        "Organisms/InviteModel.swift": ["contacts-ui.invites"]
    ]

    /// The organisms that write under the category of the model that owns them, and why.
    static let ownersCategory: [String: String] = [
        "Organisms/SnapshotFeed.swift": "Each model's own feed, made with the model's log.",
        "Organisms/MessageHandoff.swift": "Each model's own hand-off to delivery, made with the model's log.",
        "Organisms/PersonActions.swift": "The list's and the profile's shared actions, made with the model's log.",
        "Organisms/RequestExpiryWait.swift": "The list's and the profile's wait for expiry, made with the model's log.",
        "Organisms/Log+Refusals.swift": "Writes a model's refusals and failures through the model's own log."
    ]

    /// The organisms, by their files, that don't log, and why.
    static let silentOrganisms: [String: String] = [
        "Organisms/ContactListModel+Actions.swift":
            "Each action is the shared PersonActions', which logs it under the list's category.",
        "Organisms/InMemoryMuteStore.swift": "A stand-in for previews and tests, silent like NamusKitTesting's fakes.",
        "Organisms/InMemoryContactMessageDelivery.swift":
            "A stand-in for previews and tests, silent like NamusKitTesting's fakes; the models log handing over."
    ]

    /// The entries no test drives, and why.
    static let undrivenEntries: [String: String] = [
        "Couldn't make an invite": """
            Signing an invite with a valid Ed25519 key doesn't fail, and an Identity can't be made with an invalid one.
            """
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "PersonSummary": "A value the models make; they log a person by their fingerprint, redacted.",
        "ContactSection": "A value whose title is a name's initial: the list logs only how many sections it shows.",
        "SafetyNotice": "A value naming a contact: the models log only whether a person has one.",
        "ContactCard": "A value and its codec: the models log sharing and taking a card, by its fingerprint, redacted.",
        "InviteLink": "A value holding a link anyone can use: the invite model logs its ID, redacted.",
        "InviteLinkState": "A value: the invite model logs making a link and its expiry.",
        "ReceivedInvite": "A value: the invite model logs receiving it, by who it's from, redacted.",
        "ContactsUIError": "A value: the error the models throw, after logging the refusal or the failure.",
        "ContactListPolicy": "A value of the app's choices: the list logs its sorting and grouping when it changes.",
        "ContactProfilePolicy": "A value of the app's choices: the profile logs it when it changes.",
        "InvitePolicy": "A value of the app's choices: the invite model logs it when it changes.",
        "ContactMessageDelivery": "The app's seam: the models log handing over to it, and its failures.",
        "MuteStore": "The app's seam: the profile logs reading, setting and failing mutes through it.",
        "InMemoryMuteStore": "A stand-in for previews and tests: the profile logs what it reads and sets.",
        "InMemoryContactMessageDelivery": "A stand-in for previews and tests: the models log what they hand over."
    ]
}
