import NamusKitCore
import SwiftUI

/// One provider's offer for a product, in a list of the others selling it: the price, the delivery, who sells it and
/// how they're rated, with the app's add button beside them.
///
/// ```swift
/// ForEach(Array(offers.enumerated()), id: \.element.id) { index, offer in
///     ListingRow(
///         price: offer.price,
///         delivery: offer.delivery,
///         provider: Text("Sold by \(offer.providerName)"),
///         rating: offer.providerRating,
///         highlight: offer.isFeatured ? Highlight(Text("Featured offer")) : nil,
///         addTitle: Text("Add to cart"),
///         index: index,
///         isAvailable: offer.inStock,
///         isAdding: cart.isAdding(offer.id),
///         onAdd: { cart.add(offer.id) },
///         onOpenProvider: { path.append(offer.provider) }
///     )
/// }
/// ```
///
/// Every word is the app's, its "Sold by" and its add button's title too, and the kit works out nothing: the price
/// shows as ``PriceLabel`` shows one, the delivery as ``DeliveryPromiseLine``'s compact style does, without a
/// cut-off, so a list of offers stays still, and the rating in ``RatingIndicator``'s compact style. A featured offer
/// shows the app's ``Highlight`` above its price. An offer out of stock shows its price as unavailable, with
/// "Unavailable" under it, and no add button. While the app adds it, a spinner takes the add button's words, which
/// keeps its room, the button waits, and VoiceOver announces "In progress".
///
/// - States: an offer; the app's featured one; out of stock; adding.
/// - Interactions: a tap on the offer's words runs `onOpenProvider`, as for the provider's page; the add button runs
///   `onAdd`.
///
/// VoiceOver reads the offer as one button, in the order drawn: "79,900 Indian rupees, Free delivery, Sold by Corner
/// Shop, Rated 4.3 out of 5", which opens the provider; then the add button, a button of its own read by the app's
/// words, with "In progress" as its value while the app adds the offer. Voice Control knows the offer by the
/// provider's words, which are short enough to say, and the add button by its words. The add button stands after the
/// words, and under them at accessibility text sizes; the words wrap and start at the leading edge, so the row mirrors
/// in right-to-left languages. It stands on the theme's card surface, with the theme's spacing and text roles.
///
/// It writes to the log under "ui.listing-row", at info, each add and each opening of the provider, by the row's
/// index: never the provider, the price, the delivery or the rating. Its delivery line writes what it shows.
///
/// Don't use it for the product itself in a grid or a list of products: that's a ``ProductCard``. Don't use it for
/// a line of a cart: that's a ``CartRow``.
///
/// - Made of: an optional ``Highlight`` label, a ``PriceLabel``, a compact ``DeliveryPromiseLine``, the provider in
///   a text role beside a compact ``RatingIndicator`` in a ``FlowStack``, and a ``SecondaryButtonStyle`` button with
///   a `ProgressView`, side by side as the theme lays them out, on the theme's card surface.
/// - Used by: an app's list of the offers for one product, from several providers.
public struct ListingRow: View {
    private let price: Price
    private let delivery: DeliveryEstimate?
    private let provider: Text
    private let rating: RatingSummary?
    private let highlight: Highlight?
    private let addTitle: Text
    private let index: Int
    private let isAvailable: Bool
    private let isAdding: Bool
    private let onAdd: () -> Void
    private let onOpenProvider: () -> Void

