import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import NamusKitWire
import Testing

/// A key kept in memory, behind the signer seam: the suite's NIP-01 and NIP-44 vectors, signed, sealed and opened
/// through ``LocalSigner``, and the conversation keys it keeps.
@Suite(.timeLimit(.minutes(1)))
struct LocalSignerTests {
    // MARK: Signing (NIP-01)

    /// NIP-19's sample key signing EventTests' note, whose ID was computed independently.
    @Test func signsAnEventWithThePublishedID() async throws {
        let key = try PrivateKey(hexEncoded: EventTests.sampleKey)
        let signer = LocalSigner(key)
        let note = UnsignedEvent(author: signer.publicKey, kind: .textNote, content: "hello", createdAt: fixedNow)

        let event = try await signer.sign(note)

        #expect(signer.publicKey.hexEncodedString() == EventTests.samplePublicKey)
        #expect(event.id.hexEncodedString() == "eeaf6019d3539958822e623fa80fea5459003a6d9bfbf79014b01fd9bb11d46b")
        #expect(event.unsignedEvent == note)
        #expect(try Event(parsing: Data(event.jsonText.utf8)) == event)
    }

    /// The events signed outside this kit, signed again by the keys the same seeds make: the same IDs.
    @Test(arguments: [EventsSignedElsewhereTests.textNote, EventsSignedElsewhereTests.followList])
    func signsTheEventsSignedElsewhereWithTheirIDs(json: String) async throws {
        let original = try Event(parsing: Data(json.utf8))
        let seed = original.author == PrivateKey(testSeed: "alice").publicKey ? "alice" : "bob"
        let signer = LocalSigner(PrivateKey(testSeed: seed))

        let event = try await signer.sign(original.unsignedEvent)

        #expect(event.id == original.id)
        #expect(event.author == original.author)
    }

    @Test func refusesToSignAnotherAuthorsEvent() async throws {
        let theirs = UnsignedEvent(author: bob.publicKey, kind: .textNote, content: "hello", createdAt: fixedNow)
        await #expect(throws: SignerError.malformed(.authorMismatch)) {
            try await LocalSigner(alice).sign(theirs)
        }
    }

    // MARK: Sealing and opening (NIP-44 version 2)

    /// Both ways round: each side opens the published payload, and what one side seals the other opens.
    @Test(arguments: NIP44Vectors.encryptDecrypt)
    func sealsAndOpensThePublishedPayloads(
        // The published vectors are tuples, as NIP44Vectors keeps them.
        // swiftlint:disable:next large_tuple
        vector: (sec1: String, sec2: String, conversationKey: String, nonce: String, plaintext: String, payload: String)
    ) async throws {
        let first = LocalSigner(try PrivateKey(hexEncoded: vector.sec1))
        let second = LocalSigner(try PrivateKey(hexEncoded: vector.sec2))

        #expect(try await second.open(vector.payload, from: first.publicKey) == vector.plaintext)
        #expect(try await first.open(vector.payload, from: second.publicKey) == vector.plaintext)
        let sealed = try await first.seal(vector.plaintext, for: second.publicKey)
        #expect(try await second.open(sealed, from: first.publicKey) == vector.plaintext)
    }

    @Test(arguments: NIP44Vectors.invalidPlaintextLengths)
    func refusesTextOfAnInvalidLength(length: Int) async {
        await #expect(throws: SignerError.malformed(.invalidPlaintextLength)) {
            try await LocalSigner(alice).seal(String(repeating: "a", count: length), for: bob.publicKey)
        }
    }

    @Test func opensOnlyWhatWasSealedBetweenItsKeyAndThePeer() async throws {
        let sealed = try await LocalSigner(alice).seal("hello", for: bob.publicKey)

        #expect(try await LocalSigner(bob).open(sealed, from: alice.publicKey) == "hello")
        await #expect(throws: SignerError.malformed(.authenticationFailed)) {
            try await LocalSigner(alice).open(sealed, from: alice.publicKey)
        }
    }

    @Test func refusesAPayloadThatWasChanged() async throws {
        var payload = Array(try await LocalSigner(alice).seal("hello", for: bob.publicKey))
        payload[40] = payload[40] == "A" ? "B" : "A"
        await #expect(throws: SignerError.malformed(.authenticationFailed)) {
            try await LocalSigner(bob).open(String(payload), from: alice.publicKey)
        }
    }

    @Test func sealsLongerTextWithinRaisedLimits() async throws {
        let limits = ConversationKey.Limits(maximumSealedLength: 100_000)
        let text = String(repeating: "a", count: 70_000)

        let sealed = try await LocalSigner(alice, limits: limits).seal(text, for: bob.publicKey)

        #expect(try await LocalSigner(bob).open(sealed, from: alice.publicKey) == text)
        await #expect(throws: SignerError.malformed(.invalidPlaintextLength)) {
            try await LocalSigner(alice).seal(text, for: bob.publicKey)
        }
    }

    // MARK: Conversation keys

    @Test(arguments: NIP44Vectors.conversationKeys)
    // swiftlint:disable:next large_tuple
    func derivesThePublishedConversationKey(vector: (sec1: String, pub2: String, conversationKey: String)) throws {
        let signer = LocalSigner(try PrivateKey(hexEncoded: vector.sec1))
        let key = try signer.conversationKey(with: PublicKey(hexEncoded: vector.pub2))
        #expect(Hex.encode(key.rawRepresentation) == vector.conversationKey)
    }

    @Test func derivesTheConversationKeyConversationKeyAgrees() throws {
        let derived = try LocalSigner(alice).conversationKey(with: bob.publicKey)
        let agreed = try ConversationKey(privateKey: alice, publicKey: bob.publicKey)
        #expect(derived.rawRepresentation == agreed.rawRepresentation)
        #expect(derived.limits == agreed.limits)
    }

    @Test func keepsAtMostItsBoundOfConversationKeysAndTheRecentlyUsedOnes() async throws {
        let signer = LocalSigner(alice)
        let bound = LocalSigner.cachedPeerLimit
        let peers = (0...bound).map { _ in PrivateKey().publicKey }

        _ = try await signer.seal("first", for: peers[0])
        for peer in peers.dropFirst().dropLast() {
            _ = try await signer.seal("hello", for: peer)
        }
        _ = try await signer.seal("again", for: peers[0])
        #expect(signer.cachedPeers.count == bound)

        _ = try await signer.seal("one more", for: peers[bound])
        #expect(signer.cachedPeers.count == bound)
        #expect(signer.cachedPeers.contains(peers[0]))
        #expect(signer.cachedPeers.contains(peers[bound]))
        #expect(!signer.cachedPeers.contains(peers[1]))
    }

    @Test func copiesShareTheirConversationKeys() async throws {
        let signer = LocalSigner(alice)
        let copy = signer
        _ = try await copy.seal("hello", for: bob.publicKey)
        #expect(signer.cachedPeers == [bob.publicKey])
    }

    // MARK: Privacy

    @Test func theSignerNeverShowsItsKeys() throws {
        let signer = LocalSigner(alice)
        let conversationKey = try signer.conversationKey(with: bob.publicKey)
        var dumped = ""
        dump(signer, to: &dumped)

        for text in ["\(signer)", String(reflecting: signer), dumped] {
            #expect(!text.contains(Hex.encode(alice.rawRepresentation)))
            #expect(!text.contains(Hex.encode(conversationKey.rawRepresentation)))
        }
        #expect("\(signer)" == "LocalSigner(redacted)")
    }
}
