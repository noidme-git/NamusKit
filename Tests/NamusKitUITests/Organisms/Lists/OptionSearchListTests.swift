import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct OptionSearchListTests {
    /// Mother tongues, as an app's preferences offer them: one that stands alone, then languages found by their names
    /// in two scripts, one of them unavailable.
    static let languages = [
        FilterFacet.Option(id: "any", title: Text(verbatim: "Doesn't matter"), isExclusive: true),
        FilterFacet.Option(id: "hindi", title: Text(verbatim: "Hindi"), searchTerms: ["Hindi", "हिन्दी"]),
        FilterFacet.Option(id: "tamil", title: Text(verbatim: "Tamil"), count: 12, searchTerms: ["Tamil", "தமிழ்"]),
        FilterFacet.Option(id: "marathi", title: Text(verbatim: "Marāthi"), searchTerms: ["Marāthi"]),
        FilterFacet.Option(id: "konkani", title: Text(verbatim: "Konkani"), isEnabled: false, searchTerms: ["Konkani"])
    ]

    static let locale = Locale(identifier: "en_IN")

    static func list(selection: Binding<Set<String>>, limit: Int? = nil) -> some View {
        OptionSearchList(Text(verbatim: "Mother tongue"), options: languages, selection: selection, limit: limit)
            .frame(width: 320, height: 520)
    }

    /// The identifiers of the rows shown while `query` is typed.
    static func shown(_ query: String) -> [String] {
        SearchableChoiceListLook.rows(languages, query: SearchQuery(query, locale: locale)).map(\.option.id)
    }

    static func toggle(
        _ id: String,
        at index: Int,
        in selection: OptionSelection<String>,
        log: ComponentLog
    ) -> OptionSelection<String>.Outcome {
        SearchableChoiceListLook.toggle(
            id,
            at: index,
            selection: selection,
            options: languages,
            events: OptionSearchListEvents(log: log.log)
        )
    }

    @Test("A search keeps, in the app's order, the options whose words hold every word typed, whatever case or accents")
    func search() {
        let every = ["any", "hindi", "tamil", "marathi", "konkani"]
        #expect(Self.shown("") == every)
        #expect(Self.shown("   ") == every, "spaces alone search for nothing")
        #expect(Self.shown("TAM") == ["any", "tamil"])
        #expect(Self.shown("हिन्") == ["any", "hindi"], "found by its name in another script")
        #expect(Self.shown("marathi") == ["any", "marathi"], "without its accent")
        #expect(Self.shown("kon ni") == ["any", "konkani"], "every word typed, anywhere in its words")
        #expect(Self.shown("tamil hindi") == ["any"])
        let rows = SearchableChoiceListLook.rows(Self.languages, query: SearchQuery("tam", locale: Self.locale))
        #expect(rows.map(\.index) == [0, 2], "each row keeps its place among the app's options")
    }

    @Test("Options that stand alone show whatever is searched; nothing found is said while a search finds no other")
    func nothingFound() {
        func findsNothing(_ text: String) -> Bool {
            let query = SearchQuery(text, locale: Self.locale)
            let rows = SearchableChoiceListLook.rows(Self.languages, query: query)
            return SearchableChoiceListLook.findsNothing(rows, query: query)
        }
        #expect(findsNothing("zz"))
        #expect(!findsNothing("tam"))
        #expect(!findsNothing(""), "with nothing searched, every option shows")
        let plain = [FilterFacet.Option(id: "one", title: Text(verbatim: "One"))]
        #expect(Self.shown("") == Self.languages.map(\.id))
        #expect(
            SearchableChoiceListLook.rows(plain, query: SearchQuery("one", locale: Self.locale)).isEmpty,
            "an option with no words of its own is found by no search"
        )
    }

    @Test("Of several, a tap chooses or clears its row, and one that stands alone clears the others, by the one rule")
    func multiple() {
        let log = ComponentLog()
        let chosen = HeldValue<Set<String>>(["hindi"])
        let selection = OptionSelection.multiple(chosen.binding, limit: nil)
        #expect(Self.toggle("tamil", at: 2, in: selection, log: log) == .changed)
        #expect(chosen.value == ["hindi", "tamil"])
        #expect(Self.toggle("any", at: 0, in: selection, log: log) == .changed)
        #expect(chosen.value == ["any"])
        #expect(Self.toggle("hindi", at: 1, in: selection, log: log) == .changed)
        #expect(chosen.value == ["hindi"], "choosing another clears the one that stands alone")
        #expect(Self.toggle("hindi", at: 1, in: selection, log: log) == .changed)
        #expect(chosen.value.isEmpty)
        #expect(Self.toggle("konkani", at: 4, in: selection, log: log) == .unchanged, "unavailable, so not chosen")
        #expect(log.written == [
            Written(.info, "toggled index=2 isOn=true"),
            Written(.info, "exclusiveChosen index=0"),
            Written(.info, "toggled index=1 isOn=true"),
            Written(.info, "toggled index=1 isOn=false")
        ])
    }

    @Test("Of one, a tap moves the choice, and a tap on the chosen row keeps it, as a radio button does")
    func single() {
        let log = ComponentLog()
        let chosen = HeldValue<String?>("hindi")
        let selection = OptionSelection.single(chosen.binding)
        #expect(Self.toggle("tamil", at: 2, in: selection, log: log) == .changed)
        #expect(chosen.value == "tamil")
        #expect(Self.toggle("tamil", at: 2, in: selection, log: log) == .unchanged)
        #expect(chosen.value == "tamil")
        #expect(log.written == [Written(.info, "toggled index=2 isOn=true")])
    }

    @Test("Past the limit a tap is refused: written at warning, and announced in the kit's words in the app's language")
    func limit() {
        let log = ComponentLog()
        let chosen = HeldValue<Set<String>>(["hindi", "tamil"])
        let outcome = Self.toggle("marathi", at: 3, in: .multiple(chosen.binding, limit: 2), log: log)
        #expect(outcome == .refused(limit: 2))
        #expect(chosen.value == ["hindi", "tamil"])
        #expect(log.written == [Written(.warning, "limitReached limit=2")])
        let heard = HeardAnnouncements()
        outcome.announce(in: Self.locale, through: Announcer { heard.announce($0) })
        OptionSelection<String>.Outcome.changed.announce(in: Self.locale, through: Announcer { heard.announce($0) })
        #expect(heard.words == ["You can choose up to 2"], "only a refusal is announced")
    }

    @Test("Clear All clears every choice, written at info with how many; it shows only while several are chosen")
    func clearAll() {
        let log = ComponentLog()
        let chosen = HeldValue<Set<String>>(["hindi", "tamil"])
        let selection = OptionSelection.multiple(chosen.binding, limit: nil)
        #expect(SearchableChoiceListLook.showsClearAll(selection))
        SearchableChoiceListLook.clearAll(selection, events: OptionSearchListEvents(log: log.log))
        #expect(chosen.value.isEmpty)
        #expect(!SearchableChoiceListLook.showsClearAll(selection))
        #expect(
            !SearchableChoiceListLook.showsClearAll(.single(.constant("hindi"))),
            "one is changed by choosing another"
        )
        SearchableChoiceListLook.clearAll(selection, events: OptionSearchListEvents(log: log.log))
        #expect(log.written == [Written(.info, "cleared count=2")], "clearing nothing writes nothing")
        #expect(String(localized: KitWords.clearAll) == "Clear All")
    }

    @Test("VoiceOver reads a container named by the title, with how many are chosen, and each row as one button")
    func words() {
        let chosen = OptionSelection<String>.multiple(.constant(["tamil"]), limit: nil)
        let title = Text(verbatim: "Mother tongue")
        let container = SearchableChoiceListLook.accessibility(title: title, selection: chosen)
        #expect(container.element == .container)
        #expect(AccessibilityWords(container).label == "Mother tongue")
        #expect(AccessibilityWords(container).value == "1 chosen")
        let applied = AppliedAccessibilityReading.values(in: Self.list(selection: .constant(["tamil"])))
        #expect(applied.contains(container))
        #expect(applied.contains(ChoiceRowLook.accessibility(isSelected: true, index: 2, isTakingTaps: true)))
        #expect(applied.contains(ChoiceRowLook.accessibility(isSelected: false, index: 1, isTakingTaps: true)))
        #expect(applied.contains(ChoiceRowLook.accessibility(isSelected: false, index: 4, isTakingTaps: false)))
        #expect(applied.contains(.hidden), "the visible title, read once, as the container's name")
        #expect(Self.languages[4].disabledReason != nil, "an unavailable option says so in words")
        #expect(Self.languages[1].disabledReason == nil)
    }

    @Test("Activating a row, as VoiceOver's double tap does, chooses it; an unavailable row offers no activation")
    func activation() throws {
        let chosen = HeldValue<Set<String>>([])
        let drawn = DrawnAccessibility(Self.list(selection: chosen.binding))
        try drawn.activate { $0.activation == ViewAccessibility.ActionValue(2) }
        #expect(chosen.value == ["tamil"])
        #expect(throws: DrawnAccessibility.Missing.self) {
            try drawn.activate { $0.activation == ViewAccessibility.ActionValue(4) }
        }
    }

    @Test("It writes how many options it shows as it appears, how many are chosen as that changes, and nothing found")
    func logs() {
        let log = ComponentLog()
        func list(_ chosen: Set<String>) -> some View {
            OptionSearchList(
                title: Text(verbatim: "Mother tongue"),
                options: Self.languages,
                selection: .multiple(.constant(chosen), limit: nil),
                query: "zz"
            )
            .frame(width: 320, height: 520)
            .log(log.log)
        }
        let stage = Stage(list(["hindi"]))
        stage.show(list(["hindi", "tamil"]))
        let own = log.written.filter { !$0.message.hasPrefix("search") }
        #expect(own.contains(Written(.notice, "shown count=5")))
        #expect(own.contains(Written(.debug, "chosenCount count=2")))
        #expect(own.contains(Written(.debug, "nothingFound")))
        #expect(log.written.allSatisfy { Written.hasEntryShape($0.message) })
        #expect(!log.written.contains { $0.message.contains("zz") || $0.message.contains("hindi") })
    }

    @Test(
        "A row's words start at the leading edge, after its mark, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let options = [FilterFacet.Option(id: "probe", title: ComponentDirection.probe(ComponentDirection.red))]
        let list = OptionSearchList(Text(verbatim: "Language"), options: options, selection: .constant("probe"))
            .frame(width: 320, height: 280)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: list,
            family: family,
            direction: direction
        )
    }

    @Test(
        "Its title and an option's words in each script show whole, wrapping at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let one = [FilterFacet.Option(id: "one", title: Text(verbatim: "One"))]
        // As tall as a sheet on a phone; under the largest text, tall enough to show what scrolls whole.
        let height: CGFloat = textSize.isAccessibilitySize ? 1_400 : 560
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            OptionSearchList(title, options: one, selection: .constant(nil))
                .frame(height: height)
        }
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            OptionSearchList(
                Text(verbatim: "Language"),
                options: [FilterFacet.Option(id: "one", title: title)],
                selection: .constant(nil)
            )
            .frame(height: height)
        }
    }

    /// At the largest size a long title over the search grew past a phone's sheet, and drew past its top and bottom.
    @Test("At accessibility text sizes the title and the search scroll with the rows: a title taller than it stays in")
    func topScrollsAtAccessibilitySizes() throws {
        let title = Text(verbatim: Array(repeating: "Language", count: 300).joined(separator: " "))
        let one = [FilterFacet.Option(id: "one", title: Text(verbatim: "One"))]
        try ComponentScripts.expectInside(
            OptionSearchList(title, options: one, selection: .constant(nil)).frame(height: 560),
            textSize: .accessibility1,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("Its spacing and each row's padding come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = OptionSearchListMetrics(OptionSearchListTokens(), in: theme)
        #expect(standard.spacing == theme.spacing.small)
        #expect(standard.padding == theme.spacing.medium)
        let custom = OptionSearchListMetrics(OptionSearchListTokens(spacing: 4, padding: 10), in: theme)
        #expect(custom.spacing == TokenSafety.length((4 * theme.density.scale).rounded()))
        #expect(custom.padding == TokenSafety.length((10 * theme.density.scale).rounded()))
    }
}
