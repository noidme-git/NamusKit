import Foundation
import NamusKitNostr
import NamusKitTesting
import Testing

/// Gift wraps mined for relays that ask for work (NIP-13): the work is on the outer wrap, the one relays see, mined
/// under its one-time key before that key signs it, and the rumor and the seal inside are as they are without it.
@Suite(.timeLimit(.minutes(1)))
struct GiftWrappingMiningTests {
    let wrapping = GiftWrapping()
    let rumor = UnsignedEvent.directMessage(
        "See you at eight", from: alice.publicKey, to: [bob.publicKey], createdAt: fixedNow
    )

    /// The target the wrap's nonce tag commits.
    func committedTarget(of wrap: Event) throws -> Int {
        let nonce = try #require(wrap.tags(named: "nonce").first)
        return try #require(nonce.values.count == 2 ? Int(nonce.values[1]) : nil)
    }

    @Test func aMinedWrapIsCreditedTheWorkItWasAskedFor() async throws {
        let wrap = try await wrapping.wrap(
            rumor, for: bob.publicKey, sealedBy: LocalSigner(alice), at: fixedNow,
            mining: ProofOfWork(targetBits: 8), clock: ManualClock()
        )

        #expect(try committedTarget(of: wrap) == 8)
        #expect(ProofOfWork.credit(of: wrap) == 8)
        #expect(wrap.tags.first == .publicKey(bob.publicKey))
        #expect(wrap.author != alice.publicKey)
        #expect(try await wrapping.unwrap(wrap, with: LocalSigner(bob)) == rumor)
    }

    @Test func whenTimeRunsOutTheWrapCommitsTheLowerTargetItMet() async throws {
        // Every reading of the clock jumps past every limit, so each target gets one round of tries, and 256 zero
        // bits are out of reach: mining halves the target until one is met.
        let wrap = try await wrapping.wrap(
            rumor, for: bob.publicKey, sealedBy: LocalSigner(alice), at: fixedNow,
            mining: ProofOfWork(targetBits: 256), clock: StepClock(step: .seconds(3))
        )

        let committed = try committedTarget(of: wrap)
        #expect([128, 64, 32, 16, 8, 4, 2, 1].contains(committed))
        #expect(ProofOfWork.credit(of: wrap) == committed)
        #expect(try await wrapping.unwrap(wrap, with: LocalSigner(bob)) == rumor)
    }

    @Test func miningLeavesTheRumorAndTheSealAsTheyAre() async throws {
        let sender = FakeSigner(alice)
        let recipient = LocalSigner(bob)

        let wrap = try await wrapping.wrap(
            rumor, for: bob.publicKey, sealedBy: sender, at: fixedNow, mining: ProofOfWork(), clock: ManualClock()
        )

        guard sender.requests.count == 2, case .sign(let signedSeal) = sender.requests[1] else {
            Issue.record("Expected the sender's signer to seal, then sign the seal, alone: \(sender.requests)")
            return
        }
        let seal = try Event(parsing: Data(try await recipient.open(wrap.content, from: wrap.author).utf8))
        #expect(seal.id == signedSeal.id)
        #expect(seal.tags.isEmpty)
        let unwrapped = try await wrapping.unwrap(wrap, with: recipient)
        #expect(unwrapped == rumor)
        #expect(unwrapped.tags(named: "nonce").isEmpty)
    }

    @Test func aWrapIsMinedOnlyWhenAsked() async throws {
        let wrap = try await wrapping.wrap(rumor, for: bob.publicKey, sealedBy: LocalSigner(alice), at: fixedNow)

        #expect(wrap.tags == [.publicKey(bob.publicKey)])
        #expect(ProofOfWork.credit(of: wrap) == 0)
    }
}
