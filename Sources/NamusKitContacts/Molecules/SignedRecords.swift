import Foundation
import NamusKitIdentity
import NamusKitWire

/// The signed layout of invites: a format-version byte, a 64-byte Ed25519 signature, then the fields as TLV records
/// (see ``RecordFields``).
///
/// The signature covers the format's label, the version byte and the records, so a signature made for one format
/// never checks out as another. A reader skips fields it doesn't know, which the signature still covers, so a newer
/// writer can add fields without breaking older readers; a change older readers must not miss takes a new version.
struct SignedRecords {
    /// The format version this kit writes and reads.
    static let version: UInt8 = 1

    /// The length of an Ed25519 signature.
    static let signatureLength = 64

    /// The label the signature starts with, naming the format.
    let label: Data

    /// Creates the layout of the format named `label`.
    init(label: String) {
        self.label = Data(label.utf8)
    }

    /// `records`, signed with `signingKey`.
    ///
    /// - Throws: ``ContactsError/signingFailed`` if CryptoKit can't sign, which isn't expected.
    func encode(_ records: [TLVRecord], signedWith signingKey: SigningKey) throws(ContactsError) -> Data {
        let body = RecordFields.encode(records)
        let signature: Signature
        do {
            signature = try signingKey.signature(for: signedBytes(body: body))
        } catch {
            throw .signingFailed
        }
        var bytes = Data([Self.version])
        bytes.reserveCapacity(1 + Self.signatureLength + body.count)
        bytes.append(signature.rawRepresentation)
        bytes.append(body)
        return bytes
    }

    /// The records in `bytes`, with what's needed to check their signature.
    ///
    /// - Parameters:
    ///   - bytes: The signed bytes.
    ///   - malformed: What to throw when the bytes don't parse.
    /// - Throws: `malformed` when the bytes are too short or their records don't parse, and
    ///   ``ContactsError/unsupportedVersion`` when they start with another format version.
    func decode(_ bytes: Data, malformed: ContactsError) throws(ContactsError) -> Decoded {
        let bytes = Data(bytes)
        guard bytes.count > Self.signatureLength else { throw malformed }
        guard bytes[bytes.startIndex] == Self.version else { throw .unsupportedVersion }
        let body = Data(bytes.dropFirst(1 + Self.signatureLength))
        let records: [TLVRecord]
        do {
            records = try RecordFields.format.decode(body)
        } catch {
            throw malformed
        }
        guard let signature = try? Signature(rawRepresentation: bytes.dropFirst().prefix(Self.signatureLength)) else {
            throw malformed
        }
        return Decoded(records: records, signature: signature, signedBytes: signedBytes(body: body))
    }

    /// What the signature covers: the label, the version byte, then the records.
    private func signedBytes(body: Data) -> Data {
        var bytes = label
        bytes.append(Self.version)
        bytes.append(body)
        return bytes
    }

    /// Records read from signed bytes, before their signature is checked.
    struct Decoded {
        /// The records, in order.
        let records: [TLVRecord]
        /// The signature that came with them.
        let signature: Signature
        /// The bytes the signature should cover.
        let signedBytes: Data

        /// Whether `verifyingKey` made the signature over these records.
        func isSigned(by verifyingKey: VerifyingKey) -> Bool {
            verifyingKey.isValidSignature(signature, for: signedBytes)
        }
    }
}

/// The fields of a run of TLV records, by tag: each tag at most once, as two values for one field would be ambiguous.
/// Tags no reader asks for are skipped. Each tag and length is an unsigned LEB128 varint.
struct RecordFields {
    /// How the records are laid out.
    static let format = TLVFormat(tagEncoding: .leb128, lengthPrefix: .leb128)

    private let values: [UInt64: Data]
    private let malformed: ContactsError

    /// `records` as bytes.
    static func encode(_ records: [TLVRecord]) -> Data {
        do {
            return try format.encode(records)
        } catch {
            // LEB128 tags and lengths fit any record a Data can hold.
            preconditionFailure("TLV records with LEB128 tags and lengths always encode")
        }
    }

    /// Reads the records in `bytes`, throwing `malformed` if they don't parse or a tag appears twice.
    init(decoding bytes: Data, malformed: ContactsError) throws(ContactsError) {
        let records: [TLVRecord]
        do {
            records = try Self.format.decode(bytes)
        } catch {
            throw malformed
        }
        try self.init(records, malformed: malformed)
    }

