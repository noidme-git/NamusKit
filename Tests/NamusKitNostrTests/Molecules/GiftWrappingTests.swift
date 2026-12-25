import Foundation
@testable import NamusKitNostr
import Testing

/// Gift wraps sealed and opened through signers for keys in memory: what each layer holds and shows, its dates, and
/// what an unwrap refuses.
@Suite(.timeLimit(.minutes(1)))
struct GiftWrappingTests {
    let wrapping = GiftWrapping()

    func message(_ text: String = "See you at eight", from sender: PrivateKey = alice) -> UnsignedEvent {
        .directMessage(text, from: sender.publicKey, to: [bob.publicKey], createdAt: fixedNow)
    }

    @Test func theRecipientUnwrapsTheRumorAndItsSender() async throws {
        let rumor = message()
        let wrap = try await wrapping.wrap(rumor, for: bob.publicKey, sealedBy: LocalSigner(alice), at: fixedNow)

        let unwrapped = try await wrapping.unwrap(wrap, with: LocalSigner(bob))
        #expect(unwrapped == rumor)
        #expect(unwrapped.author == alice.publicKey)
        #expect(unwrapped.createdAt == fixedNow)
    }

    @Test func theWrapShowsOnlyTheRecipient() async throws {
        let wrap = try await wrapping.wrap(message(), for: bob.publicKey, sealedBy: LocalSigner(alice), at: fixedNow)

        #expect(wrap.kind == .giftWrap)
        #expect(wrap.tags == [.publicKey(bob.publicKey)])
        #expect(wrap.author != alice.publicKey)
        #expect(!wrap.content.contains("See you"))
    }

    @Test func everyWrapHasItsOwnOneTimeKey() async throws {
        let first = try await wrapping.wrap(message(), for: bob.publicKey, sealedBy: LocalSigner(alice), at: fixedNow)
        let second = try await wrapping.wrap(message(), for: bob.publicKey, sealedBy: LocalSigner(alice), at: fixedNow)
        #expect(first.author != second.author)
        #expect(first.content != second.content)
    }

    @Test func theSealIsSignedByTheSenderAndHasNoTags() async throws {
        let wrap = try await wrapping.wrap(message(), for: bob.publicKey, sealedBy: LocalSigner(alice), at: fixedNow)
        let sealJSON = try ConversationKey(privateKey: bob, publicKey: wrap.author).open(wrap.content)
        let seal = try Event(parsing: Data(sealJSON.utf8))

        #expect(seal.kind == .seal)
        #expect(seal.author == alice.publicKey)
        #expect(seal.tags.isEmpty)
    }

    @Test func outerDatesAreRandomAndNeverInTheFuture() async throws {
        let spread = GiftWrapping(dateSpread: .seconds(3_600))
        var dates: Set<Date> = []
        for _ in 0..<8 {
            let wrap = try await spread.wrap(message(), for: bob.publicKey, sealedBy: LocalSigner(alice), at: fixedNow)
            let sealJSON = try ConversationKey(privateKey: bob, publicKey: wrap.author).open(wrap.content)
            let seal = try Event(parsing: Data(sealJSON.utf8))
            for date in [wrap.createdAt, seal.createdAt] {
                #expect(date <= fixedNow)
                #expect(date >= fixedNow.addingTimeInterval(-3_600))
                dates.insert(date)
            }
        }
        #expect(dates.count > 1)
    }

    @Test func withoutASpreadTheDatesAreNow() async throws {
        let now = GiftWrapping(dateSpread: .zero)
        let wrap = try await now.wrap(message(), for: bob.publicKey, sealedBy: LocalSigner(alice), at: fixedNow)
        #expect(wrap.createdAt == fixedNow)
    }

    @Test func extraTagsFollowTheRecipient() async throws {
        let expiry = Event.Tag.expiration(fixedNow.addingTimeInterval(86_400))
        let wrap = try await wrapping.wrap(
            message(), for: bob.publicKey, sealedBy: LocalSigner(alice), tags: [expiry], at: fixedNow
        )
        #expect(wrap.tags == [.publicKey(bob.publicKey), expiry])
    }

    /// A rumor whose seal is longer than 65,535 bytes, as clients that seal with NIP-44's six-byte length send it:
    /// wrapping it needs a raised limit, and unwrapping it needs none.
    @Test func aSealLongerThanTheTwoByteLengthCarriesWrapsOnceAllowedAndAlwaysUnwraps() async throws {
        let rumor = message(String(repeating: "a", count: 60_000))
        await #expect(throws: SignerError.malformed(.invalidPlaintextLength)) {
            try await wrapping.wrap(rumor, for: bob.publicKey, sealedBy: LocalSigner(alice), at: fixedNow)
        }

