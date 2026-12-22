import Foundation
import NamusKitIdentity

/// What a group's records add up to: the roster, and which records are in effect.
///
/// Records apply one by one in the history's order, each checked against the roster before it. A record that breaks the
/// rules is skipped, so every device that holds the same records reaches the same roster.
///
/// Records made at the same time can conflict, and one author can claim an earlier date than they made a record on.
/// So taking someone out also cancels their records that the removal didn't follow and that didn't follow the removal:
/// those made at the same time as it, whatever date they claim. A removed member can't undo their removal, or act
/// after it, by dating a record back. A demotion cancels its target's concurrent records that take an admin, and a
/// leave the leaver's own concurrent records. A leave itself is never cancelled: it harms nobody, and someone who
/// signed one stays out even when the record that would have cancelled it is cancelled in turn. When a cancelled
/// record had already applied, the fold starts again without it; a cancelled record stays cancelled.
struct Fold: Sendable {
    /// Who's in the group after every record in effect.
    let roster: Roster
    /// The records in effect, in the history's order.
    let applied: [RecordID]
    /// The records in effect.
    let appliedIDs: Set<RecordID>
    /// The rotations in effect, by record.
    let rotations: [RecordID: Rotation]
    /// For each identity no longer a member, the record in effect that took them out: their latest removal, or
    /// their leave.
    let departures: [Fingerprint: RecordID]
    /// Whether a record in effect is of a kind this version doesn't know and marks as changing who holds the group's
    /// key: then this version mustn't seal or rotate the key, since its members may not be the group's.
    let requiresNewerVersion: Bool

    /// Applies `records`, a part of `history` in its order that holds every record's parents, such as all of it.
    init(_ records: [Record], in history: History) {
        var search = CancellationSearch(records: records, history: history)
        while true {
            if let fold = Self.pass(over: records, in: history, search: &search) {
                self = fold
                return
            }
        }
    }

    /// Creates a fold from what a pass found.
    private init(
        roster: Roster,
        applied: [RecordID],
        rotations: [RecordID: Rotation],
        departures: [Fingerprint: RecordID],
        requiresNewerVersion: Bool
    ) {
        self.roster = roster
        self.applied = applied
        appliedIDs = Set(applied)
        self.rotations = rotations
        self.departures = departures
        self.requiresNewerVersion = requiresNewerVersion
    }

    /// Applies `records` once, skipping those cancelled so far; nil when a record cancelled one that had already
    /// applied, so the fold must start again.
    private static func pass(over records: [Record], in history: History, search: inout CancellationSearch) -> Fold? {
        var roster = Roster()
        var applied: [RecordID] = []
        var appliedIDs = Set<RecordID>()
        var rotations: [RecordID: Rotation] = [:]
        var departures: [Fingerprint: RecordID] = [:]
        var requiresNewerVersion = false
        for (position, record) in records.enumerated() where !search.cancelled.contains(record.id) {
            guard isValid(record, in: roster, history: history) else { continue }
            let cancelled = search.cancel(recordsConcurrentWith: record)
            if cancelled.contains(where: appliedIDs.contains) {
                return nil
            }
            roster.apply(record, at: position)
            applied.append(record.id)
            appliedIDs.insert(record.id)
            switch record.body {
            case .rotateKey(let epoch, _):
                rotations[record.id] = Rotation(
                    id: record.id,
                    epoch: epoch,
                    position: position,
                    milliseconds: record.milliseconds
                )
            case .remove(let target):
                departures[target] = record.id
            case .leave:
                departures[record.author] = record.id
            case .add(let identity, _):
                departures[identity.fingerprint] = nil
            case .unknown(let kind) where Record.Body.isCritical(kind: kind):
                requiresNewerVersion = true
            case .create, .promote, .demote, .rename, .unknown:
                break
            }
        }
        return Fold(
            roster: roster,
            applied: applied,
            rotations: rotations,
            departures: departures,
            requiresNewerVersion: requiresNewerVersion
        )
    }

    /// Applies every record of `history`.
    init(_ history: History) {
        self.init(history.orderedRecords, in: history)
    }

    /// Whether `record` follows the rules at its place: its author may make it, a rotation's epoch is the one its place
    /// in the graph gives, and a creation is the group's own.
    private static func isValid(_ record: Record, in roster: Roster, history: History) -> Bool {
        guard (try? roster.check(record.body, by: record.author)) != nil else { return false }
        switch record.body {
        case .rotateKey(let epoch, _):
            return epoch == history.rotationDepths[record.id]
        case .create:
            return record.id == RecordID(history.groupID)
        default:
            return true
        }
    }
}

/// Finds the records a removal, demotion or leave cancels, and remembers every record cancelled so far.
private struct CancellationSearch {
    /// The records being folded, by author.
    private let recordsByAuthor: [Fingerprint: [Record]]
    /// The history they belong to.
    private let history: History
    /// The records each cancelling record follows and that follow it, worked out once.
    private var relatives: [RecordID: (ancestors: Set<RecordID>, descendants: Set<RecordID>)] = [:]
    /// The records cancelled so far.
    private(set) var cancelled = Set<RecordID>()

    init(records: [Record], history: History) {
        recordsByAuthor = Dictionary(grouping: records, by: \.author)
        self.history = history
    }

    /// Cancels the records `record` cancels, if it takes someone out or takes their admin role: their records, of
    /// the kinds it cancels, that it didn't follow and that didn't follow it. Leaves are never cancelled.
    ///
    /// - Returns: The records it newly cancelled.
    mutating func cancel(recordsConcurrentWith record: Record) -> [RecordID] {
        guard let removal = record.strongRemoval else { return [] }
        let related = relatives[record.id] ?? (history.ancestors(of: record.id), history.descendants(of: record.id))
        relatives[record.id] = related
        let concurrent = (recordsByAuthor[removal.target] ?? [])
            .filter { candidate in
                candidate.id != record.id
                    && !cancelled.contains(candidate.id)
                    && candidate.body != .leave
                    && (!removal.adminRecordsOnly || candidate.body.requiresAdmin)
                    && !related.ancestors.contains(candidate.id)
                    && !related.descendants.contains(candidate.id)
            }
            .map(\.id)
        cancelled.formUnion(concurrent)
        return concurrent
    }
}
