import NamusKitCore
import SwiftUI

/// The ways a product varies, such as its colour, its size or its storage, each with its options to choose one of.
///
/// Each ``VariantDimension`` shows in the app's order under its title: as a ``SwatchPicker`` where every option has a
/// colour or pattern, else as a ``ChipGroup`` of the options' names. An option whose price differs from the product's,
/// such as a larger storage, shows its own price under its name, as a chip, or as a tile in the swatch picker's tile
/// style, with a discount badge where it's on sale; one at the product's price shows none. An option that can't be
/// had, a colour or a size alike, is struck through, its own price with it on a chip, and can still be chosen, so the
/// app can say when it's back. Under each, the chosen
/// option's stock shows where few are left or it can't be had, "Only 2 left", and "Size Chart" where the dimension
/// offers one and the app opens it, for that dimension. Asked to show what's missing, such as after a tap on "Add to
/// cart", each required dimension with nothing chosen is marked "Choose one".
///
/// ```swift
/// VariantPicker(product.dimensions, selection: $variant, showsMissing: triedToBuy) { dimension in
///     sizeChart = dimension
/// }
/// ```
///
/// - States: chosen; unavailable; few left; required but missing; an option at the product's price, at its own, or on
///   sale.
/// - Interactions: a tap chooses an option; "Size Chart" opens the app's chart.
///
/// VoiceOver reads each dimension as its picker does: a container named by its title, with a button for each swatch or
/// a toggle for each chip, by its name, then its own price and discount where it shows them, "256 GB, 79,900 Indian
/// rupees, 10 percent off", selected while it's chosen and unavailable where it can't be had. The stock and
/// "Choose one" follow in words, and VoiceOver announces "Choose the missing options" as dimensions are newly marked,
/// never again for one still marked. The options wrap from the leading edge, so they mirror in right-to-left languages.
/// The space between its dimensions comes from ``VariantPickerTokens``; each picker's look from its own tokens.
///
/// It writes to the log under "ui.variant-picker": at info each option a person chooses or clears, by its position and
/// its dimension's, and a person asking for the size chart; at warning an option chosen that can't be had, and each
/// dimension as it's marked as needing a choice. Never a name or an identifier. Its pickers write their own taps.
///
/// Don't use it for a choice that isn't between a product's variants, such as filters: that's a ``ChipGroup`` or a
/// ``FilterBar``.
///
/// - Made of: a ``SwatchPicker`` or a ``ChipGroup`` for each dimension, each option's price in an ``OptionPriceLine``,
///   a ``StockStatusText``, "Choose one" in the ``CaptionLabelStyle`` with an ``Icon``, and "Size Chart" in the
///   ``TextButtonStyle``.
/// - Used by: an app's product pages and quick-add sheets.
public struct VariantPicker: View {
    private let dimensions: [VariantDimension]
    private let selection: Binding<[String: String]>
    private let showsMissing: Bool
    private let onSizeChart: ((String) -> Void)?

    /// Creates a variant picker.
    ///
    /// - Parameters:
    ///   - dimensions: The ways the product varies, in order.
    ///   - selection: The chosen option of each dimension, by the dimension's identifier; a dimension with none chosen
    ///     has no entry.
    ///   - showsMissing: Whether each required dimension with nothing chosen is marked "Choose one", such as after a
    ///     tap on "Add to Cart". False by default.
    ///   - onSizeChart: What "Size Chart" does, beside each dimension that offers one: open that dimension's chart,
    ///     given its identifier. Nil, the default, shows none.
    public init(
        _ dimensions: [VariantDimension],
        selection: Binding<[String: String]>,
        showsMissing: Bool = false,
        onSizeChart: ((String) -> Void)? = nil
    ) {
        self.dimensions = dimensions
        self.selection = selection
        self.showsMissing = showsMissing
        self.onSizeChart = onSizeChart
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.announcer) private var announcer
    @Environment(\.locale) private var locale
    @EnvironmentLog private var log