    /// Creates a provider's offer.
    ///
    /// - Parameters:
    ///   - price: What the provider asks.
    ///   - delivery: When the provider would deliver and what it costs, in the app's words; none by default.
    ///   - provider: The app's words for who sells it, such as "Sold by Corner Shop".
    ///   - rating: How people rated the provider; none by default.
    ///   - highlight: The app's words for a featured offer, shown above its price; none by default.
    ///   - addTitle: The app's words for the add button, such as "Add to cart", which VoiceOver reads and Voice Control
    ///     answers to.
    ///   - index: The row's place in the list, which the log writes in place of the provider.
    ///   - isAvailable: Whether the offer can be bought now: out of stock, its price shows as unavailable and it has
    ///     no add button. True by default.
    ///   - isAdding: Whether the app is adding the offer: the add button waits. False by default.
    ///   - onAdd: What the add button does, such as putting the offer in the cart.
    ///   - onOpenProvider: What a tap on the offer does, such as opening the provider's page.
    public init(
        price: Price,
        delivery: DeliveryEstimate? = nil,
        provider: Text,
        rating: RatingSummary? = nil,
        highlight: Highlight? = nil,
        addTitle: Text,
        index: Int,
        isAvailable: Bool = true,
        isAdding: Bool = false,
        onAdd: @escaping () -> Void,
        onOpenProvider: @escaping () -> Void
    ) {
        self.price = price
        self.delivery = delivery
        self.provider = provider
        self.rating = rating
        self.highlight = highlight
        self.addTitle = addTitle
        self.index = index
        self.isAvailable = isAvailable
        self.isAdding = isAdding
        self.onAdd = onAdd
        self.onOpenProvider = onOpenProvider
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log

    /// The row.
    public var body: some View {
        let events = ListingRowEvents(log: log)
        let canAdd = ListingRowLook.canAdd(isAvailable: isAvailable, isAdding: isAdding)
        let offer = ListingRowLook.offerAccessibility(provider: provider)
        let layout = theme.sideBySideLayout(
            alignment: .center,
            spacing: theme.spacing.small,
            stackedSpacing: theme.spacing.small
        )
        layout {
            Button {
                run(.openProvider, canAdd: canAdd, events: events)
            } label: {
                words
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
            .viewAccessibility(offer) { (action: ListingRowLook.Action) in
                run(action, canAdd: canAdd, events: events)
            }
            if isAvailable {
                addButton(canAdd: canAdd, events: events)
            }
        }
        .padding(theme.spacing.small)
        .surface(.card)
        .onChange(of: isAdding) { _, isAdding in
            ListingRowLook.addingChanged(isAdding, locale: locale, announcer: announcer)
        }
    }

    /// The offer's words, in the order VoiceOver reads them: the highlight, the price, the delivery, then the
    /// provider and its rating, which wrap onto the next line where they run out of room.
    private var words: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            if let highlight {
                HighlightLabel(highlight: highlight)
            }
            PriceLabel(price, isAvailable: isAvailable)
            if let delivery {
                DeliveryPromiseLine(delivery, style: .compact)
            }
            FlowStack(spacing: \.xSmall) {
                // Room for the marks some scripts draw above and below a line; none at its sides, so the provider's
                // words start at the leading edge, as the lines above it do.
                provider
                    .textRole(.secondary)
                    .textMarkRoom(.vertical)
                if let rating {
                    RatingIndicator(rating, style: .compact)
                }
            }
        }
    }

    /// The app's add button, or a spinner in its words' place while the app adds the offer: a button of its own, which
    /// VoiceOver reads and Voice Control answers to by the app's words.
    private func addButton(canAdd: Bool, events: ListingRowEvents) -> some View {
        let accessibility = ListingRowLook.addAccessibility(addTitle: addTitle, isAdding: isAdding)
        return Button {
            run(.add, canAdd: canAdd, events: events)
        } label: {
            ZStack {
                addTitle
                    .opacity(isAdding ? 0 : 1)
                if isAdding {
                    ProgressView()
                }
            }
        }
        .buttonStyle(.secondary)
        .disabled(!canAdd)
        .viewAccessibility(accessibility) { (action: ListingRowLook.Action) in
            run(action, canAdd: canAdd, events: events)
        }
    }

    /// Runs `action` through the seam that writes it, then the app's closure for it.
    private func run(_ action: ListingRowLook.Action, canAdd: Bool, events: ListingRowEvents) {
        ListingRowLook.run(action, index: index, canAdd: canAdd, events: events) { action in
            switch action {
            case .openProvider: onOpenProvider()
            case .add: onAdd()
            }
        }
    }
}

