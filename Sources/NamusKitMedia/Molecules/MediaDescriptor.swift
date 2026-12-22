import Foundation
import NamusKitCore
import NamusKitWire

/// What a receiver needs to know about a piece of media before its bytes arrive: what kind it is, how large, its
/// shape and length, the hash to check it against, a reference to the key that opens it, and a placeholder or
/// waveform to show meanwhile.
///
/// A descriptor travels as its ``rawRepresentation``, a compact binary form that an older reader still reads when a
/// newer writer adds fields. Every value is checked as a descriptor is created, so one decoded from anyone's bytes is
/// within the limits below.
///
/// ```swift
/// let photo = try await processor.prepare(.file(picked))
/// let descriptor = try MediaDescriptor(
///     kind: .photo,
///     byteCount: sealed.count,
///     contentHash: ContentHash(of: sealed),
///     mimeType: photo.image.format.mimeType,
///     pixelSize: photo.image.pixelSize,
///     keyReference: keyID,
///     placeholder: photo.placeholder
/// )
/// send(descriptor.rawRepresentation)
/// ```
public struct MediaDescriptor: Sendable, Hashable {
    /// The longest MIME type accepted, in UTF-8 bytes.
    public static let maximumMIMETypeLength = 127
    /// The longest key reference accepted, in bytes.
    public static let maximumKeyReferenceLength = 1024
    /// The longest side a descriptor may give, in pixels.
    public static let maximumDimension = 1 << 20
    /// The longest duration a descriptor may give: a year.
    public static let maximumDuration = Duration.seconds(365 * 24 * 60 * 60)

    /// What kind of media it is.
    public let kind: MediaKind
    /// The size of the bytes that are sent, sealed or not, in bytes.
    public let byteCount: Int
    /// The SHA-256 of the bytes that are sent: what the receiver checks them against, and what it gives a
    /// ``ChunkAssembler`` when they come in chunks.
    public let contentHash: ContentHash
    /// The MIME type of the media once opened, such as "image/jpeg", or nil when the kind says enough.
    public let mimeType: String?
    /// The picture's size, upright, for a photo or video.
    public let pixelSize: PixelSize?
    /// How long it plays, for a video or voice note, to the millisecond.
    public let duration: Duration?
    /// The app's reference to the key that opens sealed media, such as a key identifier or the key sealed to the
    /// receiver; nil for media sent unsealed. This kit never reads it.
    public let keyReference: Data?
    /// A tiny copy to show blurred while a photo or video arrives.
    public let placeholder: Placeholder?
    /// How loud a voice note is along its length.
    public let waveform: Waveform?

    /// A descriptor of these values, checked against the limits.
    ///
    /// `duration` is kept to the millisecond, as its encoding is.
    ///
    /// - Throws: ``MediaError/malformedData`` when `byteCount` is negative, `mimeType` or `keyReference` is longer
    ///   than its maximum, `pixelSize` is empty or larger than ``maximumDimension``, or `duration` is negative or
    ///   longer than ``maximumDuration``.
    public init(
        kind: MediaKind,
        byteCount: Int,
        contentHash: ContentHash,
        mimeType: String? = nil,
        pixelSize: PixelSize? = nil,
        duration: Duration? = nil,
        keyReference: Data? = nil,
        placeholder: Placeholder? = nil,
        waveform: Waveform? = nil
    ) throws(MediaError) {
        guard byteCount >= 0,
              (mimeType?.utf8.count ?? 0) <= Self.maximumMIMETypeLength,
              (keyReference?.count ?? 0) <= Self.maximumKeyReferenceLength,
              pixelSize.map(Self.isValid) ?? true,
              duration.map({ $0 >= .zero && $0 <= Self.maximumDuration }) ?? true
        else { throw .malformedData }
        self.kind = kind
        self.byteCount = byteCount
        self.contentHash = contentHash
        self.mimeType = mimeType
        self.pixelSize = pixelSize
        self.duration = duration.map { .milliseconds(Int64($0.wholeMilliseconds)) }
        self.keyReference = keyReference
        self.placeholder = placeholder
        self.waveform = waveform
    }

    private static func isValid(_ size: PixelSize) -> Bool {
        !size.isEmpty && size.width <= maximumDimension && size.height <= maximumDimension
    }

    // MARK: Encoding

    /// The tags of the descriptor's fields. Readers skip tags they don't know.
    private enum Tag: UInt64, CaseIterable {
        case kind = 1, byteCount, contentHash, mimeType, pixelSize, duration, keyReference, placeholder, waveform
    }