    /// The picker.
    public var body: some View {
        let metrics = VariantPickerMetrics(theme.components.variantPicker, in: theme)
        let events = VariantPickerEvents(log: log)
        let missing = showsMissing ? VariantPickerLook.missing(in: dimensions, selection: selection.wrappedValue) : []
        VStack(alignment: .leading, spacing: metrics.spacing) {
            ForEach(Array(dimensions.enumerated()), id: \.element.id) { index, dimension in
                VariantDimensionSection(
                    dimension: dimension,
                    choice: choice(of: dimension, at: index, events: events),
                    isMissing: missing.contains(index),
                    onSizeChart: VariantPickerLook.sizeChart(
                        of: dimension,
                        at: index,
                        events: events,
                        open: onSizeChart
                    )
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            VariantPickerLook.missingShown(missing, events: events, announcer: announcer, locale: locale)
        }
        .onChange(of: missing) { shown, missing in
            VariantPickerLook.missingShown(
                VariantPickerLook.newlyMissing(missing, after: shown),
                events: events,
                announcer: announcer,
                locale: locale
            )
        }
    }

    /// The choice of `dimension`, at `index`, as its picker reads and sets it: each change a person makes is written
    /// before the app's selection takes it.
    private func choice(
        of dimension: VariantDimension,
        at index: Int,
        events: VariantPickerEvents
    ) -> Binding<String?> {
        Binding {
            selection.wrappedValue[dimension.id]
        } set: { id in
            VariantPickerLook.choose(id, in: dimension, at: index, selection: selection, events: events)
        }
    }
}

/// One dimension of a variant picker: its options, as swatches or chips, then the chosen option's stock, "Choose one"
/// where it's missing, and "Size Chart".
private struct VariantDimensionSection: View {
    let dimension: VariantDimension
    let choice: Binding<String?>
    let isMissing: Bool
    let onSizeChart: (() -> Void)?

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
            options
            if let stock = VariantPickerLook.stockShown(in: dimension, chosen: choice.wrappedValue) {
                StockStatusText(stock)
            }
            if isMissing {
                Label {
                    Text(VariantPickerLook.chooseOne)
                } icon: {
                    Icon(systemImage: VariantPickerLook.missingSymbol, coloring: .inherited)
                }
                .labelStyle(CaptionLabelStyle(tone: .danger))
            }
            if let onSizeChart {
                Button(action: onSizeChart) {
                    Text(VariantPickerLook.sizeChart)
                }
                .buttonStyle(TextButtonStyle())
            }
        }
    }

    /// The options, as the dimension's style shows them.
    @ViewBuilder
    private var options: some View {
        switch VariantPickerLook.style(of: dimension) {
        case .swatches:
            SwatchPicker(dimension, selection: choice)
        case .chips:
            ChipGroup(
                title: dimension.title,
                options: VariantPickerLook.chipOptions(of: dimension),
                selection: .single(choice),
                layout: .wrapping,
                accessory: EmptyView(),
                unavailable: VariantPickerLook.unavailable(in: dimension),
                prices: VariantPickerLook.prices(of: dimension)
            )
        }
    }
}

#Preview {
    @Previewable @State var selection: [String: String] = [:]
    @Previewable @State var showsMissing = false
    VStack {
        VariantPicker(
            [
                VariantDimension(
                    id: "colour",
                    title: Text(verbatim: "Colour"),
                    options: [
                        .init(id: "navy", name: Text(verbatim: "Navy"), swatch: .color(.blue)),
                        .init(id: "olive", name: Text(verbatim: "Olive"), swatch: .color(.green), stock: .outOfStock)
                    ]
                ),
                VariantDimension(
                    id: "size",
                    title: Text(verbatim: "Size"),
                    options: [
                        .init(id: "m", name: Text(verbatim: "M")),
                        .init(id: "l", name: Text(verbatim: "L"), stock: .limited(remaining: 2))
                    ],
                    offersSizeChart: true
                )
            ],
            selection: $selection,
            showsMissing: showsMissing,
            onSizeChart: { _ in }
        )
        Button {
            showsMissing = true
        } label: {
            Text(verbatim: "Add to Cart")
        }
    }
    .padding()
}
