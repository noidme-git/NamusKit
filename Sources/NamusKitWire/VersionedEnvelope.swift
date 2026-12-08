import Foundation

/// A payload read back with the version of the format it was written in: a version this reader knows, or one it
/// doesn't.
///
/// Switching over it covers every known version and the unknown case, so a newer writer's bytes are reported
/// rather than misread.
public enum VersionedEnvelope<Version>: Sendable
where Version: RawRepresentable & Sendable, Version.RawValue: FixedWidthInteger {
    /// A version this reader knows, and the payload written in it.
    case known(Version, payload: Data)
    /// A version this reader doesn't know, most likely from a newer writer. The payload is kept so it can be
    /// stored or passed on unchanged.
    case unknown(version: UInt64, payload: Data)
}

extension VersionedEnvelope: Equatable where Version: Equatable {}
extension VersionedEnvelope: Hashable where Version: Hashable {}

/// How a versioned payload is written: its version number, then the payload to the end.
///
/// `Version` is the app's own list of versions, usually an enum with integer raw values.
///
/// ```swift
/// enum NoteVersion: UInt8 { case first = 1, second = 2 }
/// let format = EnvelopeFormat<NoteVersion>()
/// let bytes = try format.encode(payload, version: .second)
/// switch try format.decode(bytes) {
/// case .known(.first, let payload): …
/// case .known(.second, let payload): …
/// case .unknown(let version, _): askForUpdate(version)
/// }
/// ```
public struct EnvelopeFormat<Version>: Sendable, Hashable
where Version: RawRepresentable & Sendable, Version.RawValue: FixedWidthInteger {
    /// How the version number is written. LEB128 by default: one byte for versions below 128, room for any after.
    public var versionEncoding: IntegerEncoding

    /// Creates a format that writes the version number laid out as `versionEncoding`.
    public init(versionEncoding: IntegerEncoding = .leb128) {
        self.versionEncoding = versionEncoding
    }

    /// `payload` labelled with `version`.
    ///
    /// - Throws: `WireError.valueOutOfRange` when the version's raw value is negative or too large for its field.
    public func encode(_ payload: some Collection<UInt8>, version: Version) throws(WireError) -> Data {
        guard let number = UInt64(exactly: version.rawValue) else { throw .valueOutOfRange }
        var writer = ByteWriter(capacity: payload.count + 10)
        try writer.writeInteger(number, as: versionEncoding)
        writer.write(payload)
        return writer.data
    }

    /// The version and payload in `bytes`.
    ///
    /// - Throws: `WireError.truncated` when there's no whole version number, or the error from one that can't be
    ///   read. An unknown version isn't an error.
    public func decode(_ bytes: some DataProtocol) throws(WireError) -> VersionedEnvelope<Version> {
        var reader = ByteReader(bytes)
        let number = try reader.readInteger(versionEncoding)
        let payload = reader.readRemainingBytes()
        guard let rawValue = Version.RawValue(exactly: number), let version = Version(rawValue: rawValue) else {
            return .unknown(version: number, payload: payload)
        }
        return .known(version, payload: payload)
    }
}
