import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A conversation's info: a person's, with their number to copy; a group's, with its members and admins; muting,
/// blocking and unblocking; leaving a group; each state's phase, what it writes, and its drawing in both directions
/// and at the largest text size.
@MainActor
struct InfoPageTests {
    @Test("A person's info: their name, their number to copy, their own line, and no members")
    func person() {
        let info = ChatInfo(.person)
        #expect(info.title == "Priya")
        #expect(info.identifier == SampleChats.featured.phone)
        #expect(info.about == "At the book fair all week")
        #expect(info.members.isEmpty)
        #expect(!info.isMuted)
        #expect(info.destructiveTitle == "Block Priya")
    }

    @Test("A group's info: how many are in it, what it's for, its members with you last, and its admins marked")
    func group() {
        let info = ChatInfo(.group)
        #expect(info.title == "Weekend trek")
        #expect(info.subtitle == "Group · 5 members")
        #expect(info.about == "Walks most weekends; we pick the day in a poll")
        #expect(info.identifier == nil)
        #expect(info.members.map(\.name) == ["Farhan", "Priya", "Devika", "Joseph", "You"])
        #expect(info.members.map(\.isAdmin) == [true, false, false, false, false])
        #expect(info.destructiveTitle == "Exit Group")
    }

    @Test("Block blocks, and Unblock takes it back; a blocked person's info says so")
    func blocking() {
        var info = ChatInfo(.person)
        info.toggleBlock()
        #expect(info.isBlocked)
        #expect(info.destructiveTitle == "Unblock Priya")
        info.toggleBlock()
        #expect(!info.isBlocked)
        let blocked = ChatInfo(.blocked)
        #expect(blocked.isBlocked)
        #expect(blocked.title == "Vikram")
    }

    @Test("Mute turns the conversation's alerts off and on")
    func muting() {
        var info = ChatInfo(.person)
        info.isMuted = true
        #expect(info.isMuted)
        #expect(ChatInfo(.muted).isMuted)
    }

    @Test("Info opened from a conversation is about who the conversation is with")
    func opening() {
        let info = ChatInfo(subject: .group(SampleChats.group("g202")))
        #expect(info.title == "Family")
        #expect(info.isMuted, "the family's conversation is muted")
        #expect(info.members.map(\.name) == ["Lakshmi", "Anita", "You"])
    }

    @Test("Info opened under a call made small offers no second call, as a blocked person's offers none")
    func oneCallAtATime() {
        let person = SampleChatSubject.person(SampleChats.featured)
        #expect(ChatInfo(subject: person).canCall)
        #expect(!ChatInfo(subject: person, isInCall: true).canCall)
        #expect(!ChatInfo(.blocked).canCall)
    }

    @Test("Each state is shown in its phase; a failed load loads again", arguments: [
        (InfoState.person, ContentPhase.loaded),
        (.group, .loaded),
        (.blocked, .loaded),
        (.muted, .loaded),
        (.failed, .failed),
        (.loading, .loading)
    ])
    func phases(state: InfoState, phase: ContentPhase) {
        var info = ChatInfo(state)
        #expect(info.phase == phase)
        info.reload()
        if state == .failed {
            #expect(info.phase == .loaded)
        }
    }

    @Test("Each state is drawn under its template's phase, and nothing written carries who it's about",
          arguments: [
              (InfoState.person, "appeared phase=loaded"),
              (.group, "appeared phase=loaded"),
              (.blocked, "appeared phase=loaded"),
              (.failed, "appeared phase=failed"),
              (.loading, "appeared phase=loading")
          ])
    func states(state: InfoState, appeared: String) {
        let entries = PageChecks.entries(of: NavigationStack { InfoPage(state: state) })
        let written = PageChecks.written(entries, in: InfoTemplateEvents.category)
        #expect(written.first == LogCoverageTests.Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.chatWords)
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left", arguments: InfoState.allCases)
    func draws(state: InfoState) throws {
        try PageChecks.expectDraws(InfoPage(state: state))
    }

    @Test("At the largest text size the group's info still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PageChecks.expectDraws(InfoPage(state: .group).environment(\.dynamicTypeSize, .accessibility5))
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: InfoPage(state: .person).frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
