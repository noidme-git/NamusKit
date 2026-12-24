import Foundation
import NamusKitNostr
import NamusKitTesting
import Testing

/// The fake signer: it answers as its key, after a delay on the test's clock, or refuses, times out, or answers wrongly
/// as the test says, and records what it was asked.
@Suite(.timeLimit(.minutes(1)))
struct FakeSignerTests {
    static let alice = PrivateKey(testSeed: "alice")
    static let bob = PrivateKey(testSeed: "bob")
    static let date = Date(timeIntervalSince1970: 1_700_000_000)

    static func note(by key: PrivateKey = alice) -> UnsignedEvent {
        UnsignedEvent(author: key.publicKey, kind: .textNote, content: "hello", createdAt: date)
    }

    @Test func answersAsItsKeyAndRecordsEachRequest() async throws {
        let signer = FakeSigner(Self.alice)
        let bobs = LocalSigner(Self.bob)

        let event = try await Self.note().signed(by: signer)
        let sealed = try await signer.seal("for bob", for: Self.bob.publicKey)
        let fromBob = try await bobs.seal("for alice", for: signer.publicKey)
        let opened = try await signer.open(fromBob, from: Self.bob.publicKey)

        #expect(signer.publicKey == Self.alice.publicKey)
        #expect(event.unsignedEvent == Self.note())
        #expect(try await bobs.open(sealed, from: Self.alice.publicKey) == "for bob")
        #expect(opened == "for alice")
        #expect(signer.requests == [
            .sign(Self.note()),
            .seal("for bob", for: Self.bob.publicKey),
            .open(fromBob, from: Self.bob.publicKey)
        ])
    }

    /// Two fakes of one key stand for two runs: a file that holds a signature, such as a relay vector, stays the same.
    @Test func signsOneEventWithOneSignatureOnEveryRun() async throws {
        let first = try await Self.note().signed(by: FakeSigner(Self.alice))
        let second = try await Self.note().signed(by: FakeSigner(Self.alice))

        #expect(first.signature == second.signature)
    }

    @Test func answersOnlyOnceItsDelayHasPassedOnTheClock() async throws {
        let clock = ManualClock()
        let signer = FakeSigner(Self.alice, delay: .seconds(3), clock: clock)

        let signing = Task { try await Self.note().signed(by: signer) }
        await clock.waitForSleepers(count: 1)
        #expect(signer.requests == [.sign(Self.note())])
        clock.advance(by: .seconds(2))
        #expect(clock.sleeperCount == 1)
        clock.advance(by: .seconds(1))

        #expect(try await signing.value.id == Self.note().id)
    }

    @Test func refusesAndTimesOutAsItsAnswersSayThenAnswersAsItsFallback() async throws {
        let signer = FakeSigner(Self.alice, answers: [.refusal, .timeout])

        await #expect(throws: SignerError.refused) { try await signer.sign(Self.note()) }
        await #expect(throws: SignerError.timedOut) { try await signer.seal("hello", for: Self.bob.publicKey) }
        _ = try await signer.sign(Self.note())
        #expect(signer.requests.count == 3)
    }

    @Test func theFallbackAnswersEveryRequestAfterTheQueuedAnswers() async {
        let signer = FakeSigner(Self.alice, fallback: .refusal)

        await #expect(throws: SignerError.refused) { try await signer.sign(Self.note()) }
        await #expect(throws: SignerError.refused) { try await signer.seal("hello", for: Self.bob.publicKey) }
        await #expect(throws: SignerError.refused) { try await signer.open("payload", from: Self.bob.publicKey) }
    }

    @Test func aWrongSignatureIsAValidSignatureOfAnotherEvent() async throws {
        let signer = FakeSigner(Self.alice, fallback: .wrongSignature)

        let answer = try await signer.sign(Self.note())

        #expect(answer.author == Self.alice.publicKey)
        #expect(answer.id != Self.note().id)
        await #expect(throws: SignerError.invalidAnswer) { try await Self.note().signed(by: signer) }
    }

    @Test func aWrongKeySignsSealsAndOpensAsAnotherKey() async throws {
        let signer = FakeSigner(Self.alice, fallback: .wrongKey)
        let bobs = LocalSigner(Self.bob)

        let answer = try await signer.sign(Self.note())
        let sealed = try await signer.seal("for bob", for: Self.bob.publicKey)
        let fromBob = try await bobs.seal("for alice", for: Self.alice.publicKey)

        #expect(answer.author != Self.alice.publicKey)
        await #expect(throws: SignerError.malformed(.authenticationFailed)) {
            try await bobs.open(sealed, from: Self.alice.publicKey)
        }
        await #expect(throws: SignerError.malformed(.authenticationFailed)) {
            try await signer.open(fromBob, from: Self.bob.publicKey)
        }
    }

    @Test func aRequestCancelledWhileItWaitsEndsAsCancelled() async throws {
        let clock = ManualClock()
        let signer = FakeSigner(Self.alice, delay: .seconds(3), clock: clock)

        let signing = Task { try await signer.sign(Self.note()) }
        await clock.waitForSleepers(count: 1)
        signing.cancel()

        await #expect(throws: SignerError.cancelled) { try await signing.value }
        #expect(signer.requests == [.sign(Self.note())])
    }
}
