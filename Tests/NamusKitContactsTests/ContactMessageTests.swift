import Foundation
@testable import NamusKitContacts
import NamusKitIdentity
import NamusKitWire
import Testing

/// How receiving treats messages that weren't made for this store the way a store makes them.
struct ContactMessageTests {
    let clock = TestClock()
    let ada: Device
    let bob: Device
    let carol: Device

    init() {
        ada = Device("Ada", clock: clock)
        bob = Device("Bob", clock: clock)
        carol = Device("Carol", clock: clock)
    }

    @Test("A message sealed to someone else doesn't open")
    func sealedToSomeoneElse() async throws {
        let message = try await ada.store.sendRequest(to: bob.publicIdentity)
        await #expect(throws: ContactsError.authenticationFailed) {
            try await carol.store.receive(message.data)
        }
    }

    @Test("A message passed on, re-sealed to someone else, is refused: it names its first recipient")
    func forwardedMessages() async throws {
        let records = MessageForge.requestRecords(from: ada.identity, to: bob.publicIdentity, date: clock.now)
        let forwarded = try MessageForge.sealedRecords(records, signedBy: ada.identity, to: carol.publicIdentity)
        await #expect(throws: ContactsError.authenticationFailed) {
            try await carol.store.receive(forwarded)
        }
    }

    @Test("A message naming one sender but signed by another is refused")
    func borrowedSender() async throws {
        let eve = Identity()
        let records = MessageForge.requestRecords(from: ada.identity, to: bob.publicIdentity, date: clock.now)
        let forged = try MessageForge.sealedRecords(records, signedBy: eve, to: bob.publicIdentity)
        await #expect(throws: ContactsError.authenticationFailed) {
            try await bob.store.receive(forged)
        }
    }

    @Test("A message sealed for another purpose doesn't open as a contacts message")
    func otherAssociatedData() async throws {
        let records = MessageForge.requestRecords(from: ada.identity, to: bob.publicIdentity, date: clock.now)
        let signed = try MessageContent.format.encode(records, signedWith: ada.identity.signingKey)
        let sealed = try bob.publicIdentity.agreementKey.seal(signed, authenticating: Data("chat-message-v1".utf8))
        await #expect(throws: ContactsError.authenticationFailed) {
            try await bob.store.receive(sealed)
        }
    }

    @Test("Bytes too short to be sealed are malformed")
    func tooShort() async {
        await #expect(throws: ContactsError.malformedMessage) {
            try await bob.store.receive(Data([1, 2, 3]))
        }
    }

    @Test("A message longer than any contacts message is refused before it's opened")
    func tooLong() async {
        await #expect(throws: ContactsError.malformedMessage) {
            try await bob.store.receive(Data(count: MessageContent.maximumSealedLength + 1))
        }
    }

    @Test("Sealed bytes that aren't signed records are malformed")
    func notSignedRecords() async throws {
        let sealed = try bob.publicIdentity.agreementKey.seal(
            Data("hello".utf8),
            authenticating: MessageContent.associatedData
        )
        await #expect(throws: ContactsError.malformedMessage) {
            try await bob.store.receive(sealed)
        }
    }

    @Test("A message missing a field is malformed")
    func missingField() async throws {
        let records = MessageForge.requestRecords(from: ada.identity, to: bob.publicIdentity, date: clock.now)
            .filter { $0.tag != MessageContent.Field.date.rawValue }
        let sealed = try MessageForge.sealedRecords(records, signedBy: ada.identity, to: bob.publicIdentity)
        await #expect(throws: ContactsError.malformedMessage) {
            try await bob.store.receive(sealed)
        }
    }

    @Test("A kind of message this version doesn't know comes from a newer one")
    func unknownKind() async throws {
        var records = MessageForge.requestRecords(from: ada.identity, to: bob.publicIdentity, date: clock.now)
        records[0] = TLVRecord(tag: MessageContent.Field.kind.rawValue, value: Data([9]))
        let sealed = try MessageForge.sealedRecords(records, signedBy: ada.identity, to: bob.publicIdentity)
        await #expect(throws: ContactsError.unsupportedVersion) {
            try await bob.store.receive(sealed)
        }
    }

    @Test("Another format version inside the seal is reported as one")
    func otherFormatVersion() async throws {
        let records = MessageForge.requestRecords(from: ada.identity, to: bob.publicIdentity, date: clock.now)
        var signed = try MessageContent.format.encode(records, signedWith: ada.identity.signingKey)
        signed[signed.startIndex] = 2
        let sealed = try bob.publicIdentity.agreementKey.seal(signed, authenticating: MessageContent.associatedData)
        await #expect(throws: ContactsError.unsupportedVersion) {
            try await bob.store.receive(sealed)
        }
    }

    @Test("Fields a newer version adds are skipped")
    func unknownFieldsAreSkipped() async throws {
        let records = MessageForge.requestRecords(from: ada.identity, to: bob.publicIdentity, date: clock.now)
            + [TLVRecord(tag: 42, value: Data("from a newer version".utf8))]
        let sealed = try MessageForge.sealedRecords(records, signedBy: ada.identity, to: bob.publicIdentity)
        #expect(try await bob.store.receive(sealed).receivedRequest?.id == ada.id)
    }

    @Test("A name in a message is cleaned when it's read")
    func namesAreCleaned() async throws {
        let data = try MessageForge.message(
            .request,
            from: ada.identity,
            to: bob.publicIdentity,
            date: clock.now,
            profile: Profile(name: "Ada")
        )
        #expect(try await bob.store.receive(data).receivedRequest?.profile.name == "Ada")

        let records = MessageForge.requestRecords(from: carol.identity, to: bob.publicIdentity, date: clock.now)
            + [TLVRecord(tag: MessageContent.Field.name.rawValue, value: Data("\u{202E}Carol\u{200B}".utf8))]
        let sealed = try MessageForge.sealedRecords(records, signedBy: carol.identity, to: bob.publicIdentity)
        #expect(try await bob.store.receive(sealed).receivedRequest?.profile.name == "Carol")
    }

    @Test("An invite in a request that doesn't read is dropped, and the request stands")
    func damagedInviteIsDropped() async throws {
        let records = MessageForge.requestRecords(from: ada.identity, to: bob.publicIdentity, date: clock.now)
            + [TLVRecord(tag: MessageContent.Field.invite.rawValue, value: Data("not an invite".utf8))]
        let sealed = try MessageForge.sealedRecords(records, signedBy: ada.identity, to: bob.publicIdentity)
        let request = try #require(try await bob.store.receive(sealed).receivedRequest)
        #expect(request.invite == nil)
    }

    @Test("Request identifiers are only unique per sender, so nobody can take another's to have it dropped")
    func identifiersArePerSender() async throws {
        let shared = UUID()
        let fromCarol = try MessageForge.message(
            .request,
            from: carol.identity,
            to: bob.publicIdentity,
            requestID: shared,
            date: clock.now
        )
        let fromAda = try MessageForge.message(
            .request,
            from: ada.identity,
            to: bob.publicIdentity,
            requestID: shared,
            date: clock.now
        )
        #expect(try await bob.store.receive(fromCarol).receivedRequest?.id == carol.id)
        #expect(try await bob.store.receive(fromAda).receivedRequest?.id == ada.id)
    }

    @Test("A message dated ahead of this device's clock is still taken")
    func futureDates() async throws {
        let data = try MessageForge.message(
            .request,
            from: ada.identity,
            to: bob.publicIdentity,
            date: clock.now.addingTimeInterval(3_600)
        )
        let request = try #require(try await bob.store.receive(data).receivedRequest)
        #expect(request.date == clock.now, "a request is dated by when it arrived")
    }
}
