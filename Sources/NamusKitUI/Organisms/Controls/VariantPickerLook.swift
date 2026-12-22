import NamusKitCore
import SwiftUI

/// How a variant picker shows each dimension, which dimensions still need a choice, what a choice does, and its words.
///
/// Pure value code but ``choose(_:in:at:selection:events:)``, the action ``sizeChart(of:at:events:open:)`` gives, and
/// ``missingShown(_:events:announcer:locale:)``, which write to the log.
enum VariantPickerLook {
    /// How a dimension's options are chosen.
    enum Style: Equatable {
        /// As a ``SwatchPicker``'s swatches, where every option has a colour or pattern.
        case swatches
        /// As a ``ChipGroup``'s chips, by their names.
        case chips
    }

    /// The symbol before "Choose one".
    static let missingSymbol = "exclamationmark.circle"

    /// How `dimension` is chosen: as swatches where every option has one, else as chips.
    static func style(of dimension: VariantDimension) -> Style {
        let allHaveSwatches = !dimension.options.isEmpty && dimension.options.allSatisfy { $0.swatch != nil }
        return allHaveSwatches ? .swatches : .chips
    }

    /// The chips for `dimension`'s options, by their names, each of which can be chosen: one that can't be had is
    /// marked, ``unavailable(in:)``, never disabled, as a swatch that can't be had can still be chosen.
    static func chipOptions(of dimension: VariantDimension) -> [FilterFacet.Option] {
        dimension.options.map { FilterFacet.Option(id: $0.id, title: $0.name) }
    }

    /// The identifiers of `dimension`'s options that can't be had now, which its picker strikes through and reads as
    /// unavailable.
    static func unavailable(in dimension: VariantDimension) -> Set<String> {
        Set(dimension.options.filter { !$0.stock.isAvailable }.map(\.id))
    }

    /// The own prices of `dimension`'s options, by identifier, each with the price it sold at where it's on sale: only
    /// those whose price differs from the product's, which the app gives; one at the product's price shows none.
    static func prices(of dimension: VariantDimension) -> [String: OptionPrice] {
        dimension.options.reduce(into: [:]) { prices, option in
            prices[option.id] = option.price.map { OptionPrice(price: $0, originalPrice: option.originalPrice) }
        }
    }

    /// The positions of the required `dimensions` with none of their options chosen in `selection`, in order.
    static func missing(in dimensions: [VariantDimension], selection: [String: String]) -> [Int] {
        dimensions.indices.filter { index in
            let dimension = dimensions[index]
            guard dimension.isRequired else { return false }
            guard let chosen = selection[dimension.id] else { return true }
            return !dimension.options.contains { $0.id == chosen }
        }
    }

    /// The stock to show under `dimension` for its `chosen` option: where few are left or it can't be had; nil where
    /// it's plainly in stock, or nothing is chosen.
    static func stockShown(in dimension: VariantDimension, chosen: String?) -> StockStatus? {
        guard let chosen, let option = dimension.options.first(where: { $0.id == chosen }) else { return nil }
        return option.stock.resolved == .inStock ? nil : option.stock
    }

    /// Chooses the option `id` of `dimension`, at `index` among the picker's, in `selection`, or clears its choice
    /// for nil: written to `events` first, by position, with a warning for an option that can't be had. An `id` the
    /// dimension lacks changes nothing.
    static func choose(
        _ id: String?,
        in dimension: VariantDimension,
        at index: Int,
        selection: Binding<[String: String]>,
        events: VariantPickerEvents
    ) {
        guard let id else {
            events.cleared(dimension: index)
            selection.wrappedValue[dimension.id] = nil
            return
        }
        guard let position = dimension.options.firstIndex(where: { $0.id == id }) else { return }
        events.chosen(dimension: index, option: position)
        if !dimension.options[position].stock.isAvailable {
            events.unavailableChosen(dimension: index)
        }
        selection.wrappedValue[dimension.id] = id
    }

