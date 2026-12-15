import NamusKitCore
import SwiftUI

/// A quote of an earlier item, inside a reply or above the composer: who wrote it, in their colour beside a bar of the
/// same colour, and a short part of it, or the kind of thing it was, such as "Photo", with a thumbnail of it.
///
/// It draws the app's ``QuoteSummary``. Text shows its excerpt, at most two lines; a photo, a video or another kind
/// shows its symbol, then its caption or its word, and a thumbnail where the app gives one; a video or a voice message
/// shows its length. An item that isn't on the device shows "Original message not found", and one its author deleted
/// "This message was deleted". The author's name and the bar take the person's colour from the theme
/// (``ResolvedTheme/personColor(seed:on:)``), worked out for the `surface` the quote sits on, so the name reads there.
/// With `onTap`, a tap jumps to the original.
///
/// ```swift
/// QuoteBlock(reply.quote, on: .outgoingBubble) {
///     conversation.scroll(to: reply.quotedID)
/// }
/// ```
///
/// - States: text; a kind of content with or without a caption and a thumbnail; not found; deleted.
/// - Interactions: with `onTap`, a tap, or VoiceOver's activation, jumps to the original.
///
/// VoiceOver reads it as one element, "Replying to Ada", then the excerpt or the word for what it quotes, as "See you
/// at 5" or "Photo"; with `onTap` it's a button. The bar's width, the space between the parts and the thumbnail's side
/// come from ``QuoteBlockTokens``; the words keep room for the marks Devanagari, Tamil and Telugu draw past their
/// lines.
/// The bar and the thumbnail sit at the leading edge and the trailing one, mirrored in right-to-left languages.
///
/// It writes to the log under "ui.quote-block": at info a tap that jumps to the original. Never the author or the
/// words.
///
/// Don't use it for a forwarded item: that's the bubble's "Forwarded" caption. Don't show who someone is by the colour
/// alone: the name is always there.
///
/// - Made of: the author's name in a text look and the person's colour, a bar in that colour, an ``Icon`` for the kind
///   of content, the excerpt or the kind's word in a text role, a ``DurationText`` for a length, a ``LoadedImage`` for
///   the thumbnail, a ``TextMarkRoom``, and, with `onTap`, a `Button` in the kit's mark style.
/// - Used by: ``Bubble``'s quote, ``QuoteBar``, and an app's replies.
public struct QuoteBlock: View {
    private let quote: QuoteSummary
    private let surface: SurfaceRole
    private let onTap: (() -> Void)?