/// What a provider's offer takes, what VoiceOver hears of it, what its actions do and write, and its announcement.
enum ListingRowLook {
    /// What a person can do with an offer.
    enum Action: Hashable, Sendable {
        /// Open the provider, as a tap on the offer's words does.
        case openProvider
        /// Add the offer, as the add button does.
        case add
    }

    /// Whether the offer can be added now: while it's in stock and the app isn't adding it already.
    static func canAdd(isAvailable: Bool, isAdding: Bool) -> Bool {
        isAvailable && !isAdding
    }

    /// What VoiceOver hears of the offer's button besides its words: its activation opens the provider. Voice Control
    /// knows it by the app's `provider` words, a name short enough to say, where its whole reading isn't. The add has
    /// a button of its own, so the offer offers no add.
    static func offerAccessibility(provider: Text) -> ViewAccessibility {
        ViewAccessibility(
            activation: ViewAccessibility.ActionValue(Action.openProvider),
            inputLabels: [.given(provider)]
        )
    }

    /// What VoiceOver hears of the add button: the app's `addTitle`, the words it shows, which Voice Control answers
    /// to, with "In progress" as its value while the app adds the offer (`isAdding`). Activating it adds, through
    /// the row's step, as a tap does, so it's written alike.
    static func addAccessibility(addTitle: Text, isAdding: Bool) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.given(addTitle)),
            value: isAdding ? InProgressAnnouncement.value : nil,
            activation: ViewAccessibility.ActionValue(Action.add),
            inputLabels: [.given(addTitle)]
        )
    }

    /// Runs `action` on the row at `index`: writes it, then hands it to `perform`, which runs the app's closure for
    /// it; an add asked for while it can't add, as from the add button activated a moment after it waits, does
    /// nothing.
    static func run(
        _ action: Action,
        index: Int,
        canAdd: Bool,
        events: ListingRowEvents,
        perform: (Action) -> Void
    ) {
        switch action {
        case .openProvider:
            events.providerOpened(index: index)
        case .add:
            guard canAdd else { return }
            events.addTapped(index: index)
        }
        perform(action)
    }

    /// The app started or stopped adding the offer: announced in `locale` through `announcer` as it starts.
    @MainActor
    static func addingChanged(_ isAdding: Bool, locale: Locale, announcer: Announcer) {
        guard isAdding else { return }
        InProgressAnnouncement.announce(in: locale, through: announcer)
    }
}

/// What a provider's offer writes to the log, under "ui.listing-row": each add and each opening of the provider, by
/// the row's index. Never the provider, the price, the delivery or the rating.
struct ListingRowEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.listing-row"

    /// Events written to `log`, under the row's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person added the offer in the row at `index`.
    func addTapped(index: Int) {
        log.info("addTapped index=\(index)")
    }

    /// A person opened the provider of the offer in the row at `index`.
    func providerOpened(index: Int) {
        log.info("providerOpened index=\(index)")
    }
}

#Preview("Listing row") {
    ThemesPreview {
        VStack(spacing: 8) {
            ListingRow(
                price: Price(amount: 79_900, currencyCode: "INR"),
                delivery: DeliveryEstimate(isDeliverable: true, title: Text(verbatim: "Free delivery")),
                provider: Text(verbatim: "Sold by Corner Shop"),
                rating: RatingSummary(average: 4.3, count: 1_204),
                highlight: Highlight(Text(verbatim: "Featured offer")),
                addTitle: Text(verbatim: "Add to cart"),
                index: 0,
                onAdd: {},
                onOpenProvider: {}
            )
            ListingRow(
                price: Price(amount: 81_500, currencyCode: "INR"),
                provider: Text(verbatim: "Sold by Main Street Store"),
                addTitle: Text(verbatim: "Add to cart"),
                index: 1,
                isAdding: true,
                onAdd: {},
                onOpenProvider: {}
            )
            ListingRow(
                price: Price(amount: 78_000, currencyCode: "INR"),
                provider: Text(verbatim: "Sold by Hill Road Traders"),
                addTitle: Text(verbatim: "Add to cart"),
                index: 2,
                isAvailable: false,
                onAdd: {},
                onOpenProvider: {}
            )
        }
        .frame(width: 360)
    }
}