    /// Reads `records`, throwing `malformed` if a tag appears twice.
    init(_ records: [TLVRecord], malformed: ContactsError) throws(ContactsError) {
        var values: [UInt64: Data] = [:]
        for record in records {
            guard values.updateValue(record.value, forKey: record.tag) == nil else { throw malformed }
        }
        self.values = values
        self.malformed = malformed
    }

    /// The value under `tag`, or nil when there's none.
    func optionalData(_ tag: UInt64, maximumLength: Int) throws(ContactsError) -> Data? {
        guard let value = values[tag] else { return nil }
        guard value.count <= maximumLength else { throw malformed }
        return value
    }

    /// The value under `tag`, however long, or nil when there's none: for a field whose own reader limits its length.
    func unlimitedData(_ tag: UInt64) -> Data? {
        values[tag]
    }

    /// The value under `tag`.
    func data(_ tag: UInt64) throws(ContactsError) -> Data {
        guard let value = values[tag] else { throw malformed }
        return value
    }

    /// The one-byte value under `tag`.
    func byte(_ tag: UInt64) throws(ContactsError) -> UInt8 {
        let value = try data(tag)
        guard value.count == 1, let byte = value.first else { throw malformed }
        return byte
    }

    /// The identifier under `tag`: 16 bytes.
    func uuid(_ tag: UInt64) throws(ContactsError) -> UUID {
        guard let uuid = UUID(bytes: try data(tag)) else { throw malformed }
        return uuid
    }

    /// The date under `tag`: whole seconds since 1970 as an 8-byte big-endian signed integer.
    func date(_ tag: UInt64) throws(ContactsError) -> Date {
        var reader = ByteReader(try data(tag))
        do {
            let seconds = try reader.read(Int64.self)
            try reader.expectEnd()
            return Date(timeIntervalSince1970: TimeInterval(seconds))
        } catch {
            throw malformed
        }
    }

    /// The public identity under `tag`, in its raw form.
    func publicIdentity(_ tag: UInt64) throws(ContactsError) -> PublicIdentity {
        guard let identity = try? PublicIdentity(rawRepresentation: try data(tag)) else { throw malformed }
        return identity
    }

    /// The fingerprint under `tag`, in its raw form.
    func fingerprint(_ tag: UInt64) throws(ContactsError) -> Fingerprint {
        guard let fingerprint = try? Fingerprint(rawRepresentation: try data(tag)) else { throw malformed }
        return fingerprint
    }

    /// The UTF-8 text under `tag`, or nil when there's none.
    func optionalText(_ tag: UInt64, maximumLength: Int) throws(ContactsError) -> String? {
        guard let value = try optionalData(tag, maximumLength: maximumLength) else { return nil }
        guard let text = String(validating: value, as: UTF8.self) else { throw malformed }
        return text
    }
}

/// How the fields this kit writes are laid out in their records.
enum RecordValue {
    /// A date as whole seconds since 1970: an 8-byte big-endian signed integer.
    static func date(_ date: Date) -> Data {
        var writer = ByteWriter(capacity: 8)
        writer.write(wholeSeconds(of: date))
        return writer.data
    }

    /// `date` without its fraction of a second, the precision invites and messages carry.
    static func truncated(_ date: Date) -> Date {
        Date(timeIntervalSince1970: TimeInterval(wholeSeconds(of: date)))
    }

    /// The whole seconds since 1970 of `date`, rounded down, within the range an `Int64` holds.
    private static func wholeSeconds(of date: Date) -> Int64 {
        let seconds = date.timeIntervalSince1970.rounded(.down)
        guard seconds.isFinite else { return 0 }
        return Int64(exactly: seconds) ?? (seconds < 0 ? Int64.min : Int64.max)
    }
}

extension UUID {
    /// The identifier's 16 bytes.
    var bytes: Data {
        withUnsafeBytes(of: uuid) { Data($0) }
    }

    /// Creates an identifier from its 16 bytes, or nil for any other length.
    init?(bytes: Data) {
        guard bytes.count == 16 else { return nil }
        var value: uuid_t = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        withUnsafeMutableBytes(of: &value) { $0.copyBytes(from: bytes) }
        self.init(uuid: value)
    }
}
