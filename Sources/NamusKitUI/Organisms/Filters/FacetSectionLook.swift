import NamusKitCore
import SwiftUI

/// What a facet's section chooses into, as the bindings its controls take; what it says and VoiceOver hears of a
/// searchable facet; and what Clear does.
///
/// Pure value code but ``clear(_:facet:events:)`` and the switch of ``isOn(_:facet:events:)``, which write to the
/// log. Every binding writes through the app's ``FilterSelection``, which fits each choice to its facet.
enum FacetSectionLook {
    /// What a searchable facet's row says is chosen.
    enum ListSummary: Equatable {
        /// Nothing: "None".
        case none
        /// One option, by its title.
        case one(Text)
        /// Several options, by how many: "3 chosen".
        case several(Int)

        /// What the row shows.
        var text: Text {
            switch self {
            case .none: Text(FacetSectionLook.noneWords)
            case .one(let title): title
            case .several(let count): Text(KitWords.chosen(count))
            }
        }

        /// What VoiceOver hears as the row's value.
        var words: ViewAccessibility.Words {
            switch self {
            case .none: .kit(FacetSectionLook.noneWords)
            case .one(let title): .given(title)
            case .several(let count): .kit(KitWords.chosen(count))
            }
        }
    }

    /// The options chosen in the options facet `facet` in `selection`: none while it's unfiltered.
    static func chosen(in selection: FilterSelection, facet: FilterFacet) -> Set<String> {
        if case .options(let chosen) = selection.choice(for: facet) { chosen } else { [] }
    }

    /// How an options facet's chips and its long list choose into `selection`: several at once where it
    /// `allowsMultiple`, else one, which another moves; either by the kit's one rule for options.
    static func optionSelection(
        _ selection: Binding<FilterSelection>,
        facet: FilterFacet,
        allowsMultiple: Bool
    ) -> OptionSelection<String> {
        allowsMultiple
            ? .multiple(chosenOptions(selection, facet: facet), limit: nil)
            : .single(chosenOption(selection, facet: facet))
    }

    /// The options chosen in `facet`, for chips or a list of which several may be chosen; setting them chooses them,
    /// fitted to the facet, and setting none clears it.
    static func chosenOptions(_ selection: Binding<FilterSelection>, facet: FilterFacet) -> Binding<Set<String>> {
        Binding(
            get: { chosen(in: selection.wrappedValue, facet: facet) },
            set: { chosen in
                selection.wrappedValue.set(chosen.isEmpty ? nil : .options(chosen), for: facet)
            }
        )
    }

    /// The option chosen in `facet`, for chips or a list of which one may be chosen; nil clears it.
    static func chosenOption(_ selection: Binding<FilterSelection>, facet: FilterFacet) -> Binding<String?> {
        let chosen = chosenOptions(selection, facet: facet)
        return Binding(
            get: { chosen.wrappedValue.first },
            set: { option in chosen.wrappedValue = option.map { [$0] } ?? [] }
        )
    }

    /// The span chosen in the range facet `facet`, within `bounds`, for its slider: the whole range while it's
    /// unfiltered. Setting it chooses the span, each end as ``stored(_:bounds:step:format:)`` keeps it, fitted onto the
    /// facet's steps, and the whole range clears it.
    static func span(
        _ selection: Binding<FilterSelection>,
        facet: FilterFacet,
        bounds: ClosedRange<Decimal>,
        step: Decimal?,
        format: NumberFormat
    ) -> Binding<ClosedRange<Double>> {
        Binding(
            get: {
                let span = if case .range(let span) = selection.wrappedValue.choice(for: facet) { span } else { bounds }
                return double(span.lowerBound)...double(span.upperBound)
            },
            set: { span in
                let lower = stored(span.lowerBound, bounds: bounds, step: step, format: format)
                let upper = stored(span.upperBound, bounds: bounds, step: step, format: format)
                selection.wrappedValue.set(.range(lower...upper), for: facet)
            }
        )
    }

