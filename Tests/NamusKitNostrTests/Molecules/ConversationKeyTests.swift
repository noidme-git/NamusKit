// The published vectors are tuples, as NIP44Vectors keeps them.
// swiftlint:disable large_tuple

import CryptoKit
import Foundation
@testable import NamusKitNostr
import NamusKitWire
import Testing

/// NIP-44 version 2 against the specification's published vectors (``NIP44Vectors``), as their file says to use them.
struct ConversationKeyTests {
    @Test(arguments: NIP44Vectors.conversationKeys)
    func agreesThePublishedConversationKey(vector: (sec1: String, pub2: String, conversationKey: String)) throws {
        let key = try ConversationKey(
            privateKey: PrivateKey(hexEncoded: vector.sec1),
            publicKey: PublicKey(hexEncoded: vector.pub2)
        )
        #expect(Hex.encode(key.rawRepresentation) == vector.conversationKey)
    }

    @Test(arguments: NIP44Vectors.messageKeys)
    func derivesThePublishedMessageKeys(
        vector: (nonce: String, chachaKey: String, chachaNonce: String, hmacKey: String)
    ) throws {
        let key = ConversationKey(rawRepresentation: try bytes(NIP44Vectors.messageKeysConversationKey))
        let keys = key.messageKeys(nonce: try bytes(vector.nonce))
        #expect(Hex.encode(keys.cipherKey) == vector.chachaKey)
        #expect(Hex.encode(keys.cipherNonce) == vector.chachaNonce)
        #expect(Hex.encode(keys.macKey) == vector.hmacKey)
    }

    @Test func padsToThePublishedLengths() {
        for vector in NIP44Vectors.paddedLengths {
            #expect(ConversationKey.paddedLength(vector.length) == vector.padded, "length \(vector.length)")
        }
    }

    /// Both ways round, the exact payload with the given nonce, and the text back.
    @Test(arguments: NIP44Vectors.encryptDecrypt)
    func sealsAndOpensThePublishedPayloads(
        vector: (sec1: String, sec2: String, conversationKey: String, nonce: String, plaintext: String, payload: String)
    ) throws {
        let first = try PrivateKey(hexEncoded: vector.sec1)
        let second = try PrivateKey(hexEncoded: vector.sec2)
        let key = try ConversationKey(privateKey: first, publicKey: second.publicKey)
        let otherWay = try ConversationKey(privateKey: second, publicKey: first.publicKey)
        #expect(Hex.encode(key.rawRepresentation) == vector.conversationKey)
        #expect(otherWay.rawRepresentation == key.rawRepresentation)

        #expect(try key.seal(vector.plaintext, nonce: try bytes(vector.nonce)) == vector.payload)
        #expect(try otherWay.open(vector.payload) == vector.plaintext)
    }

    /// Many ChaCha20 blocks, up to the longest text version 2 seals.
    @Test(arguments: NIP44Vectors.longMessages)
    func sealsThePublishedLongMessages(
        vector: (
            conversationKey: String,
            nonce: String,
            pattern: String,
            repeatCount: Int,
            plaintextSHA256: String,
            payloadSHA256: String
        )
    ) throws {
        let plaintext = String(repeating: vector.pattern, count: vector.repeatCount)
        #expect(Hex.encode(SHA256.hash(data: Data(plaintext.utf8))) == vector.plaintextSHA256)
        let key = ConversationKey(rawRepresentation: try bytes(vector.conversationKey))
        let payload = try key.seal(plaintext, nonce: try bytes(vector.nonce))
        #expect(Hex.encode(SHA256.hash(data: Data(payload.utf8))) == vector.payloadSHA256)
        #expect(try key.open(payload) == plaintext)
    }

