import NamusKitCore
import SwiftUI

/// A product on a card, in a grid, a list or a row that scrolls sideways: its photo, its name, what it costs, how it
/// was rated, the colours it comes in, whether it can be bought, and ways to save it and put it in the cart.
///
/// The card draws the app's ``ProductSummary`` as it is: the price, the original price and the discount between them as
/// a ``PriceLabel`` shows them, the rating as a ``RatingIndicator``, the stock in words unless it's in stock, the
/// delivery as a ``DeliveryPromiseLine`` in its compact form and the notes after the price, and a product someone paid
/// to show always under a ``SponsoredMark``. It works out nothing else, so it never shows a saving, a count, a day or
/// a highlight the app didn't give. The whole card is one button that opens the product. Given
/// `isSaved`, a heart at its top trailing corner saves it, filled while it's saved; given `onAdd`, a plus button at its
/// bottom trailing corner puts it in the cart, while it can be bought and isn't there already, with the theme's success
/// haptic, and "In cart" shows while it is. Both sit beside the card's button, never in it, in room the card keeps for
/// them as they grow with the text. The card's menu offers the same, and why a sponsored product shows where the app
/// explains it. A photo that fails to load shows the failed placeholder, and the card's button keeps every tap.
///
/// ```swift
/// ProductCard(product, isSaved: $isSaved, onAdd: { cart.add(product) }, onOpen: { open(product) })
///     .productCardStyle(.grid)
/// ```
///
/// - States: on sale, sponsored, highlighted, few left, out of stock or not sold here, with a delivery promise and
///   notes, saved, in the cart. While products load, draw cards for placeholder products with `skeleton(_:)`.
/// - Interactions: a tap opens it; the heart saves it; the plus adds it; the menu does either, or explains a
///   sponsored one; VoiceOver's "Try Again" loads a photo that failed.
///
/// How it lays out comes from `productCardStyle(_:)`: a tile with its photo across the top in a grid, with one note, a
/// row with a square photo at the leading edge in a list, with up to three, or a small tile with only the name and the
/// price in a row. VoiceOver
/// reads the card as one button, its words in the order shown and "Saved" while it is, with its actions by name: "Save"
/// or "Unsave", "Add to cart", "Why am I seeing this ad?", and "Try Again" once its photo failed to load, as every
/// control a photo is drawn in offers. The words wrap at every text size, a list card stacks its photo over its words
/// at accessibility sizes, and every part starts at the leading edge, so it mirrors in right-to-left languages. It
/// looks the way ``ProductCardTokens`` and the theme say: its spacing and padding, its photo's shape, how many colours
/// show and the heart's tone.
///
/// It writes to the log under "ui.product-card": at debug, that it appeared, with the product's identifier redacted;
/// at info, a person opening it, with its identifier redacted, saving or unsaving it, adding it, and asking why it
/// shows, each with how they chose to. Never its name, its price or its identifier as it is. Its parts write their
/// own: its photo's loads, the heart's and the plus button's taps.
///
/// Don't use it for a product in the cart: that's a ``CartRow``. Don't put buttons of your own in its words: the card
/// is one button.
///
/// - Made of: a ``LoadedImage``, a ``SponsoredMark``, highlights in the ``CaptionLabelStyle`` with an ``Icon``, the
///   name and the subtitle in text roles, a ``RatingIndicator``, a ``Swatch`` for each colour shown, a ``PriceLabel``,
///   a ``StockStatusText``, a ``DeliveryPromiseLine`` and the notes as the highlights are drawn, as one button in the
///   ``CardSurfaceButtonStyle``, beside a `Toggle` in the ``SymbolToggleStyle`` on a floating control's surface, and
///   an ``IconButton`` with the theme's success haptic.
/// - Used by: an app's product grids, search results, wishlists and rows of similar products.
public struct ProductCard: View {
    private let product: ProductSummary
    private let isSaved: Binding<Bool>?
    private let isInCart: Bool
    private let onAdd: (() -> Void)?
    private let onExplainSponsored: (() -> Void)?
    private let onOpen: () -> Void

    /// Creates a product's card.
    ///
    /// - Parameters:
    ///   - product: What the card shows.
    ///   - isSaved: Whether the person saved the product, which the heart changes; nil, the default, shows no heart.
    ///   - isInCart: Whether the product is in the cart: "In cart" shows in place of the plus button. False by default.
    ///   - onAdd: What the plus button does: put the product in the cart. Nil, the default, shows no plus button.
    ///   - onExplainSponsored: What asking why a sponsored product shows does, from the card's menu and VoiceOver's
    ///     actions; nil, the default, offers no explanation.
    ///   - onOpen: What a tap on the card does: open the product.
    public init(
        _ product: ProductSummary,
        isSaved: Binding<Bool>? = nil,
        isInCart: Bool = false,
        onAdd: (() -> Void)? = nil,
        onExplainSponsored: (() -> Void)? = nil,
        onOpen: @escaping () -> Void
    ) {
        self.product = product
        self.isSaved = isSaved
        self.isInCart = isInCart
        self.onAdd = onAdd
        self.onExplainSponsored = onExplainSponsored
        self.onOpen = onOpen
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.productCardStyle) private var style
    @Environment(\.imageLoader) private var loader
    @EnvironmentLog private var log
    @TextScale(relativeTo: .body) private var textScale
    /// Where the photo's load is, as the photo reports it.
    @State private var photoStage = LoadedImageStage.loading
    /// The times VoiceOver's "Try Again" asked to load the photo again.
    @State private var retries = 0
    /// The adds a person made from the card, each marked with the theme's success haptic.
    @State private var adds = 0

