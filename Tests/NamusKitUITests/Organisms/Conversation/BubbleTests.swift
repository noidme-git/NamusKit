import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct BubbleTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = BubbleLook

    /// Monday, 30 November 2026, 00:53 UTC: a fixed moment, so the time draws the same each run.
    static let moment = Date(timeIntervalSince1970: 1_796_000_000)

    static let sender = BubbleSender(Text(verbatim: "Asha Rao"), colorSeed: "asha")

    static let quote = QuoteSummary(
        author: Text(verbatim: "Ravi"),
        colorSeed: "ravi",
        content: .available(kind: .text, excerpt: Text(verbatim: "Where are you?"))
    )

    /// The words of the message: what the log never holds.
    static let words = "At the station, by the clock"

    static func bubble(
        side: HorizontalEdge = .trailing,
        run: RunPosition = .alone,
        status: DeliveryStatus? = .read,
        sender: BubbleSender? = nil,
        forwarding: BubbleForwarding? = nil,
        quote: QuoteSummary? = nil,
        onRetry: (() -> Void)? = nil,
        log: Log = .disabled
    ) -> some View {
        Bubble(
            side: side,
            run: run,
            date: moment,
            status: status,
            sender: sender,
            forwarding: forwarding,
            quote: quote,
            onRetry: onRetry
        ) {
            Text(verbatim: words)
        }
        .frame(width: 360)
        .log(log)
    }

    @Test("Forwarded items say so in words: once, or many times")
    func forwarded() {
        #expect(String(localized: Look.forwardedWords(.once)) == "Forwarded")
        #expect(String(localized: Look.forwardedWords(.many)) == "Forwarded many times")
    }

    @Test("A sender's name shows over their first bubble of a run, on others' side only")
    func senderName() {
        #expect(Look.showsSender(side: .leading, run: .alone))
        #expect(Look.showsSender(side: .leading, run: .first))
        #expect(!Look.showsSender(side: .leading, run: .middle))
        #expect(!Look.showsSender(side: .leading, run: .last))
        #expect(!Look.showsSender(side: .trailing, run: .first), "the person's own bubbles carry no name")
    }

    @Test("The person's own bubbles are on the outgoing surface, everyone else's on the incoming one")
    func surfaces() {
        #expect(Look.surface(for: .trailing) == .outgoingBubble)
        #expect(Look.surface(for: .leading) == .incomingBubble)
    }

    @Test("Try again is offered for a failed send where the app retries, written at info, never the words")
    func retry() {
        #expect(Look.offersRetry(status: .failed, canRetry: true))
        #expect(!Look.offersRetry(status: .failed, canRetry: false))
        #expect(!Look.offersRetry(status: .sent, canRetry: true))
        #expect(!Look.offersRetry(status: nil, canRetry: true))
        let log = ComponentLog()
        var retried = 0
        Look.retry(events: BubbleEvents(log: log.log)) { retried += 1 }
        #expect(retried == 1)
        #expect(log.written == [Written(.info, "retryTapped")])
    }

    @Test("A tap on the quote runs the app's action, written at info")
    func quoteTap() {
        let log = ComponentLog()
        var opened = 0
        Look.quoteTapped(events: BubbleEvents(log: log.log)) { opened += 1 }
        #expect(opened == 1)
        #expect(log.written == [Written(.info, "quoteTapped")])
    }

    @Test("Drawn, the bubble is one element read in order, its quote inside; a failed one offers Try Again")
    func drawn() throws {
        let plain = AppliedAccessibilityReading.values(in: Self.bubble(quote: Self.quote))
        #expect(plain.contains(Look.accessibility(offersRetry: false)))
        #expect(plain.contains(QuoteBlockLook.accessibility(Self.quote, isTappable: false)))
        let log = ComponentLog()
        var retried = 0
        let failed = DrawnAccessibility(Self.bubble(status: .failed, onRetry: { retried += 1 }, log: log.log))
        #expect(failed.applied.contains(Look.accessibility(offersRetry: true)))
        try failed.performAction(named: "Try Again")
        #expect(retried == 1)
        #expect(log.written.contains(Written(.info, "retryTapped")))
    }

    /// The Try Again button, drawn before the bubble, was read before it, and in the destructive role, though trying
    /// again destroys nothing.
    @Test("A failed bubble is read before its Try Again button, which is in danger's colour with no role")
    func retryButton() throws {
        #expect(Look.accessibility(offersRetry: true).sortPriority > 0, "the bubble first in its group")
        #expect(Look.accessibility(offersRetry: false).sortPriority > 0)
        #expect(Look.retryStyle == .borderless(.danger))
        let log = ComponentLog()
        var retried = 0
        let failed = DrawnAccessibility(Self.bubble(status: .failed, onRetry: { retried += 1 }, log: log.log))
        #expect(failed.applied.contains(Look.rowAccessibility), "one group, so the priority stays inside it")
        try failed.activate(named: "Try Again")
        #expect(retried == 1)
        #expect(log.written.contains(Written(.info, "tapped style=borderless role=none")))
        #expect(log.written.contains(Written(.info, "retryTapped")))
    }

    @Test("It writes as it appears, with its side and its place in the run, never who wrote it or what it says")
    func appears() {
        let log = ComponentLog()
        _ = Stage(Self.bubble(side: .leading, run: .first, status: nil, sender: Self.sender, log: log.log))
        #expect(log.written.contains(Written(.debug, "appeared side=leading run=first")))
        #expect(!log.written.contains { $0.message.contains("Asha") || $0.message.contains("station") })
    }

    @Test(
        "It draws in each direction, in every theme, on either side",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        // Room around them for an elevated theme's shadow and an outlined or high-contrast theme's edge, which the
        // bubbles, flush with the screen's edges, draw past their frames.
        let both = VStack(spacing: 8) {
            Self.bubble(side: .leading, run: .first, status: nil, sender: Self.sender, forwarding: .once)
            Self.bubble(side: .trailing, run: .alone, quote: Self.quote)
        }
        .padding(20)
        try ComponentDirection.expectDraws(both, width: 400, height: 400, family: family, direction: direction)
    }

    @Test("At the largest text size it stays inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            Bubble(
                side: .leading,
                run: .first,
                date: Self.moment,
                sender: Self.sender,
                forwarding: .many,
                quote: Self.quote
            ) {
                Text(verbatim: Self.words)
            },
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("Its padding and the space between its parts come from the bubble tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = BubbleSpacing(BubbleTokens(), in: theme)
        #expect(standard.padding == theme.spacing.small)
        #expect(standard.spacing == theme.spacing.xxSmall)
        let custom = BubbleSpacing(BubbleTokens(padding: 10, spacing: 6), in: theme)
        #expect(custom.padding == TokenSafety.length((10 * theme.density.scale).rounded()))
        #expect(custom.spacing == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(BubbleTokens(drawsTail: false).overridden(by: BubbleTokens(padding: 4)).drawsTail == false)
    }
}
