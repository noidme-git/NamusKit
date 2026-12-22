import Foundation
import NamusKitIdentity
import NamusKitWire

/// The fields of a record, by tag, read by NamusKitWire's ``TLVFields``: each tag at most once, even one no reader
/// knows, so readers of every version agree on which records are valid. Tags no reader asks for are skipped, but the
/// signature still covers them.
struct RecordFields {
    private let fields: TLVFields<GroupsError>

    /// Reads the fields in `bytes`, throwing ``GroupsError/malformedData`` if they don't parse or a tag appears twice.
    init(decoding bytes: Data) throws(GroupsError) {
        fields = try TLVFields(decoding: bytes, repeats: .never, malformed: .malformedData)
    }

    /// Whether the record has the field.
    func contains(_ field: RecordFormat.Field) -> Bool {
        fields.contains(field.rawValue)
    }

    /// The field's value.
    func data(_ field: RecordFormat.Field) throws(GroupsError) -> Data {
        try required(fields.data(field.rawValue))
    }

    /// The field's one-byte value.
    func byte(_ field: RecordFormat.Field) throws(GroupsError) -> UInt8 {
        try required(fields.bigEndian(field.rawValue, as: UInt8.self))
    }

    /// The field's eight-byte big-endian signed integer.
    func int64(_ field: RecordFormat.Field) throws(GroupsError) -> Int64 {
        try required(fields.bigEndian(field.rawValue, as: Int64.self))
    }

    /// The field's eight-byte big-endian unsigned integer.
    func uint64(_ field: RecordFormat.Field) throws(GroupsError) -> UInt64 {
        try required(fields.bigEndian(field.rawValue, as: UInt64.self))
    }

    /// The field's fingerprint, in its 32 raw bytes.
    func fingerprint(_ field: RecordFormat.Field) throws(GroupsError) -> Fingerprint {
        guard let fingerprint = try? Fingerprint(rawRepresentation: try data(field)) else { throw .malformedData }
        return fingerprint
    }

    /// The field's group identifier, in its 32 raw bytes.
    func groupID(_ field: RecordFormat.Field) throws(GroupsError) -> GroupID {
        try GroupID(rawRepresentation: try data(field))
    }

    /// The field's public identity, in its raw form of ``RecordFormat/identityByteCount`` bytes.
    func publicIdentity(_ field: RecordFormat.Field) throws(GroupsError) -> PublicIdentity {
        guard let identity = try? PublicIdentity(rawRepresentation: try data(field)) else { throw .malformedData }
        return identity
    }

    /// The field's UTF-8 text, at most ``RecordFormat/maximumNameByteCount`` bytes.
    func text(_ field: RecordFormat.Field) throws(GroupsError) -> String {
        try required(fields.string(field.rawValue, maximumByteCount: RecordFormat.maximumNameByteCount))
    }

    /// The field's record identifiers: one or more 32-byte identifiers in strictly ascending order, at most
    /// ``RecordFormat/maximumParentCount``.
    func parents(_ field: RecordFormat.Field) throws(GroupsError) -> [RecordID] {
        let value = try data(field)
        let count = value.count / RecordID.byteCount
        guard !value.isEmpty, value.count.isMultiple(of: RecordID.byteCount),
              count <= RecordFormat.maximumParentCount else { throw .malformedData }
        var parents: [RecordID] = []
        parents.reserveCapacity(count)
        for index in 0 ..< count {
            let start = value.startIndex + index * RecordID.byteCount
            guard let parent = RecordID(rawRepresentation: Data(value[start ..< start + RecordID.byteCount])),
                  parents.last.map({ $0 < parent }) ?? true else { throw .malformedData }
            parents.append(parent)
        }
        return parents
    }

    /// The field's members: one or more entries of a raw public identity and a role byte, each identity once, at most
    /// ``GroupState/maximumMemberCount``.
    func members(_ field: RecordFormat.Field) throws(GroupsError) -> [Member] {
        let value = try data(field)
        let entryByteCount = RecordFormat.memberEntryByteCount
        let count = value.count / entryByteCount
        guard !value.isEmpty, value.count.isMultiple(of: entryByteCount),
              count <= GroupState.maximumMemberCount else { throw .malformedData }
        var members: [Member] = []
        members.reserveCapacity(count)
        var seen = Set<Fingerprint>()
        for index in 0 ..< count {
            let start = value.startIndex + index * entryByteCount
            let identityBytes = value[start ..< start + RecordFormat.identityByteCount]
            guard let identity = try? PublicIdentity(rawRepresentation: identityBytes),
                  let role = RecordFormat.role(for: value[start + RecordFormat.identityByteCount]) else {
                throw .malformedData
            }
            let member = Member(identity: identity, role: role)
            guard seen.insert(member.id).inserted else { throw .malformedData }
            members.append(member)
        }
        return members
    }

    /// `value`, a field every record of its kind has: ``GroupsError/malformedData`` when it's absent.
    private func required<Value>(_ value: Value?) throws(GroupsError) -> Value {
        guard let value else { throw .malformedData }
        return value
    }
}