    /// The descriptor in its compact binary form: a format version, then one record for each value it has.
    public var rawRepresentation: Data {
        var fields = TLVFieldWriter()
        fields.append(Tag.kind.rawValue, varints: UInt64(kind.rawValue))
        fields.append(Tag.byteCount.rawValue, varints: UInt64(byteCount))
        fields.append(Tag.contentHash.rawValue, contentHash.rawRepresentation)
        if let mimeType { fields.append(Tag.mimeType.rawValue, Data(mimeType.utf8)) }
        if let pixelSize {
            fields.append(Tag.pixelSize.rawValue, varints: UInt64(pixelSize.width), UInt64(pixelSize.height))
        }
        if let duration { fields.append(Tag.duration.rawValue, varints: duration.wholeMilliseconds) }
        if let keyReference { fields.append(Tag.keyReference.rawValue, keyReference) }
        if let placeholder {
            var writer = ByteWriter()
            writer.writeLEB128(UInt64(placeholder.pixelSize.width))
            writer.writeLEB128(UInt64(placeholder.pixelSize.height))
            writer.write(placeholder.jpegData)
            fields.append(Tag.placeholder.rawValue, writer.data)
        }
        if let waveform { fields.append(Tag.waveform.rawValue, Data(waveform.samples)) }
        return RecordLayout.encode(fields.records)
    }

    /// The descriptor `rawRepresentation` holds.
    ///
    /// - Throws: ``MediaError/unsupportedVersion`` when it was written in a newer format, and
    ///   ``MediaError/malformedData`` when it can't be read, lacks the kind, size or hash, repeats a field, or holds
    ///   a value outside the limits.
    public init(rawRepresentation: some DataProtocol) throws(MediaError) {
        let fields = try RecordLayout.decode(rawRepresentation, knownTags: 1..<UInt64(Tag.allCases.count + 1))
        // A LEB128 varint like every other integer here, but every kind fits in a byte (MediaKind's rule): a larger
        // one isn't a kind this or any version reads.
        guard let kind = UInt8(exactly: try fields.requiredInt(Tag.kind.rawValue)) else { throw .malformedData }

        var mimeType: String?
        if let bytes = try fields.data(Tag.mimeType.rawValue) {
            guard let text = String(validating: bytes, as: UTF8.self) else { throw .malformedData }
            mimeType = text
        }
        var pixelSize: PixelSize?
        if let sides = try fields.varints(Tag.pixelSize.rawValue, count: 2) {
            pixelSize = try Self.pixelSize(sides)
        }
        var duration: Duration?
        if let milliseconds = try fields.varint(Tag.duration.rawValue) {
            guard let value = Int64(exactly: milliseconds) else { throw .malformedData }
            duration = .milliseconds(value)
        }
        var placeholder: Placeholder?
        if let bytes = try fields.data(Tag.placeholder.rawValue) {
            var reader = ByteReader(bytes)
            let sides: [UInt64]
            do { sides = [try reader.readLEB128(UInt64.self), try reader.readLEB128(UInt64.self)] } catch {
                throw .malformedData
            }
            placeholder = try Placeholder(jpegData: reader.readRemainingBytes(), pixelSize: Self.pixelSize(sides))
        }
        var waveform: Waveform?
        if let bytes = try fields.data(Tag.waveform.rawValue) {
            guard bytes.count <= Waveform.maximumBarCount else { throw .malformedData }
            waveform = Waveform(samples: Array(bytes))
        }
        try self.init(
            kind: MediaKind(rawValue: kind),
            byteCount: fields.requiredInt(Tag.byteCount.rawValue),
            contentHash: ContentHash(rawRepresentation: fields.required(Tag.contentHash.rawValue)),
            mimeType: mimeType,
            pixelSize: pixelSize,
            duration: duration,
            keyReference: fields.data(Tag.keyReference.rawValue),
            placeholder: placeholder,
            waveform: waveform
        )
    }

    /// The size whose sides are `sides`, checked against ``maximumDimension``.
    private static func pixelSize(_ sides: [UInt64]) throws(MediaError) -> PixelSize {
        guard sides.count == 2, sides.allSatisfy({ $0 > 0 && $0 <= UInt64(maximumDimension) }) else {
            throw .malformedData
        }
        return PixelSize(width: Int(sides[0]), height: Int(sides[1]))
    }
}
