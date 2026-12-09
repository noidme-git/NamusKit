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
        let sections = ordering().sections(of: people) { PersonSummary($0) }
        #expect(sections.map(\.title) == ["A", "B", "E", "#"])
        #expect(sections[0].people.map(\.name) == ["Ada", "Anna"])
        #expect(sections[2].people.map(\.name) == ["Émile", "Eve"])
        #expect(sections[3].people.first?.name == "123")
        #expect(sections[3].people.count == 2)
    }

    @Test("Ungrouped: one section with an empty title")
    func ungrouped() {
        let people = contacts(["bob", "Ada"])
        let sections = ordering(.name, .ungrouped).sections(of: people) { PersonSummary($0) }
        #expect(sections.map(\.title) == [""])
        #expect(sections[0].people.map(\.name) == ["Ada", "bob"])
    }

    @Test("Nobody, no sections", arguments: ContactListPolicy.Grouping.allCases)
    func empty(_ grouping: ContactListPolicy.Grouping) {
        #expect(ordering(.name, grouping).sections(of: []) { PersonSummary($0) }.isEmpty)
    }

    // MARK: Search

    @Test("A search is the text without the spaces around it, or nothing")
    func query() {
        #expect(ContactOrdering.query(from: "  ada \n") == "ada")
        #expect(ContactOrdering.query(from: " \t\n ") == nil)
        #expect(ContactOrdering.query(from: "") == nil)
    }

    @Test("A search matches the name shown or the name they gave, ignoring case, accents and width")
    func matching() {
        let emile = PersonSummary(makeContact(Cast.ada, name: "Émile Zola", nickname: "Uncle"))
        let match = ordering()
        #expect(match.matches(emile, query: "uncle"))
        #expect(match.matches(emile, query: "emile"))
        #expect(match.matches(emile, query: "ZOLA"))
        #expect(match.matches(emile, query: "ｚｏｌａ"))
        #expect(match.matches(emile, query: "Ada") == false)
    }
}
