import NamusKitCore
import SwiftUI

/// A line of a shopping cart, or of the list saved for later: its photo, its name and options, what it costs, whether
/// it can still be bought and whether its price changed, with how many to buy and ways to save it or remove it. Or a
/// line of an order a person chooses, such as to return it or to cancel it.
///
/// The row draws the app's ``CartLine`` as it is: the price as a ``PriceLabel`` shows it, the stock in words unless
/// it's in stock, and, where the app gives what the line cost when it was added, the change from it, "Price dropped
/// from ₹599" or "Price went up from ₹399", each price for one of the product, as ``CartLine`` says. In the cart a
/// ``QuantityStepper`` sets how many, from one to the line's limit or the stock left, whose trash removes the line at
/// one; a line that can't be bought shows no stepper. The app keeps its quantity within that range: one above it, as
/// when the stock falls, shows as the app holds it, with the plus disabled, so the person can bring it down. Saved for
/// later, "Move to cart" takes the stepper's place while it can be bought. "Save for later", where the app offers it,
/// and "Remove" follow. Where the app lets people choose lines in the cart, such as to buy some of them now, a checkbox
/// beside the photo, at the row's leading edge, chooses the line or unchooses it, and the stepper and the buttons go on
/// working. Choosing the lines of an order, the row has a checkbox at its leading edge, and a tap anywhere
/// on it chooses the line or unchooses it, as ``SwiftUI/View/selectableRow(isSelecting:isSelected:)`` does; it shows
/// nothing about buying the line: no stepper, no buttons, no stock and no change of price. A line that can't be
/// chosen shows the app's reason under its words, such as "Return window closed on 3 Dec", and no checkbox.
///
/// ```swift
/// CartRow(line, quantity: $quantity, onSaveForLater: { cart.saveForLater(line) }, onRemove: { cart.remove(line) })
/// CartRow(line, quantity: $quantity, isSelected: $isChosen, onRemove: { cart.remove(line) })
/// CartRow(savedForLater: line, onMoveToCart: { cart.moveToCart(line) }, onRemove: { cart.unsave(line) })
/// CartRow(choosing: line, isSelected: $isReturned)
/// ```
///
/// - States: on sale, few left, out of stock or not sold here, price changed, updating (the stepper waits), saved for
///   later; in the cart, chosen or not, where the app lets people choose; while choosing, chosen or not, or not to be
///   chosen, with the app's reason.
/// - Interactions: the stepper sets how many; the buttons save the line for later, move it to the cart or remove it;
///   in the cart, the checkbox chooses the line or unchooses it. To let people take a removal back, show a ``Toast``
///   with "Undo", which owns the undo and its time. While choosing, a tap anywhere on the row chooses the line or
///   unchooses it.
///
/// VoiceOver reads the row as a group: its words as one element, then, in the cart, the checkbox where there is one, a
/// toggle named by the line's title, selected while the line is chosen, then the stepper, as its own adjustable
/// element, then "Save for later" or "Move to cart", and "Remove", each a button of its own, which Voice Control
/// answers to by name.
/// The photo is left out, since the name says what it is, unless it failed to load: then its "Couldn't load" button,
/// which tries again, is read after the row's controls. While choosing, VoiceOver reads the row as one button, by its
/// words, selected while the line is chosen, which activating chooses or unchooses; a line that can't be chosen reads
/// as its words and the reason, one element. The words wrap at every text size, the photo goes over the
/// words at accessibility sizes, the buttons wrap onto the next line where they don't fit, and every part starts at the
/// leading edge, so it mirrors in right-to-left languages. It looks the way ``CartRowTokens`` and the theme say: its
/// photo's side, its spacing and its padding.
///
/// It writes to the log under "ui.cart-row": at info, a person saving the line for later, moving it to the cart or
/// removing it, or choosing it or unchoosing it, in the cart or among an order's lines, with whether it's chosen now,
/// each with its identifier redacted; at
/// warning, a line in the cart or saved that shows and can't be bought; at debug, a price shown that changed, the way
/// it went. Never its name, its options, its price or its identifier as it is. Its parts write
/// their own: the stepper each change of the quantity, the photo its loads.
///
/// Don't use it for a product people haven't put in the cart: that's a ``ProductCard``.
///
/// - Made of: a ``LoadedImage``, the name and the options in text roles, a ``PriceLabel``, a ``StockStatusText``, the
///   price's change in the ``CaptionLabelStyle`` with an ``Icon``, a ``QuantityStepper`` and buttons in the
///   ``TextButtonStyle``, in a ``FlowStack``, on the card's surface; in the cart, a ``SelectionMark`` of the checkbox
///   kind in a button, with the theme's selection haptic; while choosing,
///   ``SwiftUI/View/selectableRow(isSelecting:isSelected:)``.
/// - Used by: an app's carts, lists saved for later, and checkout and order summaries.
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
    ///   - isSelected: Whether the person chose the line, such as to buy it now with the others they chose, which the
    ///     checkbox beside the photo changes. Nil, the default, shows no checkbox: pass nil for a line that can't be
    ///     chosen.
    ///   - onSaveForLater: What "Save for later" does: move the line to the list saved for later. Nil, the default,
    ///     shows no such button.
    ///   - onRemove: What "Remove", or the stepper's trash at one, does: take the line out of the cart.
    public init(
        _ line: CartLine,
        quantity: Binding<Int>,
        isUpdating: Bool = false,
        isSelected: Binding<Bool>? = nil,
        onSaveForLater: (() -> Void)? = nil,
        onRemove: @escaping () -> Void
    ) {
        self.line = line
        placement = .cart(
            quantity: quantity,
            isUpdating: isUpdating,
            isSelected: isSelected,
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

    /// Creates a row for choosing a line of an order, such as to return it or to cancel it.
    ///
    /// - Parameters:
    ///   - line: What the row shows: the product, and the price the app gives, such as what was paid.
    ///   - isSelected: Whether the line is chosen, which a tap anywhere on the row changes.
    ///   - reason: Why the line can't be chosen, such as "Return window closed on 3 Dec", shown under its words in
    ///     place of the checkbox; nil, the default, where it can be.
    public init(choosing line: CartLine, isSelected: Binding<Bool>, reason: Text? = nil) {
        self.line = line
        placement = .choosing(isSelected: isSelected, reason: reason)
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    /// Where the photo's load is, as the photo reports it.
    @State private var photoStage = LoadedImageStage.loading

    /// The row.
    public var body: some View {
        let metrics = CartRowMetrics(theme.components.cartRow, in: theme)
        let events = CartRowEvents(log: log)
        let range = CartRowLook.quantityRange(for: line)
        let offers = CartRowLook.offers(
            isSaved: placement.isSaved,
            savesForLater: placement.onSaveForLater != nil,
            canBuy: range != nil
        )
        choosable(events: events) {
            layout(metrics: metrics, events: events) {
                words(metrics: metrics)
                    .viewAccessibility(CartRowLook.wordsAccessibility)
                if !placement.isChoosing {
                    controls(range: range, offers: offers, events: events)
                }
            }
        }
        .padding(metrics.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.card)
        .viewAccessibility(CartRowLook.rowAccessibility)
        .onAppear {
            showNotices(events: events)
        }
        .onChange(of: CartRowNotices(line)) {
            showNotices(events: events)
        }
    }

    /// `content` as one target that chooses the line, while it can be chosen; as it is otherwise.
    @ViewBuilder
    private func choosable(events: CartRowEvents, @ViewBuilder content: () -> some View) -> some View {
        if case .choosing(let isSelected, .none) = placement {
            content()
                .selectableRow(
                    isSelecting: true,
                    isSelected: CartRowLook.choosing(isSelected, id: line.id, events: events)
                )
        } else {
            content()
        }
    }

    /// Writes what the line shows about buying it, in the cart or saved; nothing while choosing, where it shows none.
    private func showNotices(events: CartRowEvents) {
        if !placement.isChoosing {
            CartRowLook.shown(line, events: events)
        }
    }

    /// The photo, with the checkbox before it where there is one, beside the words and the controls under them; at
    /// accessibility text sizes, the photo and the checkbox over both, so neither is squeezed.
    @ViewBuilder
    private func layout<Details: View>(
        metrics: CartRowMetrics,
        events: CartRowEvents,
        @ViewBuilder details: () -> Details
    ) -> some View {
        if theme.stacksContent {
            VStack(alignment: .leading, spacing: metrics.spacing) {
                leading(metrics: metrics, events: events)
                details()
            }
        } else {
            HStack(alignment: .top, spacing: metrics.padding) {
                leading(metrics: metrics, events: events)
                VStack(alignment: .leading, spacing: metrics.spacing) {
                    details()
                }
            }
        }
    }

    /// The photo, and before it, in the cart, the checkbox that chooses the line, where the app gives one.
    private func leading(metrics: CartRowMetrics, events: CartRowEvents) -> some View {
        HStack(spacing: metrics.padding) {
            if let isSelected = placement.isSelected {
                CartRowMark(title: line.title, isSelected: isSelected.wrappedValue) { isOn in
                    CartRowLook.choose(isOn, id: line.id, events: events, isSelected: isSelected)
                }
            }
            photo(metrics: metrics)
        }
    }

    /// The product's photo, a square of the tokens' side; a placeholder where the app gives none. VoiceOver skips it
    /// unless it failed to load, where its button that tries again is the row's last element.
    private func photo(metrics: CartRowMetrics) -> some View {
        LoadedImage(line.image)
            .frame(width: metrics.imageSide, height: metrics.imageSide)
            .clipped()
            .hearsLoadedImage($photoStage)
            .viewAccessibility(CartRowLook.photoAccessibility(photoStage))
    }

    /// The row's words, from the leading edge: the name, the options, the price, the stock where it isn't plainly in
    /// stock, and how the price changed.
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
            if !placement.isChoosing, line.stock.resolved != .inStock {
                StockStatusText(line.stock)
            }
            if !placement.isChoosing, let change = CartRowLook.priceChange(of: line) {
                Label {
                    Text(CartRowLook.priceChangeWords(change, style: PriceFormat.shownStyle(for: change.previous)))
                } icon: {
                    Icon(systemImage: change.systemImage, coloring: .inherited)
                }
                .labelStyle(CaptionLabelStyle(tone: change.tone))
                .viewAccessibility(CartRowLook.priceChangeAccessibility(change))
            }
            if case .choosing(_, let reason?) = placement {
                reason
                    .textRole(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The stepper, or "Move to cart", then "Save for later" and "Remove", wrapping where they don't fit, each its own
    /// element for VoiceOver, in that order.
    private func controls(range: ClosedRange<Int>?, offers: [CartRowLook.Action], events: CartRowEvents) -> some View {
        FlowStack(spacing: \.small) {
            if case .cart(let quantity, let isUpdating, _, _, _) = placement, let range {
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

/// Where a cart row's line is: in the cart, with its quantity, saved for later, or among an order's lines a person
/// chooses from.
private enum CartRowPlacement {
    /// In the cart: how many, whether the app is updating it, whether it's chosen where people can choose it, what
    /// saving it for later does, and what removing it does.
    case cart(
        quantity: Binding<Int>,
        isUpdating: Bool,
        isSelected: Binding<Bool>?,
        onSaveForLater: (() -> Void)?,
        onRemove: () -> Void
    )
    /// Saved for later: what moving it to the cart does, and what removing it does.
    case saved(onMoveToCart: () -> Void, onRemove: () -> Void)
    /// Among an order's lines: whether it's chosen, and why it can't be, where it can't.
    case choosing(isSelected: Binding<Bool>, reason: Text?)

    /// Whether the line is saved for later.
    var isSaved: Bool {
        if case .saved = self { true } else { false }
    }

    /// Whether the line is among an order's lines a person chooses from, which shows nothing about buying it.
    var isChoosing: Bool {
        if case .choosing = self { true } else { false }
    }

    /// Whether the line is chosen in the cart; nil where it can't be chosen there, or isn't in the cart.
    var isSelected: Binding<Bool>? {
        if case .cart(_, _, let isSelected, _, _) = self { isSelected } else { nil }
    }

    /// What saving the line for later does; nil where the app offers none, or the line is saved already.
    var onSaveForLater: (() -> Void)? {
        if case .cart(_, _, _, let onSaveForLater, _) = self { onSaveForLater } else { nil }
    }

    /// What moving the line to the cart does; nil for a line in the cart.
    var onMoveToCart: (() -> Void)? {
        if case .saved(let onMoveToCart, _) = self { onMoveToCart } else { nil }
    }

    /// What removing the line does; nil while choosing, which offers no removing.
    var onRemove: (() -> Void)? {
        switch self {
        case .cart(_, _, _, _, let onRemove), .saved(_, let onRemove): onRemove
        case .choosing: nil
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
    }
    .padding()
}
