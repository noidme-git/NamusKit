import Foundation
@testable import NamusKitNostr
import Testing

struct GiftWrappingTests {
    let wrapping = GiftWrapping()

    func message(_ text: String = "See you at eight", from sender: PrivateKey = alice) -> UnsignedEvent {
        .directMessage(text, from: sender.publicKey, to: [bob.publicKey], createdAt: fixedNow)
    }

    @Test func theRecipientUnwrapsTheRumorAndItsSender() throws {
        let rumor = message()
        let wrap = try wrapping.wrap(rumor, for: bob.publicKey, sealedBy: alice, at: fixedNow)

        let unwrapped = try wrapping.unwrap(wrap, with: bob)
        #expect(unwrapped == rumor)
        #expect(unwrapped.author == alice.publicKey)
        #expect(unwrapped.createdAt == fixedNow)
    }

    @Test func theWrapShowsOnlyTheRecipient() throws {
        let wrap = try wrapping.wrap(message(), for: bob.publicKey, sealedBy: alice, at: fixedNow)

        #expect(wrap.kind == .giftWrap)
        #expect(wrap.tags == [.publicKey(bob.publicKey)])
        #expect(wrap.author != alice.publicKey)
        #expect(!wrap.content.contains("See you"))
    }

    @Test func everyWrapHasItsOwnOneTimeKey() throws {
        let first = try wrapping.wrap(message(), for: bob.publicKey, sealedBy: alice, at: fixedNow)
        let second = try wrapping.wrap(message(), for: bob.publicKey, sealedBy: alice, at: fixedNow)
        #expect(first.author != second.author)
        #expect(first.content != second.content)
    }

    @Test func theSealIsSignedByTheSenderAndHasNoTags() throws {
        let wrap = try wrapping.wrap(message(), for: bob.publicKey, sealedBy: alice, at: fixedNow)
        let sealJSON = try ConversationKey(privateKey: bob, publicKey: wrap.author).open(wrap.content)
        let seal = try Event(parsing: Data(sealJSON.utf8))

        #expect(seal.kind == .seal)
        #expect(seal.author == alice.publicKey)
        #expect(seal.tags.isEmpty)
    }

    @Test func outerDatesAreRandomAndNeverInTheFuture() throws {
        let spread = GiftWrapping(dateSpread: .seconds(3_600))
        var dates: Set<Date> = []
        for _ in 0..<8 {
            let wrap = try spread.wrap(message(), for: bob.publicKey, sealedBy: alice, at: fixedNow)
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

    @Test func withoutASpreadTheDatesAreNow() throws {
        let now = GiftWrapping(dateSpread: .zero)
        let wrap = try now.wrap(message(), for: bob.publicKey, sealedBy: alice, at: fixedNow)
        #expect(wrap.createdAt == fixedNow)
    }

    @Test func extraTagsFollowTheRecipient() throws {
        let expiry = Event.Tag.expiration(fixedNow.addingTimeInterval(86_400))
        let wrap = try wrapping.wrap(message(), for: bob.publicKey, sealedBy: alice, tags: [expiry], at: fixedNow)
        #expect(wrap.tags == [.publicKey(bob.publicKey), expiry])
    }

    /// A rumor whose seal is longer than 65,535 bytes, as clients that seal with NIP-44's six-byte length send it:
    /// wrapping it needs a raised limit, and unwrapping it needs none.
    @Test func aSealLongerThanTheTwoByteLengthCarriesWrapsOnceAllowedAndAlwaysUnwraps() throws {
        let rumor = message(String(repeating: "a", count: 60_000))
        #expect(throws: NostrError.invalidPlaintextLength) {
            try wrapping.wrap(rumor, for: bob.publicKey, sealedBy: alice, at: fixedNow)
        }

        let larger = GiftWrapping(limits: .init(maximumSealedLength: 200_000))
        let wrap = try larger.wrap(rumor, for: bob.publicKey, sealedBy: alice, at: fixedNow)
        let sealJSON = try ConversationKey(privateKey: bob, publicKey: wrap.author).open(wrap.content)
        #expect(sealJSON.utf8.count > 65_535)
        #expect(try wrapping.unwrap(wrap, with: bob) == rumor)

        let twoByteOnly = GiftWrapping(limits: .init(maximumOpenedLength: 65_535))
        #expect(throws: NostrError.invalidPlaintextLength) {
            try twoByteOnly.unwrap(wrap, with: bob)
        }
    }

    @Test func anotherKeyCantUnwrapIt() throws {
        let wrap = try wrapping.wrap(message(), for: bob.publicKey, sealedBy: alice, at: fixedNow)
        #expect(throws: NostrError.authenticationFailed) {
            try wrapping.unwrap(wrap, with: PrivateKey())
        }
    }

    @Test func onlyTheSenderCanSealTheirRumor() {
        #expect(throws: NostrError.authorMismatch) {
            try wrapping.wrap(message(from: alice), for: bob.publicKey, sealedBy: bob, at: fixedNow)
        }
    }

    @Test func aWrapOfAnotherKindIsRefused() throws {
        let note = try makeEvent()
        #expect(throws: NostrError.unexpectedKind(.textNote)) {
            try wrapping.unwrap(note, with: bob)
        }
    }

    @Test func anEphemeralWrapKindWorksBothWays() throws {
        let ephemeral = GiftWrapping(wrapKind: 21059)
        let wrap = try ephemeral.wrap(message(), for: bob.publicKey, sealedBy: alice, at: fixedNow)
        #expect(wrap.kind == 21059)
        #expect(try ephemeral.unwrap(wrap, with: bob) == message())
        #expect(throws: NostrError.unexpectedKind(21059)) {
            try wrapping.unwrap(wrap, with: bob)
        }
    }

    /// A seal signed by one key around a rumor that claims another author: the rumor's author can't be trusted.
    @Test func aRumorThatClaimsAnotherAuthorIsRefused() throws {
        let forged = message(from: bob)
        let seal = try UnsignedEvent(
            author: alice.publicKey,
            kind: .seal,
            content: ConversationKey(privateKey: alice, publicKey: bob.publicKey).seal(forged.jsonText),
            createdAt: fixedNow
        ).signed(with: alice)
        let wrap = try wrapped(seal, for: bob.publicKey)

        #expect(throws: NostrError.senderMismatch) {
            try wrapping.unwrap(wrap, with: bob)
        }
    }

    @Test func aSealWithTagsIsRefused() throws {
        let seal = try UnsignedEvent(
            author: alice.publicKey,
            kind: .seal,
            tags: [.publicKey(bob.publicKey)],
            content: ConversationKey(privateKey: alice, publicKey: bob.publicKey).seal(message().jsonText),
            createdAt: fixedNow
        ).signed(with: alice)

        #expect(throws: NostrError.malformedEvent) {
            try wrapping.unwrap(try wrapped(seal, for: bob.publicKey), with: bob)
        }
    }

    @Test func aWrapAroundSomethingOtherThanASealIsRefused() throws {
        let note = try makeEvent()
        #expect(throws: NostrError.unexpectedKind(.textNote)) {
            try wrapping.unwrap(try wrapped(note, for: bob.publicKey), with: bob)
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
