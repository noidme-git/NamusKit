import SwiftUI

extension FilterFacet {
    /// A group of a facet's options, which a list a person searches shows together under its heading, such as the
    /// countries that start with one letter, or the communities of one region.
    ///
    /// Give the group an index title, as short as a letter, where the list is long enough to jump through: where two
    /// or more groups shown have one, the list shows them at its trailing edge, as an index that jumps to a group.
    ///
    /// ```swift
    /// let first = FilterFacet.OptionGroup(Text(verbatim: "I"), indexTitle: Text(verbatim: "I"))
    /// FilterFacet.Option(id: "IN", title: Text("India"), searchTerms: ["India", "भारत"], group: first)
    /// ```
    public struct OptionGroup: Sendable, Equatable {
        /// The heading over the group's options, such as "I" or "South India".
        public var title: Text
        /// The group's words in the list's index, such as "I"; nil, the default, where the group isn't in it.
        public var indexTitle: Text?

        /// Creates a group of options.
        ///
        /// - Parameters:
        ///   - title: The heading over the group's options.
        ///   - indexTitle: The group's words in the list's index; none by default.
        public init(_ title: Text, indexTitle: Text? = nil) {
            self.title = title
            self.indexTitle = indexTitle
        }
    }
}
