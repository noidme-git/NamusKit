import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct FacetSectionTests {
    static let colour = FilterFacet(id: "colour", title: Text(verbatim: "Colour"), kind: .options([
        FilterFacet.Option(id: "red", title: Text(verbatim: "Red")),
        FilterFacet.Option(id: "blue", title: Text(verbatim: "Blue"))
    ], allowsMultiple: true))
    static let size = FilterFacet(id: "size", title: Text(verbatim: "Size"), kind: .options([
        FilterFacet.Option(id: "s", title: Text(verbatim: "S")),
        FilterFacet.Option(id: "m", title: Text(verbatim: "M"))
    ], allowsMultiple: false))
    static let language = FilterFacet(id: "language", title: Text(verbatim: "Mother tongue"), kind: .options([
        FilterFacet.Option(id: "any", title: Text(verbatim: "Doesn't matter"), isExclusive: true),
        FilterFacet.Option(id: "hindi", title: Text(verbatim: "Hindi"), searchTerms: ["Hindi"]),
        FilterFacet.Option(id: "tamil", title: Text(verbatim: "Tamil"), searchTerms: ["Tamil"])
    ], allowsMultiple: true, isSearchable: true))
    static let price = FilterFacet(
        id: "price",
        title: Text(verbatim: "Price"),
        kind: .range(0...5_000, step: 100, format: .currency(code: "INR"))
    )
    static let rating = FilterFacet(id: "rating", title: Text(verbatim: "Rating"), kind: .minimumRating(maximum: 5))
    static let delivery = FilterFacet(id: "delivery", title: Text(verbatim: "Pay on delivery"), kind: .toggle)

    /// The entries the section itself wrote, leaving out its parts'.
    static func sectionEntries(_ log: ComponentLog) -> [LogCoverageTests.Written] {
        log.sink.entries.filter { $0.category == FacetSectionEvents.category }.map(LogCoverageTests.Written.init)
    }

    @Test("An options facet's chips choose into the app's selection by the one rule, and choosing none clears it")
    func options() {
        let selection = HeldValue(FilterSelection())
        let several = FacetSectionLook.chosenOptions(selection.binding, facet: Self.language)
        several.wrappedValue = ["hindi", "tamil"]
        #expect(selection.value.choice(for: Self.language) == .options(["hindi", "tamil"]))
        #expect(several.wrappedValue == ["hindi", "tamil"])
        several.wrappedValue = ["any", "hindi"]
        #expect(selection.value.choice(for: Self.language) == .options(["any"]), "one that stands alone stays alone")
        several.wrappedValue = []
        #expect(selection.value.choice(for: Self.language) == nil)
        let one = FacetSectionLook.chosenOption(selection.binding, facet: Self.size)
        one.wrappedValue = "m"
        #expect(selection.value.choice(for: Self.size) == .options(["m"]))
        #expect(one.wrappedValue == "m")
        one.wrappedValue = nil
        #expect(selection.value.choice(for: Self.size) == nil)
        #expect(selection.value.isEmpty)
    }

    @Test("A range facet's slider spans the whole range while unfiltered, and writes the span fitted to the facet")
    func range() {
        let selection = HeldValue(FilterSelection())
        let span = Self.span(of: Self.price, in: selection)
        #expect(span.wrappedValue == 0...5_000)
        span.wrappedValue = 500...2_049
        #expect(selection.value.choice(for: Self.price) == .range(500...2_000), "snapped onto the facet's steps")
        #expect(span.wrappedValue == 500...2_000)
        span.wrappedValue = 0...5_000
        #expect(selection.value.choice(for: Self.price) == nil, "the whole range filters nothing")
    }

    /// A drag on a slider with no steps lands anywhere: it stored 2049.4897959183672, which the values over the track
    /// and VoiceOver read as "₹2,049.48979591837".
    @Test("A range with no step stores what it shows: money to its minor units, other numbers to a hundredth")
    func steplessRange() throws {
        let rupees = FilterFacet(
            id: "price",
            title: Text(verbatim: "Price"),
            kind: .range(0...5_000, format: .currency(code: "INR"))
        )
        let selection = HeldValue(FilterSelection())
        let span = Self.span(of: rupees, in: selection)
        span.wrappedValue = 0...2_049.489_795_918_367_2
        let paise = try #require(Decimal(string: "2049.49"))
        #expect(selection.value.choice(for: rupees) == .range(0...paise))
        let shown = NumberFormat.Style(.currency(code: "INR")).locale(Locale(identifier: "en_IN"))
        #expect(shown.format(span.wrappedValue.upperBound) == "₹2,049.49")
        func stored(
            _ value: Double,
            in bounds: ClosedRange<Decimal>,
            step: Decimal? = nil,
            format: NumberFormat
        ) -> Decimal {
            FacetSectionLook.stored(value, bounds: bounds, step: step, format: format)
        }
        #expect(stored(2_049.49, in: 0...5_000, format: .currency(code: "JPY")) == 2_049, "yen have no minor units")
        #expect(stored(2_049.49, in: 0...5_000, format: .number) == 2_050, "a hundredth of the range is 50")
        #expect(stored(0.489_8, in: 0...1, format: .percent) == Decimal(string: "0.49"))
        #expect(stored(140.7, in: 140...200, format: .number) == Decimal(string: "140.6"), "a hundredth from 140")
        #expect(stored(2_015.4, in: 1_990...2_026, format: .year) == 2_015, "a year is whole, as it shows")
        #expect(stored(2_015.6, in: 1_990...2_026, format: .year) == 2_016)
        #expect(stored(1_200.7, in: 0...5_000, format: .area(.squareFeet)) == 1_200, "a hundredth of the range is 50")
        #expect(
            stored(2_049.49, in: 0...5_000, step: 100, format: .currency(code: "INR")) == paise,
            "on a facet with steps, the selection fits it"
        )
    }

    /// A range of years with no step moved a hundredth of its track at each swipe, 0.36 of a year from 1990 to 2026,
    /// which its whole years then kept where it was, so VoiceOver and the arrow keys never moved it.
    @Test("A range of whole numbers with no step moves a whole number at a time; any other, a hundredth of its track")
    func sliderStep() {
        #expect(FacetSectionLook.sliderStep(nil, format: .year) == 1)
        #expect(FacetSectionLook.sliderStep(nil, format: .number) == 0)
        #expect(FacetSectionLook.sliderStep(0, format: .currency(code: "INR")) == 0)
        #expect(FacetSectionLook.sliderStep(5, format: .year) == 5)
        #expect(FacetSectionLook.sliderStep(Decimal(string: "0.5"), format: .number) == 0.5)
        let years = SliderScale(bounds: 1_990...2_026, step: FacetSectionLook.sliderStep(nil, format: .year))
        let moved = years.value(2_015, movedBy: 1)
        #expect(FacetSectionLook.stored(moved, bounds: 1_990...2_026, step: nil, format: .year) == 2_016)
    }

    /// The binding a range facet's slider moves, as the section makes it from the facet's own bounds, step and format.
    static func span(
        of facet: FilterFacet,
        in selection: HeldValue<FilterSelection>
    ) -> Binding<ClosedRange<Double>> {
        guard case let .range(bounds, step, format) = facet.kind else { return .constant(0...0) }
        return FacetSectionLook.span(selection.binding, facet: facet, bounds: bounds, step: step, format: format)
    }

    @Test("A slider's numbers come back as the decimals people read, and go out as the slider's", arguments: [
        (0.1, "0.1"), (500, "500"), (2_049.5, "2049.5"), (0.000_01, "0.00001")
    ])
    func decimals(value: Double, written: String) throws {
        let expected = try #require(Decimal(string: written))
        #expect(FacetSectionLook.decimal(value) == expected)
        #expect(FacetSectionLook.double(expected) == value)
    }

    @Test("A rating facet offers each least rating below the top, highest first, and chooses one", arguments: [
        (5, [4, 3, 2, 1]), (3, [2, 1]), (1, [1]), (0, [1])
    ])
    func ratings(maximum: Int, offered: [Int]) {
        #expect(FacetSectionLook.ratings(maximum: maximum) == offered)
    }

    @Test("Choosing a least rating writes it to the facet, and nil clears it")
    func ratingChoice() {
        let selection = HeldValue(FilterSelection())
        let least = FacetSectionLook.minimumRating(selection.binding, facet: Self.rating)
        #expect(least.wrappedValue == nil)
        least.wrappedValue = 4
        #expect(selection.value.choice(for: Self.rating) == .minimumRating(4))
        #expect(least.wrappedValue == 4)
        least.wrappedValue = nil
        #expect(selection.value.isEmpty)
    }

    /// A person's turn of the switch wrote nothing at info, where every other facet's taps do.
    @Test("A toggle facet turns on and off, each turn of its switch written at info with the facet redacted")
    func toggle() {
        let log = ComponentLog()
        let selection = HeldValue(FilterSelection())
        let events = FacetSectionEvents(log: log.log)
        let isOn = FacetSectionLook.isOn(selection.binding, facet: Self.delivery, events: events)
        #expect(!isOn.wrappedValue)
        isOn.wrappedValue = true
        #expect(selection.value.choice(for: Self.delivery) == .toggledOn)
        isOn.wrappedValue = false
        #expect(selection.value.isEmpty)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "toggled facet=<redacted> isOn=true"),
            LogCoverageTests.Written(.info, "toggled facet=<redacted> isOn=false")
        ])
    }

    @Test("Clear clears the facet alone, written at info with the facet redacted; never its title or options")
    func clear() {
        let log = ComponentLog()
        let selection = HeldValue(FilterSelection())
        selection.value.set(.options(["red"]), for: Self.colour)
        selection.value.set(.toggledOn, for: Self.delivery)
        FacetSectionLook.clear(selection.binding, facet: Self.colour, events: FacetSectionEvents(log: log.log))
        #expect(selection.value.choice(for: Self.colour) == nil)
        #expect(selection.value.choice(for: Self.delivery) == .toggledOn, "the other facets keep their choices")
        #expect(log.written == [LogCoverageTests.Written(.info, "cleared facet=<redacted>")])
    }

    @Test("A change of the facet's choice is written at debug, with the facet redacted; a change elsewhere isn't")
    func changed() {
        let log = ComponentLog()
        func section(_ selection: FilterSelection) -> some View {
            FacetSection(Self.colour, selection: .constant(selection)).log(log.log)
        }
        var chosen = FilterSelection()
        let stage = Stage(section(chosen))
        chosen.set(.toggledOn, for: Self.delivery)
        stage.show(section(chosen))
        chosen.set(.options(["blue"]), for: Self.colour)
        stage.show(section(chosen))
        #expect(Self.sectionEntries(log) == [LogCoverageTests.Written(.debug, "changed facet=<redacted>")])
    }

    @Test("The long list a searchable facet opens is written at notice as it shows and goes")
    func listShownAndDismissed() throws {
        let log = ComponentLog()
        let options = try #require(Self.optionsOf(Self.language))
        let selection = HeldValue(FilterSelection())
        func list(isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                FacetOptionList(
                    facet: Self.language,
                    options: options,
                    allowsMultiple: true,
                    selection: selection.binding
                )
            }
            .log(log.log)
        }
        let stage = Stage(list(isShown: true))
        stage.show(list(isShown: false))
        #expect(Self.sectionEntries(log) == [
            LogCoverageTests.Written(.notice, "listShown facet=<redacted>"),
            LogCoverageTests.Written(.notice, "listDismissed facet=<redacted>")
        ])
    }

    @Test("A searchable facet's row says what's chosen: None, the one option's title, or how many")
    func summary() throws {
        let options = try #require(Self.optionsOf(Self.language))
        #expect(FacetSectionLook.summary(chosen: [], options: options) == .none)
        #expect(FacetSectionLook.summary(chosen: ["tamil"], options: options) == .one(Text(verbatim: "Tamil")))
        #expect(FacetSectionLook.summary(chosen: ["hindi", "tamil"], options: options) == .several(2))
        #expect(FacetSectionLook.summary(chosen: ["gone"], options: options) == .none, "an option it doesn't have")
        #expect(String(localized: FacetSectionLook.noneWords) == "None")
        #expect(String(localized: KitWords.chosen(2)) == "2 chosen")
    }

    @Test("VoiceOver hears the facet as a heading, Clear while it has a choice, and the controls named by the facet")
    func accessibility() {
        var chosen = FilterSelection()
        chosen.set(.options(["red"]), for: Self.colour)
        let applied = AppliedAccessibilityReading.values(in: FacetSection(Self.colour, selection: .constant(chosen)))
        #expect(applied.contains(SectionHeaderLook.titleAccessibility), "the facet's title is a heading")
        #expect(applied.contains(ChipGroupLook.accessibility(title: Text(verbatim: "Colour"))))
        #expect(String(localized: KitWords.clear) == "Clear")
        let rating = AppliedAccessibilityReading.values(
            in: FacetSection(Self.rating, selection: .constant(FilterSelection()))
        )
        #expect(rating.contains(ChoiceGroupLook.accessibility(title: Text(verbatim: "Rating"))))
        #expect(String(localized: FacetSectionLook.andUpWords(4)) == "4 and up")
        let title = Text(verbatim: "Mother tongue")
        let list = AccessibilityWords(FacetSectionLook.listAccessibility(title: title, summary: .none))
        #expect(list.label == "Mother tongue")
        #expect(list.value == "None")
        #expect(AccessibilityWords(FacetSectionLook.listAccessibility(title: title, summary: .several(2))).value
            == "2 chosen")
        #expect(AccessibilityWords(FacetSectionLook.listAccessibility(
            title: title,
            summary: .one(Text(verbatim: "Tamil"))
        )).value == "Tamil")
        let searchable = AppliedAccessibilityReading.values(
            in: NavigationStack { FacetSection(Self.language, selection: .constant(FilterSelection())) }
        )
        #expect(searchable.contains(FacetSectionLook.listAccessibility(title: title, summary: .none)))
    }

}

