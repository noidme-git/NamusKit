import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import Synchronization
import Testing

/// Proof of work (NIP-13): how an event's ID scores, what its nonce tag commits, and the credit the two give together.
@Suite(.timeLimit(.minutes(1)))
struct ProofOfWorkTests {
    /// NIP-13's example of a mined note: its ID has 21 leading zero bits, and its nonce tag commits 20.
    static func specificationExample() throws -> UnsignedEvent {
        UnsignedEvent(
            author: try PublicKey(hexEncoded: "a48380f4cfcc1ad5378294fcac36439770f9c878dd880ffa94bb74ea54a6f243"),
            kind: .textNote,
            tags: [Event.Tag("nonce", ["776797", "20"])],
            content: "It's just me mining my own business",
            createdAt: Date(timeIntervalSince1970: 1_651_794_653)
        )
    }

    static let author = PrivateKey(testSeed: "proof-of-work")

    /// A note by ``author`` with `tags`, signed.
    func note(tags: [Event.Tag] = []) throws -> Event {
        try draft(tags: tags).signed(with: Self.author)
    }

    // MARK: Scoring

    @Test("NIP-13's example IDs have the difficulty the specification states")
    func specificationExampleIDs() throws {
        let thirtySix = try Event.ID(hexEncoded: "000000000e9d97a1ab09fc381030b346cdd7a142ad57e6df0b46dc9bef6c7e2d")
        let ten = try Event.ID(hexEncoded: "002f" + String(repeating: "f", count: 60))
        #expect(ProofOfWork.leadingZeroBits(of: thirtySix) == 36)
        #expect(ProofOfWork.leadingZeroBits(of: ten) == 10)
    }

    @Test(
        "Leading zero bits count from the first byte to the first bit set",
        arguments: [("80", 0), ("7f", 1), ("01", 7), ("00ff", 8), ("0040", 9), ("0000000f", 28)]
    )
    func leadingZeroBits(prefix: String, bits: Int) throws {
        let id = try Event.ID(hexEncoded: prefix + String(repeating: "f", count: 64 - prefix.count))
        #expect(ProofOfWork.leadingZeroBits(of: id) == bits)
    }

    @Test func anIDOfOnlyZerosHasAllItsBits() throws {
        let id = try Event.ID(hexEncoded: String(repeating: "0", count: 64))
        #expect(ProofOfWork.leadingZeroBits(of: id) == 256)
    }

    @Test("NIP-13's example note is credited what it commits, not the bit more its ID has")
    func specificationExampleCredit() throws {
        let example = try Self.specificationExample()
        #expect(example.id.hexEncodedString() == "000006d8c378af1779d2feebc7603a125d99eca0ccf1085959b307f64e5dd358")
        #expect(ProofOfWork.leadingZeroBits(of: example.id) == 21)
        #expect(ProofOfWork.credit(id: example.id, tags: example.tags) == 20)
    }

    @Test func anEventWithoutANonceTagHasNoCredit() throws {
        #expect(try ProofOfWork.credit(of: note()) == 0)
    }

    @Test("A commitment above the work done is credited only the work done")
    func aCommitmentAboveTheWorkIsCreditedTheWork() throws {
        let claimed = try note(tags: [Event.Tag("nonce", ["0", "200"])])
        let achieved = ProofOfWork.leadingZeroBits(of: claimed.id)
        #expect(achieved < 200)
        #expect(ProofOfWork.credit(of: claimed) == achieved)
    }

    @Test(
        "A nonce tag that commits no target, or one that isn't a whole number in digits, earns no credit",
        arguments: [["0"], ["0", ""], ["0", "eight"], ["0", "-8"], ["0", "+8"], ["0", "8.0"], ["0", " 8"],
                    ["0", "99999999999999999999999"]]
    )
    func aNonceTagWithoutATargetHasNoCredit(values: [String]) throws {
        // An ID of only zeros meets any target, so no credit can come from the work.
        let id = try Event.ID(hexEncoded: String(repeating: "0", count: 64))
        #expect(ProofOfWork.credit(id: id, tags: [Event.Tag("nonce", values)]) == 0)
    }

