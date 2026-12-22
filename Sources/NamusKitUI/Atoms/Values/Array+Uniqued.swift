extension Array where Element: Hashable {
    /// The elements, each once, where it first comes: the one owner of the rule that a list an app passes to a view
    /// that tells its elements apart by their value, such as a picker's choices or a card's actions, holds none twice.
    /// SwiftUI can't tell two equal elements apart, so a repeated one would be drawn with an identity another has.
    func uniqued() -> [Element] {
        uniqued(by: \.self)
    }
}

extension Array {
    /// The elements whose `key` no earlier element has, in their order: ``uniqued()``'s rule for a list a view tells
    /// apart by one part of each element, such as a search field's buttons by their symbols.
    func uniqued<Key: Hashable>(by key: (Element) -> Key) -> [Element] {
        var seen = Set<Key>()
        return filter { seen.insert(key($0)).inserted }
    }
}
