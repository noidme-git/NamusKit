import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct PeoplePickerTests {
    typealias Person = PeoplePicker.Person

    /// People to forward to, as an app's contacts give them: found by their names, one by a nickname too, and one who
    /// can't be chosen, with the app's reason.
    static let people = [
        Person(id: "asha", name: "Asha Rao", detail: Text(verbatim: "Hey there!")),
        Person(id: "ravi", name: "Ravi Kumar", otherSearchTerms: ["Chintu"]),
        Person(id: "meera", name: "Meera Iyer", photo: ImageReference(id: "meera-photo")),
        Person(id: "dev", name: "Dev Shah", disabledReason: Text(verbatim: "Already in the group"))
    ]

    static let locale = Locale(identifier: "en_IN")

    /// The identifiers of the people shown while `query` is typed.
    static func shown(_ query: String) -> [String] {
        SearchableChoiceListLook.rows(people, query: SearchQuery(query, locale: locale)).map(\.option.id)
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
            options: people,
            events: PeoplePickerEvents(log: log.log)
        )
    }

    @Test("A search finds people by their name or the app's other words for them, in the app's order")
    func search() {
        #expect(Self.shown("") == ["asha", "ravi", "meera", "dev"])
        #expect(Self.shown("ra") == ["asha", "ravi", "meera"], "anywhere in any word of a name")
        #expect(Self.shown("ra ku") == ["ravi"], "every word typed")
        #expect(Self.shown("chintu") == ["ravi"], "a nickname the app gave")
        #expect(Self.shown("IYER") == ["meera"])
        #expect(Self.shown("zz").isEmpty)
        let query = SearchQuery("zz", locale: Self.locale)
        let rows = SearchableChoiceListLook.rows(Self.people, query: query)
        #expect(SearchableChoiceListLook.findsNothing(rows, query: query), "no one stands alone, so nothing shows")
        #expect(Self.people[0].searchTerms == ["Asha Rao"], "by name")
        #expect(Self.people[1].searchTerms == ["Ravi Kumar", "Chintu"], "by name, then the app's other words")
    }

    /// The app's other words replaced the name, so a person given only a nickname was found by it and never by the
    /// name the list showed.
    @Test("A person given only a nickname is found by their name too, and one with no words at all is written")
    func nameAlwaysFinds() {
        let nicknamed = [Person(id: "ravi", name: "Ravi Kumar", otherSearchTerms: ["Chintu"])]
        func shown(_ query: String) -> [String] {
            SearchableChoiceListLook.rows(nicknamed, query: SearchQuery(query, locale: Self.locale)).map(\.option.id)
        }
        #expect(shown("ravi") == ["ravi"], "the name the list shows")
        #expect(shown("chintu") == ["ravi"], "the nickname")
        #expect(SearchableChoiceListLook.unsearchableCount(nicknamed) == 0)
        let unnamed = [Person(id: "blank", name: " ")]
        #expect(SearchableChoiceListLook.unsearchableCount(unnamed) == 1, "an empty name and no other words")
    }

    @Test("A tap chooses or clears a person, written at info by their place among the app's people, never who")
    func chooses() {
        let log = ComponentLog()
        let chosen = HeldValue<Set<String>>([])
        let selection = OptionSelection.multiple(chosen.binding, limit: nil)
        #expect(Self.toggle("ravi", at: 1, in: selection, log: log) == .changed)
        #expect(Self.toggle("meera", at: 2, in: selection, log: log) == .changed)
        #expect(Self.toggle("ravi", at: 1, in: selection, log: log) == .changed)
        #expect(chosen.value == ["meera"])
        #expect(log.written == [
            Written(.info, "toggled index=1 isOn=true"),
            Written(.info, "toggled index=2 isOn=true"),
            Written(.info, "toggled index=1 isOn=false")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == PeoplePickerEvents.category })
        #expect(!log.written.contains { $0.message.contains("ravi") || $0.message.contains("Ravi") })
    }

    @Test("Someone who can't be chosen says why in the app's words, and takes no tap until chosen")
    func unavailable() {
        let log = ComponentLog()
        let chosen = HeldValue<Set<String>>([])
        #expect(Self.toggle("dev", at: 3, in: .multiple(chosen.binding, limit: nil), log: log) == .unchanged)
        #expect(chosen.value.isEmpty)
        #expect(log.written.isEmpty)
        #expect(Self.people[3].disabledReason == Text(verbatim: "Already in the group"))
        #expect(!Self.people[3].isEnabled)
        #expect(Self.people[0].disabledReason == nil)
    }

    @Test("Past the limit a tap is refused: written at warning, and announced in the kit's words")
    func limit() {
        let log = ComponentLog()
        let chosen = HeldValue<Set<String>>(["asha"])
        let selection = OptionSelection.multiple(chosen.binding, limit: 1)
        let outcome = Self.toggle("ravi", at: 1, in: selection, log: log)
        #expect(outcome == .refused(limit: 1))
        #expect(chosen.value == ["asha"])
        #expect(log.written == [Written(.warning, "limitReached limit=1")])
        let heard = HeardAnnouncements()
        outcome.announce(in: Self.locale, through: Announcer { heard.announce($0) })
        #expect(heard.words == ["You can choose up to 1"])
    }

    @Test("The chosen show above the search in the app's order, and removing one clears them, written at info")
    func strip() {
        let log = ComponentLog()
        let chosen = HeldValue<Set<String>>(["meera", "asha"])
        let selection = OptionSelection.multiple(chosen.binding, limit: nil)
        let strip = PeoplePickerLook.chosen(Self.people, in: selection)
        #expect(strip.map(\.option.id) == ["asha", "meera"])
        #expect(strip.map(\.index) == [0, 2])
        let events = PeoplePickerEvents(log: log.log)
        PeoplePickerLook.remove("meera", at: 2, selection: selection, people: Self.people, events: events)
        #expect(chosen.value == ["asha"])
        #expect(log.written == [Written(.info, "removed index=2")])
    }

    @Test("VoiceOver reads a container named by the title, each person as one button, and each chosen as Remove, name")
    func words() throws {
        let chosen = HeldValue<Set<String>>(["asha"])
        let container = SearchableChoiceListLook.accessibility(
            title: Text(verbatim: "Forward to"),
            selection: .multiple(chosen.binding, limit: nil)
        )
        #expect(container.element == .container)
        #expect(AccessibilityWords(container).label == "Forward to")
        let remove = PeoplePickerLook.removeButton(name: "Asha Rao") {}
        #expect(AccessibilityWords(remove.accessibility).label == "Remove Asha Rao")
        let picker = PeoplePicker(Text(verbatim: "Forward to"), people: Self.people, selection: chosen.binding)
            .frame(width: 360, height: 560)
        let applied = AppliedAccessibilityReading.values(in: picker)
        #expect(applied.contains(container))
        #expect(applied.contains(ChoiceRowLook.accessibility(isSelected: true, index: 0, isTakingTaps: true)))
        #expect(applied.contains(ChoiceRowLook.accessibility(isSelected: false, index: 1, isTakingTaps: true)))
        #expect(applied.contains(ChoiceRowLook.accessibility(isSelected: false, index: 3, isTakingTaps: false)))
    }

    /// With no limit nothing said how many were chosen: the "3 of 5" beside the title shows only under a limit.
    @Test("Where any number may be chosen, VoiceOver hears how many are as the list's value; a limit's count says it")
    func chosenCount() {
        func value(_ selection: OptionSelection<String>) -> String? {
            let list = SearchableChoiceListLook.accessibility(title: Text(verbatim: "Forward to"), selection: selection)
            return AccessibilityWords(list).value
        }
        #expect(value(.multiple(.constant(["asha", "ravi", "meera"]), limit: nil)) == "3 chosen")
        #expect(value(.multiple(.constant(["asha"]), limit: nil)) == "1 chosen")
        #expect(value(.multiple(.constant([]), limit: nil)) == nil, "no one chosen")
        #expect(value(.multiple(.constant(["asha", "ravi"]), limit: 5)) == nil, "2 of 5 beside the title says it")
        #expect(value(.single(.constant("asha"))) == nil, "the one chosen is heard as selected in its row")
        let chosen = HeldValue<Set<String>>(["asha", "meera"])
        let picker = PeoplePicker(Text(verbatim: "Forward to"), people: Self.people, selection: chosen.binding)
            .frame(width: 360, height: 560)
        let applied = AppliedAccessibilityReading.values(in: picker)
        #expect(applied.contains { $0.element == .container && AccessibilityWords($0).value == "2 chosen" })
    }

    @Test("It writes how many people it shows as it appears, how many are chosen as that changes, and nothing found")
    func logs() {
        let log = ComponentLog()
        func picker(_ chosen: Set<String>) -> some View {
            PeoplePicker(
                title: Text(verbatim: "Forward to"),
                people: Self.people,
                selection: .constant(chosen),
                limit: nil,
                query: "zz"
            )
            .frame(width: 360, height: 560)
            .log(log.log)
        }
        let stage = Stage(picker(["asha"]))
        stage.show(picker(["asha", "ravi"]))
        let own = log.sink.entries.filter { $0.category == PeoplePickerEvents.category }.map { Written($0) }
        #expect(own == [
            Written(.notice, "shown count=4"),
            Written(.debug, "nothingFound"),
            Written(.debug, "chosenCount count=2")
        ])
        #expect(log.written.allSatisfy { Written.hasEntryShape($0.message) })
        #expect(!log.written.contains { $0.message.contains("zz") || $0.message.contains("asha") })
    }

    @Test(
        "The title starts at the leading edge, and a person's words after their mark and face, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let probe = [Person(id: "probe", name: "Probe", detail: ComponentDirection.probe(ComponentDirection.blue))]
        let picker = PeoplePicker(
            ComponentDirection.probe(ComponentDirection.red),
            people: probe,
            selection: .constant(["probe"])
        )
        .frame(width: 320, height: 320)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: picker,
            family: family,
            direction: direction
        )
    }

    @Test(
        "Its title and a person's words in each script show whole, wrapping at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let one = [Person(id: "one", name: sample.name)]
        // As tall as a sheet on a phone; under the largest text, as tall as all it scrolls, so it all shows, however
        // narrow: there a person's words wrap a few letters a line beside their face and mark.
        let height: CGFloat? = textSize.isAccessibilitySize ? nil : 560
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            PeoplePicker(title, people: one, selection: .constant(["one"]))
                .frame(height: height)
        }
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { detail in
            PeoplePicker(
                Text(verbatim: "Forward to"),
                people: [Person(id: "one", name: sample.name, detail: detail)],
                selection: .constant([])
            )
            .frame(height: height)
        }
    }

    @Test("Each form takes its title as a key, a resource, a string or a Text")
    func titleForms() {
        let chosen = Binding.constant(Set<String>())
        let pickers = [
            AnyView(PeoplePicker(LocalizedStringResource("Forward to", bundle: #bundle), people: Self.people,
                                 selection: chosen)),
            AnyView(PeoplePicker(String("Forward to"), people: Self.people, selection: chosen, limit: 2))
        ]
        for picker in pickers {
            let applied = AppliedAccessibilityReading.values(in: picker.frame(width: 360, height: 560))
            #expect(applied.contains { $0.element == .container && AccessibilityWords($0).label == "Forward to" })
        }
    }

    @Test("Its spacing and each row's padding come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = PeoplePickerMetrics(PeoplePickerTokens(), in: theme)
        #expect(standard.spacing == theme.spacing.small)
        #expect(standard.padding == theme.spacing.medium)
        let custom = PeoplePickerMetrics(PeoplePickerTokens(spacing: 4, padding: 10), in: theme)
        #expect(custom.spacing == TokenSafety.length((4 * theme.density.scale).rounded()))
        #expect(custom.padding == TokenSafety.length((10 * theme.density.scale).rounded()))
    }
}
