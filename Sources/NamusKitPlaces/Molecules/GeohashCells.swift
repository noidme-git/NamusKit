extension Geohash {
    /// The cells `coordinate` is in at each of `lengths`, shortest first and each length once: the tags a post
    /// carries so that a reader who asks for cells of any of those lengths finds it, since relays match a tag's value
    /// exactly. Lengths no geohash has, below 1 or above ``maximumLength``, are left out.
    ///
    /// ```swift
    /// let tags = Geohash.cells(containing: locality, lengths: 3...5)   // "tdr", "tdr1", "tdr1w"
    /// ```
    ///
    /// - Parameters:
    ///   - coordinate: The point, such as the middle of the place a post is about, never a person's own fix.
    ///   - lengths: The lengths a reader may ask for.
    public static func cells(containing coordinate: Coordinate, lengths: some Sequence<Int>) -> [Geohash] {
        Set(lengths).filter { (1...maximumLength).contains($0) }.sorted().map { Geohash(coordinate, length: $0) }
    }

    /// Every cell of `length` that comes within `region`'s radius of its centre: the centre's first, then the others
    /// ring by ring outwards; nil when there would be more than `limit`, or when no geohash has the length.
    ///
    /// A search asks for listings tagged with any of them, and then keeps those within the radius. A longer length
    /// reads less beyond the circle, in more cells: take the longest that a relay's limit on a filter's values allows,
    /// trying shorter ones while this gives nil.
    ///
    /// ```swift
    /// let cells = (3...6).reversed().lazy.compactMap { Geohash.cells(covering: area, length: $0, limit: 49) }.first
    /// ```
    ///
    /// - Parameters:
    ///   - region: The area: a centre and a radius.
    ///   - length: The cells' length, from 1 to ``maximumLength``.
    ///   - limit: The most cells to give.
    public static func cells(covering region: Region, length: Int, limit: Int) -> [Geohash]? {
        guard (1...maximumLength).contains(length), limit > 0 else { return nil }
        let found = cells(within: region, length: length, upTo: limit == .max ? limit : limit + 1)
        return found.count > limit ? nil : found
    }
}
