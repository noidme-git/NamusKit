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

    @Test("VoiceOver reads who is quoted, then the excerpt, or the kind of content where there's none")
    func words() {
        #expect(AccessibilityWords(QuoteBlockLook.accessibility(Self.text, isTappable: false)).label
            == "Replying to Asha")
        #expect(AccessibilityWords(QuoteBlockLook.accessibility(Self.text, isTappable: false)).value
            == "See you at 5")
        #expect(AccessibilityWords(QuoteBlockLook.accessibility(Self.photo, isTappable: false)).value == "Photo")
        let unavailable = QuoteBlockLook.accessibility(Self.quote(.unavailable), isTappable: false)
        #expect(AccessibilityWords(unavailable).value == "Original message not found")
        let deleted = QuoteBlockLook.accessibility(Self.quote(.available(kind: .deleted)), isTappable: false)
        #expect(AccessibilityWords(deleted).value == "This message was deleted")
        // A quote that jumps to the original is a button; one that only shows isn't.
        #expect(QuoteBlockLook.accessibility(Self.text, isTappable: true).traits.contains(.isButton))
        #expect(QuoteBlockLook.accessibility(Self.text, isTappable: true).activation != nil)
        #expect(!QuoteBlockLook.accessibility(Self.text, isTappable: false).traits.contains(.isButton))
        let applied = AppliedAccessibilityReading.values(in: QuoteBlock(Self.photo, on: .incomingBubble) {})
        #expect(applied.contains(QuoteBlockLook.accessibility(Self.photo, isTappable: true)))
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
