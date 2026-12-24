import Foundation
import NamusKitChatUI
import Testing
@testable import NamusKitChatsUI

/// The person's pins, unread marks and folders, and their stored form.
struct InboxPreferencesTests {
    let ana = ConversationRecord.ID.direct(Cast.ana)
    let ben = ConversationRecord.ID.direct(Cast.ben)
    let team = ConversationRecord.ID.group("team")

    // MARK: Changes

    @Test func theLatestPinIsFirstAndAPinIsKeptOnce() {
        var preferences = InboxPreferences()
        preferences.pin(ana)
        preferences.pin(ben)
        preferences.pin(ana)
        #expect(preferences.pins == [ben, ana])
        preferences.unpin(ben)
        preferences.unpin(team)
        #expect(preferences.pins == [ana])
    }

    @Test func marksAreSetAndTakenOff() {
        var preferences = InboxPreferences()
        preferences.setUnreadMark(true, for: ana)
        #expect(preferences.unreadMarks == [ana])
        preferences.setUnreadMark(false, for: ana)
        #expect(preferences == InboxPreferences())
    }

    @Test func pinsOfSomeConversationsComeOffTogether() {
        var preferences = filled()
        preferences.pin(team)
        let unpinned = preferences.unpin([team, ana])
        #expect(unpinned == [team, ana])
        #expect(preferences.pins == [ben])
        #expect(preferences.unpin([team]).isEmpty)
    }

    @Test func pinsPastTheLimitAmongThoseShownComeOffTheEarliestFirst() {
        var preferences = InboxPreferences()
        preferences.pin(ana)
        preferences.pin(team)
        preferences.pin(ben)
        let trimmed = preferences.keepPins(atMost: 1, among: [ana, ben])
        #expect(trimmed == [ana])
        #expect(preferences.pins == [ben, team], "A pin that isn't shown stays")
        #expect(preferences.keepPins(atMost: -1, among: [ben]) == [ben])
    }

    @Test func foldersAreAddedChangedAndRemovedByTheirIDs() {
        var preferences = InboxPreferences()
        let folder = InboxFolder(name: "Family", conversations: [ana])
        preferences.add(folder)
        let isRenamed = preferences.changeFolder(folder.id) { $0.name = "Home" }
        #expect(isRenamed)
        #expect(preferences.folders.first?.name == "Home")
        let isLostRenamed = preferences.changeFolder(UUID()) { $0.name = "Lost" }
        #expect(!isLostRenamed)
        let isLostRemoved = preferences.removeFolder(UUID())
        #expect(!isLostRemoved)
        let isRemoved = preferences.removeFolder(folder.id)
        #expect(isRemoved)
        #expect(preferences.folders.isEmpty)
    }

    @Test func forgettingAConversationTakesItOutOfEverything() {
        var preferences = filled()
        preferences.forget(ana)
        #expect(!preferences.pins.contains(ana))
        #expect(!preferences.unreadMarks.contains(ana))
        #expect(preferences.folders.first?.conversations == [ben])
        #expect(preferences.folders.count == 1)
    }

    @Test func keepingOnlyTheConversationsThatExistSaysWhetherItChangedAnything() {
        var preferences = filled()
        let keptEverything = preferences.keepOnly([ana, ben, team])
        #expect(!keptEverything)
        let forgotAna = preferences.keepOnly([ben])
        #expect(forgotAna)
        #expect(preferences.pins == [ben])
        #expect(preferences.unreadMarks.isEmpty)
        #expect(preferences.folders.first?.conversations == [ben])
    }

