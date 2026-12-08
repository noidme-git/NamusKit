import Foundation
@testable import NamusKitGroups
import NamusKitIdentity
import Testing

struct MessageFormatTests {
    let sender = Identity()
    let key = SecretKey()
    let groupID: GroupID

    init() throws {
        groupID = try GroupID(rawRepresentation: Data(repeating: 0x42, count: 32))
    }

    @Test("A sealed message opens with its epoch's key, with its sender's signature over it")
    func roundTrips() throws {
        let content = Data("Saturday at ten?".utf8)
        let message = try MessageFormat.seal(content, groupID: groupID, epoch: 7, key: key, signedBy: sender)
        let header = try MessageFormat.header(of: message)
        let opened = try MessageFormat.open(message, header: header, key: key)

        #expect(header.groupID == groupID)
        #expect(header.epoch == 7)
        #expect(header.keyID == KeyID(of: key))
        #expect(header.keyID != KeyID(of: SecretKey()))
        #expect(opened.content == content)
        #expect(opened.sender == sender.fingerprint)
        #expect(sender.publicIdentity.verifyingKey.isValidSignature(opened.signature, for: opened.signedBytes))
        #expect(message.range(of: content) == nil)
    }

    @Test("An empty message seals and opens")
    func sealsEmptyContent() throws {
        let message = try MessageFormat.seal(Data(), groupID: groupID, epoch: 1, key: key, signedBy: sender)
        let header = try MessageFormat.header(of: message)
        #expect(try MessageFormat.open(message, header: header, key: key).content.isEmpty)
    }

    @Test("Moving a message to another group, epoch or key identifier, or opening it with another key, fails")
    func bindsGroupEpochAndKey() throws {
        let message = try MessageFormat.seal(Data("hi".utf8), groupID: groupID, epoch: 7, key: key, signedBy: sender)
        var otherEpoch = message
        otherEpoch[otherEpoch.startIndex + 1 + GroupID.byteCount + 7] ^= 0x01
        var otherGroup = message
        otherGroup[otherGroup.startIndex + 1] ^= 0x01
        var otherKeyID = message
        otherKeyID[otherKeyID.startIndex + MessageFormat.headerByteCount - 1] ^= 0x01

        #expect(try MessageFormat.header(of: otherEpoch).epoch == 6)
        for changed in [otherEpoch, otherGroup, otherKeyID] {
            #expect(throws: GroupsError.authenticationFailed) {
                try MessageFormat.open(changed, header: try MessageFormat.header(of: changed), key: key)
            }
        }
        #expect(throws: GroupsError.authenticationFailed) {
            try MessageFormat.open(message, header: try MessageFormat.header(of: message), key: SecretKey())
        }
    }

    @Test("Another version reads as unsupported, and a short message as damaged")
    func refusesOtherVersions() throws {
        var message = try MessageFormat.seal(Data("hi".utf8), groupID: groupID, epoch: 7, key: key, signedBy: sender)
        message[message.startIndex] = 2

        #expect(throws: GroupsError.unsupportedVersion) { try MessageFormat.header(of: message) }
        #expect(throws: GroupsError.malformedData) { try MessageFormat.header(of: Data()) }
        #expect(throws: GroupsError.malformedData) { try MessageFormat.header(of: Data([1]) + Data(count: 40)) }
    }
}

struct DeliveryFormatTests {
    let recipient = Identity()

    func sampleContents() throws -> DeliveryFormat.Contents {
        let creation = try Records.creation(by: Identity())
        let rotation = try #require(RecordID(rawRepresentation: Data(repeating: 3, count: 32)))
        return DeliveryFormat.Contents(
            groupID: creation.groupID,
            records: [creation.bytes, Data([1, 2, 3])],
            keys: [EpochKey(rotation: rotation, key: SecretKey())]
        )
    }

    @Test("A delivery opens only for its recipient, with everything it carries and who sent it")
    func roundTrips() throws {
        let contents = try sampleContents()
        let sender = Identity()
        let delivery = try DeliveryFormat.seal(contents, from: sender, to: recipient.publicIdentity)
        let opened = try DeliveryFormat.open(delivery.data, with: recipient)

        #expect(delivery.recipient == recipient.publicIdentity)
        #expect(opened.sender == sender.publicIdentity)
        #expect(opened.contents.groupID == contents.groupID)
        #expect(opened.contents.records == contents.records)
        #expect(opened.contents.keys.map(\.rotation) == contents.keys.map(\.rotation))
        #expect(opened.contents.keys.map(\.key.rawRepresentation) == contents.keys.map(\.key.rawRepresentation))
        #expect(throws: GroupsError.authenticationFailed) { try DeliveryFormat.open(delivery.data, with: Identity()) }
        #expect(throws: GroupsError.malformedData) { try DeliveryFormat.open(Data([1, 2]), with: recipient) }
    }

