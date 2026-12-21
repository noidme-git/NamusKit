import NamusKitCore
import SwiftUI

/// What a cart's row offers, how many its quantity may reach, whether its price changed, what VoiceOver hears of it,
/// what its actions do, and its words.
///
/// Pure value code but ``run(_:id:events:handler:)`` and ``shown(_:events:)``, which write to the log.
enum CartRowLook {
    /// What a person can do to a line from its row, besides changing how many.
    enum Action: Hashable, Sendable {
        /// Move it from the cart to the list saved for later.
        case saveForLater
        /// Move it from the list saved for later to the cart.
        case moveToCart
        /// Take it out of the cart or the list.
        case remove
    }

    /// How a line's price changed since it was added, from the price it had then.
    enum PriceChange: Equatable, Sendable {
        /// It costs less now than `from`.
        case dropped(from: Price)
        /// It costs more now than `from`.
        case rose(from: Price)

        /// The price the line had when it was added.
        var previous: Price {
            switch self {
            case .dropped(let previous), .rose(let previous): previous
            }
        }

        /// Which way it went, as the log writes it.
        var direction: String {
            switch self {
            case .dropped: "down"
            case .rose: "up"
            }
        }

        /// The symbol before the change's words: an arrow the way the price went.
        var systemImage: String {
            switch self {
            case .dropped: "arrow.down"
            case .rose: "arrow.up"
            }
        }

        /// The tone of the change's words: a drop is good news, a rise a warning.
        var tone: Tone {
            switch self {
            case .dropped: .success
            case .rose: .warning
            }
        }
    }

    /// What the row offers, in order: in the cart, saving for later where the app does (`savesForLater`), then
    /// removing; saved for later (`isSaved`), moving to the cart while it `canBuy`, then removing.
    static func offers(isSaved: Bool, savesForLater: Bool, canBuy: Bool) -> [Action] {
        if isSaved {
            return canBuy ? [.moveToCart, .remove] : [.remove]
        }
        return savesForLater ? [.saveForLater, .remove] : [.remove]
    }

    /// The quantities `line` may take: from one to the app's limit, or to the stock left where that's fewer, and one
    /// at least; nil where it can't be bought, which shows no stepper. A pre-order runs to the app's limit, as an
    /// item in stock does.
    static func quantityRange(for line: CartLine) -> ClosedRange<Int>? {
        let limit: Int
        switch line.stock.resolved {
        case .inStock, .preOrder: limit = line.maximumQuantity
        case .limited(let remaining): limit = min(line.maximumQuantity, remaining)
        case .outOfStock, .unavailableHere, .comingSoon: return nil
        }
        return 1...max(limit, 1)
    }

    /// The range the stepper runs over for the app's `quantity`, the line's `range` of quantities: that range, or, for
    /// a quantity above it, as when the stock fell, up to the quantity, so the stepper shows what the app holds, with
    /// its plus disabled, and only takes it down.
    static func stepperRange(_ range: ClosedRange<Int>, quantity: Int) -> ClosedRange<Int> {
        range.lowerBound...max(range.upperBound, quantity)
    }

    /// How `line`'s price changed since it was added: nil without both prices, in one currency, apart.
    static func priceChange(of line: CartLine) -> PriceChange? {
        guard let price = line.price, let previous = line.previousPrice,
              price.currencyCode == previous.currencyCode, price.amount != previous.amount
        else { return nil }
        return price.amount < previous.amount ? .dropped(from: previous) : .rose(from: previous)
    }

    /// What VoiceOver hears of the row: a group whose parts keep their own elements: the words, then the checkbox
    /// where there is one, then, in the order drawn, the stepper and each button.
    static let rowAccessibility = ViewAccessibility(element: .container)

    /// What VoiceOver hears of the row's words, as ``CartRowWords`` makes them: one element, read as drawn, before the
    /// row's other parts, whatever is drawn beside them. The controls after them are their own.
    static let wordsAccessibility = ViewAccessibility(element: .combined, sortPriority: 2)

    /// What VoiceOver hears of the photo, whose load is at `stage`: nothing, since the name says what it is, unless
    /// its load failed, where its "Couldn't load" button, which tries again, stays an element of its own, read after
    /// the row's controls. A line of an order, `isOrdered`, has no such button: nothing, whatever the stage.
    static func photoAccessibility(_ stage: LoadedImageStage, isOrdered: Bool) -> ViewAccessibility {
        stage == .failed && !isOrdered ? ViewAccessibility(sortPriority: -1) : .hidden
    }

    /// What a photo that failed to load shows: in the cart or saved, a button that tries again; on a line of an
    /// order, `isOrdered`, which may be what a ``ChoiceGroup`` row's button shows, the failed placeholder alone, so
    /// the row's button keeps every tap.
    static func photoFailure(isOrdered: Bool) -> LoadedImageFailure {
        isOrdered ? .placeholder : .retry
    }

    /// The name of `action`, as its button says it.
    static func name(of action: Action) -> LocalizedStringResource {
        switch action {
        case .saveForLater: saveForLater
        case .moveToCart: moveToCart
        case .remove: KitWords.removeLine
        }
    }