    /// Creates a quote.
    ///
    /// - Parameters:
    ///   - quote: What the quote shows, as the app made it from the item quoted.
    ///   - surface: The surface the quote sits on, such as ``SurfaceRole/outgoingBubble``, which the person's colour
    ///     reads on; the background by default.
    ///   - onTap: What a tap does, such as jumping to the original; nil, the default, for a quote that only shows.
    public init(_ quote: QuoteSummary, on surface: SurfaceRole = .background, onTap: (() -> Void)? = nil) {
        self.quote = quote
        self.surface = surface
        self.onTap = onTap
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The quote.
    public var body: some View {
        if let onTap {
            let tap = { QuoteBlockLook.tap(events: QuoteBlockEvents(log: log), onTap: onTap) }
            Button(action: tap) {
                QuoteBlockContent(quote: quote, surface: surface)
            }
            .buttonStyle(MarkButtonStyle(focusShape: .roundedRectangle(radius: theme.corners.small)))
            .viewAccessibility(QuoteBlockLook.accessibility(quote, isTappable: true)) { (_: QuoteBlockLook.Action) in
                tap()
            }
        } else {
            QuoteBlockContent(quote: quote, surface: surface)
                .viewAccessibility(QuoteBlockLook.accessibility(quote, isTappable: false))
        }
    }
}

/// The bar, the words and the thumbnail: the quote as it's drawn, which ``QuoteBar`` reads in its own words.
struct QuoteBlockContent: View {
    let quote: QuoteSummary
    let surface: SurfaceRole

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let metrics = QuoteBlockMetrics(theme.components.quoteBlock, in: theme)
        let colour = theme.personColor(seed: quote.colorSeed, on: surface)
        HStack(alignment: .top, spacing: metrics.spacing) {
            Capsule()
                .fill(colour)
                .frame(width: metrics.barWidth)
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                quote.author
                    .textLook(TextLook(.label, coloring: .inherited))
                    .foregroundStyle(colour)
                    .fixedSize(horizontal: false, vertical: true)
                QuoteBlockExcerpt(content: quote.content)
            }
            .textMarkRoom(.vertical)
            .frame(maxWidth: .infinity, alignment: .leading)
            if case .available(_, _, let thumbnail?) = quote.content {
                LoadedImage(thumbnail)
                    .frame(width: metrics.thumbnailSide, height: metrics.thumbnailSide)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// What the quote says of the item: its excerpt, or its kind's symbol and word, or that it isn't there.
private struct QuoteBlockExcerpt: View {
    let content: QuoteSummary.Content

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxSmall) {
            switch content {
            case .unavailable:
                Text(QuoteBlockLook.unavailableWords)
            case .available(let kind, let excerpt, _):
                if let symbol = kind.systemImage {
                    Icon(systemImage: symbol, coloring: .inherited)
                }
                (excerpt ?? kind.shownWords)
                    .lineLimit(2)
                if excerpt == nil, let length = kind.length {
                    DurationText(length)
                }
            }
        }
        .textRole(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// What a quote reads as, and what its tap does.
enum QuoteBlockLook {
    /// The one thing VoiceOver's activation does: jump to the original.
    enum Action: Hashable, Sendable {
        case jump
    }

    /// "Original message not found": what shows for an item that isn't on the device.
    static var unavailableWords: LocalizedStringResource {
        LocalizedStringResource(
            "Original message not found",
            bundle: #bundle,
            comment: "What a quote shows in place of an earlier message that isn't on this device, such as one cleared."
        )
    }

    /// "Replying to Ada": what VoiceOver calls a quote of `author`'s.
    static func label(author: Text) -> Text {
        Text(
            "Replying to \(author)",
            bundle: #bundle,
            comment: "VoiceOver's name for a quote of an earlier message above a reply: the quoted person's name."
        )
    }

    /// What VoiceOver hears of `quote`: one element, who is quoted, then the excerpt, the word for what it quotes, or
    /// that it isn't there; a button that jumps to it where `isTappable`.
    static func accessibility(_ quote: QuoteSummary, isTappable: Bool) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(label(author: quote.author))),
            value: value(of: quote.content),
            traits: isTappable ? .isButton : [],
            activation: isTappable ? ViewAccessibility.ActionValue(Action.jump) : nil
        )
    }

    /// The words read after who is quoted.
    static func value(of content: QuoteSummary.Content) -> ViewAccessibility.Words {
        switch content {
        case .unavailable:
            .kit(unavailableWords)
        case .available(let kind, let excerpt, _):
            if let excerpt {
                .given(excerpt)
            } else if let words = kind.kitWords {
                .kit(words)
            } else {
                .given(kind.shownWords)
            }
        }
    }

    /// What a tap does: writes it, then runs `onTap`.
    static func tap(events: QuoteBlockEvents, onTap: () -> Void) {
        events.tapped()
        onTap()
    }
}

/// The lengths a quote is drawn with, from its tokens over the theme.
struct QuoteBlockMetrics: Hashable {
    /// The width of the bar at the leading edge.
    let barWidth: CGFloat
    /// The space between the bar, the words and the thumbnail.
    let spacing: CGFloat
    /// The side of the thumbnail.
    let thumbnailSide: CGFloat

    /// The metrics of a quote with `tokens` in `theme`.
    init(_ tokens: QuoteBlockTokens, in theme: ResolvedTheme) {
        barWidth = TokenSafety.spacing(tokens.barWidth, in: theme, standard: theme.spacing.xxSmall)
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
        thumbnailSide = TokenSafety.spacing(
            tokens.thumbnailSide,
            in: theme,
            standard: theme.sizes.controlSide(.regular)
        )
    }
}

/// What a quote writes to the log, under "ui.quote-block": a tap that jumps to the original. Never its words.
struct QuoteBlockEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.quote-block"

    /// Events written to `log`, under the quote's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the quote to jump to the original.
    func tapped() {
        log.info("tapped")
    }
}

#Preview("Quote block") {
    let text = QuoteSummary(
        author: Text(verbatim: "Ada"),
        colorSeed: "ada",
        content: .available(kind: .text, excerpt: Text(verbatim: "See you at 5 near the station"))
    )
    let voice = QuoteSummary(
        author: Text(verbatim: "Grace"),
        colorSeed: "grace",
        content: .available(kind: .voice(.seconds(42)))
    )
    ThemesPreview {
        QuoteBlock(text, on: .incomingBubble) {}
        QuoteBlock(voice, on: .incomingBubble)
        QuoteBlock(QuoteSummary(author: Text(verbatim: "Alan"), colorSeed: "alan", content: .unavailable))
    }
    .frame(width: 280)
}
