import CryptoKit
import Foundation
import NamusKitCore

/// Proof of work for an event (NIP-13): work done on an event's ID that a relay can check, to keep out events that
/// cost nothing to send.
///
/// The work is a nonce tag, `["nonce", <nonce>, <target>]`, tried with one nonce after another until the event's ID
/// begins with as many zero bits as the target. The target the tag commits is part of the ID, so nobody can claim
/// more work than they set out to do, and a lucky ID earns no more than its commitment: an event's ``credit(of:)`` is
/// the lower of its committed target and the zero bits its ID begins with.
///
/// Ask for the work an app's relays want, then mine each event before it's signed:
///
/// ```swift
/// let mined = await ProofOfWork().mine(note)   // 8 bits, in at most 2 seconds
/// let event = try mined.signed(with: key)
/// ```
public struct ProofOfWork: Sendable, Hashable {
    /// The zero bits the event's ID should begin with, from 0, which asks for no work, to 256.
    public var targetBits: Int

    /// How long mining tries for ``targetBits`` before it settles for less.
    public var timeLimit: Duration

    /// How long mining tries for each lower target, once ``timeLimit`` has run out.
    public var fallbackTimeLimit: Duration

    /// Work for `targetBits` zero bits, tried for `timeLimit`, then for `fallbackTimeLimit` at each lower target.
    ///
    /// - Parameters:
    ///   - targetBits: The zero bits to aim for: 8 by default, which takes about 256 tries.
    ///   - timeLimit: How long to try for them: 2 seconds by default.
    ///   - fallbackTimeLimit: How long to try for each lower target after that: 150 milliseconds by default.
    public init(
        targetBits: Int = 8,
        timeLimit: Duration = .seconds(2),
        fallbackTimeLimit: Duration = .milliseconds(150)
    ) {
        self.targetBits = targetBits
        self.timeLimit = timeLimit
        self.fallbackTimeLimit = fallbackTimeLimit
    }

    // MARK: Scoring

    /// The zero bits `id` begins with: its difficulty in NIP-13's terms, from 0 to 256.
    public static func leadingZeroBits(of id: Event.ID) -> Int {
        leadingZeroBits(in: id.rawRepresentation)
    }

    /// The work `event` is credited with: the target its nonce tag commits or the zero bits its ID begins with,
    /// whichever is lower, or 0 when it commits no target.
    ///
    /// Only the first nonce tag counts, and its target only when it's written in decimal digits alone, as mining
    /// writes it.
    public static func credit(of event: Event) -> Int {
        credit(id: event.id, tags: event.tags)
    }

    /// The work an event with `id` and `tags` is credited with, as ``credit(of:)`` counts it.
    static func credit(id: Event.ID, tags: [Event.Tag]) -> Int {
        guard let committed = committedTarget(in: tags) else { return 0 }
        return min(committed, leadingZeroBits(of: id))
    }

    /// The target the first nonce tag in `tags` commits, or nil when there's no nonce tag, it has no target, or the
    /// target isn't a whole number in decimal digits alone.
    static func committedTarget(in tags: [Event.Tag]) -> Int? {
        guard let tag = tags.first(where: { $0.name == tagName }), tag.values.count > 1 else { return nil }
        return DecimalDigits.decode(tag.values[1])
    }

    /// The name of the tag that holds the nonce and its target.
    static let tagName = "nonce"

    /// The zero bits `bytes` begin with, counted from the first byte's highest bit.
    static func leadingZeroBits(in bytes: some Sequence<UInt8>) -> Int {
        var bits = 0
        for byte in bytes {
            bits += byte.leadingZeroBitCount
            if byte != 0 {
                break
            }
        }
        return bits
    }

    // MARK: Mining

    /// `event` with the work done: a nonce tag, added last in place of any it had, whose target its ID meets.
    ///
    /// Mining tries one nonce after another for ``targetBits``, for up to ``timeLimit``. When time runs out it halves
    /// the target and tries again for ``fallbackTimeLimit``, and so on down to no work at all, so it always returns and
    /// sending never waits long. The nonce tag commits the target the ID met, never more. The clock is read between
    /// rounds of 1,024 tries, so each target may run a round over its time, and the event's date moves on with the
    /// time mining takes, as NIP-13 advises.
    ///
    /// Mine the event as it will be signed, by the author who signs it: its ID covers its author, kind, tags, content
    /// and date, so changing any of them, or signing it with another key, loses the work.
    ///
    /// It runs off the caller's actor. A cancelled task stops after its round and gets `event` back as it came.
    ///
    /// - Parameters:
    ///   - event: The event to mine, by the author who will sign it.
    ///   - clock: The clock mining is timed on: the system's by default. Tests pass one they move by hand.
    /// - Returns: The event with its nonce tag; or `event` as it came when the target is 0, the task is cancelled, or
    ///   no target down to a single bit is met in time.
    @concurrent
    public func mine(_ event: UnsignedEvent, clock: some Clock<Duration> = ContinuousClock()) async -> UnsignedEvent {
        let stopwatch = Stopwatch(clock)
        var miner = Miner(event)
        var target = min(max(targetBits, 0), Self.mostBits)
        var deadline = timeLimit
        while target > 0 {
            switch miner.search(for: target, until: deadline, on: stopwatch) {
            case .found(let mined):
                return mined
            case .cancelled:
                return event
            case .timeUp(let elapsed):
                target /= 2
                deadline = elapsed + fallbackTimeLimit
            }
        }
        return event
    }

