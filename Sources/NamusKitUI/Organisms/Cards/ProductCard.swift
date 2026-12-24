import NamusKitCore
import SwiftUI

/// A product on a card, in a grid, a list or a row that scrolls sideways: its photo, its name, what it costs, how it
/// was rated, the colours it comes in, whether it can be bought, and ways to save it and put it in the cart.
///
/// The card draws the app's ``ProductSummary`` as it is: the price, one price with the original price and the discount
/// between them, a range or a price per period, as a ``PriceLabel`` shows it, the rating as a ``RatingIndicator``, the
/// stock in words unless it's in stock, the delivery as a ``DeliveryPromiseLine`` in its compact form and the notes
/// after the price, and a product someone paid to show always under a ``SponsoredMark``. It works out nothing else, so
/// it never shows a saving, a count, a day or a highlight the app didn't give. The whole card is one button that opens
/// the product. Given `isSaved`, a heart at its top trailing corner saves it, filled while it's saved; given `onAdd`, a
/// plus button at its bottom trailing corner puts it in the cart, while it can be bought and isn't there already, with
/// the theme's success haptic, and "In cart" shows while it is. Both sit beside the card's button, never in it, in room
/// the card keeps for them as they grow with the text. The card's menu offers the same, and why a sponsored product
/// shows where the app explains it, then the app's own `menuItems`, such as "Find similar" or "Hide". A photo that
/// fails to load shows the failed placeholder, and the card's button keeps every tap.
///
/// Given an `accessory`, one control of the app's, such as a toggle that adds the product to a comparison, the card
/// draws it under its words, inside its surface and beside its button, never in it, with the plus button at the end of
/// its line. Given `cartQuantity`, the plus sits there too while the cart holds none; once it holds some, a
/// ``QuantityStepper`` takes the place of the plus and of "In cart", stepping as a ``CartRow`` does, from one up to the
/// ``ProductSummary/maximumQuantity`` or the stock left, its minus at one a trash can; a product held that can't be
/// bought now shows "In cart". While the app updates the cart, the plus and the stepper wait in place. The line keeps
/// its height as one control becomes the other, so a grid stays still, unless the accessory doesn't fit beside the
/// stepper: then, as at accessibility sizes, the control goes under it.
///
/// ```swift
/// ProductCard(product, isSaved: $isSaved, onAdd: { cart.add(product) }, onOpen: { open(product) })
///     .productCardStyle(.grid)
/// ProductCard(product, cartQuantity: $quantity, onAdd: { cart.add(product) }) {
///     open(product)
/// }
/// ProductCard(product, menuItems: [hide]) {
///     open(product)
/// } accessory: {
///     Toggle("Compare", isOn: $isCompared)
///         .toggleStyle(.selectionMark)
/// }
/// ```
///
/// - States: on sale, sponsored, highlighted, few left, out of stock or not sold here, pre-order (bought as one in
///   stock is, the day it ships under its words where the app knows it), coming soon (not on sale yet, its day under
///   its words where the app knows it: no plus), with a delivery promise and notes, saved, in the cart, with how many
///   and at the most, the cart updating, with the app's control or menu items. While products load, draw cards for
///   placeholder products with `skeleton(_:)`.
/// - Interactions: a tap opens it; the heart saves it; the plus adds it; the stepper adds one, takes one away or
///   takes it out of the cart; the menu does any of those, explains a sponsored one, or runs one of the app's items;
///   VoiceOver's "Try Again" loads a photo that failed.
///
/// How it lays out comes from `productCardStyle(_:)`: a tile with its photo across the top in a grid, with one note, a
/// row with a square photo at the leading edge in a list, with up to three, or a small tile with only the name and the
/// price in a row. VoiceOver reads the card as one button, its words in the order shown, then "Saved" while it is and
/// "In cart" and how many while the cart holds some, with its actions by name: "Save" or "Unsave", or the stepper's
/// "Increase Quantity", "Decrease Quantity" and "Remove", each announcing what the cart holds after it, "In cart, 3" or
/// "Removed from cart", "Why am I seeing this ad?", "Try Again" once its photo failed to load, as every control a photo
/// is drawn in offers, then the app's items by their titles. The plus, named "Add to Cart", and the app's accessory
/// are elements of their own, read after the card; the plus reads "In progress" while the cart updates. The
/// words wrap at every text size, a list card stacks its photo over its words at accessibility sizes, and every part
/// starts at the leading edge, so it mirrors in right-to-left languages. It looks the way ``ProductCardTokens`` and the
/// theme say: its spacing and padding, its photo's shape, how many colours show and the heart's tone.
///
/// It writes to the log under "ui.product-card": at debug, that it appeared, with the product's identifier redacted;
/// at info, a person opening it, with its identifier redacted, saving or unsaving it, adding it, changing how many the
/// cart holds, up or down, and asking why it shows, each with how they chose to, and choosing one of the app's items,
/// by its place in the menu. Never its name, its price, its identifier as it is, a quantity or an item's words. Its
/// parts write their own: its photo's loads, the heart's, the plus button's and the stepper's taps; and the app's
/// accessory writes its own.
///
/// Don't use it for a product in the cart: that's a ``CartRow``. Don't put a control of your own in its words, where
/// the card's one button would take its taps: give it as the `accessory`.
///
/// - Made of: a ``LoadedImage``, a ``SponsoredMark``, highlights in the ``CaptionLabelStyle`` with an ``Icon``, the
///   name and the subtitle in text roles, a ``RatingIndicator``, a ``Swatch`` for each colour shown, a ``PriceLabel``,
///   a ``StockStatusText``, a ``DeliveryPromiseLine`` and the notes as the highlights are drawn, as one button in the
///   ``CardSurfaceButtonStyle`` with a menu that runs the app's ``MenuAction``s, beside a `Toggle` in the
///   ``SymbolToggleStyle`` on a floating control's surface, an ``IconButton`` with the theme's success haptic, a
///   ``QuantityStepper``, and the app's accessory.
/// - Used by: an app's product grids, search results, wishlists and rows of similar products.
public struct ProductCard<Accessory: View>: View {
    private let product: ProductSummary
    private let isSaved: Binding<Bool>?
    private let isInCart: Bool
    private let cartQuantity: Binding<Int>?
    private let isUpdatingCart: Bool
    private let onAdd: (() -> Void)?
    private let onExplainSponsored: (() -> Void)?
    private let menuItems: [MenuAction]
    private let onOpen: () -> Void
    private let accessory: Accessory

