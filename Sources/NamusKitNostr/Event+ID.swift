import Foundation
import NamusKitWire

// "ID" names an identifier type in Swift, as Identifiable.ID does.
// swiftlint:disable type_name
extension Event {
    /// An event's ID: the SHA-256 of its serialization (NIP-01), 32 bytes.
    ///
    /// Its `Codable` form is the lowercase hex string the protocol uses; ``note`` is its `note` form (NIP-19), for
    /// people to copy and share.
    public struct ID: Sendable, Hashable {
        /// The ID's 32 bytes.
        public let rawRepresentation: Data

        /// Reads an ID from its 32 bytes.
        ///
        /// - Throws: ``NostrError/invalidEventID`` if there aren't 32 bytes.
        public init(rawRepresentation: some DataProtocol) throws(NostrError) {
            let bytes = Data(rawRepresentation)
            guard bytes.count == 32 else { throw .invalidEventID }
            self.rawRepresentation = bytes
        }

        /// Reads an ID from its 64 lowercase hex digits, the form events and filters carry.
        ///
        /// - Throws: ``NostrError/invalidEventID`` if the text isn't 64 lowercase hex digits.
        public init(hexEncoded text: some StringProtocol) throws(NostrError) {
            guard let bytes = LowercaseHex.decode(text, byteCount: 32) else { throw .invalidEventID }
            try self.init(rawRepresentation: bytes)
        }

        /// Wraps a digest already known to be 32 bytes.
        init(digest: Data) {
            rawRepresentation = digest
        }

        /// The ID as 64 lowercase hex digits.
        public func hexEncodedString() -> String {
            Hex.encode(rawRepresentation)
        }
    }
}
// swiftlint:enable type_name

extension Event.ID: CustomStringConvertible {
    /// The ID as lowercase hex.
    public var description: String {
        hexEncodedString()
    }
}

extension Event.ID: Codable {
    /// Reads an ID from its hex string.
    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        try self.init(hexEncoded: text)
    }

    /// Writes the ID as its lowercase hex string.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hexEncodedString())
    }
}
