import Foundation
import NamusKitContacts
import NamusKitIdentity
import Testing
@testable import NamusKitContactsUI

@Suite("Ordering, grouping and searching a contact list")
struct ContactOrderingTests {
    let english = Locale(identifier: "en_US")

    func ordering(
        _ sorting: ContactListPolicy.Sorting = .name,
        _ grouping: ContactListPolicy.Grouping = .initial
    ) -> ContactOrdering {
        ContactOrdering(policy: ContactListPolicy(sorting: sorting, grouping: grouping, locale: english))
    }

    /// Contacts with these names, each with keys of their own.
    func contacts(_ names: [String?]) -> [Contact] {
        names.enumerated().map { index, name in
            makeContact(Identity(testSeed: "person-\(index)"), name: name)
        }
    }

    /// The sections of `people` by `ordering`, sorted first as the list sorts them.
    func sections(of people: [Contact], by ordering: ContactOrdering) -> [ContactSection] {
        ordering.sections(of: ordering.sorted(people).map { ($0, PersonSummary($0)) })
    }

    // MARK: Order

    @Test("By name: the alphabet, ignoring case and accents, numbers by value, and the nameless last")
    func byName() {
        let people = contacts(["bob", nil, "Ada 10", "zoë", "Émile", "Ada", "Ada 2"])
        let names = ordering().sorted(people).map { ContactOrdering.chosenName(of: $0) }
        #expect(names == ["Ada", "Ada 2", "Ada 10", "bob", "Émile", "zoë", nil])
    }

    @Test("A nickname orders a contact, not the name they gave")
    func nicknameOrders() {
        let zed = makeContact(Cast.ada, name: "Zed", nickname: "Aaron")
        let bea = makeContact(Cast.bob, name: "Bea")
        #expect(ordering().sorted([bea, zed]) == [zed, bea])
    }

    @Test("Equal names keep one order, by fingerprint, whatever order they came in")
    func equalNames() {
        let first = makeContact(Cast.ada, name: "Sam")
        let second = makeContact(Cast.bob, name: "sam")
        let expected = first.id < second.id ? [first, second] : [second, first]
        #expect(ordering().sorted([first, second]) == expected)
        #expect(ordering().sorted([second, first]) == expected)
    }

    @Test("Newest first: by the date added, then by fingerprint")
    func recentlyAdded() {
        let old = makeContact(Cast.ada, name: "Ada", dateAdded: testStartDate)
        let new = makeContact(Cast.bob, name: "Bob", dateAdded: testStartDate + 60)
        let alsoNew = makeContact(Cast.cleo, name: "Cleo", dateAdded: testStartDate + 60)
        let sorted = ordering(.recentlyAdded).sorted([old, new, alsoNew])
        #expect(sorted.last == old)
        #expect(Set(sorted.prefix(2)) == [new, alsoNew])
        #expect(sorted[0].id < sorted[1].id)
    }

    // MARK: Initials

    @Test("A name goes under its first letter, without its accent, in capitals", arguments: [
        ("Ada", "A"),
        ("ada", "A"),
        ("Émile", "E"),
        ("zoë", "Z"),
        ("Ａda", "A"),
        ("Ωmega", "Ω"),
        ("राम", "र"),
        ("ślub", "S")
    ])
    func initials(_ name: String, _ initial: String) {
        #expect(ordering().initial(of: name) == initial)
    }

    @Test("A letter keeps its accent where the locale's alphabet has it as a letter of its own", arguments: [
        ("sv_SE", "Åsa", "Å"),
        ("sv_SE", "örjan", "Ö"),
        ("es_ES", "Ñuño", "Ñ"),
        ("en_US", "Émile", "E"),
        ("en_US", "Åsa", "A")
    ])
    func localeInitials(_ locale: String, _ name: String, _ initial: String) {
        let ordering = ContactOrdering(policy: ContactListPolicy(locale: Locale(identifier: locale)))
        #expect(ordering.initial(of: name) == initial)
    }

    @Test("In Swedish, Å is a letter after Z: its people sort after Z's, and its section comes after Z")
    func swedishAlphabet() {
        let swedish = ContactOrdering(policy: ContactListPolicy(locale: Locale(identifier: "sv_SE")))
        let people = contacts(["Åsa", "Zlatan", "Anna"])
        #expect(swedish.sorted(people).compactMap(ContactOrdering.chosenName(of:)) == ["Anna", "Zlatan", "Åsa"])
        #expect(sections(of: people, by: swedish).map(\.title) == ["A", "Z", "Å"])
    }