    /// Creates a product's card with one control of the app's beside its button, under its words.
    ///
    /// - Parameters:
    ///   - product: What the card shows.
    ///   - isSaved: Whether the person saved the product, which the heart changes; nil, the default, shows no heart.
    ///   - isInCart: Whether the product is in the cart: "In cart" shows in place of the plus button. False by default;
    ///     where the app gives `cartQuantity`, the quantity says it.
    ///   - cartQuantity: How many of the product the cart holds: above none, a ``QuantityStepper`` beside the card's
    ///     button, under its words, shows it in place of the plus button and "In cart", and changes it; its minus at
    ///     one sets none, taking it out of the cart. Nil, the default, for a card that shows "In cart" instead.
    ///   - isUpdatingCart: Whether the app is updating the cart, such as checking the stock: the plus button and the
    ///     stepper wait where they are, and the card offers neither adding nor steps. False by default.
    ///   - onAdd: What the plus button does: put the product in the cart. Nil, the default, shows no plus button.
    ///   - onExplainSponsored: What asking why a sponsored product shows does, from the card's menu and VoiceOver's
    ///     actions; nil, the default, offers no explanation.
    ///   - menuItems: The app's own items, after the card's own in its menu and VoiceOver's actions, in the order
    ///     given; none by default.
    ///   - onOpen: What a tap on the card does: open the product.
    ///   - accessory: One control of the app's, such as a toggle that adds the product to a comparison: an element of
    ///     its own, read after the card, which writes its own log.
    public init(
        _ product: ProductSummary,
        isSaved: Binding<Bool>? = nil,
        isInCart: Bool = false,
        cartQuantity: Binding<Int>? = nil,
        isUpdatingCart: Bool = false,
        onAdd: (() -> Void)? = nil,
        onExplainSponsored: (() -> Void)? = nil,
        menuItems: [MenuAction] = [],
        onOpen: @escaping () -> Void,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.product = product
        self.isSaved = isSaved
        self.isInCart = isInCart
        self.cartQuantity = cartQuantity
        self.isUpdatingCart = isUpdatingCart
        self.onAdd = onAdd
        self.onExplainSponsored = onExplainSponsored
        self.menuItems = menuItems
        self.onOpen = onOpen
        self.accessory = accessory()
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.productCardStyle) private var style
    @Environment(\.imageLoader) private var loader
    @Environment(\.announcer) private var announcer
    @Environment(\.locale) private var locale
    @EnvironmentLog private var log
    @TextScale(relativeTo: .body) private var textScale
    /// Where the photo's load is, as the photo reports it.
    @State private var photoStage = LoadedImageStage.loading
    /// The times VoiceOver's "Try Again" asked to load the photo again.
    @State private var retries = 0
    /// The adds a person made from the card, each marked with the theme's success haptic.
    @State private var adds = 0

