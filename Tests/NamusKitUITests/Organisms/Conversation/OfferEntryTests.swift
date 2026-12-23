import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The kit's sheet for an amount to offer, `offerEntry(isPresented:step:currencyCode:suggested:onSend:)`: what it says,
/// what it refuses, how it sends, and what it writes to the log.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct OfferEntryTests {
    private typealias Look = OfferEntryLook
    typealias Written = LogCoverageTests.Written

    static let english = Locale(identifier: "en")

    /// The sheet's content for a counter in rupees, opening with `suggested`, which records each time it closes.
    static func sheet(
        suggested: Decimal? = 4_500,
        log: ComponentLog = ComponentLog(),
        closed: @escaping @MainActor () -> Void = {},
        onSend: @escaping @MainActor (Decimal) async throws -> Void = { _ in }
    ) -> some View {
        OfferEntrySheet(step: .counter, currencyCode: "INR", suggested: suggested, close: closed, onSend: onSend)
            .frame(width: 390, height: 640)
            .log(log.log)
    }

    /// Whether the drawn sheet's field says `words` under it, as VoiceOver hears it in the field's hint.
    static func says(_ words: String, in drawn: DrawnAccessibility) -> Bool {
        drawn.applied.contains { AccessibilityWords($0).hint == words }
    }

    /// Activates the sheet's Send, as VoiceOver's double tap does.
    static func send(_ drawn: DrawnAccessibility) throws {
        try drawn.activate { $0.activation == ViewAccessibility.ActionValue(ActionBarLook.Action.tap) }
    }

    // MARK: The words

    @Test("Its field is named by the step: Offer, or Counteroffer for a counter")
    func title() {
        #expect(String(localized: Look.title(for: .make)) == "Offer")
        #expect(String(localized: Look.title(for: .counter)) == "Counteroffer")
    }

    // MARK: Refused

    @Test("Send with no amount, or zero, is refused with the field's message, by the kind of problem; an amount goes")
    func refusesNoAmountOrZero() throws {
        let log = ComponentLog()
        let events = OfferEntryEvents(log: log.log)
        guard case .refused(let missing) = Look.check(nil, events: events) else {
            Issue.record("no amount is refused")
            return
        }
        #expect(missing.reason == .missing)
        #expect(missing.spoken?.resolved(in: Self.english) == "Enter an amount above zero")
        guard case .refused(let zero) = Look.check(0, events: events) else {
            Issue.record("zero is refused")
            return
        }
        #expect(zero.reason == .other)
        guard case .send(let amount) = Look.check(4_500, events: events) else {
            Issue.record("an amount above zero goes")
            return
        }
        #expect(amount == 4_500)
        #expect(log.written == [
            Written(.info, "sendTapped"),
            Written(.warning, "refused reason=missing"),
            Written(.info, "sendTapped"),
            Written(.warning, "refused reason=other"),
            Written(.info, "sendTapped")
        ])
    }

    @Test("Drawn with no amount, Send says so under the field and sends nothing")
    func drawnRefusal() async throws {
        var sent: [Decimal] = []
        let drawn = DrawnAccessibility(Self.sheet(suggested: nil, onSend: { sent.append($0) }))
        try Self.send(drawn)
        for _ in 0..<20 where !Self.says("Enter an amount above zero", in: drawn) {
            await settle()
            drawn.redraw()
        }
        #expect(Self.says("Enter an amount above zero", in: drawn))
        #expect(sent.isEmpty)
    }

    // MARK: Sent

    @Test("Sending runs the app's onSend with the amount, and writes how it went, never the amount")
    func sending() async {
        let log = ComponentLog()
        let events = OfferEntryEvents(log: log.log)
        var sent: [Decimal] = []
        let went = await Look.send(4_500, events: events) { sent.append($0) }
        #expect(went == .sent)
        #expect(sent == [4_500])
        let failed = await Look.send(4_500, events: events) { _ in throw FakeOfferFailure.offline }
        #expect(failed == .failed)
        let cancelled = await Look.send(4_500, events: events) { _ in throw CancellationError() }
        #expect(cancelled == .cancelled)
        #expect(log.written == [
            Written(.info, "sent"),
            Written(.error, "sendFailed error=FakeOfferFailure.offline")
        ], "the app's own cancellation is no failure: nothing is written")
    }

    @Test("A failure shows the kit's words under the field; a send that went or that the app cancelled shows none")
    func outcomes() {
        #expect(Look.Outcome.failed.problem?.spoken?.resolved(in: Self.english) == "Couldn't do that. Try again.")
        #expect(Look.Outcome.sent.problem == nil)
        #expect(Look.Outcome.cancelled.problem == nil)
        #expect(Look.Outcome.sent.closes)
        #expect(!Look.Outcome.failed.closes)
        #expect(!Look.Outcome.cancelled.closes)
    }

    /// The sheet could be swiped or escaped away while the app sent, and the person never saw how it went.
    @Test("While it sends the sheet stays open and Send waits; once it went, it closes")
    func staysOpenWhileSending() async throws {
        let gate = LoadGate()
        var closes = 0
        var sent: [Decimal] = []
        let drawn = DrawnAccessibility(Self.sheet(closed: { closes += 1 }, onSend: { amount in
            sent.append(amount)
            await gate.load()
        }))
        try Self.send(drawn)
        await settle()
        drawn.redraw()
        try #require(gate.started == 1, "the app is sending the amount")
        #expect(sent == [4_500], "the amount it opened with")
        #expect(drawn.applied.contains(ButtonLoadingLook.accessibility(isLoading: true)), "Send waits")
        try drawn.escape()
        #expect(closes == 0, "VoiceOver's escape waits while it sends")
        #expect(throws: DrawnAccessibility.Missing.self, "Send takes no taps while it sends") {
            try Self.send(drawn)
        }
        gate.open()
        for _ in 0..<20 where closes == 0 {
            await settle()
            drawn.redraw()
        }
        #expect(closes == 1, "it closes once the amount went")
    }

    @Test("A send that fails keeps the sheet open, with the kit's words under the field, to send again")
    func failureShows() async throws {
        var closes = 0
        let drawn = DrawnAccessibility(
            Self.sheet(closed: { closes += 1 }, onSend: { _ in throw FakeOfferFailure.offline })
        )
        try Self.send(drawn)
        for _ in 0..<20 where !Self.says("Couldn't do that. Try again.", in: drawn) {
            await settle()
            drawn.redraw()
        }
        #expect(Self.says("Couldn't do that. Try again.", in: drawn))
        #expect(closes == 0)
        #expect(!drawn.applied.contains(ButtonLoadingLook.accessibility(isLoading: true)), "Send is ready again")
    }

    // MARK: Read and written

    @Test("Drawn, it's a container VoiceOver's escape closes, its field read by the step and the currency's name")
    func drawnReading() throws {
        var closes = 0
        let drawn = DrawnAccessibility(Self.sheet(closed: { closes += 1 }))
        #expect(drawn.applied.contains(SheetChromeLook.accessibility))
        #expect(drawn.applied.contains { AccessibilityWords($0).label == "Counteroffer, Indian rupees" })
        try drawn.escape()
        #expect(closes == 1)
    }

    @Test("It writes the step as it shows and how it closed, never the amount")
    func logged() throws {
        let log = ComponentLog()
        func shown(_ isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                Self.sheet(log: log)
            }
        }
        let drawn = DrawnAccessibility(shown(true))
        try drawn.escape()
        drawn.show(shown(false))
        let entries = log.sink.entries.filter { $0.category == OfferEntryEvents.category }.map(Written.init)
        #expect(entries == [Written(.notice, "shown step=counter"), Written(.info, "closed source=escape")])
        #expect(!log.written.contains { $0.message.contains("4500") || $0.message.contains("4,500") })
    }
}

/// A failure the app's send throws, as a network call does: declared at the top level, so the log names it by its type
/// and case alone.
enum FakeOfferFailure: Error {
    case offline
}
