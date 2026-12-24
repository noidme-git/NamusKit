/// The cells an area query asks for: cells of one length that together cover a region, made so that the query reveals
/// no more than which cell, at the snapping length, it was made from.
///
/// ```swift
/// let cover = AreaCover(Region(center: here, radius: .kilometers(5)))   // about nine cells of 5
/// let channel = AreaCover(cells: [cell] + cell.neighbors)               // a cell and the eight around it
/// cover.contains(post.scope)                                            // what the relay sent, checked again
/// ```
///
/// Relays match a cell exactly, so a reader sends the cells of one length, and every post filed at that length or
/// finer (``AreaScope``) carries its own cell at that length and is found. A post filed only more coarsely, such as one
/// for a whole city, is found when the cover adds parents (``addingParents(lengths:)``).
///
/// The cells keep a fixed order, the one the centre is in first and then outwards, so equal areas give equal queries.
public struct AreaCover: Sendable, Hashable {
    /// The most cells a cover takes unless it's given a budget: few enough to fit a relay's limit on a filter's values
    /// with room for other tags. It's a choice about how much a query reads; pass a smaller budget where a relay
    /// publishes a lower limit.
    public static let defaultBudget = 40

    /// No cells at all: a query for every place, which the reader then filters by distance itself.
    public static let everywhere = AreaCover(distinct: [])

    /// The cells, the one the centre is in first, then outwards; empty for ``everywhere``.
    public let cells: [Geohash]

    /// The length of the finest cells, the one the cover was chosen at; nil for ``everywhere``.
    public var length: Int? {
        cells.map(\.length).max()
    }

    /// Whether the cover is ``everywhere``: no cells, so a query reads every place.
    public var isEverywhere: Bool {
        cells.isEmpty
    }

    /// The cover of `region`, made from the cell its centre is in at `snappingLength` rather than from the centre
    /// itself.
    ///
    /// It moves the centre to that cell's centre and widens the radius by the cell's half-diagonal
    /// (``Geohash/halfDiagonal``), so the cells depend only on that cell and the radius, and still hold every point
    /// within the radius of the true centre. Then it takes the finest length in `lengths` whose cells number at most
    /// `budget` (``Geohash/cells(covering:length:limit:)``); when even the coarsest needs more, it's ``everywhere``.
    ///
    /// The relay learns which cell at `snappingLength` the query was made around: snap to a coarser length to reveal
    /// less, at the cost of reading more.
    ///
    /// - Parameters:
    ///   - region: The area: where the reader is, or the place they search around, and how far.
    ///   - budget: The most cells the cover may take: ``defaultBudget`` by default. Below 1, it's ``everywhere``.
    ///   - lengths: The lengths to choose from: 3 to 6 by default, from about 150 km to about a kilometre.
    ///   - snappingLength: The length of the cell the centre is snapped to: 6 by default, about a kilometre.
    /// - Precondition: `snappingLength` is from 1 to ``Geohash/maximumLength``.
    public init(
        _ region: Region,
        budget: Int = defaultBudget,
        lengths: ClosedRange<Int> = 3...6,
        snappingTo snappingLength: Int = 6
    ) {
        let snapped = Geohash(region.center, length: snappingLength)
        let widened = Region(center: snapped.center, radius: region.radius + snapped.halfDiagonal)
        let found = lengths.reversed().lazy.compactMap { Geohash.cells(covering: widened, length: $0, limit: budget) }
        self.init(distinct: found.first ?? [])
    }

    /// Exactly these cells, in their order, each once: a channel's cell, or a cell and the eight around it. No cells
    /// at all is ``everywhere``.
    public init(cells: [Geohash]) {
        var seen = Set<Geohash>()
        self.init(distinct: cells.filter { seen.insert($0).inserted })
    }

    /// This cover with the cells its cells are in at `lengths` added after them, each once, so posts filed only more
    /// coarsely are found too. It may ask for more cells than the budget it was made with.
    ///
    /// - Parameter lengths: The lengths of the parents to add; lengths no coarser than a cell add nothing for it.
    public func addingParents(lengths: ClosedRange<Int>) -> AreaCover {
        var seen = Set(cells)
        var added = cells
        for cell in cells {
            added += cell.chain(lengths: lengths).filter { seen.insert($0).inserted }
        }
        return AreaCover(distinct: added)
    }

    /// Whether a post filed under `scope` is in the cover: whether one of the scope's cells is one of the cover's, as
    /// a relay matches them. ``everywhere`` holds every scope. A reader checks what a relay sends with it.
    public func contains(_ scope: AreaScope) -> Bool {
        isEverywhere || scope.cells.contains { cells.contains($0) }
    }

    /// A cover of cells already known to be distinct.
    private init(distinct cells: [Geohash]) {
        self.cells = cells
    }
}