    /// What "Size chart" beside `dimension`, at `index` among the picker's, does: writes it to `events` by position,
    /// then runs the app's `open` with the dimension's identifier, so the app opens that dimension's chart; nil where
    /// the dimension offers no chart, or the app opens none.
    static func sizeChart(
        of dimension: VariantDimension,
        at index: Int,
        events: VariantPickerEvents,
        open: ((String) -> Void)?
    ) -> (() -> Void)? {
        guard dimension.offersSizeChart, let open else { return nil }
        return {
            events.sizeChartTapped(dimension: index)
            open(dimension.id)
        }
    }

    /// The dimensions of `missing` that weren't marked as needing a choice before, among `shown`: those to write and
    /// announce as they're marked. One still marked, as a person chooses another, is neither.
    static func newlyMissing(_ missing: [Int], after shown: [Int]) -> [Int] {
        missing.filter { !shown.contains($0) }
    }

    /// The `missing` dimensions shown as needing a choice: a warning for each, and one announcement through
    /// `announcer`, in `locale`, where any is missing.
    @MainActor
    static func missingShown(_ missing: [Int], events: VariantPickerEvents, announcer: Announcer, locale: Locale) {
        guard !missing.isEmpty else { return }
        for index in missing {
            events.missingRequired(dimension: index)
        }
        announcer.announce(SpokenTitle.resource(missingAnnouncement).resolved(in: locale))
    }

    /// "Size chart": the button beside a dimension that opens the app's size chart.
    static var sizeChart: LocalizedStringResource {
        LocalizedStringResource(
            "Size chart",
            bundle: #bundle,
            comment: """
                The name of a button beside a product's sizes, or another way it varies, that opens a chart of the \
                measurements of each size.
                """
        )
    }

    /// "Choose one": under a way a product varies that needs a choice before it can be bought.
    static var chooseOne: LocalizedStringResource {
        LocalizedStringResource(
            "Choose one",
            bundle: #bundle,
            comment: """
                An error under one of the ways a product varies, such as its size, when the person tried to buy it \
                without choosing one of its options.
                """
        )
    }

    /// "Choose the missing options": what VoiceOver announces as the picker marks what still needs a choice.
    static var missingAnnouncement: LocalizedStringResource {
        LocalizedStringResource(
            "Choose the missing options",
            bundle: #bundle,
            comment: """
                VoiceOver's announcement when the person tried to buy a product without choosing each way it varies, \
                such as a size: those not chosen are marked "Choose one".
                """
        )
    }
}

/// What a variant picker writes to the log, under "ui.variant-picker": the option a person chooses or clears, each by
/// its position and its dimension's, an option chosen that can't be had, a person asking for the size chart, and each
/// dimension marked as needing a choice. Never an option's or a dimension's name or identifier.
struct VariantPickerEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.variant-picker"

    /// Events written to `log`, under the picker's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person chose the option at `option` of the dimension at `dimension`.
    func chosen(dimension: Int, option: Int) {
        log.info("chosen dimension=\(dimension) option=\(option)")
    }

    /// A person cleared the choice of the dimension at `dimension`.
    func cleared(dimension: Int) {
        log.info("cleared dimension=\(dimension)")
    }

    /// The option a person chose of the dimension at `dimension` can't be had now.
    func unavailableChosen(dimension: Int) {
        log.warning("unavailableChosen dimension=\(dimension)")
    }

    /// A person asked for the size chart beside the dimension at `dimension`.
    func sizeChartTapped(dimension: Int) {
        log.info("sizeChartTapped dimension=\(dimension)")
    }

    /// The dimension at `dimension` is marked as needing a choice.
    func missingRequired(dimension: Int) {
        log.warning("missingRequired dimension=\(dimension)")
    }
}

/// A variant picker's lengths where it's drawn: its tokens over the theme's.
struct VariantPickerMetrics: Hashable {
    /// The space between one dimension and the next.
    let spacing: CGFloat

    /// The metrics of a picker with `tokens` in `theme`.
    init(_ tokens: VariantPickerTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.medium)
    }
}
