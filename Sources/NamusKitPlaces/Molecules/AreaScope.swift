/// Where a post is filed: one cell and the cells it's in, coarsest first, so that a reader who asks for cells of any of
/// their lengths finds it, since relays match a cell exactly.
///
/// ```swift
/// let place = here.coarsened(to: .neighborhood)
/// let scope = AreaScope(place.coordinate, lengths: 3...6)   // the cells of 3, 4, 5 and 6 the place is in
/// ```
///
/// A scope keeps only its cells, never the coordinate it was made from, so it says no more than its finest cell does.
/// That cell still says where a post is, to its size: coarsen a location before making a scope from it
/// (``Location/coarsened(to:)``), and for anything tied to a home, stay at length 6 or coarser, about a kilometre:
/// a cell of 7 is about 150 metres across, which comes close to placing a home.
///
/// It encodes as its cells, coarsest first, and a decoded scope is checked as ``init(cells:maximumLength:)`` checks
/// one.
public struct AreaScope: Sendable, Hashable, Codable {
    /// The cells, coarsest first, each inside the one before it.
    public let cells: [Geohash]

    /// The finest cell: the one the post is filed in.
    public var cell: Geohash {
        // A scope always holds a cell: every initialiser makes or checks one.
        cells[cells.count - 1]
    }

    /// The finest cell's centre: where the post is, to that cell's size, such as for showing how near it is.
    public var center: Coordinate {
        cell.center
    }

    /// The scope of the cell `coordinate` is in, at the longest of `lengths`: that cell's chain
    /// (``Geohash/chain(lengths:)``). Lengths below 1 or above ``Geohash/maximumLength`` are left out.
    ///
    /// - Parameters:
    ///   - coordinate: The place, already as coarse as it may be shared.
    ///   - lengths: The lengths a reader may ask with.
    /// - Precondition: `lengths` holds a length from 1 to ``Geohash/maximumLength``.
    public init(_ coordinate: Coordinate, lengths: ClosedRange<Int>) {
        precondition(
            lengths.upperBound >= 1 && lengths.lowerBound <= Geohash.maximumLength,
            "A scope needs a length from 1 to \(Geohash.maximumLength)."
        )
        self.init(Geohash(coordinate, length: min(lengths.upperBound, Geohash.maximumLength)), lengths: lengths)
    }

    /// The scope of `cell` at `lengths`: the cell's chain (``Geohash/chain(lengths:)``). A cell longer than the longest
    /// of `lengths` files the post in the cell it's in at that length, and lengths below 1 are left out.
    ///
    /// - Parameters:
    ///   - cell: The cell the post is about.
    ///   - lengths: The lengths a reader may ask with.
    /// - Precondition: `lengths` holds a length from 1 to the cell's own.
    public init(_ cell: Geohash, lengths: ClosedRange<Int>) {
        let chain = cell.chain(lengths: lengths)
        precondition(!chain.isEmpty, "A scope needs a length from 1 to its cell's own.")
        cells = chain
    }

    /// A scope from cells someone else sent, such as a post's tags, in any order; nil unless they're a chain: at
    /// least one cell, at most one of each length, each the finest or a cell it's in, and none longer than
    /// `maximumLength`. Lengths may be missing in between: a post filed at 3 and 5 is found at either.
    ///
    /// - Parameters:
    ///   - cells: The cells received.
    ///   - maximumLength: The longest cell the scope may hold, such as 6 for anything tied to a home;
    ///     ``Geohash/maximumLength`` by default.
    public init?(cells: some Sequence<Geohash>, maximumLength: Int = Geohash.maximumLength) {
        let sorted = cells.sorted { $0.length < $1.length }
        guard let finest = sorted.last, finest.length <= maximumLength,
              !zip(sorted, sorted.dropFirst()).contains(where: { $0.length == $1.length }),
              sorted.allSatisfy({ $0.contains(finest) }) else { return nil }
        self.cells = sorted
    }

    /// Decodes a scope from its cells, checking them.
    ///
    /// - Throws: `DecodingError.dataCorrupted` when the cells aren't a chain (see ``init(cells:maximumLength:)``).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let scope = AreaScope(cells: try container.decode([Geohash].self)) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "A chain of cells was expected: one of each length, each a prefix of the finest."
            )
        }
        self = scope
    }

    /// Encodes the scope as its cells, coarsest first.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(cells)
    }
}
