import Foundation
import NamusKitContacts
import NamusKitCore

/// How a contact list orders, groups and finds people, by its ``ContactListPolicy``.
struct ContactOrdering: Sendable {
    /// The title of the section for names that don't start with a letter, and for people with no name.
    static let otherSectionTitle = "#"

    /// How names compare: ignoring case, accents and width, with numbers in the order of their values.
    private static let comparison: String.CompareOptions = [
        .caseInsensitive, .diacriticInsensitive, .widthInsensitive, .numeric
    ]

    let policy: ContactListPolicy

    // MARK: Order

    /// `contacts` in the policy's order.
    func sorted(_ contacts: [Contact]) -> [Contact] {
        contacts.sorted(by: precedes)
    }

    /// Whether `lhs` comes before `rhs`: by the policy's order, then by fingerprint, so equal names keep one order.
    func precedes(_ lhs: Contact, _ rhs: Contact) -> Bool {
        switch policy.sorting {
        case .name:
            switch (Self.chosenName(of: lhs), Self.chosenName(of: rhs)) {
            case let (left?, right?):
                let order = left.compare(right, options: Self.comparison, range: nil, locale: policy.locale)
                if order != .orderedSame { return order == .orderedAscending }
            case (.some, nil):
                return true
            case (nil, .some):
                return false
            case (nil, nil):
                break
            }
        case .recentlyAdded:
            if lhs.dateAdded != rhs.dateAdded { return lhs.dateAdded > rhs.dateAdded }
        }
        return lhs.id < rhs.id
    }

    /// The name the person chose or the contact gave, whichever shows; nil for a contact known only by their
    /// fingerprint.
    static func chosenName(of contact: Contact) -> String? {
        contact.nickname ?? contact.profile.name
    }

    // MARK: Sections

    /// `people`, given in the policy's order (see ``sorted(_:)``), each with the summary their row shows, in the
    /// policy's sections. A list with nobody in it has no sections.
    func sections(of people: [(contact: Contact, person: PersonSummary)]) -> [ContactSection] {
        guard !people.isEmpty else { return [] }
        switch policy.grouping {
        case .ungrouped:
            return [ContactSection(title: "", people: people.map(\.person))]
        case .initial:
            var groups: [String: [PersonSummary]] = [:]
            for (contact, person) in people {
                groups[initial(of: Self.chosenName(of: contact)), default: []].append(person)
            }
            return groups.keys.sorted(by: titlePrecedes).map { title in
                ContactSection(title: title, people: groups[title] ?? [])
            }
        }
    }

    /// The section a name goes under: its first letter in capitals, or ``otherSectionTitle`` for a name that doesn't
    /// start with a letter, and for none.
    ///
    /// A letter loses its accent only where the policy's locale counts the two as one letter: "Émile" goes under "E"
    /// in English, but "Åsa" under "Å" in Swedish and "Ñuño" under "Ñ" in Spanish, which their alphabets order as
    /// letters of their own. Only the letter's first scalar counts, so a letter with a vowel sign, as in Indic scripts,
    /// goes under its consonant.
    func initial(of name: String?) -> String {
        guard let first = name?.first, first.isLetter else { return Self.otherSectionTitle }
        let letter = String(first).precomposedStringWithCanonicalMapping
        let folded = letter.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: policy.locale)
        let base = folded == letter || isForm(letter, of: folded) ? folded : letter
        let shown = base.uppercased(with: policy.locale)
        guard let scalar = shown.unicodeScalars.first, scalar.properties.isAlphabetic else {
            return Self.otherSectionTitle
        }
        return String(scalar)
    }

    /// Whether the policy's alphabet counts `letter` as a form of `base`, such as "É" of "E" in English, rather than a
    /// letter of its own, such as "Å" in Swedish.
    ///
    /// Compared alone with accents set aside, the two always compare the same, even where the alphabet orders them
    /// apart. Each followed by letters that differ, they let those letters decide only when the alphabet has them as
    /// one: "Åa" comes before "Ab" in English, after it in Swedish.
    private func isForm(_ letter: String, of base: String) -> Bool {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        let lower = (letter + "a").compare(base + "b", options: options, range: nil, locale: policy.locale)
        let higher = (letter + "b").compare(base + "a", options: options, range: nil, locale: policy.locale)
        return lower == .orderedAscending && higher == .orderedDescending
    }

    /// Whether the section titled `lhs` comes before the one titled `rhs`: in the locale's alphabet, with
    /// ``otherSectionTitle`` last.
    func titlePrecedes(_ lhs: String, _ rhs: String) -> Bool {
        if lhs == Self.otherSectionTitle || rhs == Self.otherSectionTitle {
            return rhs == Self.otherSectionTitle && lhs != rhs
        }
        let order = lhs.compare(rhs, options: Self.comparison, range: nil, locale: policy.locale)
        return order == .orderedSame ? lhs < rhs : order == .orderedAscending
    }

    // MARK: Search

    /// What a search for `text` looks for: the text folded as NamusKitCore's `TextFolding` folds text for every kit,
    /// in the policy's language, without the spaces around it; nil when there's nothing to search for.
    func query(from text: String) -> String? {
        let query = TextFolding.fold(text, locale: policy.locale).trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? nil : query
    }

    /// Whether `person` has a name holding `query`, as ``query(from:)`` gives it: the name shown, or the name they
    /// gave themselves, a contact's or a stranger's claim, each folded as the query is. So "हिंदी" finds "हिन्दी",
    /// "2024" finds "२०२४", and a name typed part-way through a joined letter, such as "हिन्" before the "द" that
    /// joins it, finds it too.
    func matches(_ person: PersonSummary, query: String) -> Bool {
        [person.name, person.profileName, person.claimedName].contains { name in
            name.map { TextFolding.finds(query, in: TextFolding.fold($0, locale: policy.locale)) } ?? false
        }
    }
}
