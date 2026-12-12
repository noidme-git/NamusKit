extension Array where Element: Hashable {
    /// The elements, each once, where it first comes: the one owner of the rule that a list an app passes to a view
    /// that tells its elements apart by their value, such as a picker's choices or a card's actions, holds none twice.
    /// SwiftUI can't tell two equal elements apart, so a repeated one would be drawn with an identity another has.
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
