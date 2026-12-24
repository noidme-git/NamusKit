extension Array where Element: Hashable {
    /// The elements, each once, where it first comes: how a request names each of its targets.
    func uniqued() -> [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}
