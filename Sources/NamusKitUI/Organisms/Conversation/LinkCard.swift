import NamusKitCore
import SwiftUI

/// A preview of a link: the page's picture, its title and description, and the host the link really goes to, which a
/// tap opens after asking.
///
/// It draws the app's ``LinkSummary``; the kit never fetches a page. The host always comes from the link's
/// ``LinkDestination``, never from the page, so a preview can't claim another site. A tap asks first, as
/// `confirmsOpeningLinks(_:)` asks for every web link, naming the host, then opens the link through the `openURL`
/// action around the card. A full card, in a message or a post, shows the picture above the words; a compact one, in
/// the composer, shows a thumbnail beside them, or above them at accessibility text sizes, and, with `onRemove`, a
/// button that takes the preview away.
///
/// ```swift
/// LinkCard(preview)
/// LinkCard(draft.preview, style: .compact) {
///     draft.preview = nil
/// }
/// ```
///
/// - States: full or compact; with or without a picture, a title and a description; removable in the composer.
/// - Interactions: a tap, or VoiceOver's activation, asks to open the link; "Remove Preview" runs `onRemove`.
///
/// VoiceOver reads the card as one link: the page's title, then the host, as "A guide, example.com, link", or the host
/// alone where the page has no title, then the picture's label and state, as the picture would read on its own; once
/// the picture fails to load, "Try Again" is one of its actions. "Remove Preview" is a button of its own. The question
/// is the system's dialog, read as the system reads one. The title and the description show at most three lines each,
/// and the title whole at accessibility text sizes; a host too long for the card loses its start, never its end, which
/// names the site. The space around and between the parts, the picture's shape and the thumbnail's side come from
/// ``LinkCardTokens``.
///
/// It writes to the log under "ui.link-card": at info a tap that asks to open the link, and a preview removed. The
/// question writes its own entries under "ui.link-confirmation". Never the address, the host or the page's words.
///
/// Don't use it for a link the app trusts, such as its own help page: that's a plain `Link`. Don't use it for a file:
/// that's a file card.
///
/// - Made of: a ``LoadedImage`` for the picture, the title, description and host in text roles, an ``IconButton`` to
///   remove, a `Button` in the kit's mark style, `confirmsOpeningLinks(_:)`, and the card `surface(_:)`.
/// - Used by: an app's messages, posts and composer drafts with links.
public struct LinkCard: View {
    /// How much of the preview shows.
    public enum Style: Sendable, Hashable {
        /// The picture above the title, the description and the host: in a message or a post.
        case full
        /// A thumbnail beside the title and the host: in the composer, above a draft.
        case compact
    }

    private let link: LinkSummary
    private let style: Style
    private let onRemove: (() -> Void)?

    /// Creates a link's preview.
    ///
    /// - Parameters:
    ///   - link: What the preview shows, as the app built it.
    ///   - style: Full, the default, or compact.
    ///   - onRemove: What "Remove Preview" does; nil, the default, for no button.
    public init(_ link: LinkSummary, style: Style = .full, onRemove: (() -> Void)? = nil) {
        self.link = link
        self.style = style
        self.onRemove = onRemove
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The card.
    public var body: some View {
        let metrics = LinkCardMetrics(theme.components.linkCard, in: theme)
        HStack(alignment: .top, spacing: metrics.spacing) {
            LinkCardButton(link: link, style: style, metrics: metrics)
            if let onRemove {
                IconButton(Text(LinkCardLook.removeWords), systemImage: "xmark", style: .borderless) {
                    LinkCardLook.remove(events: LinkCardEvents(log: log), onRemove: onRemove)
                }
            }
        }
        .padding(metrics.padding)
        .surface(.card)
        .confirmsOpeningLinks(.always)
    }
}

/// The card's one button, inside the question the link asks: the openURL it reads is the one that asks first.
private struct LinkCardButton: View {
    let link: LinkSummary
    let style: LinkCard.Style
    let metrics: LinkCardMetrics

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.openURL) private var openURL
    @Environment(\.imageLoader) private var loader
    @EnvironmentLog private var log
    /// Where the picture's load is, as the picture reports it.
    @State private var picture = LoadedImageStage.loading
    /// The times VoiceOver's "Try Again" asked to load the picture again.
    @State private var retries = 0

    var body: some View {
        let open = { LinkCardLook.open(link, with: openURL, events: LinkCardEvents(log: log)) }
        let reading = link.image.map { LoadedImageReading(picture, of: $0, hasLoader: loader != nil) }
        Button(action: open) {
            switch style {
            case .full: LinkCardFull(link: link, metrics: metrics, retries: retries)
            case .compact: LinkCardCompact(link: link, metrics: metrics, retries: retries)
            }
        }
        .buttonStyle(MarkButtonStyle(focusShape: .roundedRectangle(radius: theme.corners.small)))
        .hearsLoadedImage($picture)
        .viewAccessibility(LinkCardLook.accessibility(link, picture: reading)) { (action: LinkCardLook.Action) in
            switch action {
            case .open: open()
            case .retry: LoadedImageLook.retry(attempt: $retries, events: LoadedImageEvents(log: log))
            }
        }
    }
}

/// A full card's picture above its words.
private struct LinkCardFull: View {
    let link: LinkSummary
    let metrics: LinkCardMetrics
    /// The times the card asked to load the picture again.
    let retries: Int

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing) {
            if let image = link.image {
                LoadedImage(image, failure: .placeholder, retries: retries)
                    .aspectRatio(metrics.imageAspectRatio, contentMode: .fit)
            }
            LinkCardWords(link: link, showsDetail: true)
        }
    }
}

