import NamusKitCore
import SwiftUI

/// What a product card offers, what VoiceOver hears of it, what its actions do, and its words.
///
/// Pure value code but ``open(_:events:onOpen:)``, ``perform(_:from:with:events:)``, ``run(menuItem:in:events:)`` and
/// ``saved(_:events:)``, which write what a person does to the log.
enum ProductCardLook {
    /// The control size of the plus button that puts the product in the cart, which its room on the card follows.
    static let addButtonSize = ControlSize.small

    /// What a person can do to a product from its card, besides opening it.
    enum Action: Hashable, Sendable {
        /// Save the product among the person's saved ones.
        case save
        /// Take it out of them again.
        case unsave
        /// Put it in the cart.
        case add
        /// Put one more of it in the cart: the stepper's plus.
        case increaseQuantity
        /// Take one of it out of the cart: the stepper's minus.
        case decreaseQuantity
        /// Take it out of the cart: the stepper's minus at one, a trash can.
        case removeFromCart
        /// Ask why a sponsored product shows.
        case explain
        /// Load the photo again once it failed: VoiceOver's "Try Again", as on every control a photo is drawn in.
        case retry
    }

    /// What the card's menu and VoiceOver's actions run: one of the card's own actions, or one of the app's menu items,
    /// by its identifier.
    enum Choice: Hashable, Sendable {
        /// One of the card's own actions.
        case own(Action)
        /// The app's menu item with this identifier.
        case menuItem(MenuAction.ID)
    }

    /// How a person chose an action: the card's own toggle or button, its menu, or VoiceOver's actions.
    enum Source: String, Sendable {
        /// The save toggle or the add button on the card.
        case control
        /// The card's context menu.
        case menu
        /// VoiceOver's, Voice Control's or a keyboard's named action.
        case accessibility
    }

    /// How many of a product's colours the card shows, and how many it counts after them.
    struct SwatchRow: Equatable {
        /// The colours shown, from the first.
        let shown: Int
        /// The colours counted after them, as "+2"; none shows no count.
        let more: Int
    }

    /// What the card offers, in order: saving or unsaving where the app gives `isSaved`, adding where it `canAdd`, the
    /// cart's steps while the `cart` holds some, and why it shows where it `explains`.
    static func offers(isSaved: Bool?, canAdd: Bool, explains: Bool, cart: CartQuantity? = nil) -> [Action] {
        var offers: [Action] = []
        if let isSaved {
            offers.append(isSaved ? .unsave : .save)
        }
        if canAdd {
            offers.append(.add)
        }
        offers += cart?.steps ?? []
        if explains {
            offers.append(.explain)
        }
        return offers
    }

    /// Whether the card offers putting the product in the cart: where the app adds (`hasAdd`), the product isn't
    /// `isInCart` already, and its `stock` lets it be bought.
    static func canAdd(stock: StockStatus, isInCart: Bool, hasAdd: Bool) -> Bool {
        guard hasAdd, !isInCart else { return false }
        return switch stock.resolved {
        case .inStock, .limited: true
        case .outOfStock, .unavailableHere: false
        }
    }

    /// The colours shown of `count`, at most `maximum` and never fewer than none, and how many more there are.
    static func swatchRow(count: Int, maximum: Int) -> SwatchRow {
        let shown = min(max(count, 0), max(maximum, 0))
        return SwatchRow(shown: shown, more: max(count, 0) - shown)
    }

    /// What VoiceOver hears of the card besides its words, which its button reads, its photo's among them: "Saved" as
    /// its value while the product `isSaved`, then "In cart" and how many while the cart holds some, `quantity`; the
    /// `offers` as actions by name, then "Try Again" once the photo, as `photo` reads it, failed to load, then the
    /// app's `menuItems` by their titles.
    static func accessibility(
        offers: [Action],
        isSaved: Bool?,
        quantity: Int? = nil,
        photo: LoadedImageReading? = nil,
        menuItems: [MenuAction] = []
    ) -> ViewAccessibility {
        ViewAccessibility(
            value: value(isSaved: isSaved, quantity: quantity),
            actions: offers.map { ViewAccessibility.NamedAction(.kit(name(of: $0)), runs: Choice.own($0)) }
                + (photo?.actions(retry: Choice.own(.retry)) ?? [])
                + menuItems.map { ViewAccessibility.NamedAction(.given($0.title), runs: Choice.menuItem($0.id)) }
        )
    }

    /// The name of `action`, as the menu and VoiceOver offer it.
    static func name(of action: Action) -> LocalizedStringResource {
        switch action {
        case .save: save
        case .unsave: unsave
        case .add: addToCart
        case .increaseQuantity: QuantityStepperLook.increaseWords
        case .decreaseQuantity: QuantityStepperLook.decreaseWords
        case .removeFromCart: KitWords.removeLine
        case .explain: KitWords.whyThisAd
        case .retry: KitWords.tryAgain
        }
    }

