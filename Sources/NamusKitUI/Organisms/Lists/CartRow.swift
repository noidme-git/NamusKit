import NamusKitCore
import SwiftUI

/// A line of a shopping cart, or of the list saved for later: its photo, its name and options, what it costs, whether
/// it can still be bought and whether its price changed, with how many to buy and ways to save it or remove it. Or a
/// line of an order, which shows what was bought and nothing more.
///
/// The row draws the app's ``CartLine`` as it is: the price as a ``PriceLabel`` shows it, the stock in words unless
/// it's in stock, and, where the app gives what the line cost when it was added, the change from it, "Price dropped
/// from ₹599" or "Price went up from ₹399", each price for one of the product, as ``CartLine`` says. In the cart a
/// ``QuantityStepper`` sets how many, from one to the line's limit or the stock left, whose trash removes the line at
/// one; a line that can't be bought shows no stepper. The app keeps its quantity within that range: one above it, as
/// when the stock falls, shows as the app holds it, with the plus disabled, so the person can bring it down. Saved for
/// later, "Move to cart" takes the stepper's place while it can be bought. "Save for later", where the app offers it,
/// and "Remove" follow.
///
/// A line of an order, `CartRow(line)`, shows its photo and its words alone, with no card of its own: no stepper, no
/// buttons, no stock and no change of price, since none of them is anything to act on once it's bought, and it writes
/// nothing about buying it. An order's details list it as it is. To let a person choose some of an order's lines, such
/// as the ones to return, make each the content of a ``ChoiceGroup`` row: the group draws everything about choosing,
/// the card, the checkbox, the tap, and why a line can't be chosen, such as "Return window closed on 3 Dec".
///
/// ```swift
/// CartRow(line, quantity: $quantity, onSaveForLater: { cart.saveForLater(line) }, onRemove: { cart.remove(line) })
/// CartRow(savedForLater: line, onMoveToCart: { cart.moveToCart(line) }, onRemove: { cart.unsave(line) })
/// CartRow(line)
///
/// ChoiceGroup("Items to return", options: order.lines, selection: $returned) { line in
///     CartRow(line)
/// } disabledReason: { line in
///     line.canReturn ? nil : Text("Return window closed on 3 Dec")
/// }
/// ```
///
/// - States: on sale, few left, out of stock or not sold here, price changed, updating (the stepper waits), saved for
///   later; a line of an order.
/// - Interactions: the stepper sets how many; the buttons save the line for later, move it to the cart or remove it.
///   To let people take a removal back, show a ``Toast`` with "Undo", which owns the undo and its time. A line of an
///   order has none of its own.
///
/// VoiceOver reads the row as a group: its words as one element, then the stepper, as its own adjustable element, then
/// "Save for later" or "Move to cart", and "Remove", each a button of its own, which Voice Control answers to by name.
/// The photo is left out, since the name says what it is, unless it failed to load: then its "Couldn't load" button,
/// which tries again, is read after the row's controls. A line of an order reads as its words, one element, its photo
/// left out even where it failed to load, which shows the failed placeholder alone, so a row the line is the content
/// of keeps every tap; in a ``ChoiceGroup`` row, it's what the row's button reads. The words wrap at every text size,
/// the photo goes over the words at accessibility sizes, the buttons wrap onto the next line where they don't fit, and
/// every part starts at the leading edge, so it mirrors in right-to-left languages. It looks the way ``CartRowTokens``
/// and the theme say: its photo's side, its spacing and its padding.
///
/// It writes to the log under "ui.cart-row": at info, a person saving the line for later, moving it to the cart or
/// removing it, with its identifier redacted; at warning, a line in the cart or saved that shows and can't be bought;
/// at debug, a price shown that changed, the way it went. Never its name, its options, its price or its identifier as
/// it is. A line of an order writes nothing of its own: the ``ChoiceGroup`` it's chosen in writes the choice. Its
/// parts write their own: the stepper each change of the quantity, the photo its loads.
///
/// Don't use it for a product people haven't put in the cart: that's a ``ProductCard``.
///
/// - Made of: a ``LoadedImage``, the name and the options in text roles, a ``PriceLabel``, a ``StockStatusText``, the
///   price's change in the ``CaptionLabelStyle`` with an ``Icon``, a ``QuantityStepper`` and buttons in the
///   ``TextButtonStyle``, in a ``FlowStack``, on the card's surface.
/// - Used by: an app's carts, lists saved for later, checkout and order summaries, order details, and, in a
///   ``ChoiceGroup``, the lines of an order a person returns or cancels.
public struct CartRow: View {
    private let line: CartLine
    private let placement: CartRowPlacement

