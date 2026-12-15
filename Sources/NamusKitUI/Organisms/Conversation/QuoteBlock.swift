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
/// - States: text; a kind of content with or without a caption and a thumbnail; not found; deleted; a reply, a quote
///   or the app's own relation.
/// - Interactions: with `onTap`, a tap, or VoiceOver's activation, jumps to the original; without, a tap on a
///   thumbnail that failed to load tries again.
///
/// VoiceOver reads it as one element: who is quoted, in the words of its `relation` to the item that holds it, as
/// "Replying to Ada" or "Quoting Ada", or the app's own; then the excerpt of text, as "See you at 5", or the word for
/// what it quotes with its caption or its length, as "Photo, Sunset" or "Voice message, 42 seconds", and the
/// thumbnail's label and state, as the thumbnail would read on its own; with `onTap` it's a button. Once the thumbnail
/// fails to load, "Try Again" is one of its actions. The bar's width, the space between the parts and the thumbnail's
/// side come from ``QuoteBlockTokens``; the words keep room for the marks Devanagari, Tamil and Telugu draw past their
/// lines. The bar and the thumbnail sit at the leading edge and the trailing one, mirrored in right-to-left
/// languages.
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
/// - Used by: an app's replies and its composer's reply bar.
public struct QuoteBlock: View {
    /// How the item that holds a quote relates to the item it quotes, which VoiceOver says with the author's name.
    public enum Relation: Sendable, Equatable {
        /// A reply to it, in a conversation or a thread: "Replying to Ada".
        case reply
        /// An item that quotes it, such as a post that shares another with a comment: "Quoting Ada".
        case quote
        /// The app's own words for who is quoted and how, with the author's name in them, read in place of the kit's.
        case custom(Text)
    }

    private let quote: QuoteSummary
    private let relation: Relation
    private let surface: SurfaceRole
    private let onTap: (() -> Void)?

    /// Creates a quote.
    ///
    /// - Parameters:
    ///   - quote: What the quote shows, as the app made it from the item quoted.
    ///   - relation: How the item that holds the quote relates to the item quoted; a reply by default.
    ///   - surface: The surface the quote sits on, such as ``SurfaceRole/outgoingBubble``, which the person's colour
    ///     reads on; the background by default.
    ///   - onTap: What a tap does, such as jumping to the original; nil, the default, for a quote that only shows.
    public init(
        _ quote: QuoteSummary,
        relation: Relation = .reply,
        on surface: SurfaceRole = .background,
        onTap: (() -> Void)? = nil
    ) {
        self.quote = quote
        self.relation = relation
        self.surface = surface
        self.onTap = onTap
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.imageLoader) private var loader
    @EnvironmentLog private var log
    /// Where the thumbnail's load is, as the thumbnail reports it.
    @State private var thumbnailStage = LoadedImageStage.loading
    /// The times VoiceOver's "Try Again" asked to load the thumbnail again.
    @State private var retries = 0

    /// The quote.
    public var body: some View {
        let accessibility = QuoteBlockLook.accessibility(
            quote,
            relation: relation,
            isTappable: onTap != nil,
            thumbnail: thumbnailReading
        )
        Group {
            if onTap != nil {
                Button(action: jump) {
                    QuoteBlockContent(quote: quote, surface: surface, thumbnailFailure: .placeholder, retries: retries)
                }
                .buttonStyle(MarkButtonStyle(focusShape: .roundedRectangle(radius: theme.corners.small)))
            } else {
                // Nothing else takes a tap: a thumbnail that failed keeps its own button to try again.
                QuoteBlockContent(quote: quote, surface: surface, thumbnailFailure: .retry, retries: retries)
            }
        }
        .hearsLoadedImage($thumbnailStage)
        .viewAccessibility(accessibility) { (action: QuoteBlockLook.Action) in
            switch action {
            case .jump: jump()
            case .retry: LoadedImageLook.retry(attempt: $retries, events: LoadedImageEvents(log: log))
            }
        }
    }