    @Test("Only the first nonce tag counts")
    func onlyTheFirstNonceTagCounts() throws {
        let id = try Event.ID(hexEncoded: String(repeating: "0", count: 64))
        let tags = [Event.Tag("nonce", ["1", "4"]), Event.Tag("nonce", ["2", "16"])]
        #expect(ProofOfWork.credit(id: id, tags: tags) == 4)
    }

    @Test func aTargetInDigitsWithLeadingZerosIsItsNumber() throws {
        let id = try Event.ID(hexEncoded: String(repeating: "0", count: 64))
        #expect(ProofOfWork.credit(id: id, tags: [Event.Tag("nonce", ["1", "008"])]) == 8)
    }

    @Test("By default the work asks 8 bits in 2 seconds, then 150 milliseconds for each lower target")
    func defaults() {
        let work = ProofOfWork()
        #expect(work.targetBits == 8)
        #expect(work.timeLimit == .seconds(2))
        #expect(work.fallbackTimeLimit == .milliseconds(150))
    }

    // MARK: Mining

    /// A note by ``author`` at ``fixedNow``, unsigned, with `tags` and `content`.
    func draft(_ content: String = "rain", tags: [Event.Tag] = []) -> UnsignedEvent {
        UnsignedEvent(author: Self.author.publicKey, kind: .textNote, tags: tags, content: content, createdAt: fixedNow)
    }

    /// The target the mined event's nonce tag commits, read as its text.
    func committed(_ event: UnsignedEvent) throws -> Int {
        let tag = try #require(event.tags(named: "nonce").first)
        let target = try #require(tag.values.last)
        return try #require(Int(target))
    }

    @Test("A target met in time is committed in a nonce tag added last, and nothing else changes")
    func aTargetMetInTimeIsCommitted() async throws {
        let note = draft(tags: [Event.Tag("t", ["weather"])])
        let clock = ManualClock()
        let mined = await ProofOfWork().mine(note, clock: clock)

        let nonce = try #require(mined.tags.last)
        #expect(nonce.name == "nonce" && nonce.values.count == 2 && nonce.values[1] == "8")
        #expect(mined.tags.dropLast() == note.tags[...])
        #expect(mined.author == note.author && mined.kind == note.kind && mined.content == note.content)
        #expect(mined.createdAt == note.createdAt)
        #expect(ProofOfWork.leadingZeroBits(of: mined.id) >= 8)
        #expect(ProofOfWork.credit(of: try mined.signed(with: Self.author)) == 8)
    }

    @Test("The nonce commits the target met, never the more an ID may happen to have")
    func theNonceCommitsTheTargetMet() async throws {
        let work = ProofOfWork(targetBits: 4)
        var luckyOnes = 0
        for content in ["rain", "snow", "hail", "fog", "wind", "sun", "mist", "frost"] {
            let mined = await work.mine(draft(content), clock: ManualClock())
            let bits = ProofOfWork.leadingZeroBits(of: mined.id)
            #expect(try committed(mined) == 4)
            #expect(bits >= 4)
            #expect(ProofOfWork.credit(of: try mined.signed(with: Self.author)) == 4)
            luckyOnes += bits > 4 ? 1 : 0
        }
        // Half of all IDs with 4 zero bits have a fifth: some of these did, and were still committed at 4.
        #expect(luckyOnes > 0)
    }

    @Test(
        "When time runs out the target is halved, and the nonce commits the one met",
        arguments: [256, 1_000]
    )
    func whenTimeRunsOutTheTargetIsHalved(targetBits: Int) async throws {
        // Every reading of the clock jumps past every limit: each target gets one round of tries, and 256 zero bits
        // are out of reach.
        let mined = await ProofOfWork(targetBits: targetBits).mine(draft(), clock: StepClock(step: .seconds(3)))
        let target = try committed(mined)
        #expect([128, 64, 32, 16, 8, 4, 2, 1].contains(target))
        #expect(ProofOfWork.leadingZeroBits(of: mined.id) >= target)
        #expect(ProofOfWork.credit(of: try mined.signed(with: Self.author)) == target)
    }