    @Test("A name that doesn't start with a letter, and no name, go under #", arguments: [
        "123", "😀 Ada", "#hash", "-dash", "", nil
    ] as [String?])
    func otherInitials(_ name: String?) {
        #expect(ordering().initial(of: name) == ContactOrdering.otherSectionTitle)
    }

    @Test("Section titles follow the alphabet, with # last")
    func titleOrder() {
        let titles = ["#", "Z", "B", "A", "E"].sorted(by: ordering().titlePrecedes)
        #expect(titles == ["A", "B", "E", "Z", "#"])
        #expect(ordering().titlePrecedes("#", "#") == false)
    }

    // MARK: Sections

    @Test("Grouped by initial: one section a letter, in order, the people in order within each")
    func groupedSections() {
        let people = contacts(["bob", "Ada", "Émile", "Anna", "123", nil, "Eve"])
        let grouped = sections(of: people, by: ordering())
        #expect(grouped.map(\.title) == ["A", "B", "E", "#"])
        #expect(grouped[0].people.map(\.name) == ["Ada", "Anna"])
        #expect(grouped[2].people.map(\.name) == ["Émile", "Eve"])
        #expect(grouped[3].people.first?.name == "123")
        #expect(grouped[3].people.count == 2)
    }

    @Test("Ungrouped: one section with an empty title")
    func ungrouped() {
        let people = contacts(["bob", "Ada"])
        let grouped = sections(of: people, by: ordering(.name, .ungrouped))
        #expect(grouped.map(\.title) == [""])
        #expect(grouped[0].people.map(\.name) == ["Ada", "bob"])
    }

    @Test("Nobody, no sections", arguments: ContactListPolicy.Grouping.allCases)
    func empty(_ grouping: ContactListPolicy.Grouping) {
        #expect(ordering(.name, grouping).sections(of: []).isEmpty)
    }

    // MARK: Search

    @Test("A search is the text folded, without the spaces around it, or nothing")
    func query() {
        let list = ordering()
        #expect(list.query(from: "  Ada \n") == "ada")
        #expect(list.query(from: " \t\n ") == nil)
        #expect(list.query(from: "") == nil)
        #expect(list.query(from: " \u{200D} ") == nil, "Invisible formatting alone is nothing to search for")
    }

    /// Whether a search of an English list for `text` finds `person`, as the list searches.
    func finds(_ person: PersonSummary, _ text: String) -> Bool {
        let list = ordering()
        return list.query(from: text).map { list.matches(person, query: $0) } ?? true
    }

    @Test("A search matches the name shown or the name they gave, ignoring case, accents and width")
    func matching() {
        let emile = PersonSummary(makeContact(Cast.ada, name: "Émile Zola", nickname: "Uncle"))
        #expect(finds(emile, "uncle"))
        #expect(finds(emile, "emile"))
        #expect(finds(emile, "ZOLA"))
        #expect(finds(emile, "ｚｏｌａ"))
        #expect(finds(emile, "Ada") == false)
    }

    @Test("A search folds as every kit's does: a nasal either way, digits in any script, no invisible marks")
    func matchingAsEveryKitFolds() {
        let joined = PersonSummary(makeContact(Cast.ada, name: "सुरेन्द्र", nickname: "Batch २०२४"))
        #expect(finds(joined, "सुरेंद्र"))
        #expect(finds(joined, "सुरेन"), "Typed part-way, before the letter the nasal joins")
        #expect(finds(joined, "सुरेन्"), "Typed part-way, with the virama")
        #expect(finds(joined, "2024"))
        let plain = PersonSummary(makeContact(Cast.ada, name: "सुरेंद्र", nickname: "Batch 2024"))
        #expect(finds(plain, "सुरेन्द्र"))
        #expect(finds(plain, "२०२४"))
        #expect(finds(plain, "सुरेश") == false)
        let pasted = PersonSummary(makeContact(Cast.ada, name: "Ana\u{200D}bel"))
        #expect(finds(pasted, "anabel"), "An invisible joiner pasted inside a name")
    }
}