    /// The thumbnail, as VoiceOver reads it in the quote's element; nil for a quote without one.
    private var thumbnailReading: LoadedImageReading? {
        guard case .available(_, _, let thumbnail?) = quote.content else { return nil }
        return LoadedImageReading(thumbnailStage, of: thumbnail, hasLoader: loader != nil)
    }

    /// What a tap does: writes it, then runs `onTap`.
    private func jump() {
        guard let onTap else { return }
        QuoteBlockLook.tap(events: QuoteBlockEvents(log: log), onTap: onTap)
    }
}

/// The bar, the words and the thumbnail.
private struct QuoteBlockContent: View {
    let quote: QuoteSummary
    let surface: SurfaceRole
    /// What the thumbnail shows once it fails to load.
    let thumbnailFailure: LoadedImageFailure
    /// The times the quote asked to load the thumbnail again.
    let retries: Int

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
                LoadedImage(thumbnail, failure: thumbnailFailure, retries: retries)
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
    /// What VoiceOver asks of a quote: its activation jumps to the original; "Try Again" loads a thumbnail that failed
    /// to load.
    enum Action: Hashable, Sendable {
        case jump
        case retry
    }

    /// "Original message not found": what shows for an item that isn't on the device.
    static var unavailableWords: LocalizedStringResource {
        LocalizedStringResource(
            "Original message not found",
            bundle: #bundle,
            comment: "What a quote shows in place of an earlier message that isn't on this device, such as one cleared."
        )
    }

    /// What VoiceOver calls a quote of `author`'s, held by an item of `relation` to it: "Replying to Ada", "Quoting
    /// Ada", or the app's own words.
    static func label(_ relation: QuoteBlock.Relation, author: Text) -> Text {
        switch relation {
        case .reply:
            Text(
                "Replying to \(author)",
                bundle: #bundle,
                comment: "VoiceOver's name for a quote of an earlier message above a reply: the quoted person's name."
            )
        case .quote:
            Text(
                "Quoting \(author)",
                bundle: #bundle,
                comment: """
                    VoiceOver's name for a quote of an earlier post or message inside one that shares it with a \
                    comment: the quoted person's name.
                    """
            )
        case .custom(let words):
            words
        }
    }

    /// What VoiceOver hears of `quote`, held by an item of `relation` to it, with its `thumbnail` as it reads: one
    /// element, who is quoted, then what of it shows, as `value(of:thumbnail:)` says; a button that jumps to it where
    /// `isTappable`; and "Try Again" once the thumbnail failed to load.
    static func accessibility(
        _ quote: QuoteSummary,
        relation: QuoteBlock.Relation = .reply,
        isTappable: Bool,
        thumbnail: LoadedImageReading? = nil
    ) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(label(relation, author: quote.author))),
            value: value(of: quote.content, thumbnail: thumbnail),
            traits: isTappable ? .isButton : [],
            activation: isTappable ? ViewAccessibility.ActionValue(Action.jump) : nil,
            actions: thumbnail?.actions(retry: Action.retry) ?? []
        )
    }

    /// The words read after who is quoted: that it isn't there; text's excerpt alone; or the word for what it quotes,
    /// with its caption or, without one, its length, as "Photo, Sunset" or "Voice message, 42 seconds". The
    /// thumbnail's label and state follow, as `thumbnail` reads.
    static func value(
        of content: QuoteSummary.Content,
        thumbnail: LoadedImageReading? = nil
    ) -> ViewAccessibility.Words {
        let shown: [Text]
        switch content {
        case .unavailable:
            return .kit(unavailableWords)
        case .available(.text, let excerpt?, _):
            shown = [excerpt]
        case .available(let kind, let excerpt, _):
            let detail = excerpt ?? kind.length.map { Text($0, format: DurationFormat.spokenStyle) }
            shown = [kind.shownWords] + [detail].compactMap { $0 }
        }
        let words = shown + (thumbnail?.words ?? [])
        return .given(SpokenList.joined(words) ?? Text(verbatim: ""))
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
