import Foundation
import NamusKitWire

extension InstallAttestation {
    /// The key an attestation keeps, its attestation while the server doesn't know it, and whether the server does:
    /// the record under the attestation's `key`, in the format ``InstallAttestation`` gives.
    enum Record {
        case made(keyID: String)
        case attested(keyID: String, attestation: Data, clientDataHash: Data)
        case known(keyID: String)

        private static let format: UInt8 = 1

        /// Reads a stored record: ``IdentityError/unsupportedVersion`` for another format byte, and
        /// ``IdentityError/malformedStoredData`` for anything else that doesn't parse, an empty key ID among them.
        init(_ bytes: Data) throws(IdentityError) {
            var reader = ByteReader(bytes)
            guard let format = try? reader.read(UInt8.self) else { throw .malformedStoredData }
            guard format == Self.format else { throw .unsupportedVersion }
            guard let record = try? Self.read(&reader), record.keyID.isEmpty == false else {
                throw .malformedStoredData
            }
            self = record
        }

        /// The record after the format byte, or nil for a state this version doesn't know.
        private static func read(_ reader: inout ByteReader) throws(WireError) -> Self? {
            let state = try reader.read(UInt8.self)
            let keyID = try reader.readString(lengthPrefix: .uint16)
            let record: Self?
            switch state {
            case 0:
                record = .made(keyID: keyID)
            case 1:
                record = .known(keyID: keyID)
            case 2:
                let clientDataHash = try reader.readBytes(lengthPrefix: .uint8)
                let attestation = try reader.readBytes(lengthPrefix: .uint32)
                record = .attested(keyID: keyID, attestation: attestation, clientDataHash: clientDataHash)
            default:
                record = nil
            }
            try reader.expectEnd()
            return record
        }

        /// The key's ID.
        var keyID: String {
            switch self {
            case .made(let keyID), .attested(let keyID, _, _), .known(let keyID): keyID
            }
        }

        /// The record as it's stored.
        func encoded() throws(WireError) -> Data {
            var writer = ByteWriter()
            writer.write(Self.format)
            switch self {
            case .made(let keyID):
                writer.write(UInt8(0))
                try writer.write(keyID, lengthPrefix: .uint16)
            case .attested(let keyID, let attestation, let clientDataHash):
                writer.write(UInt8(2))
                try writer.write(keyID, lengthPrefix: .uint16)
                try writer.write(clientDataHash, lengthPrefix: .uint8)
                try writer.write(attestation, lengthPrefix: .uint32)
            case .known(let keyID):
                writer.write(UInt8(1))
                try writer.write(keyID, lengthPrefix: .uint16)
            }
            return writer.data
        }
    }
}
