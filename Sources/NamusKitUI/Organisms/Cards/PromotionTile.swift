import NamusKitCore
import SwiftUI

/// One group of offers on a small card, in a row that scrolls sideways on a product's page, a cart or a checkout, which
/// opens the app's list of them: "Card offers", "Up to ₹750 off with select debit cards", "4 offers".
///
/// ```swift
/// ScrollView(.horizontal) {
///     HStack(alignment: .top) {
///         ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
///             PromotionTile(
///                 group.title,
///                 headline: Text(verbatim: group.headline),
///                 detail: Text("\(group.offers.count) offers"),
///                 systemImage: group.systemImage,
///                 isApplied: group.isApplied,
///                 index: index
///             ) {
///                 showOffers(group)
///             }
///             .frame(width: 180)
///         }
///     }
/// }
/// ```
///
/// The tile shows the app's words as they are: the group's title, after its symbol on a tile filled in the accent
/// where the app gives one; the headline under them, in two lines, and as many as it needs at accessibility text
/// sizes; then the app's detail, such as how many offers the group holds. An offer in use shows the check a coupon
/// field shows for an applied code, and "Applied", in success's tone. Given the app's reason an offer can't be
/// used, such as "Not on this order", the tile is a disabled card that says why: dimmed, its symbol too, and taking no
/// taps. The kit works out none of the words, so a tile never claims an amount, a count or a state the app didn't give.
/// Every part starts at the leading edge, so it mirrors right to left, and the words wrap rather than being cut short,
/// so the tile grows taller at large text sizes and a row shows fewer.
///
/// VoiceOver reads the tile as one button, by its words in the order drawn: "Card offers, Up to ₹750 off with select
/// debit cards, 4 offers", then "Applied" or the reason, and "dimmed" while the offer can't be used. It skips the
/// symbol, which the title explains. Hardware keyboards and Full Keyboard Access reach it, and it takes taps over at
/// least ``HitArea/minimumSize``.
///
/// It writes to the log under "ui.promotion-tile", at info, each tap that opens the list, with the tile's place in its
/// row. Never its words, an offer's code or an amount.
///
/// Don't put an offer's code or terms on the tile: the list it opens shows those. Don't put buttons in it: the tile is
/// one button.
///
/// - Made of: an ``IconTile`` of the app's symbol, the app's words in text looks, and the check and "Applied" as a
///   ``Highlight``'s label, as one button in the ``CardSurfaceButtonStyle``.
/// - Used by: an app's rows of offers on a product's page, a cart or a checkout.
public struct PromotionTile: View {
    private let title: Text
    private let headline: Text
    private let detail: Text?
    private let systemImage: String?
    private let isApplied: Bool
    private let unavailableReason: Text?
    private let index: Int
    private let action: () -> Void

    /// Creates a tile titled by a localized string from the app's main bundle.
    public init(
        _ titleKey: LocalizedStringKey,
        headline: Text,
        detail: Text? = nil,
        systemImage: String? = nil,
        isApplied: Bool = false,
        unavailableReason: Text? = nil,
        index: Int,
        action: @escaping () -> Void
    ) {
        self.init(
            Text(titleKey),
            headline: headline,
            detail: detail,
            systemImage: systemImage,
            isApplied: isApplied,
            unavailableReason: unavailableReason,
            index: index,
            action: action
        )
    }

    /// Creates a tile titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        headline: Text,
        detail: Text? = nil,
        systemImage: String? = nil,
        isApplied: Bool = false,
        unavailableReason: Text? = nil,
        index: Int,
        action: @escaping () -> Void
    ) {
        self.init(
            Text(titleResource),
            headline: headline,
            detail: detail,
            systemImage: systemImage,
            isApplied: isApplied,
            unavailableReason: unavailableReason,
            index: index,
            action: action
        )
    }

    /// Creates a tile titled by a string shown as it is, such as a group's name from the app's server.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        headline: Text,
        detail: Text? = nil,
        systemImage: String? = nil,
        isApplied: Bool = false,
        unavailableReason: Text? = nil,
        index: Int,
        action: @escaping () -> Void
    ) {
        self.init(
            Text(title),
            headline: headline,
            detail: detail,
            systemImage: systemImage,
            isApplied: isApplied,
            unavailableReason: unavailableReason,
            index: index,
            action: action
        )
    }

    /// Creates a tile titled by a `Text` you have formatted.
    ///
    /// - Parameters:
    ///   - title: The group's name, such as "Card offers" or "Cashback".
    ///   - headline: The group's best offer, in a few words: two lines show, and every line at accessibility text
    ///     sizes.
    ///   - detail: More about the group, such as how many offers it holds; none by default.
    ///   - systemImage: The SF Symbol for the group, shown before its title on a tile filled in the accent; none by
    ///     default.
    ///   - isApplied: Whether an offer of the group is in use on the order: the check and "Applied" show. False by
    ///     default.
    ///   - unavailableReason: The app's words for why the group's offers can't be used, such as "Not on this order":
    ///     the tile is disabled and shows them. Nil, the default, for a tile people can open.
    ///   - index: Its place in its row, from 0: what the log writes.
    ///   - action: What a tap does: opens the app's list of the group's offers.
    public init(
        _ title: Text,
        headline: Text,
        detail: Text? = nil,
        systemImage: String? = nil,
        isApplied: Bool = false,
        unavailableReason: Text? = nil,
        index: Int,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.headline = headline
        self.detail = detail
        self.systemImage = systemImage
        self.isApplied = isApplied
        self.unavailableReason = unavailableReason
        self.index = index
        self.action = action
    }

    @EnvironmentLog private var log

    /// The tile.
    public var body: some View {
        Button {
            PromotionTileLook.open(index: index, events: PromotionTileEvents(log: log), action: action)
        } label: {
            PromotionTileLabel(
                title: title,
                headline: headline,
                detail: detail,
                systemImage: systemImage,
                isApplied: isApplied,
                unavailableReason: unavailableReason
            )
        }
        .buttonStyle(.cardSurface)
        .disabled(unavailableReason != nil)
    }
}

