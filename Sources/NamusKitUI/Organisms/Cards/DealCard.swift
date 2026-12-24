import NamusKitCore
import SwiftUI

/// A product on offer for a while, on a card: its photo, its name, its price, the time to the deal's start or end, and
/// how much of it people have claimed. For a flash sale, a deal of the day, an early-bird price or a limited drop.
///
/// ```swift
/// DealCard(
///     deal.product,
///     ends: deal.end,
///     endedText: Text("Deal ended"),
///     claimed: DealCard.Claim(deal.claimedShare, label: Text("Claimed"))
/// ) {
///     open(deal)
/// }
/// DealCard(
///     deal.product,
///     opening: DealCard.Opening(deal.start, label: Text("Starts in")),
///     ends: deal.end,
///     endedText: Text("Deal ended")
/// ) {
///     open(deal)
/// }
/// ```
///
/// The card shows the deal's phase at each moment, from the app's own start, end and stock, and draws again as it
/// changes, at the start and at the end:
///
/// - Before its start, the app's words for the wait, such as "Starts in", and the time to the start, which never
///   warns: nothing is ending.
/// - While it's live, the time to its end, as a ``Countdown`` counts it, warning in the last hour.
/// - While few are left, the same, with how many are left, as the app's stock says: "Only 3 left".
/// - Once nothing is left, "Out of stock", or "Not available here", and no time: there's nothing to hurry for.
/// - Once it has ended, the app's words for it, such as "Deal ended", whatever is left.
///
/// The share claimed shows as a bar with the app's words for it, such as "Claimed", once the deal is open, as the app
/// counts it; never before its start. The price, one price with the price before it where the app gives one, a range or
/// a price per period, shows as a ``PriceLabel`` shows it, and a product someone paid to show is always marked
/// sponsored. The card works out no
/// time, stock or share of its own: it never invents urgency, never starts a countdown again, and never moves an end.
///
/// - States: upcoming, live, almost gone, sold out, ended; sponsored or not; with a share claimed or without.
/// - Interactions: a tap opens the deal.
///
/// VoiceOver reads the card as one button, its words in the order shown: the name, the price, the time with its own
/// label ("Time left", or the app's words before the start) and the share claimed, as a whole percentage; its photo is
/// left out, as the name says what it is. The time is read when VoiceOver reaches the card, and the card never
/// announces it: the deals in a grid often end together, and each saying so would talk over the others. Everything
/// wraps at every text size and starts at the leading edge, so it mirrors in right-to-left languages.
///
/// It writes to the log under "ui.deal-card": at info a person opening it, with the product's identifier redacted; at
/// debug its phase as it appears and as it changes. Never the product's name, its price, the time or the share. Its
/// countdown writes its own phases, and its photo its loads.
///
/// Its photo takes a product photo's shape from the theme, ``ProductCardTokens/imageAspectRatio``, as a
/// ``ProductCard`` in a grid does, so the two look alike side by side.
///
/// Don't use it for a product that isn't on a time-limited deal: that's a ``ProductCard``. Don't give it an end the app
/// doesn't hold to.
///
/// - Made of: a ``LoadedImage``, a ``SponsoredMark``, the name in a text role, a ``PriceLabel``, a ``Countdown`` or a
///   ``CountdownText`` with the app's words, a ``StockStatusText`` and a `Gauge` in the ``CapacityGaugeStyle``, as one
///   button in the ``CardSurfaceButtonStyle``.
/// - Used by: an app's deals, sales and drops.
public struct DealCard: View {
    /// When a deal opens, and the app's words for the wait before it, such as "Starts in".
    public struct Opening: Sendable, Equatable {
        /// When the deal opens, as the app knows it.
        public var date: Date
        /// What the card says before the time to the start, in the app's words, such as "Starts in".
        public var label: Text

        /// Creates a deal's opening.
        ///
        /// - Parameters:
        ///   - date: When the deal opens.
        ///   - label: What the card says before the time to the start, such as "Starts in".
        public init(_ date: Date, label: Text) {
            self.date = date
            self.label = label
        }
    }

    /// How much of a deal people have claimed, as the app counts it, and the app's word for it, such as "Claimed".
    public struct Claim: Sendable, Equatable {
        /// The share claimed, from 0 to 1; a share outside them is drawn at the nearer end.
        public var share: Double
        /// What the bar is called, in the app's words, such as "Claimed".
        public var label: Text

        /// Creates a deal's claimed share.
        ///
        /// - Parameters:
        ///   - share: The share claimed, from 0 to 1.
        ///   - label: What the bar is called, such as "Claimed".
        public init(_ share: Double, label: Text) {
            self.share = share
            self.label = label
        }
    }

    private let product: ProductSummary
    private let opening: Opening?
    private let ends: Date
    private let endedText: Text
    private let claim: Claim?
    private let onOpen: () -> Void

