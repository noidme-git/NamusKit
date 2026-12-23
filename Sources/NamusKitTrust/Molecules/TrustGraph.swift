import NamusKitCore

/// Who knows whom, as an app's contacts or follows tell it: each person, with the people they know.
///
/// It gives how many steps one person is from another, which a source tells as ``TrustSignals/distance``, and how many
/// contacts two people share, its ``TrustSignals/sharedContacts``. Knowing goes one way, as a contact or a follow
/// does: a person who knows someone is a step from them, and not the other way round unless that person knows them
/// too. Pure value code: it doesn't log.
public struct TrustGraph: Sendable, Hashable {
    /// The people each person knows.
    private let edges: [PersonID: Set<PersonID>]

    /// Creates a graph from the people each person knows.
    ///
    /// - Parameter edges: Each person, with the people they know.
    public init(edges: [PersonID: Set<PersonID>]) {
        self.edges = edges
    }

    /// The fewest steps from `start` to `end` through the people each knows, at most `maximum` of them: 0 from a
    /// person to themself, 1 to someone they know.
    ///
    /// The search goes out a step at a time and stops at `maximum`, so its work is bounded by the people within
    /// that many steps, however large the graph.
    ///
    /// - Parameters:
    ///   - start: The person to count from, such as the one using the app.
    ///   - end: The person to count to.
    ///   - maximum: The most steps to look: 2 by default, for contacts and their contacts.
    /// - Returns: The fewest steps, or nil when `end` is further than `maximum`, can't be reached, or `maximum` is
    ///   negative.
    public func distance(from start: PersonID, to end: PersonID, maximum: Int = 2) -> Int? {
        guard maximum >= 0 else { return nil }
        guard start != end else { return 0 }
        var seen: Set<PersonID> = [start]
        var reached: Set<PersonID> = [start]
        for step in stride(from: 1, through: maximum, by: 1) {
            var next: Set<PersonID> = []
            for person in reached {
                for known in edges[person, default: []] where seen.insert(known).inserted {
                    if known == end { return step }
                    next.insert(known)
                }
            }
            guard next.isEmpty == false else { return nil }
            reached = next
        }
        return nil
    }

    /// How many people both `first` and `second` know, other than the two of them.
    public func sharedNeighbors(of first: PersonID, and second: PersonID) -> Int {
        edges[first, default: []]
            .intersection(edges[second, default: []])
            .subtracting([first, second])
            .count
    }
}
