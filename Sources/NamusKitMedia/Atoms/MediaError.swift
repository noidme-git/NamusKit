import Foundation
import NamusKitCore

/// What went wrong while preparing, describing or moving media.
///
/// An error describes itself only by its case and, where it has one, a chunk index, such as
/// `MediaError.chunkMismatch 3`: in a `Log` message, printed, or interpolated into a string, it writes nothing from the
/// media itself or its file's name.
public enum MediaError: Error, Sendable, Hashable, LoggableError, CustomStringConvertible {
    /// The input isn't media of the kind asked for, or can't be read as one: not an image, a video without a picture,
    /// or a file that doesn't exist.
    case unreadable
    /// The photo or video says its picture is larger than the ``DecodingLimits`` allow, so it was never decoded.
    case exceedsDecodingLimits
    /// This device can't write the format asked for, such as HEIC or HEVC on a system without that encoder.
    case unsupportedFormat
    /// Encoding failed partway: the encoder or the file it was writing to refused the data.
    case encodingFailed
    /// The media is larger than the byte limit it was given: no quality or size this kit tries makes a photo as small
    /// as its ``PhotoSettings/maximumByteCount``, or a ``ChunkManifest`` describes a file larger than its
    /// ``ChunkAssembler`` accepts.
    case exceedsByteLimit
    /// The bytes aren't a ``MediaDescriptor``, a ``ChunkManifest``, a ``ContentHash`` or a ``Placeholder`` this kit
    /// can read, or they hold values outside the limits it accepts.
    case malformedData
    /// The bytes were written in a version of the format this kit doesn't know, most likely by a newer writer.
    case unsupportedVersion
    /// The chunk index is past the last chunk the manifest lists.
    case chunkOutOfRange(index: Int)
    /// The chunk's bytes aren't the ones the manifest lists for it: another length or another SHA-256. On the sending
    /// side the file changed after its manifest was made; on the receiving side the chunk was damaged or forged.
    case chunkMismatch(index: Int)
    /// The whole file isn't the one expected: a ``ChunkManifest`` lists another SHA-256 than its ``ChunkAssembler``
    /// was given, or the file put together doesn't have the SHA-256 its manifest lists.
    case contentMismatch
    /// Chunks are still missing, so the file can't be finished yet.
    case incomplete
    /// Reading or writing a file failed: it was moved, the disk is full, or the system refused access.
    case fileAccessFailed
    /// The work was cancelled before it finished. Nothing it would have written is left behind.
    case cancelled

    /// The case and, for a chunk error, its index, such as `MediaError.chunkMismatch 3`.
    public var logDescription: String {
        switch self {
        case .unreadable: "MediaError.unreadable"
        case .exceedsDecodingLimits: "MediaError.exceedsDecodingLimits"
        case .unsupportedFormat: "MediaError.unsupportedFormat"
        case .encodingFailed: "MediaError.encodingFailed"
        case .exceedsByteLimit: "MediaError.exceedsByteLimit"
        case .malformedData: "MediaError.malformedData"
        case .unsupportedVersion: "MediaError.unsupportedVersion"
        case .chunkOutOfRange(let index): "MediaError.chunkOutOfRange \(index)"
        case .chunkMismatch(let index): "MediaError.chunkMismatch \(index)"
        case .contentMismatch: "MediaError.contentMismatch"
        case .incomplete: "MediaError.incomplete"
        case .fileAccessFailed: "MediaError.fileAccessFailed"
        case .cancelled: "MediaError.cancelled"
        }
    }

    /// The same as ``logDescription``.
    public var description: String {
        logDescription
    }
}

extension MediaError {
    /// The level a log writes this error at: info for work that was cancelled, a warning for media or a request this
    /// kit turned down, as anyone can send media, and an error for a failure on this device.
    var logLevel: LogLevel {
        switch self {
        case .cancelled:
            .info
        case .unreadable, .exceedsDecodingLimits, .exceedsByteLimit, .malformedData, .unsupportedVersion,
             .chunkOutOfRange, .chunkMismatch, .incomplete:
            .warning
        case .unsupportedFormat, .encodingFailed, .contentMismatch, .fileAccessFailed:
            .error
        }
    }

    /// Throws ``cancelled`` when the current task is cancelled.
    static func checkCancellation() throws(MediaError) {
        if Task.isCancelled { throw .cancelled }
    }
}
