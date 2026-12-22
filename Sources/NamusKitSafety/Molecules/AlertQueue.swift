import Foundation

/// The alerts on their way to each recipient, in the order they were raised, which alerts can go now, and the rules for
/// what a newer alert makes out of date.
///
/// Each recipient has a line of their own. An incident's alerts go in the order they were raised, so a recipient always
/// hears of an SOS or a missed check-in before its updates and its all-clear; alerts about different incidents don't
/// wait for each other, so one waiting to be tried again, or given up on, holds back only the alerts about its own
/// incident (``alertsToGo(for:)``). A newer alert takes out of the line what it makes out of date, unless it's being
/// sent:
///
/// - A location update takes out the older updates about its incident: only the newest place matters.
/// - An all-clear takes out the updates about its incident still waiting: the person is safe, so where they were no
///   longer matters. The incident's first alert stays and goes first, so nobody hears the all-clear of an emergency
///   they never heard of.
/// - The first alert of a new incident takes out the alerts the kit gave up on about earlier incidents, so trying again
///   doesn't send news older than it, and all that's left of an earlier incident whose own first alert was given up
///   on: its updates and its all-clear would only puzzle someone who never heard of it.
///
/// The rules apply again when an alert fails (``removeOutOfDate(for:)``), so an alert kept while it was being sent
/// doesn't go again in place of a newer one.
///
/// A value, so its owner can save it and pick up where it was.
struct AlertQueue: Sendable, Hashable, Codable {
    /// An alert waiting for one recipient.
    struct Entry: Sendable, Hashable, Codable {
        /// The alert.
        var alert: SafetyAlert
        /// How many times it didn't go.
        var failures = 0
        /// Whether the kit gave up on it, after as many failures as the retry policy allows: it holds back the
        /// alerts about its incident behind it until it's tried again.
        var isGivenUp = false
    }

    /// Each recipient's line, first to go first. A recipient with nothing waiting has no line.
    private(set) var lines: [Recipient: [Entry]] = [:]

    /// Whether nothing is waiting for anyone.
    var isEmpty: Bool {
        lines.isEmpty
    }

    /// The recipients with alerts waiting.
    var recipients: Set<Recipient> {
        Set(lines.keys)
    }

    /// The alerts that can go to `recipient` now, in the order they were raised: the first alert about each incident
    /// in their line, unless the kit gave up on it, which holds back that incident's alerts until it's tried again.
    func alertsToGo(for recipient: Recipient) -> [Entry] {
        var incidents = Set<UUID>()
        return (lines[recipient] ?? []).filter { incidents.insert($0.alert.incidentID).inserted && !$0.isGivenUp }
    }

    /// How many alerts are waiting, for every recipient together.
    var count: Int {
        lines.values.reduce(0) { $0 + $1.count }
    }

    /// Adds `alert` at the end of `recipient`'s line, and takes out what it makes out of date.
    ///
    /// - Parameters:
    ///   - alert: The new alert.
    ///   - recipient: Who it's for.
    ///   - sending: The identifier of the alert being sent to them, which stays whatever the new one makes out of
    ///     date; nil when none is.
    /// - Returns: The alerts taken out, first to last.
    @discardableResult
    mutating func add(_ alert: SafetyAlert, for recipient: Recipient, sparing sending: UUID?) -> [SafetyAlert] {
        var line = lines[recipient] ?? []
        let removed = Self.removeEntries(in: &line, madeOutOfDateBy: alert, sparing: sending)
        line.append(Entry(alert: alert))
        lines[recipient] = line
        return removed
    }

    /// Applies the rules again to `recipient`'s line, each alert in it against the ones before it, as once an alert
    /// has failed and is no longer being sent.
    ///
    /// - Returns: The alerts taken out, first to last.
    @discardableResult
    mutating func removeOutOfDate(for recipient: Recipient) -> [SafetyAlert] {
        guard let line = lines[recipient] else { return [] }
        var rebuilt: [Entry] = []
        var removed: [SafetyAlert] = []
        for entry in line {
            removed += Self.removeEntries(in: &rebuilt, madeOutOfDateBy: entry.alert, sparing: nil)
            rebuilt.append(entry)
        }
        lines[recipient] = rebuilt
        return removed
    }

