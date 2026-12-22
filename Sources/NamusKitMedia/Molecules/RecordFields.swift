import Foundation
import NamusKitWire

/// The layout both of this kit's binary formats share: a format version as a LEB128 varint, then the fields as
/// NamusKitWire's ``TLVFields``, TLV records whose tags and lengths are LEB128 varints too. Each field a format knows
/// appears at most once; readers skip tags they don't know, however often they appear, so a newer writer can add
/// fields.
enum RecordLayout {
    /// The versions of the formats this kit reads and writes.
    enum Version: UInt8 {
        case first = 1
    }

    static let envelope = EnvelopeFormat<Version>(versionEncoding: .leb128)

    /// `records` labelled with the current version.
    static func encode(_ records: [TLVRecord]) -> Data {
        do {
            return try envelope.encode(TLVFieldWriter(records).encoded(), version: .first)
        } catch {
            // A LEB128 version has room for any value, so encoding can't fail.
            preconditionFailure("A LEB128 version failed to encode: \(error)")
        }
    }

    /// The fields of `knownTags` in `bytes`.
    ///
    /// - Throws: ``MediaError/unsupportedVersion`` for a version this kit doesn't know, and
    ///   ``MediaError/malformedData`` when the bytes can't be read or a known tag repeats.
    static func decode(
        _ bytes: some DataProtocol,
        knownTags: Range<UInt64>
    ) throws(MediaError) -> TLVFields<MediaError> {
        let payload: Data
        do {
            switch try envelope.decode(bytes) {
            case .known(.first, let body): payload = body
            case .unknown: throw MediaError.unsupportedVersion
            }
        } catch let error as MediaError {
            throw error
        } catch {
            throw .malformedData
        }
        let records: [TLVRecord]
        do { records = try TLVFormat.leb128.decode(payload) } catch { throw .malformedData }
        return try TLVFields(records.filter { knownTags.contains($0.tag) }, repeats: .never, malformed: .malformedData)
    }
}

extension TLVFields where Failure == MediaError {
    /// The bytes under `tag`.
    ///
    /// - Throws: ``MediaError/malformedData`` when it's absent.
    func required(_ tag: UInt64) throws(MediaError) -> Data {
        guard let value = try data(tag) else { throw .malformedData }
        return value
    }

    /// The one LEB128 integer under `tag`, as an `Int` no larger than `maximum`.
    ///
    /// - Throws: ``MediaError/malformedData`` when it's absent, can't be read, or is too large.
    func requiredInt(_ tag: UInt64, maximum: Int = .max) throws(MediaError) -> Int {
        guard let value = try varint(tag), let integer = Int(exactly: value), integer <= maximum else {
            throw .malformedData
        }
        return integer
    }
}