    /// The ID of the folder ``filled()`` makes: fixed, so its stored form is too.
    let familyID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))

    /// Preferences with something in each part.
    func filled() -> InboxPreferences {
        var preferences = InboxPreferences()
        preferences.pin(ana)
        preferences.pin(ben)
        preferences.setUnreadMark(true, for: ana)
        preferences.add(InboxFolder(id: familyID, name: "Family", conversations: [ana, ben]))
        return preferences
    }

    // MARK: Stored form

    @Test func preferencesComeBackAsTheyWereSaved() throws {
        let preferences = filled()
        let decoded = try InboxPreferences.decoded(from: preferences.encoded())
        #expect(decoded == preferences)
    }

    @Test func theStoredFormIsTheVersionThenCanonicalJSON() throws {
        let encoded = try filled().encoded()
        let golden = """
            {"folders":[{"conversations":["\(ana)","\(ben)"],"id":"00000000-0000-0000-0000-000000000001",\
            "name":"Family"}],"pins":["\(ben)","\(ana)"],"unreadMarks":["\(ana)"]}
            """
        #expect(encoded.first == 1)
        #expect(String(bytes: encoded.dropFirst(), encoding: .utf8) == golden)
        #expect(try filled().encoded() == encoded)
    }

    /// `json` in the stored form's envelope, as `version`.
    static func envelope(_ json: String, version: UInt8 = 1) -> Data {
        Data([version]) + Data(json.utf8)
    }

    /// Data that isn't stored preferences: no envelope, or an envelope of the first version that doesn't hold them.
    static let malformedData: [Data] = [
        Data(),
        Data([0x80]),
        envelope(""),
        envelope("not json"),
        envelope("[]"),
        envelope(#"{"pins":[]}"#),
        envelope(#"{"pins":"one","unreadMarks":[],"folders":[]}"#)
    ]

    @Test(arguments: malformedData)
    func dataThatIsntPreferencesIsMalformed(data: Data) {
        #expect(throws: InboxPreferences.DecodingFailure.malformed) {
            try InboxPreferences.decoded(from: data)
        }
    }

    @Test func aNewerVersionIsRecognisedWhateverElseItHolds() {
        #expect(throws: InboxPreferences.DecodingFailure.newerVersion) {
            try InboxPreferences.decoded(from: Self.envelope(#"{"somethingNew":true}"#, version: 2))
        }
        #expect(throws: InboxPreferences.DecodingFailure.newerVersion) {
            try InboxPreferences.decoded(from: Data("not a version".utf8))
        }
    }

    @Test func keysAVersionDoesntKnowAreSkipped() throws {
        let json = #"{"pins":["\#(ana)"],"unreadMarks":[],"folders":[],"later":{"x":1}}"#
        #expect(try InboxPreferences.decoded(from: Self.envelope(json)).pins == [ana])
    }

    @Test func unreadableAndRepeatedEntriesAreLeftOut() throws {
        let folderID = UUID()
        let json = """
            {"pins": ["\(ana)", "", "\(ana)"],
             "unreadMarks": ["\(ben)", ""],
             "folders": [
                {"id": "\(folderID)", "name": "  Close   friends ", "conversations": ["\(ana)", "\(ana)", ""]},
                {"id": "\(folderID)", "name": "Repeated", "conversations": []},
                {"id": "\(UUID())", "name": "   ", "conversations": ["\(ben)"]}
             ]}
            """
        let preferences = try InboxPreferences.decoded(from: Self.envelope(json))
        #expect(preferences.pins == [ana])
        #expect(preferences.unreadMarks == [ben])
        #expect(preferences.folders == [InboxFolder(id: folderID, name: "Close friends", conversations: [ana])])
    }

    @Test func storedIDsReadBackUnchanged() throws {
        let texts = ["order:42/chat", "a b", "Ünïcødé 💬", String(repeating: "x", count: 300)]
        let ids = texts.map(Sample.conversationID)
        var preferences = InboxPreferences()
        for id in ids {
            preferences.pin(id)
            preferences.setUnreadMark(true, for: id)
        }
        preferences.add(InboxFolder(id: familyID, name: "Orders", conversations: ids))
        let decoded = try InboxPreferences.decoded(from: preferences.encoded())
        #expect(decoded == preferences)
        #expect(decoded.pins.map(\.rawValue) == ids.reversed().map(\.rawValue))
    }
}
