/// One section of a contact list: the people under one initial, or everyone in a list that isn't grouped.
///
/// ```swift
/// List {
///     ForEach(list.sections) { section in
///         Section(section.title) {
///             ForEach(section.people) { person in ListRow(person.name) }
///         }
///         .sectionIndexLabel(section.title)
///     }
/// }
/// ```
public struct ContactSection: Sendable, Hashable, Identifiable {
    /// The section's title: an initial, such as "A", "#" for names that don't start with a letter, or empty in a
    /// list that isn't grouped. Unique in a list, so it's the section's ``id`` too.
    public var title: String
    /// The people in the section, in the list's order.
    public var people: [PersonSummary]

    /// The section's identifier: its ``title``.
    public var id: String {
        title
    }

    /// Creates a section.
    ///
    /// - Parameters:
    ///   - title: The section's title, unique in its list.
    ///   - people: The people in it, in order.
    public init(title: String, people: [PersonSummary]) {
        self.title = title
        self.people = people
    }
}
