import NamusKitCore
import SwiftUI

/// The bar above a composer that shows what the next message answers, changes or comments on, with a button that
/// lets it go.
///
/// It draws the app's ``QuoteSummary`` the way a ``QuoteBlock`` does, on the bar's surface, and says what the bar is
/// for: a reply, an edit of the person's own message, or a comment on a post. The close button names what it cancels,
/// as "Cancel reply"; the app clears the quote in `onClose`, and the composer's text stays as it is.
///
/// ```swift
/// if let quoted = draft.quote {
///     QuoteBar(quoted, kind: draft.isEditing ? .edit : .reply) {
///         draft.quote = nil
///     }
/// }
/// ```
///
/// - States: replying, editing, commenting; the quote's own states, from text to an item that isn't on the device.
/// - Interactions: the close button, or VoiceOver's activation of it, runs `onClose`.
///
/// VoiceOver reads the quote as one element that only shows, "Replying to Ada", "Editing" or "Commenting on Ada",
/// then the excerpt or the word for what it quotes, and its thumbnail's state, with "Try Again" once the thumbnail
/// failed to load, as a quote that only shows reads; then the close button, named for what it cancels. Its padding
/// comes from ``QuoteBarTokens`` and the quote's lengths from ``QuoteBlockTokens``; the close button sits at the
/// trailing edge, mirrored in right-to-left languages, and the words wrap at the largest text sizes.
///
/// It writes to the log under "ui.quote-bar": at info the close, with what the bar was for. Never the quote's author
/// or words.
///
/// Don't use it inside a message: a quote in a reply is a ``QuoteBlock``. Don't use it for anything but the item the
/// next message is tied to, such as a draft's attachments: those are the composer's own.
///
/// - Made of: the quote a ``QuoteBlock`` draws, an ``IconButton`` to close, on the bar's surface.
/// - Used by: an app's composer.
public struct QuoteBar: View {
    /// What the next message does with the item the bar shows.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// It answers the item: the reply quotes it.
        case reply
        /// It replaces the item, one of the person's own, with what they type now.
        case edit
        /// It comments on the item, such as a post or a status.
        case comment
    }

    private let quote: QuoteSummary
    private let kind: Kind
    private let onClose: () -> Void

    /// Creates a quote bar.
    ///
    /// - Parameters:
    ///   - quote: What the bar shows of the item, as the app made it.
    ///   - kind: What the next message does with the item; a reply by default.
    ///   - onClose: What the close button does: the app lets the item go, such as clearing its draft's quote.
    public init(_ quote: QuoteSummary, kind: Kind = .reply, onClose: @escaping () -> Void) {
        self.quote = quote
        self.kind = kind
        self.onClose = onClose
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.imageLoader) private var loader
    @EnvironmentLog private var log
    /// Where the thumbnail's load is, as the thumbnail reports it.
    @State private var thumbnailStage = LoadedImageStage.loading
    /// The times VoiceOver's "Try Again" asked to load the thumbnail again.
    @State private var retries = 0

    /// The bar.
    public var body: some View {
        let metrics = QuoteBarMetrics(theme.components.quoteBar, in: theme)
        HStack(alignment: .center, spacing: metrics.padding) {
            // Nothing in the quote takes a tap, so a thumbnail that failed keeps its own button to try again.
            QuoteBlockContent(quote: quote, surface: .bar, thumbnailFailure: .retry, retries: retries)
                .hearsLoadedImage($thumbnailStage)
                .viewAccessibility(QuoteBarLook.quoteAccessibility(quote, kind: kind, thumbnail: thumbnailReading)) {
                    (action: QuoteBlockLook.Action) in
                    if action == .retry {
                        LoadedImageLook.retry(attempt: $retries, events: LoadedImageEvents(log: log))
                    }
                }
            IconButton(QuoteBarLook.closeTitle(kind), systemImage: "xmark") {
                QuoteBarLook.close(kind, events: QuoteBarEvents(log: log), onClose: onClose)
            }
        }
        .padding(metrics.padding)
        .frame(maxWidth: .infinity)
        .surface(SurfaceRequest(role: .bar))
    }

    /// The thumbnail, as VoiceOver reads it in the quote's element; nil for a quote without one.
    private var thumbnailReading: LoadedImageReading? {
        guard case .available(_, _, let thumbnail?) = quote.content else { return nil }
        return LoadedImageReading(thumbnailStage, of: thumbnail, hasLoader: loader != nil)
    }
}

