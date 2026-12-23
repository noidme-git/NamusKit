import NamusKitCore
import SwiftUI

/// Items often bought together: the item a person is looking at, and the app's suggestions to add with it, each
/// chosen with a checkbox, then the app's total and its button that adds them all.
///
/// The app passes the viewed item and its suggestions as ``ProductSummary`` values, and holds which suggestions are
/// chosen. A strip of their photos, joined by plus marks, sits under the app's title and wraps where the width runs
/// out. Under it each item is a row with a checkbox, as ``SelectionMarkToggleStyle`` draws one, and its name and price.
/// The viewed item is always in the bundle: its box is ticked and can't be cleared. A suggestion starts out of it,
/// as the app's `chosen` starts empty, so nothing is added that the person didn't choose. One that can't be bought
/// says so in its stock words and can't be chosen; the picker takes it out of `chosen`, as it shows and whenever the
/// suggestions change, such as when one sells out. After the rows come the app's total and the app's button, such as
/// "Add 2 to cart": the kit works out neither, so what a person reads is what the app charges. The button runs the
/// app's `onAdd` and waits on it, its words kept in place under a spinner while the rows wait too; the add runs to its
/// end, even where the picker goes first. Once the app is done, the picker shows what the app passes then, such as new
/// words for the button.
///
/// ```swift
/// BundlePicker(
///     "Frequently bought together",
///     item: product,
///     suggestions: store.suggestions(for: product),
///     chosen: $chosen,
///     total: Text(store.bundleTotal(product, chosen), format: .currency(code: "INR")),
///     actionTitle: Text("Add \(chosen.count + 1) to cart")
/// ) {
///     await store.addToCart(product, chosen)
/// }
/// ```
///
/// - States: only the viewed item; some or all suggestions chosen; a suggestion that can't be bought; adding.
/// - Interactions: a tap on a row puts its suggestion in the bundle or takes it out; the button adds the bundle.
///
/// VoiceOver reads the picker as a group named by the title, then each row as a toggle, its name, price and stock
/// words, selected while the item is in the bundle and dimmed where it can't be changed, then the total, then the
/// button by the app's words, with "In progress" as its value while the app adds, announced once as it starts. The
/// strip of photos is hidden, since the rows say all it shows. The photos wrap, the rows' checkboxes sit above their
/// words at accessibility text sizes, and every part starts at the leading edge, so the picker mirrors in right-to-left
/// languages. The photos' side and the strip's spacing come from ``BundlePickerTokens``.
///
/// It writes to the log under "ui.bundle-picker", at info: a row put in the bundle or taken out, by its place, the
/// viewed item at 0; and Add, with how many items it adds. Never an item's identifier, name or price, nor the total.
/// Its checkboxes and photos write their own.
///
/// Don't use it to sell a bundle at a price of its own that the person can't change: that's one product, on a
/// ``ProductCard``.
///
/// - Made of: a ``SectionHeader``; a strip of ``LoadedImage``s joined by an ``Icon`` of a plus mark; a `Toggle` a row
///   in ``SelectionMarkToggleStyle``, with the item's name, its ``PriceText`` and, where it can't be bought, its
///   ``StockStatusText``; the app's total in the headline role; and a `Button` in ``PrimaryButtonStyle`` whose label
///   is a working label, on the card `surface(_:)`.
/// - Used by: an app's product pages and carts.
public struct BundlePicker: View {
    private let title: Text
    private let item: ProductSummary
    private let suggestions: [ProductSummary]
    private let chosen: Binding<Set<ProductSummary.ID>>
    private let total: Text
    private let actionTitle: Text
    private let onAdd: @MainActor () async -> Void

    /// Creates a bundle picker titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What the bundle is, such as "Frequently bought together".
    ///   - item: The item a person is looking at, always in the bundle.
    ///   - suggestions: The items the app suggests adding with it, in order.
    ///   - chosen: The identifiers of the suggestions in the bundle. Start it empty, so each suggestion is the
    ///     person's choice. The picker takes out any identifier that isn't a suggestion that can be bought, such as
    ///     one that sold out, and writes nothing of it to the log, so `chosen` always holds what the rows show.
    ///   - total: What the bundle costs, as the app worked it out from `chosen`.
    ///   - actionTitle: The button's words, such as "Add 2 to cart".
    ///   - onAdd: How the app adds the viewed item and the chosen suggestions; the picker waits on it, and it runs to
    ///     its end even where the picker goes first.
    public init(
        _ titleKey: LocalizedStringKey,
        item: ProductSummary,
        suggestions: [ProductSummary],
        chosen: Binding<Set<ProductSummary.ID>>,
        total: Text,
        actionTitle: Text,
        onAdd: @escaping @MainActor () async -> Void
    ) {
        self.init(
            Text(titleKey),
            item: item,
            suggestions: suggestions,
            chosen: chosen,
            total: total,
            actionTitle: actionTitle,
            onAdd: onAdd
        )
    }