/// A promotion tile's symbol and words, padded as its card needs, from the leading edge: inside the card's button, so
/// it reads whether the button is enabled, and dims the symbol's tile, which keeps colours of its own, with it.
private struct PromotionTileLabel: View {
    let title: Text
    let headline: Text
    let detail: Text?
    let systemImage: String?
    let isApplied: Bool
    let unavailableReason: Text?

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let titleLayout = theme.sideBySideLayout(spacing: theme.spacing.small, stackedSpacing: theme.spacing.xSmall)
        VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
            titleLayout {
                if let systemImage {
                    IconTile(
                        Icon(systemImage: systemImage, textStyle: PromotionTileLook.titleLook.textStyle),
                        fill: .accent
                    )
                    .opacity(isEnabled ? 1 : theme.opacities.disabled)
                }
                title
                    .textLook(PromotionTileLook.titleLook)
                    .fixedSize(horizontal: false, vertical: true)
            }
            headline
                .textLook(PromotionTileLook.headlineLook)
                .lineLimit(textSize.isAccessibilitySize ? nil : PromotionTileLook.headlineLineLimit)
                .fixedSize(horizontal: false, vertical: true)
            if let detail {
                detail
                    .textLook(PromotionTileLook.detailLook)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if isApplied {
                HighlightLabel(highlight: PromotionTileLook.appliedHighlight)
            }
            if let unavailableReason {
                unavailableReason
                    .textLook(PromotionTileLook.reasonLook)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(theme.spacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .textMarkRoom()
    }
}

/// How a promotion tile looks, and what a tap on it does: pure value code, but for the tap, which writes to the log.
enum PromotionTileLook {
    /// The group's title: a short heading, which the symbol's tile is sized to.
    static let titleLook = TextLook(.headline)

    /// The headline, the group's best offer: running text.
    static let headlineLook = TextLook(.body)

    /// The app's detail, such as how many offers the group holds: a supporting line.
    static let detailLook = TextLook(.secondary)

    /// Why the group's offers can't be used: a small note, last on the tile.
    static let reasonLook = TextLook(.caption)

    /// The most lines the headline shows, but at accessibility text sizes, where it shows every line: the app's words,
    /// of any length, and a tile stays a tile in its row.
    static let headlineLineLimit = 2

    /// What a tile shows while an offer of its group is in use: the check a coupon field shows for an applied code,
    /// and the kit's "Applied", in success's tone, so the two read alike.
    static let appliedHighlight = Highlight(
        Text(KitWords.applied),
        systemImage: CouponFieldLook.appliedSymbol,
        tone: .success
    )

    /// What a tap does: writes the tile's place in its row, then runs the app's `action`, which opens its list of
    /// offers.
    static func open(index: Int, events: PromotionTileEvents, action: () -> Void) {
        events.opened(index: index)
        action()
    }
}

/// What a promotion tile writes to the log, under "ui.promotion-tile": each tap that opens the app's list, with the
/// tile's place in its row. Never its words, an offer's code or an amount.
struct PromotionTileEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.promotion-tile"

    /// Events written to `log`, under the promotion tile's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the tile at `index` in its row, which opens the app's list of offers.
    func opened(index: Int) {
        log.info("opened index=\(index)")
    }
}

#Preview("Promotion tile") {
    ThemesPreview {
        HStack(alignment: .top) {
            PromotionTile(
                String("Card offers"),
                headline: Text(verbatim: "Up to ₹750 off with select debit cards"),
                detail: Text(verbatim: "4 offers"),
                systemImage: "creditcard",
                index: 0
            ) {}
            PromotionTile(
                String("Cashback"),
                headline: Text(verbatim: "₹50 back on orders over ₹999"),
                systemImage: "arrow.uturn.backward.circle",
                isApplied: true,
                index: 1
            ) {}
            PromotionTile(
                String("Partner offer"),
                headline: Text(verbatim: "Free delivery with a partner plan"),
                systemImage: "shippingbox",
                unavailableReason: Text(verbatim: "Not on this order"),
                index: 2
            ) {}
        }
        .frame(width: 560)
    }
}
