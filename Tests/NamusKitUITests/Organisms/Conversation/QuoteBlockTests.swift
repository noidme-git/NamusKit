import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct QuoteBlockTests {
    static func quote(_ content: QuoteSummary.Content, author: String = "Asha") -> QuoteSummary {
        QuoteSummary(author: Text(verbatim: author), colorSeed: "asha-id", content: content)
    }

    /// A kind of content's word and symbol, as a quote shows them.
    struct Shown {
        let word: String
        let symbol: String?

        init(_ word: String, _ symbol: String?) {
            self.word = word
            self.symbol = symbol
        }
    }

    static let text = quote(.available(kind: .text, excerpt: Text(verbatim: "See you at 5")))
    static let photo = quote(.available(kind: .photo, thumbnail: ImageReference(id: "photo-1")))

    @Test("Each kind of content has a symbol and a word; text has no symbol, and an app's own kind its own")
    func kinds() {
        let words: [(kind: ContentKind, shown: Shown)] = [
            (.text, Shown("Message", nil)),
            (.photo, Shown("Photo", "camera.fill")),
            (.video(.seconds(62)), Shown("Video", "video.fill")),
            (.voice(nil), Shown("Voice message", "mic.fill")),
            (.audio, Shown("Audio", "headphones")),
            (.document, Shown("Document", "doc.fill")),
            (.location, Shown("Location", "mappin.and.ellipse")),
            (.liveLocation, Shown("Live location", "location.fill")),
            (.contact, Shown("Contact", "person.crop.circle.fill")),
            (.poll, Shown("Poll", "chart.bar.fill")),
            (.sticker, Shown("Sticker", "face.smiling")),
            (.deleted, Shown("This message was deleted", "nosign"))
        ]
        for (kind, shown) in words {
            #expect(kind.kitWords.map { String(localized: $0) } == shown.word, "\(kind)")
            #expect(kind.systemImage == shown.symbol, "\(kind)")
        }
        let gift = ContentKind.custom(systemImage: "gift", title: Text(verbatim: "Gift card"))
        #expect(gift.systemImage == "gift")
        #expect(gift.kitWords == nil)
        #expect(gift.shownWords == Text(verbatim: "Gift card"))
        #expect(ContentKind.photo.shownWords == Text(ContentKind.photoWords))
    }

    @Test("VoiceOver reads who is quoted, then text's excerpt alone, or the kind's word with its caption or length")
    func words() {
        func value(_ content: QuoteSummary.Content) -> String? {
            AccessibilityWords(QuoteBlockLook.accessibility(Self.quote(content), isTappable: false)).value
        }
        #expect(AccessibilityWords(QuoteBlockLook.accessibility(Self.text, isTappable: false)).label
            == "Replying to Asha")
        #expect(value(.available(kind: .text, excerpt: Text(verbatim: "See you at 5"))) == "See you at 5")
        #expect(value(.available(kind: .photo, thumbnail: ImageReference(id: "photo-1"))) == "Photo")
        #expect(value(.available(kind: .photo, excerpt: Text(verbatim: "Sunset"))) == "Photo, Sunset")
        #expect(value(.available(kind: .voice(.seconds(42)))) == "Voice message, 42 seconds")
        #expect(value(.available(kind: .video(.seconds(62)), excerpt: Text(verbatim: "Goal!"))) == "Video, Goal!")
        let gift = ContentKind.custom(systemImage: "gift", title: Text(verbatim: "Gift card"))
        #expect(value(.available(kind: gift, excerpt: Text(verbatim: "For you"))) == "Gift card, For you")
        #expect(value(.unavailable) == "Original message not found")
        #expect(value(.available(kind: .deleted)) == "This message was deleted")
        // A quote that jumps to the original is a button; one that only shows isn't.
        #expect(QuoteBlockLook.accessibility(Self.text, isTappable: true).traits.contains(.isButton))
        #expect(QuoteBlockLook.accessibility(Self.text, isTappable: true).activation != nil)
        #expect(!QuoteBlockLook.accessibility(Self.text, isTappable: false).traits.contains(.isButton))
        let applied = AppliedAccessibilityReading.values(in: QuoteBlock(Self.photo, on: .incomingBubble) {})
        #expect(applied.contains(QuoteBlockLook.accessibility(Self.photo, isTappable: true)))
    }

    @Test("Who is quoted is said in the words of the relation the app gives: a reply, a quote, or its own")
    func relation() {
        func label(_ relation: QuoteBlock.Relation) -> String? {
            AccessibilityWords(QuoteBlockLook.accessibility(Self.text, relation: relation, isTappable: true)).label
        }
        #expect(label(.reply) == "Replying to Asha")
        #expect(label(.quote) == "Quoting Asha")
        #expect(label(.custom(Text(verbatim: "Asha's question"))) == "Asha's question")
        let applied = AppliedAccessibilityReading.values(in: QuoteBlock(Self.text, relation: .quote) {})
        #expect(applied.contains(QuoteBlockLook.accessibility(Self.text, relation: .quote, isTappable: true)))
    }

    @Test("A thumbnail that fails to load says so in the quote, whose Try Again loads it again; a tap still jumps")
    func failedThumbnail() async throws {
        let log = ComponentLog()
        let loader = FakeImageLoader(.failure)
        var jumped = 0
        let beach = ImageReference(id: "photo-3", accessibilityLabel: Text(verbatim: "A beach"))
        let quote = Self.quote(.available(kind: .photo, excerpt: Text(verbatim: "Sunset"), thumbnail: beach))
        let drawn = DrawnAccessibility(
            QuoteBlock(quote) { jumped += 1 }
                .imageLoader(loader)
                .log(log.log)
        )
        let failed = QuoteBlockLook.accessibility(
            quote,
            isTappable: true,
            thumbnail: LoadedImageReading(.failed, of: beach, hasLoader: true)
        )
        for _ in 0..<20 where !drawn.applied.contains(failed) {
            await Task.yield()
            drawn.redraw()
        }
        try #require(drawn.applied.contains(failed), "the quote reads the thumbnail that failed")
        #expect(AccessibilityWords(failed).value == "Photo, Sunset, A beach, Couldn't load")
        #expect(AccessibilityWords(failed).actionNames == ["Try Again"])
        #expect(!drawn.applied.contains(LoadedImageLook.retryAccessibility), "the quote's button keeps every tap")
        let asked = loader.pixelSizes.count
        try drawn.performAction(named: "Try Again")
        for _ in 0..<20 where loader.pixelSizes.count == asked {
            await Task.yield()
            drawn.redraw()
        }
        #expect(loader.pixelSizes.count == asked + 1, "Try Again loads the thumbnail again")
        #expect(log.written.filter { $0.level == .info } == [LogCoverageTests.Written(.info, "retryTapped")])
        try drawn.activate { $0.activation == ViewAccessibility.ActionValue(QuoteBlockLook.Action.jump) }
        #expect(jumped == 1)
        // A quote that only shows takes no tap: its thumbnail keeps a button of its own, and VoiceOver its action.
        let shown = DrawnAccessibility(QuoteBlock(quote).imageLoader(FakeImageLoader(.failure)))
        let shownFailed = QuoteBlockLook.accessibility(
            quote,
            isTappable: false,
            thumbnail: LoadedImageReading(.failed, of: beach, hasLoader: true)
        )
        for _ in 0..<20 where !shown.applied.contains(shownFailed) {
            await Task.yield()
            shown.redraw()
        }
        #expect(shown.applied.contains(shownFailed))
        #expect(shown.applied.contains(LoadedImageLook.retryAccessibility))
    }

    @Test("A tap, or VoiceOver's activation, jumps to the original, written at info without the quote's words")
    func tap() throws {
        let log = ComponentLog()
        var jumped = 0
        try DrawnAccessibility(QuoteBlock(Self.text) { jumped += 1 }.log(log.log)).activate()
        #expect(jumped == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "tapped")])
    }

    @Test(
        "It draws inside its frame in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        for quote in [Self.text, Self.photo, Self.quote(.unavailable)] {
            try ComponentDirection.expectDraws(
                QuoteBlock(quote, on: .incomingBubble) {},
                width: 260,
                height: 80,
                family: family,
                direction: direction
            )
        }
    }

    @Test(
        "An author and an excerpt in each script show whole, wrapping at the largest sizes, inside the quote",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.name, textSize: textSize) { author in
            QuoteBlock(QuoteSummary(
                author: author,
                colorSeed: "seed",
                content: .available(kind: .text, excerpt: Text(verbatim: sample.label))
            ))
        }
        try ComponentScripts.checkNarrowTitle(sample.label, textSize: textSize) { excerpt in
            QuoteBlock(QuoteSummary(
                author: Text(verbatim: sample.name),
                colorSeed: "seed",
                content: .available(kind: .photo, excerpt: excerpt)
            ))
        }
    }

    @Test("Its bar, spacing and thumbnail come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = QuoteBlockMetrics(QuoteBlockTokens(), in: theme)
        #expect(standard.barWidth == theme.spacing.xxSmall)
        #expect(standard.spacing == theme.spacing.small)
        #expect(standard.thumbnailSide == theme.sizes.controlSide(.regular))
        let custom = QuoteBlockMetrics(QuoteBlockTokens(barWidth: 4, spacing: 6, thumbnailSide: 50), in: theme)
        #expect(custom.barWidth == TokenSafety.length((4 * theme.density.scale).rounded()))
        #expect(custom.spacing == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(custom.thumbnailSide == TokenSafety.length((50 * theme.density.scale).rounded()))
    }
}