    /// Creates a bundle picker titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        item: ProductSummary,
        suggestions: [ProductSummary],
        chosen: Binding<Set<ProductSummary.ID>>,
        total: Text,
        actionTitle: Text,
        onAdd: @escaping @MainActor () async -> Void
    ) {
        self.init(
            Text(titleResource),
            item: item,
            suggestions: suggestions,
            chosen: chosen,
            total: total,
            actionTitle: actionTitle,
            onAdd: onAdd
        )
    }

    /// Creates a bundle picker titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        item: ProductSummary,
        suggestions: [ProductSummary],
        chosen: Binding<Set<ProductSummary.ID>>,
        total: Text,
        actionTitle: Text,
        onAdd: @escaping @MainActor () async -> Void
    ) {
        self.init(
            Text(title),
            item: item,
            suggestions: suggestions,
            chosen: chosen,
            total: total,
            actionTitle: actionTitle,
            onAdd: onAdd
        )
    }

    /// Creates a bundle picker titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        item: ProductSummary,
        suggestions: [ProductSummary],
        chosen: Binding<Set<ProductSummary.ID>>,
        total: Text,
        actionTitle: Text,
        onAdd: @escaping @MainActor () async -> Void
    ) {
        self.title = title
        self.item = item
        self.suggestions = suggestions
        self.chosen = chosen
        self.total = total
        self.actionTitle = actionTitle
        self.onAdd = onAdd
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    /// The app's `onAdd` adding the bundle, or ended and not yet told; nil while it adds nothing.
    @State private var adding: Task<Void, Never>?

    /// The picker.
    public var body: some View {
        let metrics = BundlePickerMetrics(theme.components.bundlePicker, in: theme)
        let events = BundlePickerEvents(log: log)
        let items = [item] + suggestions
        let isAdding = adding != nil
        let addAccessibility = BundlePickerLook.addAccessibility(title: actionTitle, isAdding: isAdding)
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            SectionHeader(title)
            BundlePickerStrip(items: items, metrics: metrics)
            VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, product in
                    row(product, at: index, in: items, events: events)
                }
            }
            .disabled(isAdding)
            total
                .textRole(.headline)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                add(items: items, events: events)
            } label: {
                WorkingLabel(title: actionTitle, isWorking: isAdding)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isAdding)
            .viewAccessibility(addAccessibility) { (_: BundlePickerAction) in
                add(items: items, events: events)
            }
        }
        .padding(theme.spacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.card)
        .viewAccessibility(BundlePickerLook.accessibility(title: title))
        .onOutcome(of: $adding) { _ in }
        .onChange(of: BundlePickerLook.unchoosable(in: chosen.wrappedValue, among: items), initial: true) { _, out in
            guard !out.isEmpty else { return }
            chosen.wrappedValue.subtract(out)
        }
    }

    /// The row of the item at `index` among `items`: a checkbox that puts it in the bundle or takes it out, fixed on
    /// for the viewed item and off for one that can't be bought.
    private func row(
        _ product: ProductSummary,
        at index: Int,
        in items: [ProductSummary],
        events: BundlePickerEvents
    ) -> some View {
        Toggle(
            isOn: Binding {
                BundlePickerLook.isChosen(at: index, in: items, chosen: chosen.wrappedValue)
            } set: { isOn in
                BundlePickerLook.toggle(product.id, isOn: isOn, in: items, chosen: chosen, events: events)
            }
        ) {
            BundlePickerRowWords(product: product)
        }
        .toggleStyle(.selectionMark)
        .disabled(!BundlePickerLook.canChoose(at: index, in: items))
    }

    /// Starts adding the bundle of `items`, as the app adds nothing yet, and announces "In progress": the app's
    /// `onAdd` runs on the kit's runner (``AwaitedWork/start(_:)``), to its end even where the picker goes, and the
    /// button shows the app's words again once it's done.
    private func add(items: [ProductSummary], events: BundlePickerEvents) {
        let count = BundlePickerLook.count(of: items, chosen: chosen.wrappedValue)
        guard BundlePickerLook.add(count: count, isAdding: adding != nil, events: events) else { return }
        adding = AwaitedWork.start { [onAdd] in await onAdd() }
        InProgressAnnouncement.announce(in: locale, through: announcer)
    }
}

/// A bundle's strip of photos: each item's photo, the ones after the first behind a plus mark, wrapping where the width
/// runs out. Hidden from VoiceOver, since the rows say all it shows, so a photo that fails shows its placeholder alone,
/// with no button of its own.
private struct BundlePickerStrip: View {
    let items: [ProductSummary]
    let metrics: BundlePickerMetrics

    var body: some View {
        FlowLayout(alignment: .leading, spacing: metrics.spacing, lineSpacing: metrics.spacing) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, product in
                HStack(spacing: metrics.spacing) {
                    if index > 0 {
                        Icon(systemImage: "plus")
                    }
                    LoadedImage(product.image, failure: .placeholder)
                        .frame(width: metrics.imageSide, height: metrics.imageSide)
                }
            }
        }
        .viewAccessibility(BundlePickerLook.stripAccessibility)
    }
}

/// A bundle row's words: the item's name, its price, and its stock where it can't be bought.
private struct BundlePickerRowWords: View {
    let product: ProductSummary

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            product.title
            if let price = product.price {
                PriceText(price)
            }
            if !product.stock.isAvailable {
                StockStatusText(product.stock)
            }
        }
    }
}

#Preview {
    @Previewable @State var chosen: Set<ProductSummary.ID> = []
    let product = { (id: String, name: String, rupees: Decimal, stock: StockStatus) in
        ProductSummary(
            id: id,
            title: Text(verbatim: name),
            image: ImageReference(id: id),
            price: Pricing(amount: rupees, currencyCode: "INR"),
            stock: stock,
            isSponsored: false
        )
    }
    ThemesPreview {
        BundlePicker(
            String("Frequently bought together"),
            item: product("phone", "Phone", 14_999, .inStock),
            suggestions: [
                product("case", "Phone case", 499, .inStock),
                product("charger", "Charger", 999, .inStock),
                product("cable", "Cable", 299, .outOfStock)
            ],
            chosen: $chosen,
            total: Text(verbatim: "Total ₹14,999"),
            actionTitle: Text(verbatim: "Add 1 to cart")
        ) {}
        .frame(width: 340)
    }
}
