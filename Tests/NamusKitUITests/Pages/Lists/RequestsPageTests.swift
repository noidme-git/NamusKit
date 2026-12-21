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
        inbox.perform(.cancel, on: "rq5")
        inbox.perform(.send, on: "rq7")
        #expect(inbox.shown.map(\.id) == ["rq7", "rq6"])
        #expect(inbox.shown.first?.status == .sent)
        #expect(inbox.shown.first?.date == now)
        inbox.perform(.accept, on: "rq6")
        #expect(inbox.shown.last?.status == .declined, "an action that doesn't apply does nothing")
    }

    @Test("Opening a new request marks it seen; its profile opens at the interest between the two, never another kind")
    func open() {
        var inbox = RequestsInbox(.received, now: now)
        #expect(inbox.newCount == 2)
        inbox.open("rq1")
        #expect(inbox.newCount == 1)
        #expect(inbox.shown.first?.isNew == false)
        #expect(inbox[interestWith: "u102"].id == "rq1", "Kabir sent interest")
        #expect(inbox[interestWith: "u105"].status == .notSent, "Tanvi asked to see photos, and sent no interest")
        #expect(inbox[interestWith: "u106"].status == .notSent, "Imran asked for a horoscope")
        #expect(inbox[interestWith: "u110"].status == .notSent, "Rohan's request for contact details was accepted")
        let sent = RequestsInbox(.sent, now: now)
        #expect(sent[interestWith: "u101"].status == .sent)
        #expect(sent[interestWith: "u107"].status == .notSent, "a request for photos declined isn't interest declined")
        #expect(sent[interestWith: "u104"].status == .expired)
        #expect(RequestsInbox(.accepted, now: now)[interestWith: "u103"].status == .accepted)
    }

    @Test("Accepting on Tanvi's profile, opened from her request for photos, unlocks nothing; her request waits")
    func acceptOnTheProfile() {
        var inbox = RequestsInbox(.received, now: now)
        let tanvi = SamplePeople.person("u105")
        let connection = ProfileConnection(person: tanvi, now: now)
        connection.perform(.accept, on: &inbox[interestWith: tanvi.id])
        #expect(connection.access(with: inbox[interestWith: tanvi.id]).photos == .locked)
        #expect(inbox[interestWith: tanvi.id].status == .notSent)
        #expect(inbox.shown.map(\.id) == ["rq1", "rq2", "rq3", "rq4"], "answered in its row, not from the profile")
    }

    @Test("What the profile does to the interest is the inbox's: Kabir's accepted there moves; Tanvi's sent joins Sent")
    func answersFromTheProfile() {
        var inbox = RequestsInbox(.received, now: now)
        let kabir = ProfileConnection(person: SamplePeople.person("u102"), now: now)
        kabir.perform(.accept, on: &inbox[interestWith: "u102"])
        #expect(inbox.shown.map(\.id) == ["rq2", "rq3", "rq4"])
        inbox.segment = .accepted
        #expect(inbox.shown.map(\.id) == ["rq1", "rq8", "rq9"])
        let tanvi = ProfileConnection(person: SamplePeople.person("u105"), now: now)
        tanvi.perform(.send, on: &inbox[interestWith: "u105"])
        inbox.segment = .sent
        let sent = inbox.shown.first
        #expect(sent?.personID == "u105")
        #expect(sent?.kind == .interest)
        #expect(sent?.date == now)
        #expect(sent?.expiresAt == now.addingTimeInterval(SampleRequest.lifetime))
        tanvi.perform(.cancel, on: &inbox[interestWith: "u105"])
        #expect(inbox.shown.map(\.id) == ["rq5", "rq6", "rq7"], "withdrawn, it leaves Sent")
    }

    @Test("Received says how many of its requests are new, while any are; Sent and Accepted say only their names")
    func newCountInTheSegment() {
        var inbox = RequestsInbox(.received, now: now)
        #expect(RequestsSegment.allCases.map { $0.title(newCount: inbox.newCount) } == [
            "Received (2)", "Sent", "Accepted"
        ])
        inbox.open("rq1")
        inbox.open("rq2")
        #expect(RequestsSegment.received.title(newCount: inbox.newCount) == "Received")
    }

    @Test("Choosing a segment writes which, by its place and never its name; pulling the list loads it again")
    func segmentChosenAndRefresh() {
        let log = ComponentLog()
        let stage = Stage(RequestsSegmentPicker(segment: .constant(.received), newCount: 2).log(log.log))
        stage.show(RequestsSegmentPicker(segment: .constant(.accepted), newCount: 2).log(log.log))
        #expect(PageChecks.written(log.sink.entries, in: PageEvents.category) == [
            LogCoverageTests.Written(.info, "segmentChosen index=2")
        ])
        #expect(PageChecks.pullsToRefresh(RequestsPage(state: .received, now: now).body))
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

    @Test("A sent request's row offers withdraw and remind to VoiceOver; one that ran out offers Send Interest again")
    func rowActions() async throws {
        let inbox = RequestsInbox(.sent, now: now)
        var chosen: [RequestAction] = []
        let waiting = try #require(inbox.shown.first { $0.status == .sent })
        let drawn = DrawnAccessibility(
            RequestsRow(request: waiting) {} perform: { chosen.append($0) }.frame(width: PageChecks.width)
        )
        // The row performs one action at a time, in its own task, which a yield lets run; the next drawing shows it
        // ended, so the next action runs.
        try drawn.performAction(named: "Withdraw")
        await PageChecks.settle(drawn) { chosen.count == 1 }
        try drawn.performAction(named: "Remind")
        await PageChecks.settle(drawn) { chosen.count == 2 }
        let expired = try #require(inbox.shown.first { $0.status == .expired })
        let again = DrawnAccessibility(
            RequestsRow(request: expired) {} perform: { chosen.append($0) }.frame(width: PageChecks.width)
        )
        try again.performAction(named: "Send Interest")
        await PageChecks.settle(again) { chosen.count == 3 }
        #expect(chosen == [.cancel, .remind, .send])
    }

    /// An expired row said the kit's "Send request", while the profile said "Send Interest" for the same act.
    @Test("A request that ran out is sent again under the words the profile uses for it", arguments: [
        (SampleRequestKind.interest, "Send Interest"),
        (.photos, "Request Photos"),
        (.horoscope, "Request Horoscope")
    ])
    func sendAgainWords(kind: SampleRequestKind, words: String) async throws {
        let request = SampleRequest(
            id: "rq-again", personID: "u104", isIncoming: false, kind: kind, status: .expired, date: now
        )
        var chosen: [RequestAction] = []
        let drawn = DrawnAccessibility(
            RequestsRow(request: request) {} perform: { chosen.append($0) }.frame(width: PageChecks.width)
        )
        try drawn.performAction(named: words)
        await PageChecks.settle(drawn) { !chosen.isEmpty }
        #expect(chosen == [.send])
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
