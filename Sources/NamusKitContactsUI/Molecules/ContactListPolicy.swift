import Foundation

/// The choices an app makes about its contact list: the order of the people, whether they're grouped under their
/// initials for a section index, whether blocked contacts stay in the list, and the language that decides the
/// alphabet.
///
/// ```swift
/// let list = ContactListModel(
///     contacts: store,
///     blocks: blocks,
///     delivery: outbox,
///     policy: ContactListPolicy(sorting: .recentlyAdded)
/// )
/// ```
public struct ContactListPolicy: Sendable, Hashable {
    /// The order of the people in a list, and in each of its sections.
    public enum Sorting: Sendable, Hashable, CaseIterable {
        /// By the name shown, in the alphabet of the policy's locale, ignoring case, accents and width, with numbers in
        /// the order of their values: "Ada 2" before "Ada 10". People with no name come last.
        case name
        /// The most recently added first.
        case recentlyAdded
    }

    /// How a list is split into sections.
    public enum Grouping: Sendable, Hashable, CaseIterable {
        /// Under the first letter of each name, in capitals, in the alphabet of the policy's locale: without its
        /// accent where that alphabet counts it as the same letter ("Émile" under "E" in English), with it where it's a
        /// letter of its own ("Åsa" under "Å", after "Z", in Swedish). Names that don't start with a letter, and people
        /// with no name, go under "#", last.
        case initial
        /// In one section, titled with an empty string, and no section index.
        case ungrouped
    }

    /// The order of the people; ``Sorting/name`` by default.
    public var sorting: Sorting
    /// How the list is split into sections; ``Grouping/initial`` by default.
    public var grouping: Grouping
    /// Whether blocked contacts stay in the sections as well as among the blocked people; false by default, when
    /// they show only among the blocked.
    public var showsBlockedContacts: Bool
    /// The language whose alphabet orders names and initials, and whose rules match a search; the device's by
    /// default, following it when the person changes it.
    public var locale: Locale

    /// Creates a policy.
    ///
    /// - Parameters:
    ///   - sorting: The order of the people; by name by default.
    ///   - grouping: How the list is split into sections; by initial by default.
    ///   - showsBlockedContacts: Whether blocked contacts stay in the sections; false by default.
    ///   - locale: The language whose alphabet orders names; the device's by default, as it changes.
    public init(
        sorting: Sorting = .name,
        grouping: Grouping = .initial,
        showsBlockedContacts: Bool = false,
        locale: Locale = .autoupdatingCurrent
    ) {
        self.sorting = sorting
        self.grouping = grouping
        self.showsBlockedContacts = showsBlockedContacts
        self.locale = locale
    }
}
