import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct QuoteBarTests {
    static let text = QuoteSummary(
        author: Text(verbatim: "Asha"),
        colorSeed: "asha-id",
        content: .available(kind: .text, excerpt: Text(verbatim: "See you at 5"))
    )
    static let photo = QuoteSummary(
        author: Text(verbatim: "Asha"),
        colorSeed: "asha-id",
        content: .available(kind: .photo, thumbnail: ImageReference(id: "photo-1"))
    )

    /// What VoiceOver hears of `quote` in a bar of `kind`, with its `thumbnail` as it reads: the quote's own reading,
    /// named by the relation the kind gives it, as a quote that only shows.
    static func reading(
        _ quote: QuoteSummary,
        _ kind: QuoteBar.Kind,
        thumbnail: LoadedImageReading? = nil
    ) -> ViewAccessibility {
        QuoteBlockLook.accessibility(
            quote,
            relation: QuoteBarLook.relation(kind, author: quote.author),
            isTappable: false,
            thumbnail: thumbnail
        )
    }

    @Test("A reply names its quote as a quote's reply does; an edit and a comment name it in the bar's own words")
    func relations() {
        #expect(QuoteBarLook.relation(.reply, author: Text(verbatim: "Asha")) == .reply)
        #expect(AccessibilityWords(Self.reading(Self.text, .edit)).label == "Editing")
        let comment = AccessibilityWords(Self.reading(Self.photo, .comment))
        #expect(comment.label == "Commenting on Asha")
        #expect(comment.value == "Photo")
    }

    @Test(
        "The drawn bar reads its quote as one element that only shows, named for what the bar is for",
        arguments: QuoteBar.Kind.allCases
    )
    func words(kind: QuoteBar.Kind) {
        let label = switch kind {
        case .reply: "Replying to Asha"
        case .edit: "Editing"
        case .comment: "Commenting on Asha"
        }
        let reading = Self.reading(Self.text, kind)
        #expect(AccessibilityWords(reading).label == label)
        #expect(AccessibilityWords(reading).value == "See you at 5")
        #expect(reading.element == .ignoringParts)
        #expect(!reading.traits.contains(.isButton), "the quote in the bar isn't a button of its own")
        #expect(reading.activation == nil)
        #expect(AppliedAccessibilityReading.values(in: QuoteBar(Self.text, kind: kind) {}).contains(reading))
    }

    @Test("Its close button says what it cancels", arguments: QuoteBar.Kind.allCases)
    func closeNames(kind: QuoteBar.Kind) {
        let expected = switch kind {
        case .reply: "Cancel Reply"
        case .edit: "Cancel Editing"
        case .comment: "Cancel Comment"
        }
        #expect(String(localized: QuoteBarLook.closeTitle(kind)) == expected)
    }

    @Test("Activating its drawn close button runs the app's action and writes the kind at info, never the quote")
    func close() throws {
        let log = ComponentLog()
        var closed = 0
        let drawn = DrawnAccessibility(QuoteBar(Self.text, kind: .edit) { closed += 1 }.log(log.log))
        try drawn.activate(named: "Cancel Editing")
        #expect(closed == 1)
        let bar = log.sink.entries.filter { $0.category == QuoteBarEvents.category }.map(LogCoverageTests.Written.init)
        #expect(bar == [LogCoverageTests.Written(.info, "closed kind=edit")])
        #expect(!log.sink.entries.contains { $0.message.contains("Asha") || $0.message.contains("See you") })
    }

    /// Try Again was proven to load the thumbnail again, but not to be written: a retry that skipped the log's entry
    /// left every test green.
    @Test("A thumbnail that fails to load says so in the bar's quote; Try Again is written and loads it again")
    func failedThumbnail() async throws {
        let loader = FakeImageLoader(.failure)
        let log = ComponentLog()
        let beach = ImageReference(id: "photo-3", accessibilityLabel: Text(verbatim: "A beach"))
        let quote = QuoteSummary(
            author: Text(verbatim: "Asha"),
            colorSeed: "asha-id",
            content: .available(kind: .photo, excerpt: Text(verbatim: "Sunset"), thumbnail: beach)
        )
        let drawn = DrawnAccessibility(QuoteBar(quote, kind: .comment) {}.imageLoader(loader).log(log.log))
        let failed = Self.reading(quote, .comment, thumbnail: LoadedImageReading(.failed, of: beach, hasLoader: true))
        for _ in 0..<20 where !drawn.applied.contains(failed) {
            await Task.yield()
            drawn.redraw()
        }
        try #require(drawn.applied.contains(failed), "the bar's quote reads the thumbnail that failed")
        #expect(AccessibilityWords(failed).value == "Photo, Sunset, A beach, Couldn't load")
        #expect(AccessibilityWords(failed).actionNames == ["Try Again"])
        // Nothing else in the bar takes the thumbnail's tap, so it keeps its own button to try again.
        #expect(drawn.applied.contains(LoadedImageLook.retryAccessibility))
        let asked = loader.pixelSizes.count
        try drawn.performAction(named: "Try Again")
        for _ in 0..<20 where loader.pixelSizes.count == asked {
            await Task.yield()
            drawn.redraw()
        }
        #expect(loader.pixelSizes.count == asked + 1, "Try Again loads the thumbnail again")
        let retries = log.sink.entries.filter { $0.category == LoadedImageEvents.category && $0.level == .info }
        #expect(retries.map { LogCoverageTests.Written($0) } == [LogCoverageTests.Written(.info, "retryTapped")])
    }

    @Test(
        "It draws inside its frame in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func drawn(family: Theme.Family, direction: LayoutDirection) throws {
        for quote in [Self.text, Self.photo] {
            // Room round the bar for the shadow the elevated family gives its surface.
            try ComponentDirection.expectDraws(
                QuoteBar(quote) {}.padding(20),
                width: 340,
                height: 120,
                family: family,
                direction: direction
            )
        }
    }

    @Test(
        "An author and an excerpt in each script show whole, wrapping at the largest sizes, inside the bar",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.label, textSize: textSize) { excerpt in
            QuoteBar(QuoteSummary(
                author: Text(verbatim: sample.name),
                colorSeed: "seed",
                content: .available(kind: .text, excerpt: excerpt)
            )) {}
        }
    }

    @Test("Its padding comes from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(QuoteBarMetrics(QuoteBarTokens(), in: theme).padding == theme.spacing.small)
        let custom = QuoteBarMetrics(QuoteBarTokens(padding: 6), in: theme)
        #expect(custom.padding == TokenSafety.length((6 * theme.density.scale).rounded()))
    }
}
