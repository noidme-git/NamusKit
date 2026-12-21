import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct OptionSearchListSectionsTests {
    typealias Written = LogCoverageTests.Written

    static let locale = Locale(identifier: "en_IN")

    /// The group of the options under `letter`, which the index shows as the letter too.
    static func letter(_ letter: String) -> FilterFacet.OptionGroup {
        FilterFacet.OptionGroup(Text(verbatim: letter), indexTitle: Text(verbatim: letter))
    }

    /// A country, found by `terms`, under its first letter.
    static func country(_ id: String, _ name: String, _ terms: [String], _ first: String) -> FilterFacet.Option {
        FilterFacet.Option(id: id, title: Text(verbatim: name), searchTerms: terms, group: letter(first))
    }

    /// Countries under their first letters, after one that stands alone, in no group.
    static let countries = [
        FilterFacet.Option(id: "any", title: Text(verbatim: "Anywhere"), isExclusive: true),
        country("bd", "Bangladesh", ["Bangladesh"], "B"),
        country("bt", "Bhutan", ["Bhutan"], "B"),
        country("in", "India", ["India", "भारत"], "I"),
        country("np", "Nepal", ["Nepal"], "N")
    ]

    /// The rows of `options` shown while `query` is typed.
    static func rows(
        _ query: String,
        _ options: [FilterFacet.Option] = countries
    ) -> [SearchableChoiceListRow<FilterFacet.Option>] {
        SearchableChoiceListLook.rows(options, query: SearchQuery(query, locale: locale))
    }

    /// The identifiers of the options in each section shown while `query` is typed.
    static func sections(_ query: String, _ options: [FilterFacet.Option] = countries) -> [[String]] {
        SearchableChoiceListLook.sections(rows(query, options)).map { $0.rows.map(\.option.id) }
    }

    static func list(selection: Binding<String?>, log: Log = .disabled) -> some View {
        OptionSearchList(Text(verbatim: "Country"), options: countries, selection: selection)
            .frame(width: 320, height: 640)
            .log(log)
    }

    @Test("Options show in their groups, in the app's order: a new group starts wherever the group changes")
    func grouping() {
        #expect(Self.sections("") == [["any"], ["bd", "bt"], ["in"], ["np"]])
        let groups = SearchableChoiceListLook.sections(Self.rows("")).map(\.group)
        #expect(groups == [nil, Self.letter("B"), Self.letter("I"), Self.letter("N")])
        let sections = SearchableChoiceListLook.sections(Self.rows(""))
        #expect(sections.map(\.id.run) == [0, 1, 3, 4], "each keyed by where its run starts among the app's options")
        #expect(sections[1].rows.map(\.index) == [1, 2], "rows keep their place among the app's options")
    }

    /// A section was keyed by its first row's option, so a search that dropped that option gave the section a new
    /// identity, and its key was an option's identifier too.
    @Test("A section keeps its key through a search that keeps any of its options, and runs apart keep apart")
    func sectionKeys() {
        let all = SearchableChoiceListLook.sections(Self.rows(""))
        let found = SearchableChoiceListLook.sections(Self.rows("bh"))
        #expect(found.map { $0.rows.map(\.option.id) } == [["any"], ["bt"]])
        #expect(found[1].id == all[1].id, "Bhutan alone keeps the B section's key")
        let apart = [Self.countries[1], Self.countries[3], Self.countries[2]]
        let keys = SearchableChoiceListLook.sections(Self.rows("", apart)).map(\.id)
        #expect(keys.map(\.run) == [0, 1, 2])
        #expect(Set(keys).count == 3, "a group that comes again is a section of its own")
    }

    /// The index stayed on the entry last jumped to, whatever a person scrolled to since.
    @Test("The index is at the group topmost on screen, or the one above it, as a person scrolls or searches")
    func indexFollowsTheList() {
        let index = SearchableChoiceListLook.index(SearchableChoiceListLook.sections(Self.rows("")))
        let key = { (run: Int) in SearchableChoiceListSectionID(run: run) }
        #expect(SearchableChoiceListLook.entry(in: index, at: nil) == 0, "before the scroll says")
        #expect(SearchableChoiceListLook.entry(in: index, at: key(0)) == 0, "above every entry: the first")
        #expect(SearchableChoiceListLook.entry(in: index, at: key(1)) == 0)
        #expect(SearchableChoiceListLook.entry(in: index, at: key(3)) == 1)
        #expect(SearchableChoiceListLook.entry(in: index, at: key(4)) == 2)
        // A search drops the I section the list was at: it's at the entry above it.
        let narrowed = index.filter { $0.id != key(3) }
        #expect(SearchableChoiceListLook.entry(in: narrowed, at: key(3)) == 0)
        // After a jump the index stays where the person jumped, until they scroll by hand.
        #expect(SearchableChoiceListLook.isPersonScrolling(.interacting))
        #expect(SearchableChoiceListLook.isPersonScrolling(.decelerating))
        #expect(!SearchableChoiceListLook.isPersonScrolling(.idle))
        #expect(!SearchableChoiceListLook.isPersonScrolling(.animating))
    }

    @Test("A search keeps the groups of the options it finds, and drops a group it finds nothing in")
    func searching() {
        #expect(Self.sections("bh") == [["any"], ["bt"]])
        #expect(Self.sections("भारत") == [["any"], ["in"]])
        #expect(Self.sections("zz") == [["any"]])
    }

    @Test("Options in no group show together, as one card with no heading, as before")
    func ungrouped() {
        let plain = Self.countries.map { option in
            var option = option
            option.group = nil
            return option
        }
        #expect(Self.sections("", plain) == [["any", "bd", "bt", "in", "np"]])
        #expect(SearchableChoiceListLook.sections(Self.rows("", plain)).map(\.group) == [nil])
        #expect(SearchableChoiceListLook.sections(Self.rows("zz", [])).isEmpty)
    }

    @Test("A group that comes again after another starts again: the app keeps a group's options together")
    func apart() {
        let options = [Self.countries[1], Self.countries[3], Self.countries[2]]
        #expect(Self.sections("", options) == [["bd"], ["in"], ["bt"]])
    }

    @Test("The index holds each group with an index title, in order, and shows only where two or more have one")
    func index() {
        let index = SearchableChoiceListLook.index(SearchableChoiceListLook.sections(Self.rows("")))
        #expect(index.map(\.id.run) == [1, 3, 4])
        #expect(index.map(\.title) == [Text(verbatim: "B"), Text(verbatim: "I"), Text(verbatim: "N")])
        #expect(SearchableChoiceListLook.index(SearchableChoiceListLook.sections(Self.rows("bh"))).isEmpty)
        let headed = Self.countries.map { option in
            var option = option
            option.group = option.group.map { FilterFacet.OptionGroup($0.title) }
            return option
        }
        #expect(
            SearchableChoiceListLook.index(SearchableChoiceListLook.sections(Self.rows("", headed))).isEmpty,
            "groups with headings alone: no index"
        )
    }

    @Test("A heading lines up with its rows' marks: their padding less the room a header keeps around its words")
    func headingInset() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(SearchableChoiceListLook.headingInset(rowPadding: 16, in: theme) == 16 - theme.spacing.xxSmall)
        #expect(SearchableChoiceListLook.headingInset(rowPadding: 0, in: theme) == 0)
    }

    @Test("A touch along the index lands on the entry under it; past either end, on the entry at that end")
    func touches() {
        #expect(SectionIndexLook.position(atY: 0, height: 300, count: 3) == 0)
        #expect(SectionIndexLook.position(atY: 150, height: 300, count: 3) == 1)
        #expect(SectionIndexLook.position(atY: 299, height: 300, count: 3) == 2)
        #expect(SectionIndexLook.position(atY: -20, height: 300, count: 3) == 0)
        #expect(SectionIndexLook.position(atY: 900, height: 300, count: 3) == 2)
        #expect(SectionIndexLook.position(atY: 10, height: 0, count: 3) == 0)
        #expect(SectionIndexLook.position(atY: .nan, height: 300, count: 3) == 0)
    }

    @Test("VoiceOver reads the index as one adjustable element, Index, with the entry it's at as its value")
    func indexWords() {
        let accessibility = SectionIndexLook.accessibility(title: Text(verbatim: "I"))
        #expect(accessibility.element == .ignoringParts)
        #expect(AccessibilityWords(accessibility).label == "Index")
        #expect(AccessibilityWords(accessibility).value == "I")
        #expect(accessibility.adjustment != nil)
    }

    @Test("Drawn, each group has its heading and the index is there; a swipe up jumps to the next entry, written")
    func drawn() throws {
        let log = ComponentLog()
        let applied = AppliedAccessibilityReading.values(in: Self.list(selection: .constant(nil), log: log.log))
        #expect(applied.filter { $0 == SectionHeaderLook.titleAccessibility }.count == 3, "B, I and N")
        #expect(applied.contains(SectionIndexLook.accessibility(title: Text(verbatim: "B"))))
        let drawn = DrawnAccessibility(Self.list(selection: .constant(nil), log: log.log))
        try drawn.adjust(.increment) { $0 == SectionIndexLook.accessibility(title: Text(verbatim: "B")) }
        drawn.redraw()
        #expect(drawn.applied.contains(SectionIndexLook.accessibility(title: Text(verbatim: "I"))))
        #expect(log.written.contains(Written(.debug, "indexJumped position=1")))
        #expect(!log.written.contains { $0.message.contains("India") || $0.message.contains("Bhutan") })
    }

    @Test("Without groups it draws no heading and no index")
    func drawnPlain() {
        let plain = OptionSearchListTests.languages
        let applied = AppliedAccessibilityReading.values(
            in: OptionSearchList(Text(verbatim: "Language"), options: plain, selection: .constant(nil))
                .frame(width: 320, height: 520)
        )
        #expect(!applied.contains(SectionHeaderLook.titleAccessibility))
        #expect(!applied.contains { $0.adjustment != nil })
    }

    @Test("A jump through the index is written at debug with its place in the index, never the group's words")
    func logs() {
        let log = ComponentLog()
        OptionSearchListEvents(log: log.log).indexJumped(position: 2)
        #expect(log.written == [Written(.debug, "indexJumped position=2")])
    }

    @Test(
        "Grouped, it draws in each direction, in every theme, the index at the trailing edge",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            Self.list(selection: .constant("in")),
            width: 320,
            height: 640,
            family: family,
            direction: direction
        )
    }

    @Test(
        "Grouped, at the largest text size it stays inside a narrow screen",
        arguments: ScriptRenderingTests.textSizes
    )
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            OptionSearchList(Text(verbatim: "Country"), options: Self.countries, selection: .constant(nil))
                .frame(height: 900),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