    /// The step a range facet's slider moves in: the facet's own `step`; else one where the facet's numbers are whole
    /// (``NumberFormat/isWhole``), so a swipe or an arrow key moves a year a year; else none, and the slider moves a
    /// hundredth of its track.
    static func sliderStep(_ step: Decimal?, format: NumberFormat) -> Double {
        if let step, step > 0 {
            return double(step)
        }
        return format.isWhole ? 1 : 0
    }

    /// The number a slider's `value` stores in a range facet within `bounds`: the decimal people read
    /// (``decimal(_:)``), which the selection then fits onto the facet's steps. Where the facet has no step, a drag
    /// lands anywhere, so the number is first kept to what its values show, and the number stored, shown, read by
    /// VoiceOver and queried is one: money to its currency's minor units, so ₹2,049.49 and never ₹2,049.48979…; a
    /// year to a whole year (``NumberFormat/isWhole``), so 2015 and never 2015.32; any other number to a hundredth of
    /// the range from its lower bound, the move a slider with no steps makes for a swipe or an arrow key.
    static func stored(
        _ value: Double,
        bounds: ClosedRange<Decimal>,
        step: Decimal?,
        format: NumberFormat
    ) -> Decimal {
        let exact = decimal(value)
        if let step, step > 0 {
            return exact
        }
        if case .currency(let code) = format {
            return rounded(exact, places: PriceFormat.minorUnits(of: code))
        }
        if format.isWhole {
            return rounded(exact, places: 0)
        }
        let hundredth = (bounds.upperBound - bounds.lowerBound) / 100
        guard hundredth > 0 else { return exact }
        return bounds.lowerBound + rounded((exact - bounds.lowerBound) / hundredth, places: 0) * hundredth
    }

