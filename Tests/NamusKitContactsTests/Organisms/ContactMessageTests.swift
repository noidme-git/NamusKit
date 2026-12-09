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
        let message = try await ada.store.makeRequest(to: bob.publicIdentity)
        await #expect(throws: ContactsError.authenticationFailed) {
            try await carol.store.receive(message.data)
        }
    }

    @Test("The sender is whoever sealed the message, and only they can say what it says")
    func senderIsWhoSealed() async throws {
        let eve = Identity()
        let records = MessageForge.requestRecords(date: clock.now)
        let sealed = try MessageForge.sealedRecords(records, from: eve, to: bob.publicIdentity)
        #expect(try await bob.store.receive(sealed).receivedRequest?.id == eve.fingerprint)
    }

    @Test("A message sealed for another purpose doesn't open as a contacts message")
    func otherAssociatedData() async throws {
        let records = MessageForge.requestRecords(date: clock.now)
        let sealed = try MessageForge.sealedRecords(
            records,
            from: ada.identity,
            to: bob.publicIdentity,
            associatedData: Data("chat-message-v1".utf8)
        )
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

    @Test("Data sealed without a sender doesn't open as a message")
    func anonymousSeal() async throws {
        let sealed = try bob.publicIdentity.agreementKey.seal(
            RecordFields.encode(MessageForge.requestRecords(date: clock.now)),
            authenticating: MessageContent.associatedData
        )
        await #expect(throws: ContactsError.authenticationFailed) {
            try await bob.store.receive(sealed)
        }
    }

    @Test("Sealed bytes that aren't records are malformed")
    func notRecords() async throws {
        let sealed = try ada.identity.seal(
            Data([0x80]),
            to: bob.publicIdentity,
            authenticating: MessageContent.associatedData
        )
        await #expect(throws: ContactsError.malformedMessage) {
            try await bob.store.receive(sealed)
        }
    }

    @Test("A field given twice is malformed, as its value would be ambiguous")
    func repeatedField() async throws {
        let records = MessageForge.requestRecords(date: clock.now)
            + [TLVRecord(tag: MessageContent.Field.name.rawValue, value: Data("Ada".utf8)),
               TLVRecord(tag: MessageContent.Field.name.rawValue, value: Data("Eve".utf8))]
        let sealed = try MessageForge.sealedRecords(records, from: ada.identity, to: bob.publicIdentity)
        await #expect(throws: ContactsError.malformedMessage) {
            try await bob.store.receive(sealed)
        }
    }

    @Test("A copy sent before its message was made is malformed")
    func sendDateBeforeDate() async throws {
        let records = MessageForge.requestRecords(date: clock.now).map { record in
            guard record.tag == MessageContent.Field.sendDate.rawValue else { return record }
            return TLVRecord(tag: record.tag, value: RecordValue.date(clock.now.addingTimeInterval(-1)))
        }
        let sealed = try MessageForge.sealedRecords(records, from: ada.identity, to: bob.publicIdentity)
        await #expect(throws: ContactsError.malformedMessage) {
            try await bob.store.receive(sealed)
        }
    }

    @Test("A message missing a field is malformed")
    func missingField() async throws {
        let records = MessageForge.requestRecords(date: clock.now)
            .filter { $0.tag != MessageContent.Field.sendDate.rawValue }
        let sealed = try MessageForge.sealedRecords(records, from: ada.identity, to: bob.publicIdentity)
        await #expect(throws: ContactsError.malformedMessage) {
            try await bob.store.receive(sealed)
        }
    }

    @Test("A kind of message this version doesn't know comes from a newer one")
    func unknownKind() async throws {
        var records = MessageForge.requestRecords(date: clock.now)
        records[0] = TLVRecord(tag: MessageContent.Field.kind.rawValue, value: Data([9]))
        let sealed = try MessageForge.sealedRecords(records, from: ada.identity, to: bob.publicIdentity)
        await #expect(throws: ContactsError.unsupportedVersion) {
            try await bob.store.receive(sealed)
        }
    }

    @Test("Another version of the sealed format is reported as one")
    func otherFormatVersion() async throws {
        var sealed = try await ada.store.makeRequest(to: bob.publicIdentity).data
        sealed[sealed.startIndex] = 2
        await #expect(throws: ContactsError.unsupportedVersion) {
            try await bob.store.receive(sealed)
        }
    }

    @Test("Fields a newer version adds are skipped")
    func unknownFieldsAreSkipped() async throws {
        let records = MessageForge.requestRecords(date: clock.now)
            + [TLVRecord(tag: 42, value: Data("from a newer version".utf8))]
        let sealed = try MessageForge.sealedRecords(records, from: ada.identity, to: bob.publicIdentity)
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

        let records = MessageForge.requestRecords(date: clock.now)
            + [TLVRecord(tag: MessageContent.Field.name.rawValue, value: Data("\u{202E}Carol\u{200B}".utf8))]
        let sealed = try MessageForge.sealedRecords(records, from: carol.identity, to: bob.publicIdentity)
        #expect(try await bob.store.receive(sealed).receivedRequest?.profile.name == "Carol")
    }

    @Test("An invite in a request that doesn't read is dropped, and the request stands")
    func damagedInviteIsDropped() async throws {
        let records = MessageForge.requestRecords(date: clock.now)
            + [TLVRecord(tag: MessageContent.Field.invite.rawValue, value: Data("not an invite".utf8))]
        let sealed = try MessageForge.sealedRecords(records, from: ada.identity, to: bob.publicIdentity)
        let request = try #require(try await bob.store.receive(sealed).receivedRequest)
        #expect(request.invite == nil)
    }

    @Test("An invite in a request longer than any invite is dropped, and the request stands")
    func overlongInviteIsDropped() async throws {
        let tooLong = Data(count: Invite.maximumEncodedLength + 1)
        let records = MessageForge.requestRecords(date: clock.now)
            + [TLVRecord(tag: MessageContent.Field.invite.rawValue, value: tooLong)]
        let sealed = try MessageForge.sealedRecords(records, from: ada.identity, to: bob.publicIdentity)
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

    @Test("A message dated ahead of this device's clock, within the clock skew, is still taken")
    func futureDates() async throws {
        let data = try MessageForge.message(
            .request,
            from: ada.identity,
            to: bob.publicIdentity,
            date: clock.now.addingTimeInterval(24 * 60 * 60)
        )
        let request = try #require(try await bob.store.receive(data).receivedRequest)
        #expect(request.date == clock.now, "a request is dated by when it arrived")
    }

    @Test("A message dated further ahead than the clock skew is ignored")
    func postdated() async throws {
        let data = try MessageForge.message(
            .request,
            from: ada.identity,
            to: bob.publicIdentity,
            date: clock.now.addingTimeInterval(24 * 60 * 60 + 1)
        )
        #expect(try await bob.store.receive(data).ignoredReason == .postdated)
        #expect(try await bob.store.snapshot().requests.isEmpty)
    }

    @Test("A copy sent further ahead than the clock skew is ignored, though its request was made in time")
    func postdatedCopy() async throws {
        let data = try MessageForge.message(
            .request,
            from: ada.identity,
            to: bob.publicIdentity,
            date: clock.now,
            sendDate: clock.now.addingTimeInterval(2 * 24 * 60 * 60)
        )
        #expect(try await bob.store.receive(data).ignoredReason == .postdated)
    }

    @Test("A declined request dated ahead stays declined until a copy of it would be refused as expired")
    func futureDatesStayHandled() async throws {
        let data = try MessageForge.message(
            .request,
            from: ada.identity,
            to: bob.publicIdentity,
            date: clock.now.addingTimeInterval(12 * 60 * 60)
        )
        _ = try await bob.store.receive(data)
        try await bob.store.declineRequest(from: ada.id)
        clock.advance(by: 30 * 24 * 60 * 60)
        #expect(try await bob.store.receive(data).ignoredReason == .duplicate)
        clock.advance(by: 12 * 60 * 60)
        #expect(try await bob.store.receive(data).ignoredReason == .expired)
    }
}