/// What the bar shows and says: the words for each kind, and what its close button does.
enum QuoteBarLook {
    /// What VoiceOver hears of the quote in the bar, with its `thumbnail` as it reads: the quote's own reading, as one
    /// element that only shows, named for what the bar is for and who is quoted.
    static func quoteAccessibility(
        _ quote: QuoteSummary,
        kind: QuoteBar.Kind,
        thumbnail: LoadedImageReading? = nil
    ) -> ViewAccessibility {
        QuoteBlockLook.accessibility(
            quote,
            relation: .custom(label(kind, author: quote.author)),
            isTappable: false,
            thumbnail: thumbnail
        )
    }

    /// What the bar is for, said with the quoted person's name where it matters.
    static func label(_ kind: QuoteBar.Kind, author: Text) -> Text {
        switch kind {
        case .reply:
            QuoteBlockLook.label(.reply, author: author)
        case .edit:
            Text(
                "Editing",
                bundle: #bundle,
                comment: "VoiceOver's name for the bar above the composer while the person changes a message they sent."
            )
        case .comment:
            Text(
                "Commenting on \(author)",
                bundle: #bundle,
                comment: """
                    VoiceOver's name for the bar above the composer while the person comments on a post or a status: \
                    the name of the person who posted it.
                    """
            )
        }
    }

    /// The close button's name: what it cancels.
    static func closeTitle(_ kind: QuoteBar.Kind) -> LocalizedStringResource {
        switch kind {
        case .reply:
            LocalizedStringResource(
                "Cancel reply",
                bundle: #bundle,
                comment: "The close button of the bar above the composer: the next message no longer answers the quote."
            )
        case .edit:
            LocalizedStringResource(
                "Cancel editing",
                bundle: #bundle,
                comment: "The close button of the bar above the composer: the message being changed stays as it was."
            )
        case .comment:
            LocalizedStringResource(
                "Cancel comment",
                bundle: #bundle,
                comment: "The close button of the bar above the composer: the next message won't comment on the post."
            )
        }
    }

    /// What the close button does: writes it with `kind`, then runs `onClose`.
    static func close(_ kind: QuoteBar.Kind, events: QuoteBarEvents, onClose: () -> Void) {
        events.closed(kind)
        onClose()
    }
}

/// The lengths the bar is drawn with, from its tokens over the theme.
struct QuoteBarMetrics: Hashable {
    /// The space around the quote and the close button, and between them.
    let padding: CGFloat

    /// The metrics of a quote bar with `tokens` in `theme`.
    init(_ tokens: QuoteBarTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.small)
    }
}

/// What the bar writes to the log, under "ui.quote-bar": its close, with what it was for. Never the quote.
struct QuoteBarEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.quote-bar"

    /// Events written to `log`, under the bar's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The person closed the bar: the next message no longer does `kind` to the item.
    func closed(_ kind: QuoteBar.Kind) {
        log.info("closed kind=\(name: kind)")
    }
}

#Preview("Quote bar") {
    let quote = QuoteSummary(
        author: Text(verbatim: "Ada"),
        colorSeed: "ada",
        content: .available(kind: .text, excerpt: Text(verbatim: "See you at 5 near the station"))
    )
    ThemesPreview {
        VStack(spacing: 0) {
            ForEach(QuoteBar.Kind.allCases, id: \.self) { kind in
                QuoteBar(quote, kind: kind) {}
            }
        }
    }
}