/// Its numbers and words in each language, and its drawing in each direction, script and theme.
extension FacetSectionTests {
    @Test(
        "A least rating, for one and for five, reads in each language",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            PluralWordsTests.Reading(language: "en", one: "1 and up", five: "5 and up"),
            PluralWordsTests.Reading(language: "hi", one: "1 और उससे ऊपर", five: "5 और उससे ऊपर"),
            PluralWordsTests.Reading(language: "ta", one: "1 மற்றும் அதற்கு மேல்", five: "5 மற்றும் அதற்கு மேல்"),
            PluralWordsTests.Reading(language: "te", one: "1 మరియు అంతకంటే ఎక్కువ", five: "5 మరియు అంతకంటే ఎక్కువ")
        ]
    )
    func andUpPlurals(reading: PluralWordsTests.Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(FacetSectionLook.andUpWords(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(FacetSectionLook.andUpWords(5), in: locale) == reading.five)
    }

    @Test(
        "How many are chosen, for one and for five, reads in each language",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            PluralWordsTests.Reading(language: "en", one: "1 chosen", five: "5 chosen"),
            PluralWordsTests.Reading(language: "hi", one: "1 चुना गया", five: "5 चुने गए"),
            PluralWordsTests.Reading(language: "ta", one: "1 தேர்ந்தெடுக்கப்பட்டது", five: "5 தேர்ந்தெடுக்கப்பட்டன"),
            PluralWordsTests.Reading(language: "te", one: "1 ఎంచుకోబడింది", five: "5 ఎంచుకోబడ్డాయి")
        ]
    )
    func chosenPlurals(reading: PluralWordsTests.Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(KitWords.chosen(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(KitWords.chosen(5), in: locale) == reading.five)
    }

    @Test(
        "The chips run from the leading edge, the first before the second, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let facet = FilterFacet(id: "colour", title: Text(verbatim: "Colour"), kind: .options([
            FilterFacet.Option(id: "first", title: ComponentDirection.probe(ComponentDirection.red)),
            FilterFacet.Option(id: "second", title: ComponentDirection.probe(ComponentDirection.blue))
        ], allowsMultiple: true))
        let section = FacetSection(facet, selection: .constant(FilterSelection()))
            .frame(width: 360)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: section,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A facet's title and a rating's words in each script show whole, and a range in the script's digits",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.label, textSize: textSize) { title in
            FacetSection(
                FilterFacet(id: "facet", title: title, kind: .options([
                    FilterFacet.Option(id: "one", title: Text(verbatim: sample.label))
                ], allowsMultiple: true)),
                selection: .constant(FilterSelection())
            )
        }
        // A rating's words beside its stars, or under them at the accessibility sizes, in the group its facet shows.
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { words in
            ChoiceGroup(
                title: Text(verbatim: "Rating"),
                options: [FacetRating(id: 4)],
                selection: .single(.constant(nil)),
                row: { rating in FacetRatingRow(rating: rating.id, maximum: 5, words: words) },
                disabledReason: { _ in nil },
                showsTitle: false
            )
        }
        let price = FilterFacet(id: "price", title: Text(verbatim: sample.label), kind: .range(0...5_000, step: 100))
        try ComponentScripts.expectNativeDigits(
            FacetSection(price, selection: .constant(FilterSelection())),
            sample: sample,
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("Its spacing comes from its tokens, over the theme's")
    func metrics() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(FacetSectionMetrics(FacetSectionTokens(), in: theme).spacing == theme.spacing.small)
        let custom = FacetSectionMetrics(FacetSectionTokens(spacing: 4), in: theme)
        #expect(custom.spacing == TokenSafety.length((4 * theme.density.scale).rounded()))
    }

    /// The options of an options facet.
    static func optionsOf(_ facet: FilterFacet) -> [FilterFacet.Option]? {
        if case .options(let options, _, _) = facet.kind { options } else { nil }
    }
}
