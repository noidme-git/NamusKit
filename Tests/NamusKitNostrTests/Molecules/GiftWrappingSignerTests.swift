import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import Testing

/// Gift wraps sealed and opened through signers that keep their keys elsewhere: they may take a while, say no, or
/// answer wrongly, and only the wrap's one-time key is ever in the wrapping's hands.
@Suite(.timeLimit(.minutes(1)))
struct GiftWrappingSignerTests {
    let wrapping = GiftWrapping()

    func message(_ text: String = "See you at eight", from sender: PrivateKey = alice) -> UnsignedEvent {
        .directMessage(text, from: sender.publicKey, to: [bob.publicKey], createdAt: fixedNow)
    }

    @Test func wrapsAndUnwrapsThroughSignersThatAnswerOnlyAfterTheirDelay() async throws {
        let clock = ManualClock()
        let sender = FakeSigner(alice, delay: .seconds(3), clock: clock)
        let recipient = FakeSigner(bob, delay: .seconds(3), clock: clock)
        let rumor = message()

        let wrapped = Task { try await wrapping.wrap(rumor, for: bob.publicKey, sealedBy: sender, at: fixedNow) }
        for sleep in 1...2 {
            await clock.waitForStartedSleeps(count: sleep)
            clock.advance(by: .seconds(3))
        }
        let wrap = try await wrapped.value

        let unwrapping = Task { try await wrapping.unwrap(wrap, with: recipient) }
        for sleep in 3...4 {
            await clock.waitForStartedSleeps(count: sleep)
            clock.advance(by: .seconds(3))
        }
        let unwrapped = try await unwrapping.value

        #expect(unwrapped == rumor)
        #expect(wrap.author != alice.publicKey)
        #expect(wrap.tags == [.publicKey(bob.publicKey)])
        guard sender.requests.count == 2,
              case .seal(let rumorText, for: let sealedFor) = sender.requests[0],
              case .sign(let seal) = sender.requests[1] else {
            Issue.record("Expected a seal, then a signing: \(sender.requests)")
            return
        }
        #expect(rumorText == rumor.jsonText)
        #expect(sealedFor == bob.publicKey)
        #expect(seal.kind == .seal)
        #expect(seal.tags.isEmpty)
        #expect(recipient.requests == [
            .open(wrap.content, from: wrap.author),
            .open(seal.content, from: alice.publicKey)
        ])
    }

    @Test func aRefusalInTheMiddleOfAWrapGivesNoWrap() async throws {
        let sender = FakeSigner(alice, answers: [.correct, .refusal])

        await #expect(throws: SignerError.refused) {
            try await wrapping.wrap(message(), for: bob.publicKey, sealedBy: sender, at: fixedNow)
        }
        #expect(sender.requests.count == 2)
    }

    @Test func aSealSignedForAnotherEventGivesNoWrap() async throws {
        let sender = FakeSigner(alice, answers: [.correct, .wrongSignature])

        await #expect(throws: SignerError.invalidAnswer) {
            try await wrapping.wrap(message(), for: bob.publicKey, sealedBy: sender, at: fixedNow)
        }
    }

    @Test func aRecipientsSignerThatRefusesUnwrapsNothing() async throws {
        let wrap = try await wrapping.wrap(message(), for: bob.publicKey, sealedBy: LocalSigner(alice), at: fixedNow)

        await #expect(throws: SignerError.refused) {
            try await wrapping.unwrap(wrap, with: FakeSigner(bob, fallback: .refusal))
        }
    }

    @Test func onlyTheSignersOwnRumorIsSealedAndItsSignerIsNeverAsked() async {
        let sender = FakeSigner(bob)

        await #expect(throws: SignerError.malformed(.authorMismatch)) {
            try await wrapping.wrap(message(from: alice), for: bob.publicKey, sealedBy: sender, at: fixedNow)
        }
        #expect(sender.requests.isEmpty)
    }

    @Test func whatTheWrapItselfRefusesComesAsMalformed() async throws {
        let note = try makeEvent()
        await #expect(throws: SignerError.malformed(.unexpectedKind(.textNote))) {
            try await wrapping.unwrap(note, with: LocalSigner(bob))
        }
    }

    /// The wrapping's limits hold for the layers a signer seals and opens, too: a rumor too long for them is never
    /// handed to the signer, and a layer that opens to text longer than they allow is refused.
    @Test func theWrappingsLimitsHoldForTheLayersTheSignerSealsAndOpens() async throws {
        let sender = FakeSigner(alice)
        let long = message(String(repeating: "a", count: 70_000))
        await #expect(throws: SignerError.malformed(.invalidPlaintextLength)) {
            try await wrapping.wrap(long, for: bob.publicKey, sealedBy: sender, at: fixedNow)
        }
        #expect(sender.requests.isEmpty)

        let larger = GiftWrapping(limits: .init(maximumSealedLength: 200_000))
        let rumor = message(String(repeating: "a", count: 60_000))
        let wrap = try await larger.wrap(rumor, for: bob.publicKey, sealedBy: LocalSigner(alice), at: fixedNow)
        #expect(try await wrapping.unwrap(wrap, with: LocalSigner(bob)) == rumor)
        let twoByteOnly = GiftWrapping(limits: .init(maximumOpenedLength: 65_535))
        await #expect(throws: SignerError.malformed(.invalidPlaintextLength)) {
            try await twoByteOnly.unwrap(wrap, with: LocalSigner(bob))
        }
    }

    /// A rumor that fits the limits whose seal doesn't: at the default limits, the seal of a 60,000-character rumor
    /// takes about 80,000 bytes. A signer that asks the person would ask twice for a wrap that's never made.
    @Test func aRumorWhoseSealWouldBeTooLongIsNeverHandedToTheSigner() async {
        let sender = FakeSigner(alice)
        let rumor = message(String(repeating: "a", count: 60_000))

        await #expect(throws: SignerError.malformed(.invalidPlaintextLength)) {
            try await wrapping.wrap(rumor, for: bob.publicKey, sealedBy: sender, at: fixedNow)
        }
        #expect(sender.requests.isEmpty)
    }

    /// The seal's length is known to the byte before the signer is asked: limits as long as a real seal of the rumor
    /// wrap it, and a byte shorter refuse it unasked. The longer rumor is sealed with NIP-44's six-byte length.
    @Test(arguments: [16, 70_000])
    func theSignerIsAskedOnlyWhenTheSealFitsToTheByte(textLength: Int) async throws {
        let rumor = message(String(repeating: "a", count: textLength))
        let roomy = GiftWrapping(dateSpread: .zero, limits: .init(maximumSealedLength: 200_000))
        let measured = try await roomy.wrap(
            rumor, for: bob.publicKey, sealedBy: LocalSigner(alice, limits: roomy.limits), at: fixedNow
        )
        let sealJSON = try ConversationKey(privateKey: bob, publicKey: measured.author).open(measured.content)

        let exact = ConversationKey.Limits(maximumSealedLength: sealJSON.utf8.count)
        let fitting = GiftWrapping(dateSpread: .zero, limits: exact)
        let wrap = try await fitting.wrap(
            rumor, for: bob.publicKey, sealedBy: LocalSigner(alice, limits: exact), at: fixedNow
        )
        #expect(try await fitting.unwrap(wrap, with: LocalSigner(bob)) == rumor)

        let sender = FakeSigner(alice)
        let byteShort = GiftWrapping(dateSpread: .zero, limits: .init(maximumSealedLength: sealJSON.utf8.count - 1))
        await #expect(throws: SignerError.malformed(.invalidPlaintextLength)) {
            try await byteShort.wrap(rumor, for: bob.publicKey, sealedBy: sender, at: fixedNow)
        }
        #expect(sender.requests.isEmpty)
    }
}