    /// The card.
    public var body: some View {
        let metrics = ProductCardMetrics(theme.components.productCard, in: theme, textScale: textScale)
        let events = ProductCardEvents(log: log)
        let canAdd = ProductCardLook.canAdd(stock: product.stock, isInCart: isInCart, hasAdd: onAdd != nil)
        let offers = ProductCardLook.offers(
            isSaved: isSaved?.wrappedValue,
            canAdd: canAdd,
            explains: product.isSponsored && onExplainSponsored != nil
        )
        let accessibility = ProductCardLook.accessibility(
            offers: offers,
            isSaved: isSaved?.wrappedValue,
            photo: LoadedImageReading(photoStage, of: product.image, hasLoader: loader != nil)
        )
        Button {
            ProductCardLook.open(product.id, events: events, onOpen: onOpen)
        } label: {
            content(metrics: metrics, canAdd: canAdd)
        }
        .buttonStyle(.cardSurface)
        .hearsLoadedImage($photoStage)
        .viewAccessibility(accessibility) { (action: ProductCardLook.Action) in
            perform(action, from: .accessibility, events: events)
        }
        .contextMenu {
            ForEach(offers, id: \.self) { action in
                Button {
                    perform(action, from: .menu, events: events)
                } label: {
                    Label {
                        Text(ProductCardLook.name(of: action))
                    } icon: {
                        Image(systemName: ProductCardLook.systemImage(of: action))
                    }
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            if let isSaved {
                saveToggle(isSaved, metrics: metrics, events: events)
                    .padding(metrics.padding)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if canAdd {
                addButton(events: events)
                    .padding(metrics.padding)
            }
        }
        .haptic(.success, trigger: adds)
        .onAppear {
            events.appeared(id: product.id)
        }
    }

    /// Whether the card lays out as a list's row: in the list style, unless text is at an accessibility size, where the
    /// photo goes over the words, as in a grid, so neither is squeezed.
    private var isRow: Bool {
        style == .list && !theme.stacksContent
    }

    /// The photo and the words, as the style lays them out, with room where the heart and the plus button sit.
    @ViewBuilder
    private func content(metrics: ProductCardMetrics, canAdd: Bool) -> some View {
        if isRow {
            HStack(alignment: .top, spacing: metrics.padding) {
                photo
                    .frame(width: metrics.listImageSide, height: metrics.listImageSide)
                    .clipped()
                details(metrics: metrics, reservesAdd: false)
                    .padding(.vertical, metrics.padding)
                    .padding(.trailing, metrics.padding)
                    .padding(.trailing, metrics.trailingRoom(showsSave: isSaved != nil, canAdd: canAdd))
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear
                    .aspectRatio(metrics.imageAspectRatio, contentMode: .fit)
                    .overlay { photo }
                    .clipped()
                details(metrics: metrics, reservesAdd: canAdd)
                    .padding(metrics.padding)
            }
        }
    }

    /// The product's photo, filling its frame; a placeholder where the app gives none. Failed, it's the placeholder
    /// alone, never a button in the card's, and loads again at each of the card's retries.
    private var photo: some View {
        LoadedImage(product.image, failure: .placeholder, retries: retries)
    }

    /// The card's words, from the leading edge: the sponsored mark, the highlights, the name and the subtitle, the
    /// rating, the colours, then the price and the stock, with room after them for the plus button where it shows.
    private func details(metrics: ProductCardMetrics, reservesAdd: Bool) -> some View {
        VStack(alignment: .leading, spacing: metrics.spacing) {
            if product.isSponsored {
                SponsoredMark()
            }
            if style.showsDetails {
                // Placed by their order: a product's highlights are drawn as one list, never moved, added to or
                // animated one by one, and a `Text` gives them no key of their own.
                ForEach(Array(product.highlights.enumerated()), id: \.offset) { _, highlight in
                    HighlightLabel(highlight: highlight)
                }
            }
            product.title
                .textRole(.body)
                .lineLimit(theme.stacksContent ? nil : style.titleLineLimit)
                .fixedSize(horizontal: false, vertical: true)
            if style.showsDetails {
                if let subtitle = product.subtitle {
                    subtitle
                        .textRole(.secondary)
                        .lineLimit(theme.labelLineLimit)
                }
                if let rating = product.rating {
                    RatingIndicator(rating, style: .compact)
                }
                swatches(metrics: metrics)
            }
            HStack(alignment: .bottom, spacing: metrics.spacing) {
                VStack(alignment: .leading, spacing: metrics.spacing) {
                    purchase
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if reservesAdd {
                    // The plus button sits over this room, beside the card's button, as wide as it's drawn here.
                    Color.clear
                        .frame(width: metrics.addRoom, height: metrics.addRoom)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textMarkRoom()
    }

    /// The price, the stock where it isn't plainly in stock, "In cart" while the product is there, then the app's
    /// delivery promise, in its compact form, and the app's notes, as many as the style keeps room for.
    @ViewBuilder
    private var purchase: some View {
        if let price = product.price {
            PriceLabel(price, original: product.originalPrice)
        }
        if product.stock.resolved != .inStock {
            StockStatusText(product.stock)
        }
        if isInCart {
            Label {
                Text(ProductCardLook.inCart)
            } icon: {
                Icon(systemImage: ProductCardLook.inCartSymbol, coloring: .inherited)
            }
            .labelStyle(CaptionLabelStyle(tone: .success))
        }
        if style.showsDetails, let delivery = product.delivery {
            DeliveryPromiseLine(delivery, style: .compact)
        }
        // Placed by their order, as the highlights are: the app gives its notes as one list.
        ForEach(Array(product.notes.prefix(style.maximumNotes).enumerated()), id: \.offset) { _, note in
            HighlightLabel(highlight: note)
        }
    }

    /// The colours the product comes in, up to the tokens' number, and a count of the rest, read as how many there are.
    @ViewBuilder
    private func swatches(metrics: ProductCardMetrics) -> some View {
        let fills = product.swatches.uniqued()
        let row = ProductCardLook.swatchRow(count: fills.count, maximum: metrics.maximumSwatches)
        if !fills.isEmpty {
            HStack(spacing: theme.spacing.xxSmall) {
                ForEach(fills.prefix(row.shown), id: \.self) { fill in
                    FilledSwatch(fill: fill)
                }
                if row.more > 0 {
                    Text(KitWords.overflow(row.more))
                        .textRole(.caption)
                }
            }
            .controlSize(.mini)
            .viewAccessibility(.reading(.kit(ProductCardLook.colours(fills.count))))
        }
    }

    /// The heart that saves the product: on a floating surface over the photo, or as it is beside a list card's words.
    @ViewBuilder
    private func saveToggle(
        _ isSaved: Binding<Bool>,
        metrics: ProductCardMetrics,
        events: ProductCardEvents
    ) -> some View {
        let toggle = Toggle(isOn: ProductCardLook.saved(isSaved, events: events)) {
            Text(ProductCardLook.save)
        }
        .toggleStyle(.symbol(ProductCardLook.saveSymbol, tone: metrics.saveTone))
        if isRow {
            toggle
                .viewAccessibility(.hidden)
        } else {
            toggle
                .padding(theme.spacing.xxSmall)
                .surface(.floatingControl, in: Circle())
                .viewAccessibility(.hidden)
        }
    }

    /// The plus button that puts the product in the cart.
    private func addButton(events: ProductCardEvents) -> some View {
        IconButton(Text(ProductCardLook.addToCart), systemImage: ProductCardLook.addSymbol, style: .primary) {
            perform(.add, from: .control, events: events)
        }
        .controlSize(ProductCardLook.addButtonSize)
        .viewAccessibility(.hidden)
    }

    /// Runs `action`, chosen from `source`, written to the log first; nothing for an action the app didn't give. An
    /// add that ran plays the theme's success haptic.
    private func perform(
        _ action: ProductCardLook.Action,
        from source: ProductCardLook.Source,
        events: ProductCardEvents
    ) {
        let handlers = ProductCardLook.Handlers(
            isSaved: isSaved,
            onAdd: onAdd,
            onExplain: onExplainSponsored,
            onRetry: { LoadedImageLook.retry(attempt: $retries, events: LoadedImageEvents(log: log)) }
        )
        if ProductCardLook.perform(action, from: source, with: handlers, events: events) == .success {
            adds += 1
        }
    }
}

#Preview {
    @Previewable @State var isSaved = false
    @Previewable @State var isInCart = false
    let product = ProductSummary(
        id: "sku-1",
        title: Text(verbatim: "Cotton shirt"),
        subtitle: Text(verbatim: "Indigo"),
        price: Price(amount: 499, currencyCode: "INR"),
        originalPrice: Price(amount: 999, currencyCode: "INR"),
        rating: RatingSummary(average: 4.3, count: 1_204),
        highlights: [Highlight(Text(verbatim: "Bestseller"))],
        stock: .limited(remaining: 3),
        isSponsored: true,
        swatches: [.color(.indigo), .color(.red), .color(.green), .color(.black), .color(.white)]
    )
    HStack(alignment: .top) {
        ProductCard(product, isSaved: $isSaved, isInCart: isInCart, onAdd: { isInCart = true }, onOpen: {})
            .frame(width: 180)
        ProductCard(product, isSaved: $isSaved) {}
            .productCardStyle(.compact)
            .frame(width: 140)
    }
    .padding()
}
