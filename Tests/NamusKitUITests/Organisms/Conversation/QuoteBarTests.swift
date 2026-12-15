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

    @Test("VoiceOver reads what the bar is for and who is quoted, then the excerpt or the kind of content")
    func words() {
        let reply = AccessibilityWords(QuoteBarLook.quoteAccessibility(Self.text, kind: .reply))
        #expect(reply.label == "Replying to Asha")
        #expect(reply.value == "See you at 5")
        let edit = AccessibilityWords(QuoteBarLook.quoteAccessibility(Self.text, kind: .edit))
        #expect(edit.label == "Editing")
        #expect(edit.value == "See you at 5")
        let comment = AccessibilityWords(QuoteBarLook.quoteAccessibility(Self.photo, kind: .comment))
        #expect(comment.label == "Commenting on Asha")
        #expect(comment.value == "Photo")
        // The quote in the bar only shows: it isn't a button of its own.
        #expect(!QuoteBarLook.quoteAccessibility(Self.text, kind: .reply).traits.contains(.isButton))
        #expect(QuoteBarLook.quoteAccessibility(Self.text, kind: .reply).element == .ignoringParts)
    }

    @Test("Its close button says what it cancels", arguments: QuoteBar.Kind.allCases)
    func closeNames(kind: QuoteBar.Kind) {
        let expected = switch kind {
        case .reply: "Cancel reply"
        case .edit: "Cancel editing"
        case .comment: "Cancel comment"
        }
        #expect(String(localized: QuoteBarLook.closeTitle(kind)) == expected)
    }

    @Test("The drawn bar applies the quote's reading for its kind")
    func applied() {
        for kind in QuoteBar.Kind.allCases {
            let applied = AppliedAccessibilityReading.values(in: QuoteBar(Self.text, kind: kind) {})
            #expect(applied.contains(QuoteBarLook.quoteAccessibility(Self.text, kind: kind)), "\(kind)")
        }
    }

    @Test("Closing it runs the app's action and writes the kind at info, never the quote's words")
    func close() {
        let log = ComponentLog()
        var closed = 0
        _ = Stage(QuoteBar(Self.text, kind: .edit) { closed += 1 }.log(log.log))
        QuoteBarLook.close(.edit, events: QuoteBarEvents(log: log.log)) { closed += 1 }
        #expect(closed == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "closed kind=edit")])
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
