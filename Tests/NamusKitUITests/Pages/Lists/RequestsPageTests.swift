import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The requests between the person using the app and others, received, sent and accepted: what each asks for, the
/// answers and their moves between segments, what's new, the profile each opens, the actions VoiceOver offers, what it
/// writes, and its drawing in both directions and at the largest text size.
@MainActor
struct RequestsPageTests {
    private let now = SamplePeople.moment

    @Test("Each segment lists its own requests, newest first")
    func segments() {
        var inbox = RequestsInbox(.received, now: now)
        #expect(inbox.shown.map(\.id) == ["rq1", "rq2", "rq3", "rq4"])
        inbox.segment = .sent
        #expect(inbox.shown.map(\.id) == ["rq5", "rq6", "rq7"])
        inbox.segment = .accepted
        #expect(inbox.shown.map(\.id) == ["rq8", "rq9"])
        #expect(RequestsInbox(.sent, now: now).segment == .sent)
        #expect(RequestsInbox(.accepted, now: now).segment == .accepted)
    }

    @Test("Accepting a request moves it to Accepted; declining one takes it out of Received")
    func answers() {
        var inbox = RequestsInbox(.received, now: now)
        inbox.perform(.accept, on: "rq1")
        inbox.perform(.decline, on: "rq3")
        #expect(inbox.shown.map(\.id) == ["rq2", "rq4"])
        inbox.segment = .accepted
        #expect(inbox.shown.map(\.id) == ["rq1", "rq8", "rq9"])
    }

    @Test("Withdrawing a sent request takes it back; sending one that ran out starts it again, now")
    func sent() {
        var inbox = RequestsInbox(.sent, now: now)
        inbox.perform(.withdraw, on: "rq5")
        inbox.perform(.send, on: "rq7")
        #expect(inbox.shown.map(\.id) == ["rq7", "rq6"])
        #expect(inbox.shown.first?.status == .sent)
        #expect(inbox.shown.first?.date == now)
        inbox.perform(.accept, on: "rq6")
        #expect(inbox.shown.last?.status == .declined, "an action that doesn't apply does nothing")
    }

    @Test("Opening a new request marks it seen, and opens the profile where the request stands")
    func open() {
        var inbox = RequestsInbox(.received, now: now)
        #expect(inbox.newCount == 2)
        inbox.open("rq1")
        #expect(inbox.newCount == 1)
        #expect(inbox.shown.first?.isNew == false)
        #expect(inbox.profileState(of: "rq1") == .received)
        let sent = RequestsInbox(.sent, now: now)
        #expect(sent.profileState(of: "rq5") == .sent)
        #expect(sent.profileState(of: "rq6") == .declined)
        #expect(sent.profileState(of: "rq7") == .expired)
        #expect(RequestsInbox(.accepted, now: now).profileState(of: "rq8") == .accepted)
    }

    @Test("Requests received ask for interest, photos, contact details and a horoscope")
    func kinds() {
        let kinds = RequestsInbox(.received, now: now).shown.map(\.kind)
        #expect(Set(kinds.map { $0.words(received: true) }).count == SampleRequestKind.allCases.count)
        #expect(kinds.count == SampleRequestKind.allCases.count)
    }

    @Test("With nothing received, Received shows its empty state, and Sent still lists what was sent")
    func empty() {
        var inbox = RequestsInbox(.empty, now: now)
        #expect(inbox.phase == .empty)
        inbox.segment = .sent
        #expect(inbox.phase == .loaded)
        var failed = RequestsInbox(.failed, now: now)
        #expect(failed.phase == .failed)
        failed.reload()
        #expect(failed.phase == .loaded)
    }

    @Test("A sent request's row offers withdraw and remind to VoiceOver; one that ran out offers sending it again")
    func rowActions() throws {
        let inbox = RequestsInbox(.sent, now: now)
        var chosen: [RequestAction] = []
        let waiting = try #require(inbox.shown.first { $0.status == .sent })
        let drawn = DrawnAccessibility(
            RequestsRow(request: waiting) {} perform: { chosen.append($0) }.frame(width: PageChecks.width)
        )
        try drawn.performAction(named: "Withdraw")
        try drawn.performAction(named: "Remind")
        let expired = try #require(inbox.shown.first { $0.status == .expired })
        let again = DrawnAccessibility(
            RequestsRow(request: expired) {} perform: { chosen.append($0) }.frame(width: PageChecks.width)
        )
        try again.performAction(named: "Send request")
        #expect(chosen == [.withdraw, .remind, .send])
    }

    @Test("Each state is drawn under its template's phase, and nothing written carries a person's words", arguments: [
        (RequestsState.received, "appeared phase=loaded"),
        (.sent, "appeared phase=loaded"),
        (.accepted, "appeared phase=loaded"),
        (.empty, "appeared phase=empty"),
        (.offline, "appeared phase=offline"),
        (.failed, "appeared phase=failed"),
        (.loading, "appeared phase=loading")
    ])
    func states(state: RequestsState, appeared: String) {
        let entries = PageChecks.entries(of: NavigationStack { RequestsPage(state: state, now: now) })
        let written = PageChecks.written(entries, in: ListTemplateEvents.category)
        #expect(written.first == LogCoverageTests.Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.peopleWords)
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: RequestsState.allCases
    )
    func draws(state: RequestsState) throws {
        try PageChecks.expectDraws(RequestsPage(state: state, now: now))
    }

    @Test("At the largest text size the requests still draw inside a phone's screen, in both directions")
    func largestText() throws {
        try PageChecks.expectDraws(
            RequestsPage(state: .received, now: now).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: RequestsPage(state: .received, now: now).frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