    /// Creates a row for a line in the cart.
    ///
    /// - Parameters:
    ///   - line: What the row shows.
    ///   - quantity: How many the person buys, which the stepper sets within the line's limit and its stock. Keep it
    ///     within them: one above shows as it is, and the stepper only takes it down.
    ///   - isUpdating: Whether the app is updating the quantity, such as checking the stock: the stepper waits. False
    ///     by default.
    ///   - onSaveForLater: What "Save for later" does: move the line to the list saved for later. Nil, the default,
    ///     shows no such button.
    ///   - onRemove: What "Remove", or the stepper's trash at one, does: take the line out of the cart.
    public init(
        _ line: CartLine,
        quantity: Binding<Int>,
        isUpdating: Bool = false,
        onSaveForLater: (() -> Void)? = nil,
        onRemove: @escaping () -> Void
    ) {
        self.line = line
        placement = .cart(
            quantity: quantity,
            isUpdating: isUpdating,
            onSaveForLater: onSaveForLater,
            onRemove: onRemove
        )
    }

    /// Creates a row for a line saved for later.
    ///
    /// - Parameters:
    ///   - line: What the row shows.
    ///   - onMoveToCart: What "Move to cart" does, offered while the line can be bought.
    ///   - onRemove: What "Remove" does: take the line out of the list.
    public init(savedForLater line: CartLine, onMoveToCart: @escaping () -> Void, onRemove: @escaping () -> Void) {
        self.line = line
        placement = .saved(onMoveToCart: onMoveToCart, onRemove: onRemove)
    }

