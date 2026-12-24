import Foundation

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
    public init(targetBits: Int = 8, timeLimit: Duration = .seconds(2), fallbackTimeLimit: Duration = .milliseconds(150)) {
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
}