    /// What VoiceOver hears of a price's change: its words, with the earlier price's amount in words.
    static func priceChangeAccessibility(_ change: PriceChange) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.kit(priceChangeWords(change, style: PriceFormat.spokenStyle(for: change.previous))))
        )
    }

    /// Runs the app's `handler` for `action` on the line `id`, written to `events` first; nothing where the app gave
    /// none.
    static func run(_ action: Action, id: String, events: CartRowEvents, handler: (() -> Void)?) {
        guard let handler else { return }
        switch action {
        case .saveForLater: events.savedForLater(id: id)
        case .moveToCart: events.movedToCart(id: id)
        case .remove: events.removed(id: id)
        }
        handler()
    }

    /// What a row writes as `line` shows: a warning where it can't be bought, and a change of its price, at debug.
    static func shown(_ line: CartLine, events: CartRowEvents) {
        if quantityRange(for: line) == nil {
            events.outOfStockShown(line.stock.resolved)
        }
        if let change = priceChange(of: line) {
            events.priceChangedShown(change)
        }
    }

    /// "Save for later": the button and action that move a line from the cart to the list saved for later.
    static var saveForLater: LocalizedStringResource {
        LocalizedStringResource(
            "Save for later",
            bundle: #bundle,
            comment: """
                The name of a button on a line of a shopping cart that moves the line out of the cart into a list the \
                person keeps to buy later.
                """
        )
    }

    /// "Move to cart": the button and action that move a line saved for later back to the cart.
    static var moveToCart: LocalizedStringResource {
        LocalizedStringResource(
            "Move to cart",
            bundle: #bundle,
            comment: """
                The name of a button on a line the person saved for later that moves it back into their shopping \
                cart.
                """
        )
    }

    /// "Price dropped from ₹599" or "Price went up from ₹399": how the price changed since the line was added, the
    /// earlier price written in `style`.
    static func priceChangeWords(
        _ change: PriceChange,
        style: Decimal.FormatStyle.Currency
    ) -> LocalizedStringResource {
        switch change {
        case .dropped(let previous):
            LocalizedStringResource(
                "Price dropped from \(PriceFormat.shownAmount(of: previous), format: style)",
                bundle: #bundle,
                comment: """
                    Under a line of a shopping cart whose price is lower than when the person added it: the price it \
                    had then, such as Price dropped from ₹599.
                    """
            )
        case .rose(let previous):
            LocalizedStringResource(
                "Price went up from \(PriceFormat.shownAmount(of: previous), format: style)",
                bundle: #bundle,
                comment: """
                    Under a line of a shopping cart whose price is higher than when the person added it: the price it \
                    had then, such as Price went up from ₹399.
                    """
            )
        }
    }
}

/// What a cart's row writes to the log, under "ui.cart-row": a person saving a line for later, moving it to the cart,
/// removing it or one of its extras, tapping its options to change them, choosing one of the app's actions, by its
/// place, or turning its checkbox in the cart, with the line's identifier redacted; a line shown that can't be bought,
/// a price shown that changed, and what stops a line being ordered and the app's words about its limit, each once each
/// time it shows. Never the product's name, its options, its price or its identifier as it is; its stepper writes the
/// quantity's changes.
struct CartRowEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.cart-row"

    /// Events written to `log`, under the row's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person saved the line `id` for later.
    func savedForLater(id: String) {
        log.info("savedForLater item=\(redacted: id)")
    }

    /// A person moved the line `id` to the cart.
    func movedToCart(id: String) {
        log.info("movedToCart item=\(redacted: id)")
    }

    /// A person removed the line `id`, with its button or the stepper's trash.
    func removed(id: String) {
        log.info("removed item=\(redacted: id)")
    }

    /// A person removed the extra at `index` among the line `id`'s extras, from 0 in the app's order; never the extra's
    /// identifier or words.
    func addOnRemoved(index: Int, id: String) {
        log.info("addOnRemoved index=\(index) item=\(redacted: id)")
    }

    /// A person chose the app's action at `index`, from 0 in the app's order, on the line `id`.
    func actionTapped(index: Int, id: String) {
        log.info("actionTapped index=\(index) item=\(redacted: id)")
    }

    /// A person tapped the options of the line `id` to change them; the app shows the choices.
    func variantTapped(id: String) {
        log.info("variantTapped item=\(redacted: id)")
    }

    /// A person turned the checkbox of the line `id` in the cart: `isOn`, whether it's chosen now.
    func chosen(isOn: Bool, id: String) {
        log.info("chosen isOn=\(isOn) item=\(redacted: id)")
    }

    /// A line shows that can't be bought, with its `status`: sold out, not sold here, or not on sale yet.
    func outOfStockShown(_ status: StockStatus) {
        let name = switch status {
        case .unavailableHere: "unavailableHere"
        case .comingSoon: "comingSoon"
        case .inStock, .limited, .outOfStock, .preOrder: "outOfStock"
        }
        log.warning("outOfStockShown status=\(public: name)")
    }

    /// A line shows whose price changed since it was added, the way it went.
    func priceChangedShown(_ change: CartRowLook.PriceChange) {
        log.debug("priceChangedShown direction=\(public: change.direction)")
    }

    /// A line shows what stops it being ordered as it is; never the app's words.
    func issueShown() {
        log.debug("issueShown")
    }

    /// A line in the cart shows the app's words about its limit, its quantity at the limit; never the words.
    func limitShown() {
        log.debug("limitShown")
    }
}

/// A cart row's lengths where it's drawn: its tokens over the theme's.
struct CartRowMetrics: Hashable {
    /// The side of the row's square photo.
    let imageSide: CGFloat
    /// The space between the row's lines.
    let spacing: CGFloat
    /// The padding around the row's photo and words.
    let padding: CGFloat

    /// The metrics of a row with `tokens` in `theme`.
    init(_ tokens: CartRowTokens, in theme: ResolvedTheme) {
        imageSide = TokenSafety.spacing(tokens.imageSide, in: theme, standard: theme.sizes.ringDiameter(.large))
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xSmall)
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.small)
    }
}