    /// The card, and its foot where the app gave an accessory.
    public var body: some View {
        let metrics = ProductCardMetrics(theme.components.productCard, in: theme, textScale: textScale)
        let events = ProductCardEvents(log: log)
        let cart = self.cart
        // While the app updates the cart, the plus stays, waiting, as the stepper does; only the action goes.
        let canAdd = ProductCardLook.canAdd(
            stock: product.stock,
            isInCart: cart.map { $0.quantity > 0 } ?? isInCart,
            hasAdd: onAdd != nil
        )
        ProductCardFootLayout(inset: metrics.padding, leading: footLeading(metrics)) {
            card(metrics: metrics, events: events, canAdd: canAdd, cart: cart)
            if hasFoot {
                ProductCardFoot(
                    accessory: hasAccessory ? accessory : nil,
                    spacing: metrics.spacing,
                    controlHeight: metrics.addRoom
                ) {
                    cartControl(cart: cart, canAdd: canAdd, events: events)
                }
            }
        }
        .haptic(.success, trigger: adds)
        .onAppear {
            events.appeared(id: product.id)
        }
    }

    /// Whether the card draws a foot under its words, beside its button: where the app gave the cart's quantity or an
    /// accessory, which the plus button joins.
    private var hasFoot: Bool {
        cartQuantity != nil || hasAccessory
    }

    /// Whether the app gave an accessory: a card made without one has nothing to draw there.
    private var hasAccessory: Bool {
        Accessory.self != EmptyView.self
    }

    /// Where the product stands in the cart, where the app gave its quantity.
    private var cart: ProductCardLook.CartQuantity? {
        cartQuantity.map { ProductCardLook.CartQuantity($0.wrappedValue, of: product, isUpdating: isUpdatingCart) }
    }

    /// Where the foot starts from the card's leading edge: where its words start, past a list card's photo.
    private func footLeading(_ metrics: ProductCardMetrics) -> CGFloat {
        isRow ? metrics.listImageSide + metrics.padding : metrics.padding
    }