    @Test(arguments: NIP44Vectors.invalidPlaintextLengths)
    func refusesTextOfAnInvalidLength(length: Int) throws {
        let key = ConversationKey(rawRepresentation: try bytes(NIP44Vectors.messageKeysConversationKey))
        #expect(throws: NostrError.invalidPlaintextLength) {
            try key.seal(String(repeating: "a", count: length))
        }
    }

    /// Text sealed by nostr-tools with NIP-44's six-byte length opens under the default limits, and seals to the same
    /// payload once the sealing limit allows it.
    @Test(arguments: NIP44ExtendedLengthVectors.longMessages)
    func opensAndSealsTextWithTheSixByteLength(
        vector: (
            conversationKey: String,
            nonce: String,
            pattern: String,
            repeatCount: Int,
            plaintextSHA256: String,
            payloadSHA256: String
        )
    ) throws {
        let plaintext = String(repeating: vector.pattern, count: vector.repeatCount)
        #expect(Hex.encode(SHA256.hash(data: Data(plaintext.utf8))) == vector.plaintextSHA256)
        let raw = try bytes(vector.conversationKey)
        let sealing = ConversationKey(rawRepresentation: raw, limits: .init(maximumSealedLength: 100_000))
        let payload = try sealing.seal(plaintext, nonce: try bytes(vector.nonce))
        #expect(Hex.encode(SHA256.hash(data: Data(payload.utf8))) == vector.payloadSHA256)
        #expect(try ConversationKey(rawRepresentation: raw).open(payload) == plaintext)
    }

    @Test func sealsTheTwoByteLengthUpTo65535Bytes() throws {
        let key = ConversationKey(rawRepresentation: try bytes(NIP44Vectors.messageKeysConversationKey))
        let longest = try key.seal(String(repeating: "a", count: 65_535), nonce: Data(count: 32))
        let opened = try #require(Data(base64Encoded: longest))
        #expect(opened.count == 65 + 2 + 65_536)
        #expect(throws: NostrError.invalidPlaintextLength) {
            try key.seal(String(repeating: "a", count: 65_536))
        }
    }

    @Test func refusesTextLongerThanItsOpeningLimit() throws {
        let raw = try bytes(NIP44Vectors.messageKeysConversationKey)
        let sealing = ConversationKey(rawRepresentation: raw, limits: .init(maximumSealedLength: 75_000))
        let payload = try sealing.seal(String(repeating: "a", count: 75_000))

        let atTheLimit = ConversationKey(rawRepresentation: raw, limits: .init(maximumOpenedLength: 75_000))
        #expect(try atTheLimit.open(payload).utf8.count == 75_000)
        // Below the limit, in the same padding step: its size passes, and its length doesn't.
        let sameStep = ConversationKey(rawRepresentation: raw, limits: .init(maximumOpenedLength: 70_000))
        #expect(throws: NostrError.invalidPlaintextLength) { try sameStep.open(payload) }
        // Too large for the limit before it's decoded.
        let twoByte = ConversationKey(rawRepresentation: raw, limits: .init(maximumOpenedLength: 65_535))
        #expect(throws: NostrError.invalidPlaintextLength) { try twoByte.open(payload) }
        #expect(throws: NostrError.invalidPlaintextLength) {
            try twoByte.open(String(repeating: "A", count: 87_476))
        }
    }

    /// Padding sealed as it is, so its MAC holds and only the length before the text is wrong.
    @Test func refusesASixByteLengthThatTheTwoByteOneCarriesOrThatDisagreesWithThePadding() throws {
        let key = ConversationKey(rawRepresentation: try bytes(NIP44Vectors.messageKeysConversationKey))
        let nonce = Data(count: 32)
        let hello = Data("hello".utf8) + Data(count: 27)
        #expect(try key.open(key.seal(padded: Data([0, 5]) + hello, nonce: nonce)) == "hello")

        let sixByteForShortText = Data([0, 0, 0, 0, 0, 5]) + hello
        let longText = Data(repeating: 0x61, count: 65_536)
        let longerThanItsPadding = Data([0, 0, 0, 1, 0, 1]) + longText
        let noLength = Data([0, 0, 0, 0, 0, 0]) + hello
        for padded in [sixByteForShortText, longerThanItsPadding, noLength] {
            #expect(throws: NostrError.invalidPadding) { try key.open(key.seal(padded: padded, nonce: nonce)) }
        }
        let sixByte = Data([0, 0, 0, 1, 0, 0]) + longText
        #expect(try key.open(key.seal(padded: sixByte, nonce: nonce)).utf8.count == 65_536)
    }

    @Test func limitsStayWithinWhatTheLengthsCarry() {
        let limits = ConversationKey.Limits(maximumSealedLength: 0, maximumOpenedLength: .max)
        #expect(limits.maximumSealedLength == 1)
        #expect(limits.maximumOpenedLength == 4_294_967_295)
        #expect(ConversationKey.Limits() == .init(maximumSealedLength: 65_535, maximumOpenedLength: 1_048_576))
    }

    @Test(arguments: NIP44Vectors.invalidConversationKeys)
    func refusesKeysThatCantAgree(vector: (sec1: String, pub2: String, note: String)) {
        #expect(throws: NostrError.invalidKey, "\(vector.note)") {
            try ConversationKey(
                privateKey: PrivateKey(hexEncoded: vector.sec1),
                publicKey: PublicKey(hexEncoded: vector.pub2)
            )
        }
    }

    @Test(arguments: NIP44Vectors.invalidPayloads)
    func refusesThePublishedInvalidPayloads(vector: (conversationKey: String, payload: String, note: String)) throws {
        let key = ConversationKey(rawRepresentation: try bytes(vector.conversationKey))
        #expect(throws: NostrError.self, "\(vector.note)") {
            try key.open(vector.payload)
        }
    }

    @Test func eachInvalidPayloadFailsForItsOwnReason() throws {
        let vectors = NIP44Vectors.invalidPayloads
        func error(_ index: Int) throws -> NostrError? {
            let key = ConversationKey(rawRepresentation: try bytes(vectors[index].conversationKey))
            do {
                _ = try key.open(vectors[index].payload)
                return nil
            } catch {
                return error
            }
        }
        #expect(try error(0) == .unsupportedVersion)
        #expect(try error(1) == .unsupportedVersion)
        #expect(try error(2) == .malformedPayload)
        #expect(try error(3) == .authenticationFailed)
        #expect(try error(5) == .invalidPadding)
        #expect(try error(8) == .malformedPayload)
        #expect(try error(9) == .malformedPayload)
    }

    @Test func eachSealIsDifferent() throws {
        let key = try ConversationKey(privateKey: alice, publicKey: bob.publicKey)
        let first = try key.seal("hello")
        let second = try key.seal("hello")
        #expect(first != second)
        #expect(try key.open(first) == "hello")
        #expect(try key.open(second) == "hello")
    }

    @Test func anotherConversationCantOpenIt() throws {
        let payload = try ConversationKey(privateKey: alice, publicKey: bob.publicKey).seal("hello")
        let stranger = try ConversationKey(privateKey: PrivateKey(), publicKey: alice.publicKey)
        #expect(throws: NostrError.authenticationFailed) {
            try stranger.open(payload)
        }
    }

    @Test func theKeyNeverShowsItself() throws {
        let key = try ConversationKey(privateKey: alice, publicKey: bob.publicKey)
        var dumped = ""
        dump(key, to: &dumped)
        for text in ["\(key)", String(reflecting: key), dumped] {
            #expect(!text.contains(Hex.encode(key.rawRepresentation)))
        }
    }

    /// ChaCha20 on its own, against RFC 8439 section 2.4.2: block 1 onwards encrypts the sunscreen text.
    @Test func chaCha20MatchesRFC8439() throws {
        let cipher = ChaCha20(key: Data(0..<32), nonce: try bytes("000000000000004a00000000"))
        let text = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, "
            + "sunscreen would be it."
        let expected = "6e2e359a2568f98041ba0728dd0d6981e97e7aec1d4360c20a27afccfd9fae0b"
            + "f91b65c5524733ab8f593dabcd62b3571639d624e65152ab8f530c359f0861d8"
            + "07ca0dbf500d6a6156a38e088a22b65e52bc514d16ccf806818ce91ab7793736"
            + "5af90bbf74a35be6b40b8eedf2785e42874d"
        #expect(Hex.encode(cipher.apply(to: Data(text.utf8), counter: 1)) == expected)
    }
}

// swiftlint:enable large_tuple