    /// Creates a deal's card.
    ///
    /// - Parameters:
    ///   - product: What's on offer, with its price and its stock as the app has them.
    ///   - opening: When the deal opens, with the app's words for the wait; nil, the default, for a deal open now.
    ///   - ends: When the deal ends, as the app holds to it.
    ///   - endedText: What shows once it has ended, in place of the time, such as "Deal ended".
    ///   - claimed: How much of it people have claimed, as the app counts it; nil, the default, shows no bar.
    ///   - onOpen: What a tap on the card does: open the deal.
    public init(
        _ product: ProductSummary,
        opening: Opening? = nil,
        ends: Date,
        endedText: Text,
        claimed: Claim? = nil,
        onOpen: @escaping () -> Void
    ) {
        self.product = product
        self.opening = opening
        self.ends = ends
        self.endedText = endedText
        claim = claimed
        self.onOpen = onOpen
    }

    /// The card, drawn again at the deal's start and at its end.
    public var body: some View {
        TimelineView(DealCardLook.schedule(opens: opening?.date, ends: ends)) { context in
            DealCardFace(
                product: product,
                now: context.date,
                opening: opening,
                ends: ends,
                endedText: endedText,
                claim: claim,
                onOpen: onOpen
            )
        }
    }
}

/// A deal's card at one moment, in the phase the moment puts it in. ``DealCard`` draws it at each moment its schedule
/// gives; the tests draw it at a fixed one.
struct DealCardFace: View {
    let product: ProductSummary
    let now: Date
    let opening: DealCard.Opening?
    let ends: Date
    let endedText: Text
    let claim: DealCard.Claim?
    let onOpen: () -> Void

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    var body: some View {
        let phase = DealCardLook.phase(at: now, opens: opening?.date, ends: ends, stock: product.stock)
        let events = DealCardEvents(log: log)
        Button {
            DealCardLook.open(product.id, events: events, onOpen: onOpen)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                photo
                words(phase: phase)
                    .padding(theme.spacing.small)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.cardSurface)
        .onAppear {
            events.appeared(phase)
        }
        .onChange(of: phase) { _, phase in
            events.phaseChanged(phase)
        }
    }

    /// The photo across the card's top, in the shape a product card's tokens give a product's photo; the theme's
    /// placeholder where there's none or it fails.
    private var photo: some View {
        Color.clear
            .aspectRatio(ProductCardMetrics.imageAspectRatio(theme.components.productCard), contentMode: .fit)
            .overlay {
                LoadedImage(product.image, failure: .placeholder)
            }
            .clipped()
            .viewAccessibility(DealCardLook.photoAccessibility)
    }

    /// The sponsored mark, the name, the price, then what the phase shows: the time, the stock, the share claimed.
    private func words(phase: DealCardPhase) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
            if product.isSponsored {
                SponsoredMark()
            }
            product.title
                .textRole(.body)
                .fixedSize(horizontal: false, vertical: true)
            if let price = product.price {
                PriceLabel(price, original: product.originalPrice)
            }
            time(phase: phase)
            if DealCardLook.showsStock(in: phase) {
                StockStatusText(product.stock)
            }
            if let claim, DealCardLook.showsClaim(in: phase) {
                Gauge(value: DealCardLook.shownShare(claim.share)) {
                    claim.label
                } currentValueLabel: {
                    Text(DealCardLook.shownShare(claim.share), format: .percent)
                }
                .gaugeStyle(.capacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textMarkRoom()
    }

    /// The time to the start, with the app's words before it, or to the end; none once nothing is left.
    @ViewBuilder
    private func time(phase: DealCardPhase) -> some View {
        switch DealCardLook.countdown(in: phase) {
        case .toStart:
            if let opening {
                FlowStack(spacing: \.xxSmall) {
                    opening.label
                        .textRole(.secondary)
                        .viewAccessibility(.hidden)
                    // Past the start the card is live and shows the time to the end, so this never shows its end;
                    // and nothing ends at the start, so it never warns.
                    CountdownText(until: opening.date, endedText: Text(verbatim: ""), warningBelow: .zero)
                        .viewAccessibility(DealCardLook.startAccessibility(opening.label))
                }
            }
        case .toEnd:
            Countdown(until: ends, endedText: endedText, warningBelow: .seconds(3_600), announces: false)
        case nil:
            EmptyView()
        }
    }
}

#Preview {
    let now = Date.now
    let kettle = ProductSummary(
        id: "kettle",
        title: Text(verbatim: "Steel kettle, 1.5 L"),
        price: Pricing(amount: 899, currencyCode: "INR"),
        originalPrice: Price(amount: 1_499, currencyCode: "INR"),
        stock: .limited(remaining: 3),
        isSponsored: false
    )
    ThemesPreview {
        HStack(alignment: .top) {
            DealCard(
                kettle,
                ends: now.addingTimeInterval(2_000),
                endedText: Text(verbatim: "Deal ended"),
                claimed: .init(0.8, label: Text(verbatim: "Claimed"))
            ) {}
            DealCard(
                kettle,
                opening: .init(now.addingTimeInterval(7_200), label: Text(verbatim: "Starts in")),
                ends: now.addingTimeInterval(20_000),
                endedText: Text(verbatim: "Deal ended")
            ) {}
        }
        .frame(width: 360)
    }
}
