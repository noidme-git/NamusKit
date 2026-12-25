import Foundation
import NamusKitCore

/// How each relay is doing: which rest after failing, which have their writes paused after refusing them, and which
/// to try first.
///
/// A ``RelayPool`` keeps its relays' health as it goes, on its own clock, as its ``RelayHealthPolicy`` says: every
/// relay's answer to a write, and every attempt to open its connection. A relay that fails rests, and one that refuses
/// writes has them paused; a success ends its rest and starts its ladder over. While a relay rests, the writes that
/// don't need it leave it out, and reads don't wait for its stored events, as long as another relay can take them,
/// except a subscription with no time limit; while its writes are paused, no write goes to it, and reads go on.
///
/// Exempt relays, such as an app's own and those a person added by hand, never rest and never have their writes
/// paused: only their write budget slows them.
///
/// ```swift
/// let pool = RelayPool(relays: relays, health: RelayHealthPolicy(exempt: [ownRelay]), log: log)
///
/// let best = await pool.health?.ranked(pool.relays.map(\.url))
/// await pool.health?.setExempt([ownRelay, addedByHand])
/// ```
///
/// It keeps what it learns in memory only, so a relaunch starts every relay healthy. It writes under the category
/// "nostr.health", where the pool logs, only each rest and pause with its length, each relay that answers again after
/// resting, and how many relays are exempt, with URLs redacted.
public actor RelayHealth {
    /// A relay's health now.
    public struct State: Sendable, Equatable {
        /// When the relay's rest ends, while it rests: writes that don't need it leave it out, and reads with a time
        /// limit don't wait for its stored events, until then.
        public let restingUntil: Date?

        /// When the pause on writes to the relay ends, while one is on: no write goes to it until then.
        public let writesPausedUntil: Date?

        /// Whether the relay neither rests nor has its writes paused.
        public var isHealthy: Bool {
            restingUntil == nil && writesPausedUntil == nil
        }
    }

    /// What one relay's answer to a write says of its health.
    enum Answer: Equatable {
        /// It took the event, or held it back: it works.
        case success

        /// It answered, though not with the event taken: it's there, and nothing more is known.
        case answered

        /// It failed: no answer, a failed socket, or an `error:` answer.
        case failure

        /// It refused the event with `code`, which pauses writes when the policy gives the code a pause.
        case refusal(RelayReason.Code)
    }

    /// What came of one attempt to open a relay's connection.
    enum ConnectionResult: Equatable {
        /// The connection opened, `latency` after the attempt started.
        case opened(latency: Duration)

        /// The attempt failed.
        case failed

        /// The server answered, but not as a relay does.
        case brokenAnswer
    }

    /// What's known of one relay.
    struct Record {
        /// Failures since its last success, answer or rest.
        var failuresInARow = 0
        /// Rests since its last success.
        var rests = 0
        /// When its rest ends, on the stopwatch, while it rests.
        var restEnds: Duration?
        /// Write pauses since a write was last accepted outside one.
        var writePauses = 0
        /// When its write pause ends, on the stopwatch, while one is on.
        var pauseEnds: Duration?
        /// Whether the last write or connection that counted succeeded.
        var succeededLast = false
        /// How long its last connection took to open.
        var connectTime: Duration?

        /// Whether it rests at `reading`.
        func isResting(at reading: Duration) -> Bool {
            restEnds.map { $0 > reading } ?? false
        }

        /// Whether its writes are paused at `reading`.
        func isPaused(at reading: Duration) -> Bool {
            pauseEnds.map { $0 > reading } ?? false
        }
    }

    /// Where a relay stands among others: the healthy first, then those that succeeded last, then the faster to
    /// connect, then the first given.
    private struct Rank: Comparable {
        let isHealthy: Bool
        let succeededLast: Bool
        let connectTime: Duration?
        let offset: Int
        let relay: URL

        init(_ record: Record?, at reading: Duration, offset: Int, relay: URL) {
            isHealthy = record.map { !$0.isResting(at: reading) && !$0.isPaused(at: reading) } ?? true
            succeededLast = record?.succeededLast ?? false
            connectTime = record?.connectTime
            self.offset = offset
            self.relay = relay
        }

        static func < (lhs: Rank, rhs: Rank) -> Bool {
            if lhs.isHealthy != rhs.isHealthy { return lhs.isHealthy }
            if lhs.succeededLast != rhs.succeededLast { return lhs.succeededLast }
            switch (lhs.connectTime, rhs.connectTime) {
            case let (left?, right?) where left != right: return left < right
            case (.some, nil): return true
            case (nil, .some): return false
            default: return lhs.offset < rhs.offset
            }
        }
    }

    /// When a relay rests, for how long, how long its writes pause, and which relays never rest or pause.
    private(set) var policy: RelayHealthPolicy
    /// The health's clock, started when it was made: rests and pauses end on it.
    nonisolated let stopwatch: Stopwatch
    private let now: @Sendable () -> Date
    private let log: Log
    /// What's known of each relay, by URL.
    private(set) var records: [URL: Record] = [:]

    /// Creates the health of relays all healthy until they fail, as a pool makes it.
    ///
    /// - Parameters:
    ///   - policy: When a relay rests, for how long, how long its writes pause after a refusal, and which relays
    ///     never rest or pause.
    ///   - clock: The clock rests and pauses end on: the pool's.
    ///   - now: The device's time, which the dates of ``State`` count from: the pool's.
    ///   - log: Where the health writes each rest and pause, under the category "nostr.health", with URLs redacted:
    ///     the pool's.
    init(
        policy: RelayHealthPolicy = RelayHealthPolicy(),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.policy = policy
        stopwatch = Stopwatch(clock)
        self.now = now
        var log = log
        log.category = "nostr.health"
        self.log = log
    }

    /// The health of the relay at `relay` now.
    public func state(of relay: URL) -> State {
        let reading = stopwatch.elapsed
        let date = now()
        let record = records[relay]
        func until(_ end: Duration?) -> Date? {
            guard let end, end > reading else { return nil }
            return date.addingTimeInterval((end - reading).timeInterval)
        }
        return State(restingUntil: until(record?.restEnds), writesPausedUntil: until(record?.pauseEnds))
    }

    /// `relays`, the ones to try first first: the healthy before those resting or with their writes paused, then in
    /// each, those whose last write or connection succeeded, then those whose connection opened faster, and a relay
    /// with nothing to tell it apart in the order given.
    public func ranked(_ relays: some Collection<URL>) -> [URL] {
        let reading = stopwatch.elapsed
        return relays.enumerated()
            .map { offset, relay in Rank(records[relay], at: reading, offset: offset, relay: relay) }
            .sorted()
            .map(\.relay)
    }

    /// Sets the relays that never rest and never have their writes paused, as when a person adds one by hand, and
    /// ends the rest and the pause of each.
    public func setExempt(_ relays: Set<URL>) {
        policy.exempt = relays
        for relay in relays where records[relay] != nil {
            records[relay]?.failuresInARow = 0
            records[relay]?.rests = 0
            records[relay]?.restEnds = nil
            records[relay]?.writePauses = 0
            records[relay]?.pauseEnds = nil
        }
        log.notice("\(relays.count) relay(s) are exempt")
    }

    // MARK: Recording

    /// Records what one relay's answer to a write says of it.
    func record(_ answer: Answer, from relay: URL) {
        var record = records[relay] ?? Record()
        switch answer {
        case .success:
            record.succeededLast = true
            endRest(of: &record, at: relay)
            if !record.isPaused(at: stopwatch.elapsed) {
                record.writePauses = 0
                record.pauseEnds = nil
            }
        case .answered:
            record.failuresInARow = 0
        case .failure:
            record.succeededLast = false
            countFailure(of: &record, at: relay)
        case .refusal(let code):
            record.failuresInARow = 0
            pauseWrites(of: &record, at: relay, after: code)
        }
        records[relay] = record
    }

    /// Records what came of one attempt to open a relay's connection.
    func recordConnection(_ result: ConnectionResult, at relay: URL) {
        var record = records[relay] ?? Record()
        switch result {
        case .opened(let latency):
            record.connectTime = latency
            record.succeededLast = true
            endRest(of: &record, at: relay)
        case .failed:
            record.succeededLast = false
            countFailure(of: &record, at: relay)
        case .brokenAnswer:
            record.succeededLast = false
            restAtOnce(&record, at: relay)
        }
        records[relay] = record
    }

    /// Ends the relay's rest, and starts its rests over.
    private func endRest(of record: inout Record, at relay: URL) {
        if record.rests > 0 {
            log.debug("\(redacted: relay.absoluteString) answers again: its rests start over")
        }
        record.failuresInARow = 0
        record.rests = 0
        record.restEnds = nil
    }

    /// Counts a failure, and rests the relay after enough in a row, or after one once it has rested. A failure while
    /// it rests, as of a write sent before, doesn't count.
    private func countFailure(of record: inout Record, at relay: URL) {
        let reading = stopwatch.elapsed
        guard !policy.exempt.contains(relay), !record.isResting(at: reading) else { return }
        record.failuresInARow += 1
        guard record.failuresInARow >= policy.failuresBeforeRest || record.rests > 0 else { return }
        let rest = policy.rest(after: record.rests)
        log.warning("""
            Resting \(redacted: relay.absoluteString) for \(rest) after \(record.failuresInARow) failure(s) in a row
            """)
        record.rests += 1
        record.failuresInARow = 0
        record.restEnds = reading + rest
    }

    /// Rests the relay for the policy's rest after a broken answer, unless it's exempt or rests longer already.
    private func restAtOnce(_ record: inout Record, at relay: URL) {
        guard !policy.exempt.contains(relay) else { return }
        let end = stopwatch.elapsed + policy.brokenAnswerRest
        guard record.restEnds.map({ $0 < end }) ?? true else { return }
        log.warning("""
            Resting \(redacted: relay.absoluteString) for \(policy.brokenAnswerRest): it answered, but not as a relay
            """)
        record.rests += 1
        record.failuresInARow = 0
        record.restEnds = end
    }

    /// Pauses writes to the relay after a refusal with `code`, when the policy gives the code a pause. A refusal while
    /// they're paused, as of a write sent before, doesn't stretch the pause.
    private func pauseWrites(of record: inout Record, at relay: URL, after code: RelayReason.Code) {
        let reading = stopwatch.elapsed
        guard !policy.exempt.contains(relay), !record.isPaused(at: reading),
              let pause = policy.writePause(after: code, pauses: record.writePauses) else { return }
        log.warning("Paused writes to \(redacted: relay.absoluteString) for \(pause): \(public: code.rawValue)")
        record.writePauses += 1
        record.pauseEnds = reading + pause
    }
}