    /// The card's one button, with its menu, what VoiceOver hears of it, the heart, and the plus button in its corner
    /// where the card has no foot.
    private func card(
        metrics: ProductCardMetrics,
        events: ProductCardEvents,
        canAdd: Bool,
        cart: ProductCardLook.CartQuantity?
    ) -> some View {
        let offers = ProductCardLook.offers(
            isSaved: isSaved?.wrappedValue,
            canAdd: canAdd && !isUpdatingCart,
            explains: product.isSponsored && onExplainSponsored != nil,
            cart: cart
        )
        let accessibility = ProductCardLook.accessibility(
            offers: offers,
            isSaved: isSaved?.wrappedValue,
            quantity: cart?.quantity,
            photo: LoadedImageReading(photoStage, of: product.image, hasLoader: loader != nil),
            menuItems: menuItems
        )
        let addsInCorner = canAdd && !hasFoot
        return Button {
            ProductCardLook.open(product.id, events: events, onOpen: onOpen)
        } label: {
            content(metrics: metrics, canAdd: addsInCorner)
                .frame(maxHeight: hasFoot ? .infinity : nil, alignment: .top)
        }
        .buttonStyle(.cardSurface)
        .hearsLoadedImage($photoStage)
        .viewAccessibility(accessibility) { (choice: ProductCardLook.Choice) in
            run(choice, from: .accessibility, events: events)
        }
        .contextMenu {
            menu(offers: offers, events: events)
        }
        .overlay(alignment: .topTrailing) {
            if let isSaved {
                ProductCardSaveToggle(
                    isOn: ProductCardLook.saved(isSaved, events: events),
                    tone: metrics.saveTone,
                    isFloating: !isRow
                )
                .padding(metrics.padding)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if addsInCorner {
                addButton(events: events)
                    .padding(metrics.padding)
            }
        }
    }

    /// The card's menu: what it offers, then the app's items.
    @ViewBuilder
    private func menu(offers: [ProductCardLook.Action], events: ProductCardEvents) -> some View {
        ForEach(offers, id: \.self) { action in
            Button {
                run(.own(action), from: .menu, events: events)
            } label: {
                Label {
                    Text(ProductCardLook.name(of: action))
                } icon: {
                    Image(systemName: ProductCardLook.systemImage(of: action))
                }
            }
        }
        ForEach(menuItems) { item in
            MenuActionButton(item: item) {
                run(.menuItem(item.id), from: .menu, events: events)
            }
        }
    }

    /// Whether the card lays out as a list's row: in the list style, unless text is at an accessibility size, where the
    /// photo goes over the words, as in a grid, so neither is squeezed.
    private var isRow: Bool {
        style == .list && !theme.stacksContent
    }

    /// The photo and the words, as the style lays them out, with room where the heart sits, and the plus button where
    /// it sits in the card's corner (`canAdd`).
    @ViewBuilder
    private func content(metrics: ProductCardMetrics, canAdd: Bool) -> some View {
        if isRow {
            HStack(alignment: .top, spacing: metrics.padding) {
                photo
                    .frame(width: metrics.listImageSide, height: metrics.listImageSide)
                    .clipped()
                ProductCardWords(product: product, metrics: metrics, showsInCart: showsInCart, reservesAdd: false)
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
                ProductCardWords(product: product, metrics: metrics, showsInCart: showsInCart, reservesAdd: canAdd)
                    .padding(metrics.padding)
            }
        }
    }

    /// The product's photo, filling its frame; a placeholder where the app gives none. Failed, it's the placeholder
    /// alone, never a button in the card's, and loads again at each of the card's retries.
    private var photo: some View {
        LoadedImage(product.image, failure: .placeholder, retries: retries)
    }

    /// Whether "In cart" shows after the price: while the product is in the cart, where the app gives no quantity
    /// for the stepper to show, or the cart holds some of a product that can't be bought now, which shows no stepper.
    private var showsInCart: Bool {
        cart.map { $0.quantity > 0 && !$0.showsStepper } ?? isInCart
    }

    /// The cart's control in the foot: the stepper while the cart holds some of a product that can be bought now,
    /// which VoiceOver skips as the card offers its steps, else the plus button where the card can add the product.
    @ViewBuilder
    private func cartControl(
        cart: ProductCardLook.CartQuantity?, canAdd: Bool, events: ProductCardEvents
    ) -> some View {
        if let cartQuantity, let cart, cart.quantity > 0, let range = cart.range {
            QuantityStepper(
                value: ProductCardLook.cartQuantity(cartQuantity, events: events),
                in: range,
                isUpdating: cart.isUpdating
            ) {
                perform(.removeFromCart, from: .control, events: events)
            }
            .viewAccessibility(.hidden)
        } else if canAdd {
            addButton(events: events)
        }
    }

    /// The plus button that puts the product in the cart, waiting in place while the app updates the cart.
    private func addButton(events: ProductCardEvents) -> some View {
        ProductCardAddButton(isWaiting: isUpdatingCart) {
            perform(.add, from: .control, events: events)
        }
    }

    /// Runs `choice`, chosen from `source`: one of the card's own actions, or one of the app's items.
    private func run(_ choice: ProductCardLook.Choice, from source: ProductCardLook.Source, events: ProductCardEvents) {
        switch choice {
        case .own(let action): perform(action, from: source, events: events)
        case .menuItem(let id): ProductCardLook.run(menuItem: id, in: menuItems, events: events)
        }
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
            cartQuantity: cartQuantity,
            cart: cart,
            onExplain: onExplainSponsored,
            onRetry: { LoadedImageLook.retry(attempt: $retries, events: LoadedImageEvents(log: log)) },
            announcer: announcer,
            locale: locale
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
        price: Pricing(amount: 499, currencyCode: "INR"),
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
