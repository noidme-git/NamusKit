import Foundation
import NamusKitIdentity
import NamusKitMessaging
import Testing
@testable import NamusKitChatsUI

/// The person's pins, unread marks, mute ends and folders, and their stored form.
struct InboxPreferencesTests {
    let ana = Conversation.ID.direct(Cast.ana.fingerprint)
    let ben = Conversation.ID.direct(Cast.ben.fingerprint)
    let team = Conversation.ID.group("team")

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

    @Test func marksAndMuteEndsAreSetAndTakenOff() {
        var preferences = InboxPreferences()
        preferences.setUnreadMark(true, for: ana)
        preferences.setMuteEnd(testStart, for: ben)
        #expect(preferences.unreadMarks == [ana])
        #expect(preferences.muteEnds == [ben: testStart])
        preferences.setUnreadMark(false, for: ana)
        preferences.setMuteEnd(nil, for: ben)
        #expect(preferences == InboxPreferences())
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
        #expect(preferences.muteEnds[ana] == nil)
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
        #expect(preferences.muteEnds.isEmpty)
        #expect(preferences.folders.first?.conversations == [ben])
    }

    @Test func muteEndsOfUnmutedConversationsAreForgotten() {
        var preferences = filled()
        let forgotOthers = preferences.forgetMuteEnds(of: [ben, team])
        #expect(!forgotOthers)
        let forgotAna = preferences.forgetMuteEnds(of: [ana])
        #expect(forgotAna)
        #expect(preferences.muteEnds.isEmpty)
    }

    /// Preferences with something in each part.
    func filled() -> InboxPreferences {
        var preferences = InboxPreferences()
        preferences.pin(ana)
        preferences.pin(ben)
        preferences.setUnreadMark(true, for: ana)
        preferences.setMuteEnd(testStart.addingTimeInterval(3_600), for: ana)
        preferences.add(InboxFolder(name: "Family", conversations: [ana, ben]))
        return preferences
    }

    // MARK: Stored form

    @Test func preferencesComeBackAsTheyWereSaved() throws {
        let preferences = filled()
        let decoded = try InboxPreferences.decoded(from: preferences.encoded())
        #expect(decoded == preferences)
    }

    @Test func theStoredFormIsStable() throws {
        #expect(try filled().encoded() == filled().encoded())
    }

    @Test(arguments: [
        Data(),
        Data("not json".utf8),
        Data("[]".utf8),
        Data(#"{"version":1}"#.utf8),
        Data(#"{"version":"one","pins":[]}"#.utf8),
    ])
    func dataThatIsntPreferencesIsMalformed(data: Data) {
        #expect(throws: InboxPreferences.DecodingFailure.malformed) {
            try InboxPreferences.decoded(from: data)
        }
    }

    @Test func aNewerVersionIsRecognisedWhateverElseItHolds() {
        #expect(throws: InboxPreferences.DecodingFailure.newerVersion) {
            try InboxPreferences.decoded(from: Data(#"{"version":2,"somethingNew":true}"#.utf8))
        }
    }

    @Test func unreadableAndRepeatedEntriesAreLeftOut() throws {
        let folderID = UUID()
        let json = """
            {"version": 1,
             "pins": ["\(ana)", "nonsense", "\(ana)", "group:"],
             "unreadMarks": ["\(ben)", "direct:00"],
             "muteEnds": {"\(team)": 0, "bad": 0},
             "folders": [
                {"id": "\(folderID)", "name": "  Close   friends ", "conversations": ["\(ana)", "\(ana)", "x"]},
                {"id": "\(folderID)", "name": "Repeated", "conversations": []},
                {"id": "\(UUID())", "name": "   ", "conversations": ["\(ben)"]}
             ]}
            """
        let preferences = try InboxPreferences.decoded(from: Data(json.utf8))
        #expect(preferences.pins == [ana])
        #expect(preferences.unreadMarks == [ben])
        #expect(preferences.muteEnds == [team: Date(timeIntervalSinceReferenceDate: 0)])
        #expect(preferences.folders == [InboxFolder(id: folderID, name: "Close friends", conversations: [ana])])
    }
}
