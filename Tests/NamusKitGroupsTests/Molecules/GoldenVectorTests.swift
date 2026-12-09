import Foundation
@testable import NamusKitGroups
import NamusKitIdentity
import NamusKitWire
import Testing

/// Fixed bytes that pin the data formats DataFormats.md describes, so another implementation can check itself against
/// them. Signatures are random, so records are pinned by decoding fixed bytes, and by the identifiers and commitments
/// derived from them.
struct GoldenVectorTests {
    /// `count` copies of the byte written as two hexadecimal digits.
    func repeated(_ byte: String, _ count: Int) -> String {
        String(repeating: byte, count: count)
    }

    /// The bytes of `hex`.
    func bytes(_ hex: String) throws -> Data {
        try Hex.decode(hex)
    }

    @Test("A leave record decodes field by field, and its identifier is fixed")
    func decodesALeaveRecord() throws {
        let record = try RecordFormat.decode(bytes(
            "01" + repeated("11", 64)
                + "0120" + repeated("22", 32) // group
                + "0220" + repeated("33", 32) // parents
                + "0320" + repeated("44", 32) // author
                + "0408" + "00000000000007d0" // date: 2,000 milliseconds
                + "050106" // kind: leave
        ))

        #expect(record.groupID.rawRepresentation == Data(repeating: 0x22, count: 32))
        #expect(record.parents.map(\.rawRepresentation) == [Data(repeating: 0x33, count: 32)])
        #expect(record.author.rawRepresentation == Data(repeating: 0x44, count: 32))
        #expect(record.milliseconds == 2_000)
        #expect(record.body == .leave)
        #expect(record.id.rawRepresentation == (try bytes(
            "c1f2e0b074bfed8c4759cbd3bddd5ced20bd8d95879a6b38d96b61ae8fa4f79e"
        )))
    }

    @Test("A key commitment and a key identifier are fixed for a fixed key")
    func derivesFromAKey() throws {
        let key = try SecretKey(rawRepresentation: bytes(repeated("55", 32)))
        let groupID = try GroupID(rawRepresentation: bytes(repeated("22", 32)))

        #expect(KeyCommitment.make(to: key, groupID: groupID, epoch: 3) == (try bytes(
            "2fc2570529a846a21d5e111338fe16f1a6ca16485857260e2091ca057777636d"
        )))
        #expect(KeyID(of: key).rawRepresentation == (try bytes("37f2e87ca1fc18ff63e64e0bcdc3d687")))
    }

    @Test("A message header is its version, group, epoch and key identifier")
    func writesAMessageHeader() throws {
        let groupID = try GroupID(rawRepresentation: bytes(repeated("22", 32)))
        let keyID = try #require(KeyID(rawRepresentation: bytes(repeated("77", 16))))
        let expected = try bytes("01" + repeated("22", 32) + "0000000000000003" + repeated("77", 16))

        #expect(MessageFormat.header(groupID: groupID, epoch: 3, keyID: keyID).bytes == expected)
    }

    @Test("A delivery's contents encode to fixed bytes and read back")
    func encodesDeliveryContents() throws {
        let expected = try bytes(
            "01" + repeated("22", 32)
                + "01" + "02aabb" // one record of two bytes
                + "01" + repeated("33", 32) + repeated("55", 32) // one key
        )
        let rotation = try #require(RecordID(rawRepresentation: bytes(repeated("33", 32))))
        let contents = DeliveryFormat.Contents(
            groupID: try GroupID(rawRepresentation: bytes(repeated("22", 32))),
            records: [Data([0xAA, 0xBB])],
            keys: [EpochKey(rotation: rotation, key: try SecretKey(rawRepresentation: bytes(repeated("55", 32))))]
        )

        #expect(DeliveryFormat.encode(contents) == expected)
        let read = try DeliveryFormat.decode(expected)
        #expect(read.records == [Data([0xAA, 0xBB])])
        #expect(read.keys.map(\.rotation) == [rotation])
    }

    @Test("A stored key ring encodes to fixed bytes and reads back")
    func encodesAKeyRing() throws {
        let rotation = try #require(RecordID(rawRepresentation: bytes(repeated("33", 32))))
        let dropped = try #require(RecordID(rawRepresentation: bytes(repeated("66", 32))))
        let droppedKey = SecretKey()
        var ring = KeyRing()
        ring.insert(try SecretKey(rawRepresentation: bytes(repeated("55", 32))), for: rotation)
        ring.insert(droppedKey, for: dropped)
        ring.learn([rotation], at: 1_800_000_000_000)
        ring.retain([rotation])
        let expected = try bytes(
            "01" // envelope version
                + "01" + repeated("33", 32) + repeated("55", 32) // held keys
                + "00" // waiting keys
                + "01" + repeated("33", 32) + "000001a3185c5000" // learned
                + "01" + repeated("66", 32) + Hex.encode(KeyID(of: droppedKey).rawRepresentation)
        )

        #expect(StoredGroup.encode(ring) == expected)
        #expect(try StoredGroup.decodeKeyRing(expected) == ring)
    }
}