    @Test("The target asked for gets the whole time limit, and each lower one the fallback time, give or take a round")
    func eachTargetGetsItsTime() async throws {
        let step = Duration.milliseconds(100)
        let clock = StepClock(step: step)
        let work = ProofOfWork(targetBits: 256)
        let mined = await work.mine(draft(), clock: clock)
        #expect(try committed(mined) < 256)
        #expect(clock.elapsed >= work.timeLimit)
        // At most the 8 lower targets, each its fallback time and a round over it.
        #expect(clock.elapsed <= work.timeLimit + step + (work.fallbackTimeLimit + step) * 8)
    }

    @Test("The event's date moves on with the time mining takes")
    func theDateMovesWithTheTimeMiningTakes() async throws {
        let clock = StepClock(step: .milliseconds(500))
        let note = draft()
        let mined = await ProofOfWork(targetBits: 256).mine(note, clock: clock)
        let moved = mined.createdAt.timeIntervalSince(note.createdAt)
        #expect(moved >= 2)
        #expect(moved <= clock.elapsed.timeInterval)
    }

    @Test("A run on a clock that moves by the round is the same every time")
    func aRunCountedInRoundsIsDeterministic() async {
        let work = ProofOfWork(targetBits: 256)
        let first = await work.mine(draft(), clock: StepClock(step: .seconds(3)))
        let second = await work.mine(draft(), clock: StepClock(step: .seconds(3)))
        #expect(first == second)
    }

    @Test("A cancelled run stops between rounds and gives the event back as it came")
    func aCancelledRunStopsBetweenRounds() async {
        let (readings, reading) = AsyncStream<Void>.makeStream()
        // The clock never moves, so only cancellation can end a search for 256 zero bits.
        let clock = StepClock(step: .zero) { count in
            if count == 3 {
                reading.yield()
            }
        }
        let note = draft()
        let mining = Task { await ProofOfWork(targetBits: 256).mine(note, clock: clock) }
        var iterator = readings.makeAsyncIterator()
        _ = await iterator.next()  // two rounds are done
        mining.cancel()
        #expect(await mining.value == note)
    }

    @Test("A target of no bits asks for no work", arguments: [0, -8])
    func aTargetOfNoBitsAsksForNoWork(targetBits: Int) async {
        let note = draft()
        #expect(await ProofOfWork(targetBits: targetBits).mine(note, clock: ManualClock()) == note)
    }

    @Test("Mining replaces a nonce tag the event had, and keeps its other tags")
    func miningReplacesANonceTag() async throws {
        let note = draft(tags: [Event.Tag("nonce", ["12", "30"]), Event.Tag("t", ["weather"])])
        let mined = await ProofOfWork().mine(note, clock: ManualClock())
        #expect(mined.tags(named: "nonce").count == 1)
        #expect(mined.tags.first == Event.Tag("t", ["weather"]))
        #expect(try committed(mined) == 8)
    }

    @Test("The ID covers the author, so work mined for one author doesn't count for another")
    func theWorkIsTheAuthors() async throws {
        let mined = await ProofOfWork().mine(draft(), clock: ManualClock())
        let other = PrivateKey(testSeed: "proof-of-work-other")
        var moved = mined
        moved.author = other.publicKey
        #expect(ProofOfWork.credit(of: try mined.signed(with: Self.author)) == 8)
        #expect(ProofOfWork.credit(of: try moved.signed(with: other)) < 8)
    }
}

/// A ``ManualClock`` that moves on by `step` each time it's read, as if each round of work between two readings took
/// that long, and tells `onRead` how many times it has been read.
final class StepClock: Clock, Sendable {
    typealias Instant = TestInstant

    private let base = ManualClock()
    private let step: Duration
    private let readings = Mutex(0)
    private let onRead: @Sendable (Int) -> Void

    init(step: Duration, onRead: @escaping @Sendable (Int) -> Void = { _ in }) {
        self.step = step
        self.onRead = onRead
    }

    var now: TestInstant {
        base.advance(by: step)
        let count = readings.withLock { count in
            count += 1
            return count
        }
        onRead(count)
        return base.now
    }

    var minimumResolution: Duration { .zero }

    /// How far the clock has moved since it was made.
    var elapsed: Duration {
        TestInstant.start.duration(to: base.now)
    }

    func sleep(until deadline: TestInstant, tolerance: Duration? = nil) async throws {
        try await base.sleep(until: deadline, tolerance: tolerance)
    }
}
