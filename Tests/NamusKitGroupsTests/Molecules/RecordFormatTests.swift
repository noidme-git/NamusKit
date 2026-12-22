import Foundation
@testable import NamusKitGroups
import NamusKitIdentity
import NamusKitWire
import Testing

struct RecordFormatTests {
    let creator = Identity()

    @Test("Every kind of record reads back as it was made, and its author's signature checks out")
    func roundTrips() throws {
        let other = newMember()
        let creation = try Records.creation(by: creator, name: "Trip", others: [other.member], milliseconds: 1_234)
        let bodies: [Record.Body] = [
            .add(Identity().publicIdentity, .admin),
            .remove(other.member.id),
            .promote(other.member.id),
            .demote(other.member.id),
            .leave,
            .rename("Weekend trip"),
            .rotateKey(epoch: 2, commitment: Data(repeating: 9, count: KeyCommitment.byteCount)),
            .unknown(kind: 200)
        ]

        for body in bodies {
            let record = try Records.make(body, by: creator, after: [creation], at: 5_678)
            let read = try RecordFormat.decode(record.bytes)

            #expect(read.id == record.id)
            #expect(read.body == body)
            #expect(read.groupID == creation.groupID)
            #expect(read.parents == [creation.id])
            #expect(read.author == creator.fingerprint)
            #expect(read.milliseconds == 5_678)
            #expect(read.isSigned(by: creator.publicIdentity))
            #expect(!read.isSigned(by: other.identity.publicIdentity))
        }
    }

    @Test("A creation names no group and no parents, and its identifier is its group's")
    func creationIsItsOwnGroup() throws {
        let creation = try Records.creation(by: creator, others: [newMember().member])
        let read = try RecordFormat.decode(creation.bytes)

        #expect(read.parents.isEmpty)
        #expect(RecordID(read.groupID) == read.id)
        #expect(read.embeddedAuthorIdentity == creator.publicIdentity)
        #expect(read.isSigned(by: creator.publicIdentity))
    }

    @Test("A record's identifier covers its signature: the same change signed twice is two records")
    func identifierCoversSignature() throws {
        let creation = try Records.creation(by: creator)
        let record = try Records.make(.rename("A"), by: creator, after: [creation], at: 2_000)
        var resigned = record.bytes
        resigned.replaceSubrange(
            1 ..< 1 + RecordFormat.signatureByteCount,
            with: Data(repeating: 0xAB, count: RecordFormat.signatureByteCount)
        )

        #expect(RecordFormat.identifier(of: record.bytes) == record.id)
        #expect(RecordFormat.identifier(of: resigned) != record.id)
        #expect(try RecordFormat.decode(resigned).signedBytes == record.signedBytes)
    }

    @Test("A changed byte breaks the signature or the record")
    func detectsTampering() throws {
        let creation = try Records.creation(by: creator)
        let record = try Records.make(.rename("Climbing"), by: creator, after: [creation], at: 2_000)

        for index in stride(from: 1 + RecordFormat.signatureByteCount, to: record.bytes.count, by: 3) {
            var bytes = record.bytes
            bytes[index] ^= 0x01
            guard let changed = try? RecordFormat.decode(bytes) else { continue }
            #expect(!changed.isSigned(by: creator.publicIdentity))
        }
    }

    @Test("Another format version reads as unsupported, not as damage")
    func refusesOtherVersions() throws {
        let creation = try Records.creation(by: creator)
        var bytes = creation.bytes
        bytes[0] = 2

        #expect(throws: GroupsError.unsupportedVersion) { try RecordFormat.decode(bytes) }
        #expect(throws: GroupsError.malformedData) { try RecordFormat.decode(Data([1, 2, 3])) }
    }