    /// Creates a row for a line of an order: its photo and its words alone, with no card, nothing to act on, and
    /// nothing about buying it, as an order's details list it, or as the content of a ``ChoiceGroup`` row a person
    /// chooses it in.
    ///
    /// - Parameter line: What the row shows: the product, and the price the app gives, such as what was paid.
    public init(_ line: CartLine) {
        self.line = line
        placement = .ordered
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    /// Where the photo's load is, as the photo reports it.
    @State private var photoStage = LoadedImageStage.loading

    /// The row: a line of an order as what was bought alone; a line in the cart or saved on its card, with its
    /// controls.
    public var body: some View {
        let metrics = CartRowMetrics(theme.components.cartRow, in: theme)
        if placement.isOrdered {
            layout(metrics: metrics) {
                words(metrics: metrics)
                    .viewAccessibility(CartRowLook.wordsAccessibility)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            let events = CartRowEvents(log: log)
            let range = CartRowLook.quantityRange(for: line)
            let offers = CartRowLook.offers(
                isSaved: placement.isSaved,
                savesForLater: placement.onSaveForLater != nil,
                canBuy: range != nil
            )
            layout(metrics: metrics) {
                words(metrics: metrics)
                    .viewAccessibility(CartRowLook.wordsAccessibility)
                controls(range: range, offers: offers, events: events)
            }
            .padding(metrics.padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface(.card)
            .viewAccessibility(CartRowLook.rowAccessibility)
            .onAppear {
                CartRowLook.shown(line, events: events)
            }
            .onChange(of: CartRowNotices(line)) {
                CartRowLook.shown(line, events: events)
            }
        }
    }

    /// The photo beside the words and the controls under them; at accessibility text sizes, the photo over both, so
    /// neither is squeezed.
    @ViewBuilder
    private func layout<Details: View>(metrics: CartRowMetrics, @ViewBuilder details: () -> Details) -> some View {
        if theme.stacksContent {
            VStack(alignment: .leading, spacing: metrics.spacing) {
                photo(metrics: metrics)
                details()
            }
        } else {
            HStack(alignment: .top, spacing: metrics.padding) {
                photo(metrics: metrics)
                VStack(alignment: .leading, spacing: metrics.spacing) {
                    details()
                }
            }
        }
    }

    /// The product's photo, a square of the tokens' side; a placeholder where the app gives none. VoiceOver skips it
    /// unless it failed to load, where its button that tries again is the row's last element; on a line of an order,
    /// which has no such button, always.
    private func photo(metrics: CartRowMetrics) -> some View {
        let isOrdered = placement.isOrdered
        return LoadedImage(line.image, failure: CartRowLook.photoFailure(isOrdered: isOrdered))
            .frame(width: metrics.imageSide, height: metrics.imageSide)
            .clipped()
            .hearsLoadedImage($photoStage)
            .viewAccessibility(CartRowLook.photoAccessibility(photoStage, isOrdered: isOrdered))
    }

    /// The row's words, from the leading edge: the name, the options, the price, and, but on a line of an order, the
    /// stock where it isn't plainly in stock and how the price changed.
    private func words(metrics: CartRowMetrics) -> some View {
        VStack(alignment: .leading, spacing: metrics.spacing) {
            line.title
                .textRole(.body)
                .lineLimit(theme.stacksContent ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
            if let details = line.details {
                details
                    .textRole(.secondary)
                    .lineLimit(theme.labelLineLimit)
            }
            if let price = line.price {
                PriceLabel(price, original: line.originalPrice)
            }
            if !placement.isOrdered, line.stock.resolved != .inStock {
                StockStatusText(line.stock)
            }
            if !placement.isOrdered, let change = CartRowLook.priceChange(of: line) {
                Label {
                    Text(CartRowLook.priceChangeWords(change, style: PriceFormat.shownStyle(for: change.previous)))
                } icon: {
                    Icon(systemImage: change.systemImage, coloring: .inherited)
                }
                .labelStyle(CaptionLabelStyle(tone: change.tone))
                .viewAccessibility(CartRowLook.priceChangeAccessibility(change))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The stepper, or "Move to cart", then "Save for later" and "Remove", wrapping where they don't fit, each its own
    /// element for VoiceOver, in that order.
    private func controls(range: ClosedRange<Int>?, offers: [CartRowLook.Action], events: CartRowEvents) -> some View {
        FlowStack(spacing: \.small) {
            if case .cart(let quantity, let isUpdating, _, _) = placement, let range {
                QuantityStepper(
                    value: quantity,
                    in: CartRowLook.stepperRange(range, quantity: quantity.wrappedValue),
                    isUpdating: isUpdating
                ) {
                    run(.remove, events: events)
                }
            }
            ForEach(offers, id: \.self) { action in
                Button {
                    run(action, events: events)
                } label: {
                    Text(CartRowLook.name(of: action))
                }
                .buttonStyle(TextButtonStyle())
            }
        }
    }

    /// Runs `action`, written to the log first; nothing for an action the row doesn't offer.
    private func run(_ action: CartRowLook.Action, events: CartRowEvents) {
        let handler: (() -> Void)? = switch action {
        case .saveForLater: placement.onSaveForLater
        case .moveToCart: placement.onMoveToCart
        case .remove: placement.onRemove
        }
        CartRowLook.run(action, id: line.id, events: events, handler: handler)
    }
}

/// Where a cart row's line is: in the cart, with its quantity, saved for later, or among an order's lines.
private enum CartRowPlacement {
    /// In the cart: how many, whether the app is updating it, what saving it for later does, and what removing it
    /// does.
    case cart(quantity: Binding<Int>, isUpdating: Bool, onSaveForLater: (() -> Void)?, onRemove: () -> Void)
    /// Saved for later: what moving it to the cart does, and what removing it does.
    case saved(onMoveToCart: () -> Void, onRemove: () -> Void)
    /// Among an order's lines: what was bought, and nothing to act on.
    case ordered

    /// Whether the line is saved for later.
    var isSaved: Bool {
        if case .saved = self { true } else { false }
    }

    /// Whether the line is among an order's lines, which shows nothing about buying it.
    var isOrdered: Bool {
        if case .ordered = self { true } else { false }
    }

    /// What saving the line for later does; nil where the app offers none, or the line is saved already.
    var onSaveForLater: (() -> Void)? {
        if case .cart(_, _, let onSaveForLater, _) = self { onSaveForLater } else { nil }
    }

    /// What moving the line to the cart does; nil for a line in the cart.
    var onMoveToCart: (() -> Void)? {
        if case .saved(let onMoveToCart, _) = self { onMoveToCart } else { nil }
    }

    /// What removing the line does; nil for a line of an order, which offers no removing.
    var onRemove: (() -> Void)? {
        switch self {
        case .cart(_, _, _, let onRemove), .saved(_, let onRemove): onRemove
        case .ordered: nil
        }
    }
}

/// What a row writes about when a line shows: whether it can't be bought, and how its price changed.
private struct CartRowNotices: Equatable {
    let isUnavailable: Bool
    let priceChange: CartRowLook.PriceChange?

    init(_ line: CartLine) {
        isUnavailable = CartRowLook.quantityRange(for: line) == nil
        priceChange = CartRowLook.priceChange(of: line)
    }
}

#Preview {
    @Previewable @State var quantity = 1
    let line = CartLine(
        id: "line-1",
        title: Text(verbatim: "Cotton shirt"),
        details: Text(verbatim: "Indigo, M"),
        price: Price(amount: 499, currencyCode: "INR"),
        originalPrice: Price(amount: 999, currencyCode: "INR"),
        previousPrice: Price(amount: 599, currencyCode: "INR"),
        stock: .limited(remaining: 3)
    )
    VStack {
        CartRow(line, quantity: $quantity, onSaveForLater: {}, onRemove: {})
        CartRow(savedForLater: line, onMoveToCart: {}, onRemove: {})
        CartRow(line)
    }
    .padding()
}