    /// `value` rounded to `places` digits after the decimal point, a half away from zero.
    private static func rounded(_ value: Decimal, places: Int) -> Decimal {
        var value = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, places, .plain)
        return rounded
    }

    /// Whether the section writes each change of `facet`'s choice as it happens: every kind's but a range's, whose
    /// choice changes with each step of a drag, and which its slider writes once a person's move settles.
    static func writesEachChange(of facet: FilterFacet) -> Bool {
        if case .range = facet.kind { false } else { true }
    }

    /// The least ratings a rating facet offers, highest first: each from just below the top of a scale of `maximum`
    /// down to one, and one alone on a scale of one or none.
    static func ratings(maximum: Int) -> [Int] {
        Array((1...max(maximum - 1, 1)).reversed())
    }

    /// The least rating chosen in `facet`; nil clears it.
    static func minimumRating(_ selection: Binding<FilterSelection>, facet: FilterFacet) -> Binding<Int?> {
        Binding(
            get: {
                if case .minimumRating(let rating) = selection.wrappedValue.choice(for: facet) { rating } else { nil }
            },
            set: { rating in
                selection.wrappedValue.set(rating.map(FilterSelection.Choice.minimumRating), for: facet)
            }
        )
    }

    /// Whether the toggle facet `facet` is on, for its switch: only a person turns it, so each turn is written to
    /// `events`, then chooses the facet, or clears it when it's turned off.
    static func isOn(
        _ selection: Binding<FilterSelection>,
        facet: FilterFacet,
        events: FacetSectionEvents
    ) -> Binding<Bool> {
        Binding(
            get: { selection.wrappedValue.choice(for: facet) == .toggledOn },
            set: { isOn in
                events.toggled(facetID: facet.id, isOn: isOn)
                selection.wrappedValue.set(isOn ? .toggledOn : nil, for: facet)
            }
        )
    }

    /// What Clear does: writes it, then clears `facet` alone.
    static func clear(_ selection: Binding<FilterSelection>, facet: FilterFacet, events: FacetSectionEvents) {
        events.cleared(facetID: facet.id)
        selection.wrappedValue.set(nil, for: facet)
    }

    /// What a searchable facet's row says of `chosen` among `options`: None, the one option's title, or how many.
    /// Identifiers the facet doesn't have count for nothing.
    static func summary(chosen: Set<String>, options: [FilterFacet.Option]) -> ListSummary {
        let titles = options.filter { chosen.contains($0.id) }.map(\.title)
        return switch titles.count {
        case 0: .none
        case 1: .one(titles[0])
        default: .several(titles.count)
        }
    }

    /// What VoiceOver hears of a searchable facet's row: one button, named by the facet's `title`, with what's chosen
    /// as its value.
    static func listAccessibility(title: Text, summary: ListSummary) -> ViewAccessibility {
        ViewAccessibility(label: .words(.given(title)), value: summary.words)
    }

    /// `value`, a slider's number, as the decimal people read: the shortest that reads back as it, so 0.1 is 0.1, not
    /// the binary fraction nearest it.
    static func decimal(_ value: Double) -> Decimal {
        Decimal(string: String(value), locale: Locale(identifier: "en_US_POSIX")) ?? Decimal(value)
    }

    /// `value`, a facet's number, as a slider's.
    static func double(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }

    /// "Clear Colour": VoiceOver's name for the Clear beside a facet's `title`, and one Voice Control answers to, so
    /// each facet's Clear says which it clears where a sheet holds several.
    static func clearName(_ title: Text) -> Text {
        Text(
            "Clear \(title)",
            bundle: #bundle,
            comment: """
                VoiceOver's name for the Clear button beside a filter's title: Clear, then that title, such as Clear \
                Colour. It clears what's chosen in that filter alone. Voice Control also answers to it.
                """
        )
    }

    /// "None": a searchable facet's row while nothing in it is chosen.
    static var noneWords: LocalizedStringResource {
        LocalizedStringResource(
            "None",
            bundle: #bundle,
            comment: """
                Under the title of a long list people search and choose from, such as languages, in a filter or a \
                preference: nothing in it is chosen yet. Tapping it opens the list.
                """
        )
    }

    /// "4 and up": a least rating a rating facet offers, after the symbols filled to it.
    static func andUpWords(_ rating: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(rating) and up",
            bundle: #bundle,
            comment: """
                A choice in a filter of ratings, after stars filled to it: things rated this many stars or more, \
                such as 4 and up. It also stands alone, with no stars, on a filter's chip or token.
                """
        )
    }
}

/// A facet's section's spacing where it's drawn: its tokens over the theme's.
struct FacetSectionMetrics: Hashable {
    /// The space between the facet's heading and its control.
    let spacing: CGFloat

    /// The metrics of a facet's section with `tokens` in `theme`.
    init(_ tokens: FacetSectionTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
    }
}

/// What a facet's section writes to the log, under "ui.facet-section": each change of the facet's choice, Clear, a
/// toggle facet's switch turned, and a searchable facet's list showing and going, each with the facet's identifier
/// redacted. Never a title, an option or a value.
struct FacetSectionEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.facet-section"

    /// Events written to `log`, under the section's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The facet's choice changed, by a person or by the app; a range's, once a person's move of its slider settled.
    func changed(facetID: String) {
        log.debug("changed facet=\(redacted: facetID)")
    }

    /// A person cleared the facet.
    func cleared(facetID: String) {
        log.info("cleared facet=\(redacted: facetID)")
    }

    /// A person turned a toggle facet's switch on or off.
    func toggled(facetID: String, isOn: Bool) {
        log.info("toggled facet=\(redacted: facetID) isOn=\(isOn)")
    }

    /// A searchable facet's long list showed.
    func listShown(facetID: String) {
        log.notice("listShown facet=\(redacted: facetID)")
    }

    /// A searchable facet's long list went: Back, or gone with its screen.
    func listDismissed(facetID: String) {
        log.notice("listDismissed facet=\(redacted: facetID)")
    }
}