    /// The most zero bits an ID can begin with: all 256 of its bits.
    static let mostBits = 256
}

/// One run of mining: the event without a nonce tag, its date as the time mining takes moves it on, and the next
/// nonce to try.
private struct Miner {
    /// What a search at one target came to.
    enum Outcome {
        /// The event with a nonce tag whose target its ID meets.
        case found(UnsignedEvent)
        /// The search's time ran out, when the stopwatch read `elapsed`.
        case timeUp(Duration)
        /// The task was cancelled.
        case cancelled
    }

    /// How many nonces are tried between two readings of the clock and two checks for cancellation.
    static let triesPerRound = 1_024

    private var event: UnsignedEvent
    private let start: Date
    private var nonce: UInt64 = 0

    init(_ event: UnsignedEvent) {
        var event = event
        event.tags.removeAll { $0.name == ProofOfWork.tagName }
        self.event = event
        start = event.createdAt
    }

    /// Tries nonces for `target`, a round at a time, until one meets it, the stopwatch reads `deadline` or the task is
    /// cancelled, moving the event's date on as the stopwatch does.
    mutating func search(for target: Int, until deadline: Duration, on stopwatch: Stopwatch) -> Outcome {
        var serialization = MiningSerialization(of: event, target: target)
        while true {
            for _ in 0..<Self.triesPerRound {
                if serialization.leadingZeroBits(withNonce: nonce) >= target {
                    return .found(MiningSerialization.candidate(event, nonce: nonce, target: target))
                }
                nonce &+= 1
            }
            if Task.isCancelled {
                return .cancelled
            }
            let elapsed = stopwatch.elapsed
            let date = start.addingTimeInterval(elapsed.timeInterval)
            let isDateMoved = UnsignedEvent.timestamp(of: date) != UnsignedEvent.timestamp(of: event.createdAt)
            if isDateMoved {
                event.createdAt = date
            }
            if elapsed >= deadline {
                return .timeUp(elapsed)
            }
            if isDateMoved {
                serialization = MiningSerialization(of: event, target: target)
            }
        }
    }
}

/// The bytes an event's ID hashes, with a nonce tag added last whose nonce, 16 hex digits wide, is written in place
/// for each try, so a try costs one hash.
private struct MiningSerialization {
    private static let nonceWidth = 16
    private static let hexDigits = Array("0123456789abcdef".utf8)

    private var bytes: [UInt8]
    private let nonceStart: Int

    /// The serialization of `event` with a nonce tag committing `target`.
    init(of event: UnsignedEvent, target: Int) {
        // Two placeholders that differ in every digit, and that JSON escapes in neither, find the nonce's bytes.
        let lowest = Self.serialization(of: event, nonceDigit: "0", target: target)
        let highest = Self.serialization(of: event, nonceDigit: "f", target: target)
        guard let start = zip(lowest, highest).enumerated().first(where: { $0.element.0 != $0.element.1 })?.offset
        else {
            preconditionFailure("Two different nonces always serialize differently")
        }
        bytes = lowest
        nonceStart = start
    }

    /// The bytes `event` serializes to with a nonce of `nonceDigit` repeated, committing `target`.
    private static func serialization(of event: UnsignedEvent, nonceDigit: Character, target: Int) -> [UInt8] {
        let nonceText = String(repeating: nonceDigit, count: nonceWidth)
        return Array(candidate(event, nonceText: nonceText, target).serialization)
    }

    /// The zero bits the event's ID begins with when its nonce is `nonce`.
    mutating func leadingZeroBits(withNonce nonce: UInt64) -> Int {
        var value = nonce
        for index in (nonceStart ..< nonceStart + Self.nonceWidth).reversed() {
            bytes[index] = Self.hexDigits[Int(value & 0xF)]
            value >>= 4
        }
        return ProofOfWork.leadingZeroBits(in: SHA256.hash(data: bytes))
    }

    /// `event` with a nonce tag for `nonce`, committing `target`: the event whose serialization holds that nonce.
    static func candidate(_ event: UnsignedEvent, nonce: UInt64, target: Int) -> UnsignedEvent {
        let digits = String(nonce, radix: 16)
        return candidate(event, nonceText: String(repeating: "0", count: nonceWidth - digits.count) + digits, target)
    }

    private static func candidate(_ event: UnsignedEvent, nonceText: String, _ target: Int) -> UnsignedEvent {
        var candidate = event
        candidate.tags.append(Event.Tag(ProofOfWork.tagName, [nonceText, String(target)]))
        return candidate
    }
}