    /// Takes the alert with `id` out of `recipient`'s line, once it has gone.
    @discardableResult
    mutating func remove(_ id: UUID, for recipient: Recipient) -> Entry? {
        guard var line = lines[recipient], let index = line.firstIndex(where: { $0.alert.id == id }) else { return nil }
        let entry = line.remove(at: index)
        lines[recipient] = line.isEmpty ? nil : line
        return entry
    }

    /// Counts a failure of the alert with `id` in `recipient`'s line.
    ///
    /// - Returns: How many times it has failed now; 0 when it isn't in their line.
    mutating func recordFailure(of id: UUID, for recipient: Recipient) -> Int {
        guard var line = lines[recipient], let index = line.firstIndex(where: { $0.alert.id == id }) else { return 0 }
        line[index].failures += 1
        lines[recipient] = line
        return line[index].failures
    }

    /// Gives up on the alert with `id` in `recipient`'s line.
    mutating func giveUp(_ id: UUID, for recipient: Recipient) {
        guard var line = lines[recipient], let index = line.firstIndex(where: { $0.alert.id == id }) else { return }
        line[index].isGivenUp = true
        lines[recipient] = line
    }

    /// Gives every alert the kit gave up on another go, with its failures forgotten.
    ///
    /// - Returns: The alerts given another go, for each recipient, in the order they were raised.
    mutating func revive() -> [Recipient: [SafetyAlert]] {
        var revived: [Recipient: [SafetyAlert]] = [:]
        for (recipient, line) in lines where line.contains(where: \.isGivenUp) {
            revived[recipient] = line.filter(\.isGivenUp).map(\.alert)
            lines[recipient] = line.map { entry in
                guard entry.isGivenUp else { return entry }
                return Entry(alert: entry.alert)
            }
        }
        return revived
    }

    /// Forgets every alert waiting, for everyone.
    mutating func removeAll() {
        lines = [:]
    }

    /// Takes out of `line` the entries that `alert`, newer than all of them, makes out of date, except the one with
    /// the identifier `spared`, if any.
    ///
    /// - Returns: The alerts taken out, first to last.
    private static func removeEntries(
        in line: inout [Entry],
        madeOutOfDateBy alert: SafetyAlert,
        sparing spared: UUID?
    ) -> [SafetyAlert] {
        // Earlier incidents whose first alert the kit gave up on: a new incident takes out all that's left of them.
        let abandoned: Set<UUID> = alert.kind.opensIncident
            ? Set(line.lazy.filter { entry in
                entry.isGivenUp && entry.alert.kind.opensIncident && entry.alert.incidentID != alert.incidentID
            }.map(\.alert.incidentID))
            : []
        var kept: [Entry] = []
        var removed: [SafetyAlert] = []
        for entry in line {
            let isOutOfDate = alert.makesOutOfDate(entry) || abandoned.contains(entry.alert.incidentID)
            if isOutOfDate && entry.alert.id != spared {
                removed.append(entry.alert)
            } else {
                kept.append(entry)
            }
        }
        line = kept
        return removed
    }
}

extension SafetyAlert {
    /// Whether this alert, newer than `entry`, makes it out of date on its own, as ``AlertQueue`` describes.
    func makesOutOfDate(_ entry: AlertQueue.Entry) -> Bool {
        guard entry.alert.incidentID == incidentID else {
            return kind.opensIncident && entry.isGivenUp
        }
        switch kind {
        case .locationUpdate, .allClear: return entry.alert.kind == .locationUpdate
        case .sos, .missedCheckIn: return false
        }
    }
}