    @Test("Another version, extra bytes, or too many keys don't read")
    func refusesDamage() throws {
        var bytes = DeliveryFormat.encode(try sampleContents())
        #expect(throws: Never.self) { try DeliveryFormat.decode(bytes) }

        bytes.append(0)
        #expect(throws: GroupsError.malformedData) { try DeliveryFormat.decode(bytes) }
        bytes.removeLast()
        bytes[bytes.startIndex] = 9
        #expect(throws: GroupsError.unsupportedVersion) { try DeliveryFormat.decode(bytes) }

        let creation = try Records.creation(by: Identity())
        let rotation = try #require(RecordID(rawRepresentation: Data(repeating: 3, count: 32)))
        let tooMany = DeliveryFormat.Contents(
            groupID: creation.groupID,
            records: [],
            keys: Array(
                repeating: EpochKey(rotation: rotation, key: SecretKey()),
                count: DeliveryFormat.maximumKeyCount + 1
            )
        )
        #expect(throws: GroupsError.malformedData) { try DeliveryFormat.decode(DeliveryFormat.encode(tooMany)) }
    }
}

struct StoredGroupTests {
    let creator = Identity()

    @Test("A history reads back from its file with its records in order, and those still waiting")
    func historyRoundTrips() throws {
        let creation = try Records.creation(by: creator)
        let rename = try Records.make(.rename("A"), by: creator, after: [creation], at: 2_000)
        let missing = try Records.make(.rename("B"), by: creator, after: [rename], at: 3_000)
        let waiting = try Records.make(.rename("C"), by: creator, after: [missing], at: 4_000)
        var original = try history(of: [creation, rename])
        original.insert([waiting], waitingLimit: .records(10))

        let read = try StoredGroup.decodeHistory(
            StoredGroup.encode(original),
            groupID: creation.groupID,
            waitingLimit: .records(10)
        )

        #expect(read.order == original.order)
        #expect(read.pending.map(\.id) == [waiting.id])
        let otherGroup = try GroupID(rawRepresentation: Data(count: 32))
        #expect(throws: GroupsError.malformedStoredData) {
            try StoredGroup.decodeHistory(StoredGroup.encode(original), groupID: otherGroup, waitingLimit: .records(10))
        }
        #expect(throws: GroupsError.malformedStoredData) {
            try StoredGroup.decodeHistory(Data([1, 2, 3]), groupID: creation.groupID, waitingLimit: .records(10))
        }
        #expect(throws: GroupsError.unsupportedVersion) {
            try StoredGroup.decodeHistory(Data([9]), groupID: creation.groupID, waitingLimit: .records(10))
        }
    }

    @Test("A key ring reads back from its secret: held and waiting keys, learning dates and dropped keys")
    func keyRingRoundTrips() throws {
        let first = try #require(RecordID(rawRepresentation: Data(repeating: 1, count: 32)))
        let second = try #require(RecordID(rawRepresentation: Data(repeating: 2, count: 32)))
        let third = try #require(RecordID(rawRepresentation: Data(repeating: 3, count: 32)))
        var ring = KeyRing()
        let key = SecretKey()
        let droppedKey = SecretKey()
        ring.insert(key, for: first)
        ring.insert(droppedKey, for: third)
        ring.learn([first, third], at: 5_000)
        ring.retain([first])
        ring.receive(SecretKey(), for: second, maximumPendingCount: 5)

        let read = try StoredGroup.decodeKeyRing(StoredGroup.encode(ring))

        #expect(read == ring)
        #expect(read.key(for: first)?.rawRepresentation == key.rawRepresentation)
        #expect(read.key(for: third) == nil)
        #expect(read.hasDropped(KeyID(of: droppedKey)))
        #expect(read.learned == [first: 5_000, third: 5_000])
        #expect(read.pending.map(\.rotation) == [second])
        #expect(throws: GroupsError.unsupportedVersion) { try StoredGroup.decodeKeyRing(Data([2, 0, 0])) }
        #expect(throws: GroupsError.malformedStoredData) { try StoredGroup.decodeKeyRing(Data([1, 5])) }
    }
}
