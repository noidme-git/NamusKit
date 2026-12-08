import Foundation
import NamusKitWire

/// The identifier of a group: 32 bytes that every member's device derives from the group's creation.
///
/// It's the SHA-256 identifier of the signed record that created the group, so it commits to the creator, the first
/// members and the name they started with: nobody can start a second group under the same identifier. Its text form,
/// its `Codable` form and its description are 64 lowercase hexadecimal digits.
///
/// An identifier tells devices which group data belongs to, so log it with `redacted:`.
public struct GroupID: Sendable, Hashable {
    static let byteCount = 32

    /// The identifier's 32 raw bytes.
    public let rawRepresentation: Data

    /// Creates an identifier from its 32 raw bytes.
    ///
    /// - Throws: ``GroupsError/malformedData`` if there aren't 32 bytes.
    public init(rawRepresentation: some ContiguousBytes) throws(GroupsError) {
        let bytes = rawRepresentation.withUnsafeBytes { Data($0) }
        guard bytes.count == Self.byteCount else { throw .malformedData }
        self.rawRepresentation = bytes
    }

    /// Creates an identifier from 64 hexadecimal digits in either case, the form ``hexEncodedString()`` gives.
    ///
    /// - Throws: ``GroupsError/malformedData`` if the text isn't 64 hexadecimal digits.
    public init(hexEncoded text: String) throws(GroupsError) {
        let bytes: Data
        do {
            bytes = try Hex.decode(text)
        } catch {
            throw .malformedData
        }
        try self.init(rawRepresentation: bytes)
    }

    /// Wraps a record identifier: a group's identifier is its creation record's.
    init(_ recordID: RecordID) {
        rawRepresentation = recordID.rawRepresentation
    }

    /// The identifier as 64 lowercase hexadecimal digits.
    public func hexEncodedString() -> String {
        Hex.encode(rawRepresentation)
    }
}

extension GroupID: Codable {
    /// Decodes an identifier from a string of 64 hexadecimal digits.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        do {
            try self.init(hexEncoded: text)
        } catch {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: container.codingPath,
                debugDescription: "Not 64 hexadecimal digits.",
                underlyingError: error
            ))
        }
    }

    /// Encodes the identifier as 64 lowercase hexadecimal digits.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hexEncodedString())
    }
}

extension GroupID: CustomStringConvertible {
    /// The identifier as 64 lowercase hexadecimal digits.
    public var description: String {
        hexEncodedString()
    }
}

/// The identifier of one signed record in a group's history: the SHA-256 of its bytes under a label.
struct RecordID: Sendable, Hashable, Comparable {
    static let byteCount = 32

    /// The identifier's 32 raw bytes.
    let rawRepresentation: Data

    /// Creates an identifier from 32 raw bytes, or nil for any other length.
    init?(rawRepresentation: Data) {
        guard rawRepresentation.count == Self.byteCount else { return nil }
        self.rawRepresentation = Data(rawRepresentation)
    }

    /// The record identifier a group's identifier stands for: its creation record's.
    init(_ groupID: GroupID) {
        rawRepresentation = groupID.rawRepresentation
    }

    /// Orders identifiers by their raw bytes, the last tie-break of a group's history.
    static func < (lhs: RecordID, rhs: RecordID) -> Bool {
        lhs.rawRepresentation.lexicographicallyPrecedes(rhs.rawRepresentation)
    }
}