    @Test("A field given twice makes the record unreadable")
    func refusesRepeatedFields() throws {
        let creation = try Records.creation(by: creator)
        let fields = [
            TLVRecord(tag: RecordFormat.Field.groupID.rawValue, value: creation.groupID.rawRepresentation),
            TLVRecord(tag: RecordFormat.Field.parents.rawValue, value: creation.id.rawRepresentation),
            TLVRecord(tag: RecordFormat.Field.author.rawValue, value: creator.fingerprint.rawRepresentation),
            TLVRecord(tag: RecordFormat.Field.date.rawValue, value: RecordFormat.bigEndian(Int64(2_000))),
            TLVRecord(tag: RecordFormat.Field.kind.rawValue, value: Data([RecordFormat.Kind.leave.rawValue])),
            TLVRecord(tag: RecordFormat.Field.kind.rawValue, value: Data([RecordFormat.Kind.leave.rawValue]))
        ]
        let bytes = try Records.signedBytes(fields, by: creator)

        #expect(throws: GroupsError.malformedData) { try RecordFormat.decode(bytes) }
    }

    @Test("A tag appears at most once, even one no reader knows, so readers of every version agree on a record")
    func refusesRepeatedUnknownFields() throws {
        let creation = try Records.creation(by: creator)
        let fields = [
            TLVRecord(tag: RecordFormat.Field.groupID.rawValue, value: creation.groupID.rawRepresentation),
            TLVRecord(tag: RecordFormat.Field.parents.rawValue, value: creation.id.rawRepresentation),
            TLVRecord(tag: RecordFormat.Field.author.rawValue, value: creator.fingerprint.rawRepresentation),
            TLVRecord(tag: RecordFormat.Field.date.rawValue, value: RecordFormat.bigEndian(Int64(2_000))),
            TLVRecord(tag: RecordFormat.Field.kind.rawValue, value: Data([RecordFormat.Kind.leave.rawValue])),
            TLVRecord(tag: 99, value: Data([1]))
        ]

        #expect(try RecordFormat.decode(Records.signedBytes(fields, by: creator)).body == .leave)
        let repeated = fields + [TLVRecord(tag: 99, value: Data([2]))]
        #expect(throws: GroupsError.malformedData) {
            try RecordFormat.decode(Records.signedBytes(repeated, by: creator))
        }
    }

    @Test("Parents must be in ascending order, each once")
    func refusesUnorderedParents() throws {
        let creation = try Records.creation(by: creator)
        let first = try Records.make(.rename("A"), by: creator, after: [creation], at: 2_000)
        let second = try Records.make(.rename("B"), by: creator, after: [creation], at: 2_001)
        let parents = [first.id, second.id].sorted()
        func record(parents: [RecordID]) throws -> Data {
            try Records.signedBytes([
                TLVRecord(tag: RecordFormat.Field.groupID.rawValue, value: creation.groupID.rawRepresentation),
                TLVRecord(
                    tag: RecordFormat.Field.parents.rawValue,
                    value: parents.reduce(into: Data()) { $0.append($1.rawRepresentation) }
                ),
                TLVRecord(tag: RecordFormat.Field.author.rawValue, value: creator.fingerprint.rawRepresentation),
                TLVRecord(tag: RecordFormat.Field.date.rawValue, value: RecordFormat.bigEndian(Int64(3_000))),
                TLVRecord(tag: RecordFormat.Field.kind.rawValue, value: Data([RecordFormat.Kind.leave.rawValue]))
            ], by: creator)
        }

        #expect(try RecordFormat.decode(record(parents: parents)).parents == parents)
        #expect(throws: GroupsError.malformedData) { try RecordFormat.decode(record(parents: parents.reversed())) }
        #expect(throws: GroupsError.malformedData) { try RecordFormat.decode(record(parents: [first.id, first.id])) }
        #expect(throws: GroupsError.malformedData) { try RecordFormat.decode(record(parents: [])) }
    }

    @Test("A creation must list its author as an admin")
    func creationNeedsItsAuthorAsAdmin() throws {
        let other = newMember()
        let fields = [
            TLVRecord(tag: RecordFormat.Field.author.rawValue, value: creator.fingerprint.rawRepresentation),
            TLVRecord(tag: RecordFormat.Field.date.rawValue, value: RecordFormat.bigEndian(Int64(1_000))),
            TLVRecord(tag: RecordFormat.Field.kind.rawValue, value: Data([RecordFormat.Kind.create.rawValue])),
            TLVRecord(tag: RecordFormat.Field.nonce.rawValue, value: Data(count: RecordFormat.nonceByteCount)),
            TLVRecord(tag: RecordFormat.Field.name.rawValue, value: Data("Trip".utf8)),
            TLVRecord(
                tag: RecordFormat.Field.members.rawValue,
                value: other.member.identity.rawRepresentation + Data([RecordFormat.byte(for: .admin)])
            )
        ]
        let bytes = try Records.signedBytes(fields, by: creator)

        #expect(throws: GroupsError.malformedData) { try RecordFormat.decode(bytes) }
    }

    @Test("A name longer than a record may carry makes the record unreadable")
    func refusesHugeNames() throws {
        let creation = try Records.creation(by: creator)
        func rename(byteCount: Int) throws -> Data {
            try Records.signedBytes([
                TLVRecord(tag: RecordFormat.Field.groupID.rawValue, value: creation.groupID.rawRepresentation),
                TLVRecord(tag: RecordFormat.Field.parents.rawValue, value: creation.id.rawRepresentation),
                TLVRecord(tag: RecordFormat.Field.author.rawValue, value: creator.fingerprint.rawRepresentation),
                TLVRecord(tag: RecordFormat.Field.date.rawValue, value: RecordFormat.bigEndian(Int64(2_000))),
                TLVRecord(tag: RecordFormat.Field.kind.rawValue, value: Data([RecordFormat.Kind.rename.rawValue])),
                TLVRecord(tag: RecordFormat.Field.name.rawValue, value: Data(repeating: 0x61, count: byteCount))
            ], by: creator)
        }

        let longest = String(repeating: "a", count: RecordFormat.maximumNameByteCount)
        #expect(try RecordFormat.decode(rename(byteCount: RecordFormat.maximumNameByteCount)).body == .rename(longest))
        #expect(throws: GroupsError.malformedData) {
            try RecordFormat.decode(rename(byteCount: RecordFormat.maximumNameByteCount + 1))
        }
    }

    @Test("A kind a newer version makes reads, and changes nothing an app sees")
    func readsUnknownKinds() throws {
        let creation = try Records.creation(by: creator)
        let record = try Records.make(.unknown(kind: 77), by: creator, after: [creation], at: 2_000)

        #expect(try RecordFormat.decode(record.bytes).body == .unknown(kind: 77))
        #expect(record.change == nil)
    }

    @Test("An unknown kind from 128 up stops this version sealing and rotating; one below changes nothing")
    func marksCriticalUnknownKinds() async throws {
        let creation = try Records.creation(by: creator)
        let harmless = try Records.make(.unknown(kind: 0x7F), by: creator, after: [creation], at: 2_000)
        let critical = try Records.make(.unknown(kind: 0x80), by: creator, after: [harmless], at: 3_000)

        #expect(!(try fold(of: [creation, harmless])).requiresNewerVersion)
        #expect(try fold(of: [creation, harmless, critical]).requiresNewerVersion)
        #expect(!Record.Body.isCritical(kind: 0x7F))
        #expect(Record.Body.isCritical(kind: 0xFF))
    }

    @Test("A record shows the app the change it makes, with its name cleaned")
    func showsItsChange() throws {
        let creation = try Records.creation(by: creator, name: "  Trip\u{202E} ")
        let rename = try Records.make(.rename(" Weekend \n trip "), by: creator, after: [creation], at: 2_000)

        let created = try #require(creation.change)
        #expect(created.author == creator.fingerprint)
        #expect(created.date == Date(timeIntervalSince1970: 1))
        guard case .create(let name, let members) = created.kind else {
            Issue.record("Expected a creation")
            return
        }
        #expect(name == "Trip")
        #expect(members.map(\.id) == [creator.fingerprint])
        #expect(rename.change?.kind == .rename("Weekend trip"))
    }
}
