import NamusKitCore
import SwiftUI

/// A line of a shopping cart, or of the list saved for later: its photo, its name and options, what it costs, whether
/// it can still be bought and whether its price changed, with how many to buy and ways to save it or remove it. Or a
/// line of an order, such as in a checkout's summary or an order's details, which shows what was bought, and how many
/// where the app gives it, and nothing more.
///
/// The row draws the app's ``CartLine`` as it is, each part where the app gives it: the name; the line's highlights,
/// such as a quality check it passed, in the app's order, wrapping as they need; the options; who provides it, in the
/// app's sentence, such as which store sells it; when and for how much it can be delivered, as a compact
/// ``DeliveryPromiseLine`` shows it, with no time left to a cut-off, so the cart stays still; the price as a
/// ``PriceLabel`` shows it, with the app's words before the original price, such as "MRP"; what the app says of the
/// line's offers, after an offer's symbol, in the success tone; the stock in words unless it's in stock; and, where the
/// app gives what the line cost when it was added, the change from it, "Price dropped from ₹599" or "Price went up from
/// ₹399", each price for one of the product, as ``CartLine`` says; the extras the person attached, such as
/// installation, each indented with what it costs; and last of the words, what stops the line being ordered as it is,
/// such as an address it can't be delivered to, in the app's words, after a warning's symbol, in the warning tone. In
/// the cart a ``QuantityStepper`` sets how many, from one to the line's limit or the stock left, whose trash removes
/// the line at one; a line that can't be bought shows no stepper. The app keeps its quantity within that range: one
/// above it, as when the stock falls, shows as the app holds it, with the plus disabled, so the person can bring it
/// down. Once the quantity is at the line's limit, or the app holds it above, the app's words about that limit, such as
/// "Up to 4 per order", show under the controls, where the app gives them. Saved for later, "Move to Cart" takes the
/// stepper's place while it can be bought. "Save for Later", where the app offers it, and "Remove" follow, then, in the
/// cart, the app's own actions, such as "Buy this now", in its order. Where the app removes extras in the cart, each
/// extra is a row of its own under the words, with a "Remove" that waits, a spinner in its word's place, while the app
/// removes it: a control, so it follows all the words, what stops the line being ordered among them, and the options'
/// chip. An extra the person didn't attach never shows. Where the app lets people choose lines in the cart, such as to
/// buy some of them now, a checkbox beside the photo, at the row's leading edge, chooses the line or unchooses it, and
/// the stepper and the buttons go on working. Where the app lets people change a line's options in the cart, such as
/// its colour or its size, the options leave the words and show as a chip with a chevron after all of them, who
/// provides it, its delivery and its price among them, which tells the app to show the choices; a line that can't be
/// bought keeps it, so people can choose options in stock.
///
/// A line of an order, `CartRow(line)`, shows its photo and its words alone, with no card of its own: no stepper, no
/// buttons, no checkbox, no chip, no delivery, no offers, no stock and no change of price, since none of them is
/// anything to act on once it's bought. Its highlights, who provides it, its extras and what stops it being ordered
/// still show. Given how many of it the order holds, `CartRow(line, quantity: 2)`, it says "Quantity" and the number
/// before the price, as a checkout's summary lists a line. To let a person choose some of an order's lines, such as the
/// ones to return, make each the content of a ``ChoiceGroup`` row: the group draws everything about choosing, the card,
/// the checkbox, the tap, and why a line can't be chosen, such as "Return window closed on 3 Dec".
///
/// ```swift
/// CartRow(line, quantity: $quantity, onSaveForLater: { cart.saveForLater(line) }, onRemove: { cart.remove(line) })
/// CartRow(line, quantity: $quantity, isSelected: $isChosen, onChangeVariant: { editing = line }) { cart.remove(line) }
/// CartRow(savedForLater: line, onMoveToCart: { cart.moveToCart(line) }, onRemove: { cart.unsave(line) })
/// CartRow(line, quantity: order.quantity(of: line))
///
/// ChoiceGroup("Items to return", options: order.lines, selection: $returned) { line in
///     CartRow(line)
/// } disabledReason: { line in
///     line.canReturn ? nil : Text("Return window closed on 3 Dec")
/// }
/// ```
///
/// - States: on sale, few left, out of stock or not sold here, pre-order (bought as one in stock is, the day it ships
///   under its words where the app knows it), coming soon (not on sale yet, its day under its words where the app knows
///   it: no stepper, and no "Move to Cart" while saved for later), price changed, updating (the stepper waits), saved
///   for later; with or without highlights, who provides it, a delivery, words before the original price and an offers
///   note; in the cart, chosen or not, where the app lets people choose, and with options people can change, where the
///   app lets them, and at the line's limit, with the app's words about it; with or without what stops the line being
///   ordered; a line of an order, with or without how many.
/// - Interactions: the stepper sets how many; the buttons save the line for later, move it to the cart, remove it or
///   one of its extras, or run the app's actions; in the cart, the checkbox chooses the line or unchooses it, and the
///   options' chip asks the app to show the choices. To let people take a removal back, show a ``Toast`` with "Undo",
///   which owns the undo and its time. A line of an order has none of its own.
///
/// VoiceOver reads the row as a group: its words as one element, in the order drawn, the delivery read as it is and
/// never counting down, then, in the cart, the checkbox where there is one, a toggle named by the line's title,
/// selected while the line is chosen, then the options' chip where there is one, a button named by the options that
/// says it changes them, then each extra's words and its "Remove", named by the extra, such as "Remove Installation",
/// which says "In progress" while the app removes it, then the stepper, as its own adjustable element, whose value,
/// once the limit note shows, says it after the number, such as "4, Up to 4 per order": VoiceOver says it with the
/// change that reached the limit and never moves, and a change the app makes takes no one anywhere. Then "Save for
/// later" or "Move to Cart", "Remove" and the app's actions, each a button of its own, which Voice Control answers to
/// by name; the drawn note isn't read again. The photo is left out, since the name says what it is, unless it failed to
/// load: then its "Couldn't load" button, which tries again, is read after the row's controls. A line of an order reads
/// as its words, one element, such as "Cotton shirt, Indigo, M, Quantity, 2, ₹499", what stops it being ordered last,
/// its photo left out even where it failed to load, which shows the failed placeholder alone, so a row the line is the
/// content of keeps every tap; in a ``ChoiceGroup`` row, it's what the row's button reads. The words wrap at every text
/// size, the photo goes over the words at accessibility sizes, the buttons wrap onto the next line where they don't
/// fit, and every part starts at the leading edge, so it mirrors in right-to-left languages. It looks the way
/// ``CartRowTokens`` and the theme say: its photo's side, its spacing and its padding.
///
/// It writes to the log under "ui.cart-row": at info, a person saving the line for later, moving it to the cart,
/// removing it, removing one of its extras or choosing one of the app's actions, each by its place, tapping its
/// options to change them, or turning its checkbox in the cart, with whether it's chosen now, each with its identifier
/// redacted; at warning, a line in the cart or saved that shows and can't be bought; at debug, a price shown that
/// changed, the way it went, and what stops the line being ordered and the limit note, each once each time it shows.
/// Never the line's words, its price or its identifier as it is. A line of an order writes only what stops it being
/// ordered, at debug, as it shows: the ``ChoiceGroup`` it's chosen in writes the choice. Its parts write their own:
/// the stepper each change of the quantity, the photo its loads, the delivery what it shows.
///
/// Don't use it for a product people haven't put in the cart: that's a ``ProductCard``.
///
/// - Made of: a ``LoadedImage``, the name, the options and who provides it in text roles, the highlights in the
///   ``CaptionLabelStyle`` with an ``Icon``, in a ``FlowStack``, a compact ``DeliveryPromiseLine``, a ``PriceLabel``, a
///   ``StockStatusText``, the offers note, the price's change and what stops the line being ordered in the
///   ``CaptionLabelStyle`` with an ``Icon``, the extras in a text role with a ``PriceText``, a ``QuantityStepper`` and
///   buttons, the app's actions as its menus draw them and the extras' "Remove" with a spinner, in the
///   ``TextButtonStyle``, in a ``FlowStack``, the limit note in a text role, on the card's surface; in the cart, a
///   ``SelectionMark`` of the checkbox kind in a button, with the theme's selection haptic, and the options in a
///   ``Chip``'s chrome with an ``Icon`` after them, as a button; on a line of an order, the kit's word "Quantity" and
///   the number in a text role, inside a ``TextMarkRoom`` above and below.
/// - Used by: an app's carts, lists saved for later, checkout and order summaries, order details, and, in a
///   ``ChoiceGroup``, the lines of an order a person returns or cancels,
///   and ``OrderRow``'s lines.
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
    ///   - onChangeVariant: What a tap on the line's options does: show the app's choices of its other options, such
    ///     as its colours and sizes. Given, the line's ``CartLine/details`` show as a chip after all its words; nil,
    ///     the default, shows them among the words.
    ///   - onSaveForLater: What "Save for Later" does: move the line to the list saved for later. Nil, the default,
    ///     shows no such button.
    ///   - actions: The app's own actions on the line, such as buying it now, as buttons after "Remove", in the order
    ///     given; none by default.
    ///   - onRemoveAddOn: How the app removes one of the line's extras, by its identifier, awaited: each attached extra
    ///     then has a "Remove", which waits until it's done. Nil, the default, shows the extras without one.
    ///   - onRemove: What "Remove", or the stepper's trash at one, does: take the line out of the cart.
    public init(
        _ line: CartLine,
        quantity: Binding<Int>,
        isUpdating: Bool = false,
        isSelected: Binding<Bool>? = nil,
        onChangeVariant: (() -> Void)? = nil,
        onSaveForLater: (() -> Void)? = nil,
        actions: [MenuAction] = [],
        onRemoveAddOn: (@MainActor (CartLine.AddOn.ID) async -> Void)? = nil,
        onRemove: @escaping () -> Void
    ) {
        self.line = line
        placement = .cart(
            CartRowInCart(
                quantity: quantity,
                isUpdating: isUpdating,
                isSelected: isSelected,
                onChangeVariant: onChangeVariant,
                onSaveForLater: onSaveForLater,
                actions: actions,
                onRemoveAddOn: onRemoveAddOn,
                onRemove: onRemove
            )
        )
    }

    /// Creates a row for a line saved for later.
    ///
    /// - Parameters:
    ///   - line: What the row shows.
    ///   - onMoveToCart: What "Move to Cart" does, offered while the line can be bought.
    ///   - onRemove: What "Remove" does: take the line out of the list.
    public init(savedForLater line: CartLine, onMoveToCart: @escaping () -> Void, onRemove: @escaping () -> Void) {
        self.line = line
        placement = .saved(onMoveToCart: onMoveToCart, onRemove: onRemove)
    }

    /// Creates a row for a line of an order: its photo and its words alone, with no card, nothing to act on, and
    /// nothing about buying it, as a checkout's summary or an order's details list it, or as the content of a
    /// ``ChoiceGroup`` row a person chooses it in.
    ///
    /// - Parameters:
    ///   - line: What the row shows: the product, and the price the app gives, such as what was paid.
    ///   - quantity: How many of it the order holds, said as "Quantity" and the number before the price, as the app
    ///     gives it. Nil, the default, says none.
    public init(_ line: CartLine, quantity: Int? = nil) {
        self.line = line
        placement = .ordered(quantity: quantity)
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    /// Where the photo's load is, as the photo reports it.
    @State private var photoStage = LoadedImageStage.loading

    /// The row: a line of an order as what was bought alone; a line in the cart or saved on its card, with its
    /// controls. Each writes once each time what stops the line being ordered shows.
    public var body: some View {
        let metrics = CartRowMetrics(theme.components.cartRow, in: theme)
        let events = CartRowEvents(log: log)
        form(metrics: metrics, events: events)
            .onChange(of: line.issue != nil, initial: true) { _, isShown in
                if isShown {
                    events.issueShown()
                }
            }
    }

    /// A line of an order, its photo and its words alone, with room above and below for the marks some scripts draw
    /// past their lines, as it has no card's padding, and at their sides too where the words go under the photo, at
    /// accessibility text sizes, and meet the row's edges; a line in the cart or saved, on its card.
    @ViewBuilder
    private func form(metrics: CartRowMetrics, events: CartRowEvents) -> some View {
        if case .ordered(let quantity) = placement {
            layout(metrics: metrics, events: events) {
                CartRowWords(
                    line: line,
                    spacing: metrics.spacing,
                    showsDetails: true,
                    isOrdered: true,
                    quantity: quantity,
                    addOns: CartRowLook.attached(line.addOns)
                )
                .textMarkRoom(theme.stacksContent ? .horizontal : [])
            }
            .textMarkRoom(.vertical)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            onCard(metrics: metrics, events: events)
        }
    }

    /// A line in the cart or saved for later, on its card: its words, then the options' chip, the extras' rows, the
    /// controls and the limit note, where each shows. It writes what the line shows about buying it.
    private func onCard(metrics: CartRowMetrics, events: CartRowEvents) -> some View {
        let canBuy = line.stock.isAvailable
        let offers = CartRowLook.offers(
            isSaved: placement.isSaved,
            savesForLater: placement.onSaveForLater != nil,
            canBuy: canBuy
        )
        let variant = CartRowLook.variantChip(details: line.details, changesVariant: placement.onChangeVariant != nil)
        return layout(metrics: metrics, events: events) {
            CartRowWords(
                line: line,
                spacing: metrics.spacing,
                showsDetails: variant == nil,
                isOrdered: false,
                quantity: nil,
                addOns: placement.onRemoveAddOn == nil ? CartRowLook.attached(line.addOns) : []
            )
            if let variant, let onChangeVariant = placement.onChangeVariant {
                CartRowVariantChip(details: variant) {
                    CartRowLook.changeVariant(id: line.id, events: events, handler: onChangeVariant)
                }
            }
            if let onRemoveAddOn = placement.onRemoveAddOn, !CartRowLook.attached(line.addOns).isEmpty {
                CartRowAddOns(addOns: line.addOns, lineID: line.id, events: events, remove: onRemoveAddOn)
            }
            controls(offers: offers, events: events)
            if let limitNote = shownLimitNote {
                CartRowLimitNote(note: limitNote)
            }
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
        .onChange(of: shownLimitNote != nil, initial: true) { _, isShown in
            if isShown {
                events.limitShown()
            }
        }
    }

    /// The app's words about the line's limit, where they show: in the cart, at the limit or above it.
    private var shownLimitNote: Text? {
        guard case .cart(let cart) = placement,
              CartRowLook.showsLimitNote(line, quantity: cart.quantity.wrappedValue)
        else { return nil }
        return line.limitNote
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
                CartRowMark(title: line.title, isSelected: isSelected, lineID: line.id, events: events)
            }
            photo(metrics: metrics)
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

    /// The stepper, or "Move to Cart", then "Save for Later" and "Remove", then the app's actions in the cart, wrapping
    /// where they don't fit, each its own element for VoiceOver, in that order.
    private func controls(offers: [CartRowLook.Action], events: CartRowEvents) -> some View {
        FlowStack(spacing: \.small) {
            if case .cart(let cart) = placement,
               let range = line.stock.quantityRange(
                   maximum: line.maximumQuantity,
                   holding: cart.quantity.wrappedValue
               ) {
                QuantityStepper(
                    value: cart.quantity,
                    in: range,
                    isUpdating: cart.isUpdating,
                    valueNote: shownLimitNote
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
            if case .cart(let cart) = placement {
                MenuActionButtons(actions: cart.actions) { id in
                    CartRowLook.runAction(id, in: cart.actions, lineID: line.id, events: events)
                }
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

/// What a row writes about when a line shows: whether it can't be bought, and how its price changed.
private struct CartRowNotices: Equatable {
    let isUnavailable: Bool
    let priceChange: CartRowLook.PriceChange?

    init(_ line: CartLine) {
        isUnavailable = !line.stock.isAvailable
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
        CartRow(line, quantity: 2)
    }
    .padding()
}
