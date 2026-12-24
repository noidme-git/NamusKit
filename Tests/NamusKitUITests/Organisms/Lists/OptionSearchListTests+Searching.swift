import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// How a long list stays quick to search: it builds only the rows on screen, folds its options' words once, and says
/// where an option can't be found; and the forms its title takes.
extension OptionSearchListTests {
    @Test("However long the list, it builds only the rows on screen")
    func buildsRowsOnScreen() {
        let options = (0..<1_000).map { number in
            FilterFacet.Option(id: "o\(number)", title: Text(verbatim: "Option"), searchTerms: ["Option"])
        }
        let built = BuiltRows()
        let list = SearchableChoiceList(
            title: Text(verbatim: "Long"),
            options: options,
            selection: .multiple(.constant(Set<String>()), limit: nil),
            events: OptionSearchListEvents.self,
            query: "",
            spacing: 8,
            padding: 12
        ) {
            EmptyView()
        } row: { option in
            built.row(option.id)
        }
        .frame(width: 320, height: 520)
        _ = AppliedAccessibilityReading.values(in: list)
        #expect(built.ids.contains("o0"), "the first rows show")
        #expect(built.ids.count < 100, "not all 1,000: built \(built.ids.count)")
    }

    @Test("Each option the search finds is one view, its row with the separator above it, however many it finds")
    func oneViewPerRow() throws {
        try #require(Self.shown("").count > 2, "several rows, so each but the first has a separator above it")
        for query in ["", "TAM", "zz"] {
            let rows = SearchableChoiceListLook.rows(Self.languages, query: SearchQuery(query, locale: Self.locale))
            let counted = CountedViews()
            let stack = Group(subviews: SearchableChoiceListRows(rows: rows) { row in Text(verbatim: row.option.id) }) {
                counted.count($0)
            }
            _ = AppliedAccessibilityReading.values(in: stack)
            #expect(counted.value == rows.count, "\(rows.count) found for \"\(query)\"")
        }
    }

    @Test("Options no search can find are written at warning, by how many, as it appears and as that changes")
    func unsearchable() {
        let plain = FilterFacet.Option(id: "plain", title: Text(verbatim: "Plain"))
        let bare = FilterFacet.Option(id: "bare", title: Text(verbatim: "Bare"))
        #expect(SearchableChoiceListLook.unsearchableCount(Self.languages) == 0, "the one alone shows whatever's typed")
        #expect(SearchableChoiceListLook.unsearchableCount(Self.languages + [plain, bare]) == 2)
        let blank = FilterFacet.Option(id: "blank", title: Text(verbatim: "Blank"), searchTerms: ["", " "])
        #expect(SearchableChoiceListLook.unsearchableCount([blank]) == 1, "words of only spaces find nothing")
        let log = ComponentLog()
        func list(_ options: [FilterFacet.Option]) -> some View {
            OptionSearchList(Text(verbatim: "Mother tongue"), options: options, selection: .constant(Set<String>()))
                .frame(width: 320, height: 520)
                .log(log.log)
        }
        let stage = Stage(list(Self.languages + [plain]))
        stage.show(list(Self.languages + [plain, bare]))
        stage.show(list(Self.languages))
        #expect(log.written.filter { $0.level == .warning } == [
            Written(.warning, "unsearchable count=1"),
            Written(.warning, "unsearchable count=2")
        ])
        #expect(!log.written.contains { $0.message.contains("plain") || $0.message.contains("Bare") })
    }

    @Test("A search matches each keystroke against the options' words as folded once, folding only words it lacks")
    func foldedOnce() {
        let terms = SearchableChoiceListLook.searchTerms(of: Self.languages)
        let folded = FoldedSearchTerms(terms, locale: Self.locale)
        #expect(folded.folded(["Marāthi"], at: 3, in: Self.locale) == ["marathi"])
        for (position, words) in terms.enumerated() {
            let once = folded.folded(words, at: position, in: Self.locale)
            #expect(once == words.map { TextFolding.fold($0, locale: Self.locale) })
        }
        let kept = FoldedSearchTerms(terms: [["Hindi"]], folded: [["kept"]], locale: Self.locale)
        let hindi = [FilterFacet.Option(id: "hindi", title: Text(verbatim: "Hindi"), searchTerms: ["Hindi"])]
        let typed = SearchQuery("kept", locale: Self.locale)
        #expect(SearchableChoiceListLook.rows(hindi, query: typed, folded: kept).map(\.option.id) == ["hindi"])
        #expect(SearchableChoiceListLook.rows(hindi, query: typed).isEmpty, "folding them anew finds no such word")
        #expect(kept.folded(["Tamil"], at: 0, in: Self.locale) == ["tamil"], "words changed since: folded now")
        #expect(kept.folded(["Hindi"], at: 1, in: Self.locale) == ["hindi"], "at another place: folded now")
        let turkish = Locale(identifier: "tr_TR")
        #expect(
            kept.folded(["Hindi"], at: 0, in: turkish) == [TextFolding.fold("Hindi", locale: turkish)],
            "in another language: folded in it"
        )
        for query in ["", "TAM", "हिन्", "marathi", "kon ni", "zz"] {
            let search = SearchQuery(query, locale: Self.locale)
            #expect(
                SearchableChoiceListLook.rows(Self.languages, query: search, folded: folded).map(\.option.id)
                    == Self.shown(query),
                "the kept words find what folding them anew finds"
            )
        }
    }

    @Test("Each form takes its title as a key, a resource, a string or a Text, for one option or several")
    func titleForms() {
        let resource = LocalizedStringResource("Mother tongue", bundle: #bundle)
        let word = String("Mother tongue")
        let several = Binding.constant(Set<String>())
        let one = Binding<String?>.constant(nil)
        let lists: [AnyView] = [
            AnyView(OptionSearchList(resource, options: Self.languages, selection: several)),
            AnyView(OptionSearchList(word, options: Self.languages, selection: several, limit: 2)),
            AnyView(OptionSearchList(resource, options: Self.languages, selection: one)),
            AnyView(OptionSearchList(word, options: Self.languages, selection: one))
        ]
        for list in lists {
            let applied = AppliedAccessibilityReading.values(in: list.frame(width: 320, height: 520))
            #expect(applied.contains { $0.element == .container && AccessibilityWords($0).label == "Mother tongue" })
        }
    }
}

/// The options whose rows a list built, as it built them.
@MainActor
private final class BuiltRows {
    var ids: Set<String> = []

    /// Notes that the row of the option `id` was built, and gives its words.
    func row(_ id: String) -> Text {
        ids.insert(id)
        return Text(verbatim: "Option")
    }
}

/// How many views a drawing resolved a stack's content to.
@MainActor
private final class CountedViews {
    var value: Int?

    /// Notes how many `subviews` there are, and draws none of them.
    func count(_ subviews: SubviewsCollection) -> Color {
        value = subviews.count
        return .clear
    }
}