/// A compact card's thumbnail beside its words, or above them at accessibility text sizes.
private struct LinkCardCompact: View {
    let link: LinkSummary
    let metrics: LinkCardMetrics
    /// The times the card asked to load the thumbnail again.
    let retries: Int

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let layout = theme.sideBySideLayout(alignment: .top, spacing: metrics.spacing, stackedSpacing: metrics.spacing)
        layout {
            if let image = link.image {
                LoadedImage(image, failure: .placeholder, retries: retries)
                    .frame(width: metrics.thumbnailSide, height: metrics.thumbnailSide)
            }
            LinkCardWords(link: link, showsDetail: false)
        }
    }
}

/// The page's title and description, and the host the link goes to.
private struct LinkCardWords: View {
    let link: LinkSummary
    let showsDetail: Bool

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            if let title = link.title {
                title
                    .textRole(.headline)
                    .lineLimit(theme.stacksContent ? nil : LinkCardLook.titleLineLimit)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if showsDetail, let detail = link.detail {
                detail
                    .textRole(.secondary)
                    .lineLimit(LinkCardLook.detailLineLimit)
            }
            Text(verbatim: link.destination.host)
                .textRole(.caption)
                .lineLimit(1)
                .truncationMode(LinkCardLook.hostTruncation)
        }
        .textMarkRoom(.vertical)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What a link card reads as, and what its buttons do.
enum LinkCardLook {
    /// What VoiceOver asks of a card: its activation asks to open the link; "Try Again" loads a picture that failed to
    /// load.
    enum Action: Hashable, Sendable {
        case open
        case retry
    }

    /// The most lines a page's title shows: it's someone else's words, of any length, and a card stays a card in a
    /// conversation. At accessibility text sizes the title shows whole, on as many lines as it takes.
    static let titleLineLimit = 3

    /// The most lines a page's description shows: it's the page's own words, read after its title.
    static let detailLineLimit = 3

    /// Where a host too long for the card is cut: at its start, so its end, which names the site, always shows, as
    /// "…attacker.example" rather than "accounts.bank.example…".
    static let hostTruncation = Text.TruncationMode.head

    /// "Remove Preview": the compact card's button that takes the preview away.
    static var removeWords: LocalizedStringResource {
        LocalizedStringResource(
            "Remove Preview",
            bundle: #bundle,
            comment: "The button on a link's preview above a message being written that takes the preview away."
        )
    }

    /// What VoiceOver hears of `link`'s card, with its picture as `picture` reads; nil for a card without one.
    static func accessibility(_ link: LinkSummary, picture: LoadedImageReading? = nil) -> ViewAccessibility {
        accessibility(title: link.title, host: link.destination.host, picture: picture)
    }

    /// What VoiceOver hears of a card titled `title` whose link goes to `host`: one link, its title then the host, or
    /// the host alone where there's no title, then the picture's label and state as `picture` reads; with "Try Again"
    /// among its actions once the picture failed to load.
    static func accessibility(title: Text?, host: String, picture: LoadedImageReading? = nil) -> ViewAccessibility {
        let hostWords = Text(verbatim: host)
        let after = (title == nil ? [] : [hostWords]) + (picture?.words ?? [])
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(title ?? hostWords)),
            value: SpokenList.joined(after).map { .given($0) },
            traits: .isLink,
            activation: ViewAccessibility.ActionValue(Action.open),
            actions: picture?.actions(retry: Action.retry) ?? []
        )
    }

    /// What a tap does: writes it, then asks `openURL`, the action around the card, which asks before it opens.
    @MainActor
    static func open(_ link: LinkSummary, with openURL: OpenURLAction, events: LinkCardEvents) {
        events.tapped()
        openURL(link.destination.url)
    }

    /// What "Remove Preview" does: writes it, then runs `onRemove`.
    static func remove(events: LinkCardEvents, onRemove: () -> Void) {
        events.removed()
        onRemove()
    }
}

/// The lengths and shape a link card is drawn with, from its tokens over the theme.
struct LinkCardMetrics: Hashable {
    /// The space around the parts, inside the card.
    let padding: CGFloat
    /// The space between the picture, the words and the button.
    let spacing: CGFloat
    /// A full card's picture's width divided by its height.
    let imageAspectRatio: CGFloat
    /// The side of a compact card's thumbnail.
    let thumbnailSide: CGFloat

    /// The metrics of a card with `tokens` in `theme`.
    init(_ tokens: LinkCardTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.medium)
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xSmall)
        let ratio = tokens.imageAspectRatio ?? LinkCardTokens.standardImageAspectRatio
        imageAspectRatio = ratio > 0 && ratio.isFinite ? ratio : LinkCardTokens.standardImageAspectRatio
        thumbnailSide = TokenSafety.spacing(tokens.thumbnailSide, in: theme, standard: theme.sizes.controlSide(.large))
    }
}

/// What a link card writes to the log, under "ui.link-card": a tap that asks to open the link, and a preview removed.
/// Never the address, the host or the page's words.
struct LinkCardEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.link-card"

    /// Events written to `log`, under the link card's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the card, which asks to open the link.
    func tapped() {
        log.info("tapped")
    }

    /// A person removed the preview.
    func removed() {
        log.info("removed")
    }
}

#Preview("Link card") {
    ThemesPreview {
        if let url = URL(string: "https://example.com/guide"), let destination = LinkDestination(url: url) {
            LinkCard(LinkSummary(
                destination: destination,
                title: Text(verbatim: "A guide to getting started"),
                detail: Text(verbatim: "Everything you need for your first week.")
            ))
            LinkCard(LinkSummary(destination: destination, title: Text(verbatim: "A guide")), style: .compact) {}
        }
    }
    .frame(width: 320)
}