        let larger = GiftWrapping(limits: .init(maximumSealedLength: 200_000))
        let wrap = try await larger.wrap(
            rumor, for: bob.publicKey, sealedBy: LocalSigner(alice, limits: larger.limits), at: fixedNow
        )
        let sealJSON = try ConversationKey(privateKey: bob, publicKey: wrap.author).open(wrap.content)
        #expect(sealJSON.utf8.count > 65_535)
        #expect(try await wrapping.unwrap(wrap, with: LocalSigner(bob)) == rumor)

        let twoByteOnly = GiftWrapping(limits: .init(maximumOpenedLength: 65_535))
        await #expect(throws: SignerError.malformed(.invalidPlaintextLength)) {
            try await twoByteOnly.unwrap(wrap, with: LocalSigner(bob, limits: twoByteOnly.limits))
        }
    }

    @Test func anotherKeyCantUnwrapIt() async throws {
        let wrap = try await wrapping.wrap(message(), for: bob.publicKey, sealedBy: LocalSigner(alice), at: fixedNow)
        await #expect(throws: SignerError.malformed(.authenticationFailed)) {
            try await wrapping.unwrap(wrap, with: LocalSigner(PrivateKey()))
        }
    }

    @Test func onlyTheSenderCanSealTheirRumor() async {
        await #expect(throws: SignerError.malformed(.authorMismatch)) {
            try await wrapping.wrap(message(from: alice), for: bob.publicKey, sealedBy: LocalSigner(bob), at: fixedNow)
        }
    }

    @Test func aWrapOfAnotherKindIsRefused() async throws {
        let note = try makeEvent()
        await #expect(throws: SignerError.malformed(.unexpectedKind(.textNote))) {
            try await wrapping.unwrap(note, with: LocalSigner(bob))
        }
    }

    @Test func anEphemeralWrapKindWorksBothWays() async throws {
        let ephemeral = GiftWrapping(wrapKind: 21059)
        let wrap = try await ephemeral.wrap(message(), for: bob.publicKey, sealedBy: LocalSigner(alice), at: fixedNow)
        #expect(wrap.kind == 21059)
        #expect(try await ephemeral.unwrap(wrap, with: LocalSigner(bob)) == message())
        await #expect(throws: SignerError.malformed(.unexpectedKind(21059))) {
            try await wrapping.unwrap(wrap, with: LocalSigner(bob))
        }
    }

    /// A seal signed by one key around a rumor that claims another author: the rumor's author can't be trusted.
    @Test func aRumorThatClaimsAnotherAuthorIsRefused() async throws {
        let forged = message(from: bob)
        let seal = try UnsignedEvent(
            author: alice.publicKey,
            kind: .seal,
            content: ConversationKey(privateKey: alice, publicKey: bob.publicKey).seal(forged.jsonText),
            createdAt: fixedNow
        ).signed(with: alice)
        let wrap = try wrapped(seal, for: bob.publicKey)

        await #expect(throws: SignerError.malformed(.senderMismatch)) {
            try await wrapping.unwrap(wrap, with: LocalSigner(bob))
        }
    }

    @Test func aSealWithTagsIsRefused() async throws {
        let seal = try UnsignedEvent(
            author: alice.publicKey,
            kind: .seal,
            tags: [.publicKey(bob.publicKey)],
            content: ConversationKey(privateKey: alice, publicKey: bob.publicKey).seal(message().jsonText),
            createdAt: fixedNow
        ).signed(with: alice)
        let wrap = try wrapped(seal, for: bob.publicKey)

        await #expect(throws: SignerError.malformed(.malformedEvent)) {
            try await wrapping.unwrap(wrap, with: LocalSigner(bob))
        }
    }

    @Test func aWrapAroundSomethingOtherThanASealIsRefused() async throws {
        let wrap = try wrapped(try makeEvent(), for: bob.publicKey)
        await #expect(throws: SignerError.malformed(.unexpectedKind(.textNote))) {
            try await wrapping.unwrap(wrap, with: LocalSigner(bob))
        }
    }

    /// `event` wrapped for `recipient` under a one-time key, as a wrap's outer layer is made.
    private func wrapped(_ event: Event, for recipient: PublicKey) throws -> Event {
        let wrapKey = PrivateKey()
        return try UnsignedEvent(
            author: wrapKey.publicKey,
            kind: .giftWrap,
            tags: [.publicKey(recipient)],
            content: ConversationKey(privateKey: wrapKey, publicKey: recipient).seal(event.jsonText),
            createdAt: fixedNow
        ).signed(with: wrapKey)
    }
}
