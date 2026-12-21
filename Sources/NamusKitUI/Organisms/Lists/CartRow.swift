import NamusKitCore
import SwiftUI

/// A line of a shopping cart, or of the list saved for later: its photo, its name and options, what it costs, whether
/// it can still be bought and whether its price changed, with how many to buy and ways to save it or remove it. Or a
/// line of an order a person chooses, such as to return it or to cancel it. Or a line of a checkout's or an order's
/// summary, which only says what it is, how many and what it costs.
///
/// The row draws the app's ``CartLine`` as it is, each part where the app gives it: the name; the line's highlights,
/// such as a quality check it passed, in the app's order, wrapping as they need; the options; who provides it, in the
/// app's sentence, such as which store sells it; when and for how much it can be delivered, as a compact
/// ``DeliveryPromiseLine`` shows it, with no time left to a cut-off, so the cart stays still; the price as a
/// ``PriceLabel`` shows it, with the app's words before the original price, such as "MRP"; what the app says of the
/// line's offers, after an offer's symbol, in the success tone; the stock in words unless it's in stock; and, where the
/// app gives what the line cost when it was added, the change from it, "Price dropped from ₹599" or "Price went up from
/// ₹399", each price for one of the product, as ``CartLine`` says; the extras the person attached, such as
/// installation, each indented with what it costs; and last, what stops the line being ordered as it is, such as an
/// address it can't be delivered to, in the app's words, after a warning's symbol, in the warning tone. In the cart a
/// ``QuantityStepper`` sets how many, from one to the line's limit or the stock left, whose trash removes the line at
/// one; a line that can't be bought shows no stepper. The app keeps its quantity within that range: one above it, as
/// when the stock falls, shows as the app holds it, with the plus disabled, so the person can bring it down. Once the
/// quantity is at the line's limit, or the app holds it above, the app's words about that limit, such as "Up to 4 per
/// order", show under the controls, where the app gives them. Saved for later, "Move to cart" takes the stepper's place
/// while it can be bought. "Save for later", where the app offers it, and "Remove" follow, then, in the cart, the app's
/// own actions, such as "Buy this now", in its order. Where the app removes extras in the cart, each extra is a row of
/// its own under the words, with a "Remove" that waits, a spinner in its word's place, while the app removes it. An
/// extra the person didn't attach never shows. Where the app lets people choose lines in the cart, such as to buy some
/// of them now, a checkbox beside the photo, at the row's leading edge, chooses the line or unchooses it, and the
/// stepper and the buttons go on working. Where the app lets people change a line's options in the cart, such as its
/// colour or its size, the options show as a chip with a chevron after the row's words, which tells the app to show the
/// choices; a line that can't be bought keeps it, so people can choose options in stock. Choosing the lines of an
/// order, the row has a checkbox at its leading edge, and a tap anywhere on it chooses the line or unchooses it, as
/// ``SwiftUI/View/selectableRow(isSelecting:isSelected:)`` does; it shows nothing about buying the line: no stepper, no
/// buttons, no delivery, no offers, no stock, no change of price and nothing that stops it being ordered. Its
/// highlights and who provides it still show. A line that can't be chosen shows the app's reason under its words, such
/// as "Return window closed on 3 Dec", and no checkbox. In a summary, the row says "Quantity" and how many the order
/// holds, as the app gives it, before the price, and has no stepper, no checkbox, no chip and no buttons.
///
/// ```swift
/// CartRow(line, quantity: $quantity, onSaveForLater: { cart.saveForLater(line) }, onRemove: { cart.remove(line) })
/// CartRow(line, quantity: $quantity, isSelected: $isChosen, onChangeVariant: { editing = line }) { cart.remove(line) }
/// CartRow(savedForLater: line, onMoveToCart: { cart.moveToCart(line) }, onRemove: { cart.unsave(line) })
/// CartRow(choosing: line, isSelected: $isReturned)
/// CartRow(summary: line, quantity: 2)
/// ```
///
/// - States: on sale, few left, out of stock or not sold here, price changed, updating (the stepper waits), saved for
///   later; with or without highlights, who provides it, a delivery, words before the original price and an offers
///   note; in the cart, chosen or not, where the app lets people choose, and with options people can change, where
///   the app lets them, and at the line's limit, with the app's words about it; while choosing, chosen or not, or not
///   to be chosen, with the app's reason; in a summary, with
///   how many; with or without what stops the line being ordered, but while choosing.
/// - Interactions: the stepper sets how many; the buttons save the line for later, move it to the cart, remove it or
///   one of its extras, or run the app's actions;
///   in the cart, the checkbox chooses the line or unchooses it, and the options' chip asks the app to show the
///   choices. To let people take a removal back, show a ``Toast`` with "Undo", which owns the undo and its time. While
///   choosing, a tap anywhere on the row chooses the line or unchooses it.
///
/// VoiceOver reads the row as a group: its words as one element, in the order drawn, the delivery read as it is and
/// never counting down, then, in the cart, the checkbox where there is one, a toggle named by the line's title,
/// selected while the line is chosen, then the options' chip where there is one, a button named by the options that
/// says it changes them, then each extra's words and its "Remove", named by the extra, such as "Remove Installation",
/// which says "In progress" while the app removes it, then the stepper, as its own adjustable element, then "Save for
/// later" or "Move to cart", "Remove" and the app's actions, each a button of its own, which Voice Control answers to
/// by name, then the limit note, where it shows, the app's words as one element: VoiceOver moves to it as it comes to
/// show, once, since the kit can't speak the app's words, and never as a row appears with it. The photo is left out,
/// since the name says what it is, unless it failed to load: then its "Couldn't load" button, which tries again, is
/// read after the row's controls. While choosing, VoiceOver reads the row as one button, by its words, selected while
/// the line is chosen, which activating chooses or unchooses; a line that can't be chosen reads as its words and the
/// reason, one element. A summary reads as its words, one element, what stops the line being ordered last. The words
/// wrap at every text size, the photo goes over the words at accessibility sizes, the buttons wrap onto the next line
/// where they don't fit, and every part starts at the leading edge, so it mirrors in right-to-left languages. It looks
/// the way ``CartRowTokens`` and the theme say: its photo's side, its spacing and its padding.
///
/// It writes to the log under "ui.cart-row": at info, a person saving the line for later, moving it to the cart,
/// removing it, removing one of its extras or choosing one of the app's actions, each by its place, tapping its
/// options to change them, or choosing it or unchoosing it, in the cart or among an order's lines, with whether it's
/// chosen now, each with its identifier redacted; at warning, a line in the cart, saved or in a summary that shows and
/// can't be bought; at debug, a price shown that changed, the way it went, and what stops the line being ordered and
/// the limit note, each once each time it shows. Never the line's words, its price or its identifier as it is. Its
/// parts write their own: the stepper each change of the quantity, the photo its loads, the delivery what it shows.
///
/// Don't use it for a product people haven't put in the cart: that's a ``ProductCard``.
///
/// - Made of: a ``LoadedImage``, the name, the options and who provides it in text roles, the highlights in the
///   ``CaptionLabelStyle`` with an ``Icon``, in a ``FlowStack``, a compact ``DeliveryPromiseLine``, a ``PriceLabel``, a
///   ``StockStatusText``, the offers note, the price's change and what stops the line being ordered in the
///   ``CaptionLabelStyle`` with an ``Icon``, the extras in a text role with a ``PriceText``, a ``QuantityStepper`` and
///   buttons, the app's actions as its menus draw them and the extras' "Remove" with a spinner, in the
///   ``TextButtonStyle``, in a ``FlowStack``, the limit note in a text role, on the card's surface; in the cart, a
///   ``SelectionMark`` of the checkbox
///   kind in a button, with the theme's selection haptic, and the options in a ``Chip``'s chrome with an ``Icon``
///   after them, as a button; while choosing, ``SwiftUI/View/selectableRow(isSelecting:isSelected:)``; in a summary,
///   the kit's word "Quantity" and the number in a text role.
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
    ///   - onChangeVariant: What a tap on the line's options does: show the app's choices of its other options, such
    ///     as its colours and sizes. Given, the line's ``CartLine/details`` show as a chip after its words; nil, the
    ///     default, shows them as words.
    ///   - onSaveForLater: What "Save for later" does: move the line to the list saved for later. Nil, the default,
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

    /// A row showing `line` in `placement`: what each form's initialiser makes.
    init(line: CartLine, placement: CartRowPlacement) {
        self.line = line
        self.placement = placement
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    /// Where the photo's load is, as the photo reports it.
    @State private var photoStage = LoadedImageStage.loading
    /// Whether VoiceOver is on the limit note, moved there as it came to show.
    @AccessibilityFocusState private var isReadingLimit: Bool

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
        let variant = CartRowLook.variantChip(details: line.details, changesVariant: placement.onChangeVariant != nil)
        choosable(events: events) {
            layout(metrics: metrics, events: events) {
                CartRowWords(
                    line: line,
                    spacing: metrics.spacing,
                    showsDetails: variant == nil,
                    showsBuying: !placement.isChoosing,
                    quantity: placement.summaryQuantity,
                    addOns: placement.onRemoveAddOn == nil ? CartRowLook.attached(line.addOns) : [],
                    reason: placement.reason
                )
                .viewAccessibility(CartRowLook.wordsAccessibility)
                if let variant, let onChangeVariant = placement.onChangeVariant {
                    CartRowVariantChip(details: variant) {
                        CartRowLook.changeVariant(id: line.id, events: events, handler: onChangeVariant)
                    }
                }
                if let onRemoveAddOn = placement.onRemoveAddOn, !CartRowLook.attached(line.addOns).isEmpty {
                    CartRowAddOns(addOns: line.addOns, lineID: line.id, events: events, remove: onRemoveAddOn)
                }
                if placement.showsControls {
                    controls(range: range, offers: offers, events: events)
                }
                if let limitNote = shownLimitNote {
                    CartRowLimitNote(note: limitNote)
                        .accessibilityFocused($isReadingLimit)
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
        .onChange(of: CartRowLook.showsIssue(line, isChoosing: placement.isChoosing), initial: true) { _, isShown in
            if isShown {
                events.issueShown()
            }
        }
        .onChange(of: shownLimitNote != nil, initial: true) { wasShown, isShown in
            if CartRowLook.limitNoteChanged(wasShown: wasShown, isShown: isShown, events: events) {
                isReadingLimit = true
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

    /// Writes what the line shows about buying it, in the cart, saved or in a summary; nothing while choosing, where it
    /// shows none.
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

    /// The stepper, or "Move to cart", then "Save for later" and "Remove", then the app's actions in the cart, wrapping
    /// where they don't fit, each its own element for VoiceOver, in that order.
    private func controls(range: ClosedRange<Int>?, offers: [CartRowLook.Action], events: CartRowEvents) -> some View {
        FlowStack(spacing: \.small) {
            if case .cart(let cart) = placement, let range {
                QuantityStepper(
                    value: cart.quantity,
                    in: CartRowLook.stepperRange(range, quantity: cart.quantity.wrappedValue),
                    isUpdating: cart.isUpdating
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
                CartRowActions(actions: cart.actions) { id in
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
