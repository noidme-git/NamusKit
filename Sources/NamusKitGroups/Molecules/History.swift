import Foundation
import NamusKitIdentity

/// A group's history: every signed record a store has of it, as a graph that starts at the group's creation.
///
/// A record joins the history once all its parents have and its author's signature checks out; until then it waits.
/// The history keeps the records in one order that every device computes the same way from the same records: parents
/// before their children, and records made at the same time, none having seen the other, by date, then author, then
/// identifier. Adding records never changes the order of those already there, only where the new ones go.
struct History: Sendable {
    /// The group.
    let groupID: GroupID

    /// The records that joined, by identifier.
    private(set) var records: [RecordID: Record] = [:]

    /// Records waiting for parents or for their author's identity, oldest first, within the store's waiting limit.
    private(set) var pending: [Record] = []

    /// The identities the records that joined name, by fingerprint. A fingerprint covers both keys of its identity, so
    /// one fingerprint always maps to the same identity, whichever record named it.
    private(set) var identities: [Fingerprint: PublicIdentity] = [:]

    /// The identifiers of the records that joined, in the history's order.
    private(set) var order: [RecordID] = []

    /// The children of each record that has some.
    private(set) var children: [RecordID: [RecordID]] = [:]

    /// The number of key rotations on the longest path of the graph from the creation to each record, the record
    /// included: a rotation's epoch.
    private(set) var rotationDepths: [RecordID: UInt64] = [:]

    /// Starts a history with a group's creation.
    ///
    /// - Throws: ``GroupsError/authenticationFailed`` if the record isn't a creation signed by its creator.
    init(genesis: Record) throws(GroupsError) {
        guard genesis.isCreation, let creator = genesis.embeddedAuthorIdentity, genesis.isSigned(by: creator) else {
            throw .authenticationFailed
        }
        groupID = genesis.groupID
        records[genesis.id] = genesis
        learnIdentities(in: genesis)
        reorder()
    }

    /// The record with `id`, if it joined.
    subscript(id: RecordID) -> Record? {
        records[id]
    }

    /// Whether a record with `id` joined or waits.
    func contains(_ id: RecordID) -> Bool {
        records[id] != nil || pending.contains { $0.id == id }
    }

    /// The records that joined, in the history's order.
    var orderedRecords: [Record] {
        order.compactMap { records[$0] }
    }

    /// The identity with `fingerprint`, when a record that joined names it.
    func identity(of fingerprint: Fingerprint) -> PublicIdentity? {
        identities[fingerprint]
    }

    /// The records nothing follows: the parents a new record names. When there are more than a record may name, the
    /// last ones in the history's order.
    var heads: [RecordID] {
        let heads = order.filter { children[$0] == nil }
        return Array(heads.suffix(RecordFormat.maximumParentCount))
    }

    /// The epoch a rotation with ``heads`` as its parents starts.
    var nextEpoch: UInt64 {
        (heads.compactMap { rotationDepths[$0] }.max() ?? 0) + 1
    }

    /// Every record `id` follows, directly or not, without `id` itself.
    func ancestors(of id: RecordID) -> Set<RecordID> {
        walk(from: records[id]?.parents ?? []) { records[$0]?.parents ?? [] }
    }

    /// Every record that follows `id`, directly or not, without `id` itself.
    func descendants(of id: RecordID) -> Set<RecordID> {
        walk(from: children[id] ?? []) { children[$0] ?? [] }
    }

    /// Adds `incoming` records, and every waiting record they let join.
    ///
    /// A record joins once its parents have and its author's identity is known: then its signature must check out, or
    /// it's dropped. A record whose author's identity is known already is checked on arrival, so a forged one never
    /// waits. Records of other groups, creations other than this group's, and records already here are skipped. The
    /// records that wait stay within `waitingLimit`: those that waited first stay, and new ones past it go, so a
    /// delivery never pushes out what was waiting.
    ///
    /// - Parameters:
    ///   - incoming: The records to add.
    ///   - waitingLimit: How many records, and how many bytes of them, may wait.
    ///   - isTrusted: Whether the records come from this store's own storage, where they were checked when they joined,
    ///     so their signatures aren't checked again.
    /// - Returns: The identifiers of the records that joined.
    @discardableResult
    mutating func insert(
        _ incoming: some Sequence<Record>,
        waitingLimit: WaitingLimit,
        isTrusted: Bool = false
    ) -> [RecordID] {
        let arrived = arrivals(incoming, isTrusted: isTrusted)
        var waiting = pending + arrived.records
        let joined = join(&waiting, checkedIDs: arrived.checkedIDs)
        pending = waitingLimit.prefix(of: waiting)
        if !joined.isEmpty {
            reorder()
        }
        return joined
    }

