import Foundation
import NamusKitCore

/// What went wrong while preparing, describing, moving or hosting media.
///
/// An error describes itself only by its case and, where it has one, a chunk index, such as
/// `MediaError.chunkMismatch 3`: in a `Log` message, printed, or interpolated into a string, it writes nothing from the
/// media itself, its file's name or where it's hosted.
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
    /// The photo keeps metadata, so no ``PhotoHost`` publishes it: a host takes only a photo prepared with
    /// ``MetadataPolicy/removeAll``, and refuses any other before it does any work.
    case metadataNotRemoved
    /// The photo host can't be reached, or failed while it was asked, so trying again later may work.
    case hostUnavailable
    /// The photo host turned the photo down, for a reason of its own other than its size or the credential.
    case hostRefused
    /// The photo host asked for fewer requests: try again after `retryAfter`, or, when it named no time, later.
    case rateLimited(retryAfter: Duration?)
    /// The photo host didn't accept the credential this device sent with the request, or the request had none.
    case unauthorized
    /// The photo host won't keep a file this large. A limit this kit was given locally is
    /// ``exceedsByteLimit`` instead.
    case tooLarge

    /// The case and, for a chunk error, its index, such as `MediaError.chunkMismatch 3`. A host's wait isn't written:
    /// ``rateLimited(retryAfter:)`` is `MediaError.rateLimited`.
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
        case .metadataNotRemoved: "MediaError.metadataNotRemoved"
        case .hostUnavailable: "MediaError.hostUnavailable"
        case .hostRefused: "MediaError.hostRefused"
        case .rateLimited: "MediaError.rateLimited"
        case .unauthorized: "MediaError.unauthorized"
        case .tooLarge: "MediaError.tooLarge"
        }
    }

    /// The same as ``logDescription``.
    public var description: String {
        logDescription
    }
}

extension MediaError {
    /// The level a log writes this error at: info for work that was cancelled; a warning for media or a request this
    /// kit turned down, as anyone can send media, and for a photo host that's out of reach, turns a photo down or asks
    /// for a wait, which trying again or later can mend; and an error for a failure on this device, a credential a
    /// host refuses, or a photo with metadata sent to be published, which only a change to the app mends. The kits
    /// that put a ``PhotoHost`` on a network log its errors at these levels too.
    package var logLevel: LogLevel {
        switch self {
        case .cancelled:
            .info
        case .unreadable, .exceedsDecodingLimits, .exceedsByteLimit, .malformedData, .unsupportedVersion,
             .chunkOutOfRange, .chunkMismatch, .incomplete, .hostUnavailable, .hostRefused, .rateLimited, .tooLarge:
            .warning
        case .unsupportedFormat, .encodingFailed, .contentMismatch, .fileAccessFailed, .unauthorized,
             .metadataNotRemoved:
            .error
        }
    }

    /// Throws ``cancelled`` when the current task is cancelled.
    static func checkCancellation() throws(MediaError) {
        if Task.isCancelled { throw .cancelled }
    }
}
