import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// A conversation's info: a person's, with their photo and number to copy; a group's, with its members, their photos
/// and its admins; muting, blocking and unblocking, and which of them ask first; leaving a group; each state's phase,
/// what it writes, and its drawing in both directions and at the largest text size.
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
        #expect(info.photo == SampleChats.featured.photo)
        #expect(info.photo != nil)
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
        #expect(info.photo == nil, "a group shows its initials")
        let photos = ["c102", "c101", "c103", "c104"].map { SampleChats.contact($0).photo }
        #expect(photos.compactMap(\.self).count == 3, "Joseph has none")
        #expect(info.members.map(\.photo) == photos + [nil], "each member's own, and none for you")
    }

    @Test("Block asks first, then blocks; Unblock unblocks at once; closing the question keeps things as they are")
    func blocking() {
        var info = ChatInfo(.person)
        #expect(info.asksFirst)
        info.pressDestructive()
        #expect(info.isConfirming)
        #expect(!info.isBlocked, "nothing is blocked until the person answers")
        info.cancelConfirming()
        #expect(!info.isConfirming)
        #expect(!info.isBlocked)
        info.pressDestructive()
        info.confirm()
        #expect(info.isBlocked)
        #expect(!info.isConfirming)
        #expect(info.destructiveTitle == "Unblock Priya")
        #expect(!info.asksFirst)
        info.pressDestructive()
        #expect(!info.isConfirming, "Unblock takes nothing away, so it doesn't ask")
        #expect(!info.isBlocked)
        let blocked = ChatInfo(.blocked)
        #expect(blocked.isBlocked)
        #expect(blocked.title == "Vikram")
        #expect(!blocked.canCall, "a blocked person can't be called")
    }

    @Test("Exit Group asks first; leaving takes the person out, and the group's info only shows it then")
    func leaving() {
        var info = ChatInfo(.group)
        #expect(info.asksFirst)
        info.pressDestructive()
        #expect(info.isConfirming)
        #expect(!info.hasLeft)
        info.confirm()
        #expect(info.hasLeft)
        #expect(!info.members.contains { $0.name == "You" })
        #expect(info.subtitle == "Group · 4 members")
        #expect(info.destructiveTitle == nil, "nothing more to leave")
        #expect(!info.canCall)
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

    @Test(
        "Each state is drawn under its template's phase, and nothing written carries who it's about",
        arguments: InfoState.allCases
    )
    func states(state: InfoState) {
        let entries = PageChecks.entries(of: NavigationStack { InfoPage(state: state) })
        let written = PageChecks.written(entries, in: InfoTemplateEvents.category)
        #expect(written.first == Written(.notice, "appeared phase=\(Self.phase(of: state))"))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.chatWords)
    }

    /// The phase each state's template appears in, as the log names it.
    private static func phase(of state: InfoState) -> String {
        switch state {
        case .person, .group, .blocked, .muted: "loaded"
        case .failed: "failed"
        case .loading: "loading"
        }
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left", arguments: InfoState.allCases)
    func draws(state: InfoState) throws {
        try PhoneScreen.expectDraws(InfoPage(state: state))
    }

    @Test("At the largest text size the group's info still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PhoneScreen.expectDraws(InfoPage(state: .group).environment(\.dynamicTypeSize, .accessibility5))
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: InfoPage(state: .person).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