    /// The records of `incoming` that may wait to join, in order: this group's, not creations, not here or waiting
    /// already, and, when their author's identity is known, signed by them; and those whose signatures needn't be
    /// checked again, because they're trusted or were checked here.
    private func arrivals(
        _ incoming: some Sequence<Record>,
        isTrusted: Bool
    ) -> (records: [Record], checkedIDs: Set<RecordID>) {
        var seen = Set(pending.map(\.id))
        var arrivals: [Record] = []
        var checkedIDs = Set<RecordID>()
        for record in incoming where record.groupID == groupID && !record.isCreation {
            guard records[record.id] == nil, seen.insert(record.id).inserted else { continue }
            if isTrusted {
                checkedIDs.insert(record.id)
            } else if let author = identities[record.author] {
                guard record.isSigned(by: author) else { continue }
                checkedIDs.insert(record.id)
            }
            arrivals.append(record)
        }
        return (arrivals, checkedIDs)
    }

    /// Lets join every record of `waiting` whose parents have joined and whose author's signature checks out, until
    /// none is left that can, dropping those whose signature doesn't; leaves the rest in `waiting`, in order.
    ///
    /// - Returns: The identifiers of the records that joined.
    private mutating func join(_ waiting: inout [Record], checkedIDs: Set<RecordID>) -> [RecordID] {
        var joined: [RecordID] = []
        var progressed = true
        while progressed {
            progressed = false
            var stillWaiting: [Record] = []
            for record in waiting {
                guard record.parents.allSatisfy({ records[$0] != nil }), let author = identities[record.author] else {
                    stillWaiting.append(record)
                    continue
                }
                if checkedIDs.contains(record.id) || record.isSigned(by: author) {
                    records[record.id] = record
                    learnIdentities(in: record)
                    joined.append(record.id)
                    progressed = true
                }
            }
            waiting = stillWaiting
        }
        return joined
    }

    // MARK: Order

    /// Recomputes the order, the children and the rotation depths from the records.
    private mutating func reorder() {
        var children: [RecordID: [RecordID]] = [:]
        var remainingParents: [RecordID: Int] = [:]
        for record in records.values {
            remainingParents[record.id] = record.parents.count
            for parent in record.parents {
                children[parent, default: []].append(record.id)
            }
        }
        // Kahn's algorithm, taking the record that comes first among those whose parents are all placed. `available`
        // is sorted so that record is last.
        var available: [Record] = records[RecordID(groupID)].map { [$0] } ?? []
        var order: [RecordID] = []
        order.reserveCapacity(records.count)
        var depths: [RecordID: UInt64] = [:]
        while let next = available.popLast() {
            order.append(next.id)
            let parentDepth = next.parents.compactMap { depths[$0] }.max() ?? 0
            depths[next.id] = parentDepth + (next.isRotation ? 1 : 0)
            for child in children[next.id] ?? [] {
                remainingParents[child, default: 0] -= 1
                guard remainingParents[child] == 0, let record = records[child] else { continue }
                // Records that come after it stay in front of it, those that come before it behind it.
                let index = available.partitioningIndex { Self.comesBefore($0, record) }
                available.insert(record, at: index)
            }
        }
        self.order = order
        self.children = children
        rotationDepths = depths
    }

    /// Whether `lhs` comes before `rhs` among records whose parents are all placed: the earlier date, then the lower
    /// author fingerprint, then the lower identifier.
    static func comesBefore(_ lhs: Record, _ rhs: Record) -> Bool {
        if lhs.milliseconds != rhs.milliseconds {
            return lhs.milliseconds < rhs.milliseconds
        }
        if lhs.author != rhs.author {
            return lhs.author < rhs.author
        }
        return lhs.id < rhs.id
    }

    // MARK: Helpers

    /// Notes the identities `record` names.
    private mutating func learnIdentities(in record: Record) {
        switch record.body {
        case .create(_, _, let members):
            for member in members {
                identities[member.id] = member.identity
            }
        case .add(let identity, _):
            identities[identity.fingerprint] = identity
        default:
            break
        }
    }

    /// Every record reachable from `start` through `next`, `start` included.
    private func walk(from start: [RecordID], next: (RecordID) -> [RecordID]) -> Set<RecordID> {
        var reached = Set<RecordID>()
        var queue = start
        while let id = queue.popLast() {
            guard reached.insert(id).inserted else { continue }
            queue.append(contentsOf: next(id))
        }
        return reached
    }
}

private extension Array {
    /// The index of the first element of a partitioned array for which `belongsInSecondPartition` is true, found by
    /// binary search: the array must hold every element for which it's false before every one for which it's true.
    func partitioningIndex(where belongsInSecondPartition: (Element) -> Bool) -> Int {
        var low = startIndex
        var high = endIndex
        while low < high {
            let middle = low + (high - low) / 2
            if belongsInSecondPartition(self[middle]) {
                high = middle
            } else {
                low = middle + 1
            }
        }
        return low
    }
}

/// How many records, and how many bytes of them, may wait in a group's history for the records they follow.
struct WaitingLimit: Sendable, Hashable {
    /// The most records.
    let count: Int
    /// The most bytes, all records together.
    let byteCount: Int

    /// The longest start of `records` within the limit.
    func prefix(of records: [Record]) -> [Record] {
        var kept: [Record] = []
        var bytes = 0
        for record in records {
            guard kept.count < count, record.bytes.count <= byteCount - bytes else { break }
            kept.append(record)
            bytes += record.bytes.count
        }
        return kept
    }
}