    /// The symbol of `action` in the card's menu.
    static func systemImage(of action: Action) -> String {
        switch action {
        case .save: "heart"
        case .unsave: "heart.slash"
        case .add: addSymbol
        case .increaseQuantity: "plus"
        case .decreaseQuantity: "minus"
        case .removeFromCart: "trash"
        case .explain: SponsoredMarkLook.explainSymbol
        case .retry: "arrow.clockwise"
        }
    }

    /// The add button's symbol.
    static let addSymbol = "plus"
    /// The symbol before "In cart".
    static let inCartSymbol = "checkmark"
    /// The save toggle's symbol, in its outline form; it's filled while the product is saved.
    static let saveSymbol = "heart"

    /// What a tap on the card does: writes it to `events`, with the product's identifier redacted, then runs `onOpen`.
    static func open(_ id: String, events: ProductCardEvents, onOpen: () -> Void) {
        events.opened(id: id)
        onOpen()
    }

    /// What the app gave a card to act with; nil for each it didn't give, whose action the card doesn't offer.
    struct Handlers {
        /// Whether the person saved the product, which saving and unsaving set.
        var isSaved: Binding<Bool>?
        /// What adding the product to the cart does.
        var onAdd: (() -> Void)?
        /// How many of the product the cart holds, which the cart's steps set.
        var cartQuantity: Binding<Int>?
        /// Where the product stands in the cart, which decides the steps that run.
        var cart: CartQuantity?
        /// What asking why a sponsored product shows does.
        var onExplain: (() -> Void)?
        /// What loading the photo again does: the card's own, which the photo writes.
        var onRetry: (() -> Void)?
    }

    /// Runs `action`, chosen from `source`, with the app's `handlers`: saves or unsaves through its binding, runs its
    /// add or explain action, or steps the cart's quantity, written to `events` first, or loads the photo again;
    /// nothing for an action the app didn't give. Returns the theme's haptic that marks what it did: success as the
    /// product goes into the cart; none for the rest, as the heart and the stepper play their own and a button plays
    /// none, nor for an action that didn't run.
    @discardableResult
    static func perform(
        _ action: Action,
        from source: Source,
        with handlers: Handlers,
        events: ProductCardEvents
    ) -> Theme.HapticEvent? {
        switch action {
        case .save, .unsave:
            guard let isSaved = handlers.isSaved else { return nil }
            let isOn = action == .save
            events.saveToggled(isOn: isOn, source: source)
            isSaved.wrappedValue = isOn
            return nil
        case .add:
            guard let onAdd = handlers.onAdd else { return nil }
            events.quickAdded(source: source)
            onAdd()
            return .success
        case .increaseQuantity, .decreaseQuantity, .removeFromCart:
            return step(action, from: source, with: handlers, events: events)
        case .explain:
            guard let onExplain = handlers.onExplain else { return nil }
            events.explainTapped(source: source)
            onExplain()
            return nil
        case .retry:
            handlers.onRetry?()
            return nil
        }
    }

    /// Runs the app's item with the identifier `id`, written to `events` first by its place in `menuItems`; nothing
    /// where the menu no longer holds it, so a menu whose items changed never runs one in place of another.
    @MainActor
    static func run(menuItem id: MenuAction.ID, in menuItems: [MenuAction], events: ProductCardEvents) {
        guard let index = menuItems.firstIndex(where: { $0.id == id }) else { return }
        events.menuItemChosen(index: index)
        menuItems[index].perform()
    }

    /// `isSaved`, as the save toggle on the card changes it: each change a person makes is written to `events` before
    /// the app's binding takes it.
    static func saved(_ isSaved: Binding<Bool>, events: ProductCardEvents) -> Binding<Bool> {
        Binding {
            isSaved.wrappedValue
        } set: { isOn in
            events.saveToggled(isOn: isOn, source: .control)
            isSaved.wrappedValue = isOn
        }
    }

    /// "Save", keyed as the card's: the heart, and the action, that keep the product among the person's saved ones, as
    /// a wishlist does. The English alone also names saving a message being edited, ``KitWords/save``.
    static var save: LocalizedStringResource {
        LocalizedStringResource(
            "product-card.save",
            defaultValue: "Save",
            bundle: #bundle,
            comment: """
                The name of the heart on a product's card, and of its menu item and VoiceOver action, that keeps the \
                product among the person's saved products, as a wishlist does.
                """
        )
    }

    /// "Unsave": the action that takes a saved product out of the person's saved ones.
    static var unsave: LocalizedStringResource {
        LocalizedStringResource(
            "Unsave",
            bundle: #bundle,
            comment: """
                The name of the menu item and VoiceOver action on a saved product's card that takes it out of the \
                person's saved products, as a wishlist does.
                """
        )
    }

    /// "Saved": what VoiceOver hears after a card's words while its product is saved.
    static var saved: LocalizedStringResource {
        LocalizedStringResource(
            "Saved",
            bundle: #bundle,
            comment: """
                VoiceOver's value on a product's card while the person has saved the product, as in a wishlist; the \
                card shows it as a filled heart.
                """
        )
    }

