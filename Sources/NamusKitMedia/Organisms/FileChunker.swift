import CryptoKit
import Foundation
import NamusKitCore

/// Cuts a file into chunks for sending it in pieces: makes its ``ChunkManifest``, then reads any chunk on demand,
/// checked against it.
///
/// The sender reads only the chunks still needed, so a transfer resumes where the receiver's
/// ``ChunkAssembler/resumeOffset`` says it stopped:
///
/// ```swift
/// let chunker = FileChunker()
/// let manifest = try await chunker.manifest(of: file).output
/// send(manifest.rawRepresentation)
/// for index in manifest.chunkIndices(resumingAt: receiverOffset) {
///     try await send(chunker.chunk(index, of: file, manifest: manifest))
/// }
/// ```
public struct FileChunker: Sendable {
    /// The chunk size used unless another is given: 256 KiB, small enough to resend cheaply on a poor network.
    public static let defaultChunkSize = 256 << 10

    /// How many bytes each chunk is, all but the last.
    public let chunkSize: Int
    private let log: Log

    /// A chunker that cuts files into chunks of `chunkSize` bytes.
    ///
    /// - Parameters:
    ///   - chunkSize: How many bytes each chunk is, all but the last.
    ///   - log: Where the chunker writes what it reads, under "media.chunker", with sizes and chunk numbers but never
    ///     a file's name or its bytes.
    /// - Precondition: `chunkSize` is within 1...``ChunkManifest/maximumChunkSize``.
    public init(chunkSize: Int = defaultChunkSize, log: Log = .disabled) {
        precondition(
            (1...ChunkManifest.maximumChunkSize).contains(chunkSize),
            "A chunk size must be within 1 byte to 16 MiB"
        )
        self.chunkSize = chunkSize
        var log = log
        log.category = "media.chunker"
        self.log = log
    }

    /// Starts hashing the file at `url` into its manifest, a chunk at a time, reporting progress as it goes.
    ///
    /// The operation throws ``MediaError/fileAccessFailed`` when the file can't be read, and
    /// ``MediaError/cancelled``.
    public func manifest(of url: URL) -> MediaOperation<ChunkManifest> {
        let chunkSize = chunkSize
        let log = log
        log.info("Making the manifest of a file in chunks of \(chunkSize) bytes")
        return MediaOperation { reporter throws(MediaError) in
            do throws(MediaError) {
                let manifest = try Self.manifest(of: url, chunkSize: chunkSize, reporter: reporter, log: log)
                log.info("Made the manifest of \(manifest.byteCount) bytes in \(manifest.chunkCount) chunks")
                return manifest
            } catch {
                log.write("Couldn't make the manifest of a file: \(error)", at: error.logLevel)
                throw error
            }
        }
    }

    /// Hashes the file at `url` into its manifest, a chunk at a time.
    private static func manifest(
        of url: URL,
        chunkSize: Int,
        reporter: ProgressReporter,
        log: Log
    ) throws(MediaError) -> ChunkManifest {
        let byteCount = try FileReading.byteCount(of: url)
        var whole = SHA256()
        var chunkHashes: [ContentHash] = []
        var read = 0
        // Blocks are cut into chunks here, so a read that returns fewer bytes than asked can't shift a boundary.
        var pending = Data()
        try FileReading.forEachBlock(of: url, blockSize: chunkSize) { block throws(MediaError) in
            try MediaError.checkCancellation()
            whole.update(data: block)
            pending.append(block)
            while pending.count >= chunkSize {
                chunkHashes.append(ContentHash(of: pending.prefix(chunkSize)))
                pending.removeFirst(chunkSize)
            }
            read += block.count
            if byteCount > 0 { reporter.report(Double(read) / Double(byteCount)) }
        }
        if !pending.isEmpty { chunkHashes.append(ContentHash(of: pending)) }
        // The file grew or shrank while it was read.
        guard read == byteCount else {
            log.debug("The file was \(byteCount) bytes, then \(read) as it was read: it changed")
            throw .fileAccessFailed
        }
        return try ChunkManifest(
            byteCount: byteCount,
            chunkSize: chunkSize,
            chunkHashes: chunkHashes,
            contentHash: ContentHash(rawRepresentation: Data(whole.finalize()))
        )
    }

    /// Chunk `index` of the file at `url`, checked against `manifest`.
    ///
    /// It reads and hashes one chunk synchronously, on the caller's thread: at the default chunk size that's quick,
    /// but call it from a background task rather than the main actor when chunks are large.
    ///
    /// - Throws: ``MediaError/chunkOutOfRange(index:)`` when the manifest has no such chunk,
    ///   ``MediaError/chunkMismatch(index:)`` when the file changed since its manifest was made, and
    ///   ``MediaError/fileAccessFailed`` when it can't be read.
    public func chunk(_ index: Int, of url: URL, manifest: ChunkManifest) throws(MediaError) -> Chunk {
        let range: Range<Int>
        do throws(MediaError) {
            range = try manifest.byteRange(ofChunk: index)
        } catch {
            log.warning("Turned down chunk \(index): the manifest has \(manifest.chunkCount)")
            throw error
        }
        let data: Data
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            try handle.seek(toOffset: UInt64(range.lowerBound))
            data = try handle.read(upToCount: range.count) ?? Data()
        } catch {
            log.error("Couldn't read chunk \(index): \(error)")
            throw .fileAccessFailed
        }
        guard data.count == range.count, ContentHash(of: data) == manifest.chunkHashes[index] else {
            // On the sending side, a chunk that no longer matches means the file changed: it can't be sent.
            log.error("Chunk \(index) no longer matches the manifest: the file changed since it was made")
            throw .chunkMismatch(index: index)
        }
        log.debug("Read chunk \(index) of \(manifest.chunkCount), \(data.count) bytes")
        return Chunk(index: index, data: data)
    }
}
