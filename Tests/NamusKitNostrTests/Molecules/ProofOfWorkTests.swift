import Foundation
@testable import NamusKitNostr
import NamusKitTesting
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
        try UnsignedEvent(author: Self.author.publicKey, kind: .textNote, tags: tags, content: "rain", createdAt: fixedNow)
            .signed(with: Self.author)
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
}