    /// "Add to cart": the add button's name, and the action that puts the product in the cart.
    static var addToCart: LocalizedStringResource {
        LocalizedStringResource(
            "Add to cart",
            bundle: #bundle,
            comment: """
                The name of the plus button on a product's card, and of its menu item and VoiceOver action, which \
                put the product in the person's shopping cart.
                """
        )
    }

    /// "In cart": what a card shows, in place of its add button, while the product is in the cart.
    static var inCart: LocalizedStringResource {
        LocalizedStringResource(
            "In cart",
            bundle: #bundle,
            comment: "Shown on a product's card, with a check mark, while the product is in the person's shopping cart."
        )
    }

    /// "6 colours": what VoiceOver hears of the colours a product comes in, shown as small swatches on its card.
    static func colours(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) colours",
            bundle: #bundle,
            comment: """
                VoiceOver's reading of the small colour swatches on a product's card: how many colours or patterns \
                the product comes in, such as 6 colours. The one form is for a single colour.
                """
        )
    }
}

/// What a product card writes to the log, under "ui.product-card": that it appeared, with the product's identifier
/// redacted, a person opening it, saving or unsaving it, adding it to the cart, changing how many the cart holds, and
/// asking why it shows, with how they chose to, and choosing one of the app's menu items, by its place in the menu.
/// Never the product's name, its price, its identifier as it is, a quantity or an item's words.
struct ProductCardEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.product-card"

    /// Events written to `log`, under the card's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The card appeared, showing the product `id`.
    func appeared(id: String) {
        log.debug("appeared item=\(redacted: id)")
    }

    /// A person opened the product `id`.
    func opened(id: String) {
        log.info("opened item=\(redacted: id)")
    }

    /// A person saved the product, `isOn`, or took it out of their saved ones, from `source`.
    func saveToggled(isOn: Bool, source: ProductCardLook.Source) {
        log.info("saveToggled isOn=\(isOn) source=\(public: source.rawValue)")
    }

    /// A person put the product in the cart, from `source`.
    func quickAdded(source: ProductCardLook.Source) {
        log.info("quickAdded source=\(public: source.rawValue)")
    }

    /// A person changed how many of the product the cart holds, one more (`isUp`) or fewer, or none, from `source`.
    func quantityChanged(isUp: Bool, source: ProductCardLook.Source) {
        log.info("quantityChanged direction=\(public: isUp ? "up" : "down") source=\(public: source.rawValue)")
    }

    /// A person asked why the sponsored product shows, from `source`.
    func explainTapped(source: ProductCardLook.Source) {
        log.info("explainTapped source=\(public: source.rawValue)")
    }

    /// A person chose the app's menu item at `index` in the card's menu, or among VoiceOver's actions.
    func menuItemChosen(index: Int) {
        log.info("menuItemChosen index=\(index)")
    }
}

/// A product card's lengths and choices where it's drawn: its tokens over the theme's, and the room its plus button
/// takes at the card's text size.
struct ProductCardMetrics: Hashable {
    /// The space between the card's lines of words.
    let spacing: CGFloat
    /// The padding around the card's words.
    let padding: CGFloat
    /// The photo's width over its height, in the grid and compact styles.
    let imageAspectRatio: CGFloat
    /// The side of a list card's square photo.
    let listImageSide: CGFloat
    /// How many of the product's colours show before the rest are counted.
    let maximumSwatches: Int
    /// The tone of the save toggle's symbol while the product is saved.
    let saveTone: Tone
    /// The side of the room the plus button takes after the price: the button's own width, as ``IconButton`` works it
    /// out at this text size, and never less than the taps it takes, ``HitArea/minimumSize``.
    let addRoom: CGFloat

    /// The metrics of a card with `tokens` in `theme`, while text is drawn at `textScale` times its default size.
    init(_ tokens: ProductCardTokens, in theme: ResolvedTheme, textScale: CGFloat) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xSmall)
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.small)
        let ratio = tokens.imageAspectRatio ?? 1
        imageAspectRatio = ratio.isFinite && ratio > 0 ? ratio : 1
        listImageSide = TokenSafety.spacing(
            tokens.listImageSide,
            in: theme,
            standard: theme.sizes.ringDiameter(.extraLarge)
        )
        maximumSwatches = max(tokens.maximumSwatches ?? 4, 0)
        saveTone = tokens.saveTone ?? .accent
        let addButton = IconButtonMetrics(
            theme.components.iconButton,
            size: ProductCardLook.addButtonSize,
            in: theme,
            textScale: textScale
        )
        addRoom = max(addButton.diameter, HitArea.minimumSize)
    }

    /// The room a list card keeps after its words for what sits at its trailing edge: the plus button's where it
    /// `canAdd`, else the heart's taps where it `showsSave`, else none.
    func trailingRoom(showsSave: Bool, canAdd: Bool) -> CGFloat {
        if canAdd {
            addRoom
        } else if showsSave {
            HitArea.minimumSize
        } else {
            0
        }
    }
}
