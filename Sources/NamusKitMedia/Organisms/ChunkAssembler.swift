import CryptoKit
import Foundation
import NamusKitCore

/// Puts a file back together from its chunks as they arrive, in any order, checking each against the file's
/// ``ChunkManifest`` and the whole file at the end.
///
/// The manifest and the chunks come from whoever passes the transfer on, so they're checked against the whole file's
/// hash as the app got it over a channel it trusts, such as an end-to-end encrypted message carrying the file's
/// ``MediaDescriptor``: a manifest for any other file is refused before a chunk is taken.
///
/// Chunks are written straight to their place in the file, so the assembler keeps no more than one chunk in memory.
/// When the transfer stops, through a lost connection or the app quitting, a new assembler on the same file finds the
/// chunks already there and checks them again, so it resumes without any state of its own: send the sender its
/// ``resumeOffset``, or ask for the ``missingChunkIndices``.
///
/// ```swift
/// let assembler = try await ChunkAssembler(
///     manifest: manifest,
///     expecting: descriptor.contentHash,
///     file: partialURL,
///     maximumByteCount: 200 << 20
/// )
/// request(from: await assembler.resumeOffset)
/// for await chunk in incoming {
///     try await assembler.receive(chunk)
///     if await assembler.isComplete { break }
/// }
/// try await assembler.finish()
/// ```
///
/// A manifest comes from the sender, so it can claim any size. Pass the largest file the app accepts, and check the
/// free space on the volume against ``ChunkManifest/byteCount`` before starting a large transfer.
public actor ChunkAssembler {
    /// The manifest chunks are checked against.
    public let manifest: ChunkManifest
    /// The file the chunks are written to.
    public let file: URL

    private var received: [Bool]
    private let handle: FileHandle
    private let log: Log

    /// An assembler that writes `manifest`'s chunks to `file`, keeping the chunks already there.
    ///
    /// A new file is created. An existing one is cut to the manifest's size, and each whole chunk in it is checked
    /// against its hash: those that match count as received, and the rest are written again as they arrive.
    ///
    /// - Parameters:
    ///   - manifest: The file's manifest, as the sender sent it.
    ///   - contentHash: The whole file's SHA-256 as the app got it over a channel it trusts, such as the
    ///     ``MediaDescriptor/contentHash`` of an end-to-end encrypted message. A manifest that lists another is
    ///     refused before anything is created or changed.
    ///   - file: Where the file is put together.
    ///   - maximumByteCount: The largest file accepted, in bytes. A manifest describing a larger one is refused
    ///     before anything is created.
    ///   - log: Where the assembler writes what it receives and checks, under "media.assembler", with sizes and chunk
    ///     numbers but never the file's name or its bytes.
    /// - Throws: ``MediaError/contentMismatch`` when the manifest isn't for the file `contentHash` names,
    ///   ``MediaError/exceedsByteLimit`` when it describes a file larger than `maximumByteCount`,
    ///   ``MediaError/fileAccessFailed`` when the file can't be created, read or written, and
    ///   ``MediaError/cancelled`` when the task is cancelled while existing chunks are checked.
    public init(
        manifest: ChunkManifest,
        expecting contentHash: ContentHash,
        file: URL,
        maximumByteCount: Int,
        log: Log = .disabled
    ) async throws(MediaError) {
        var log = log
        log.category = "media.assembler"
        self.log = log
        guard manifest.contentHash == contentHash else {
            log.warning("Turned down a manifest: it isn't for the file expected")
            throw .contentMismatch
        }
        guard manifest.byteCount <= maximumByteCount else {
            log.warning("""
                Turned down a manifest of \(manifest.byteCount) bytes: the largest file taken is \(maximumByteCount)
                """)
            throw .exceedsByteLimit
        }
        self.manifest = manifest
        self.file = file
        let opened: FileHandle
        do throws(MediaError) {
            opened = try Self.open(file, log: log)
        } catch {
            log.error("Couldn't open the file to put together: \(error)")
            throw error
        }
        do {
            received = try await Self.chunksAlreadyReceived(in: opened, manifest: manifest)
        } catch {
            try? opened.close()
            log.write("Couldn't check the chunks already in the file: \(error)", at: error.logLevel)
            throw error
        }
        handle = opened
        let kept = received.filter { $0 }.count
        if kept > 0 {
            log.info("Resuming a file: \(kept) of \(manifest.chunkCount) chunks are in it already")
        } else {
            log.info("Putting together a file of \(manifest.byteCount) bytes from \(manifest.chunkCount) chunks")
        }
    }

    /// The file at `url`, made if it isn't there, opened for reading and writing.
    private static func open(_ url: URL, log: Log) throws(MediaError) -> FileHandle {
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: url.path) {
            guard fileManager.createFile(atPath: url.path, contents: nil) else { throw .fileAccessFailed }
            log.debug("Made a new file to put together")
        }
        do {
            return try FileHandle(forUpdating: url)
        } catch {
            throw .fileAccessFailed
        }
    }

    deinit {
        try? handle.close()
    }

    /// Which of `manifest`'s chunks the file behind `handle` already holds, after cutting it to the manifest's size.
    /// Read off the actor, as a large partial file takes a while to check.
    @concurrent
    private static func chunksAlreadyReceived(
        in handle: FileHandle,
        manifest: ChunkManifest
    ) async throws(MediaError) -> [Bool] {
        var received = [Bool](repeating: false, count: manifest.chunkCount)
        do {
            var size = Int(try handle.seekToEnd())
            if size > manifest.byteCount {
                try handle.truncate(atOffset: UInt64(manifest.byteCount))
                size = manifest.byteCount
            }
            for index in 0..<manifest.chunkCount {
                try MediaError.checkCancellation()
                let range = try manifest.byteRange(ofChunk: index)
                guard range.upperBound <= size else { break }
                try handle.seek(toOffset: UInt64(range.lowerBound))
                let data = try handle.read(upToCount: range.count) ?? Data()
                received[index] = data.count == range.count && ContentHash(of: data) == manifest.chunkHashes[index]
            }
        } catch let error as MediaError {
            throw error
        } catch {
            throw .fileAccessFailed
        }
        return received
    }

    /// Checks `chunk` against the manifest and writes it to its place in the file. A chunk already received is
    /// ignored, so a chunk sent twice does no harm.
    ///
    /// - Throws: ``MediaError/chunkOutOfRange(index:)`` when the manifest has no such chunk,
    ///   ``MediaError/chunkMismatch(index:)`` when its bytes aren't the ones the manifest lists (nothing is written),
    ///   and ``MediaError/fileAccessFailed`` when it can't be written.
    public func receive(_ chunk: Chunk) throws(MediaError) {
        let range: Range<Int>
        do throws(MediaError) {
            range = try manifest.byteRange(ofChunk: chunk.index)
        } catch {
            log.warning("Turned down chunk \(chunk.index): the manifest has \(manifest.chunkCount)")
            throw error
        }
        guard !received[chunk.index] else {
            log.debug("Chunk \(chunk.index) is in already: ignored")
            return
        }
        guard chunk.data.count == range.count, ContentHash(of: chunk.data) == manifest.chunkHashes[chunk.index] else {
            log.warning("Turned down chunk \(chunk.index): its bytes aren't the ones the manifest lists")
            throw .chunkMismatch(index: chunk.index)
        }
        do {
            try handle.seek(toOffset: UInt64(range.lowerBound))
            try handle.write(contentsOf: chunk.data)
        } catch {
            log.error("Couldn't write chunk \(chunk.index): \(error)")
            throw .fileAccessFailed
        }
        received[chunk.index] = true
        log.debug("Wrote chunk \(chunk.index): \(received.filter { $0 }.count) of \(manifest.chunkCount) are in")
    }

    /// Whether every chunk has been received.
    public var isComplete: Bool {
        !received.contains(false)
    }

    /// How many bytes of the file have been received, in any order.
    public var receivedByteCount: Int {
        received.indices.reduce(0) { total, index in
            received[index] ? total + ((try? manifest.byteRange(ofChunk: index).count) ?? 0) : total
        }
    }

    /// How many bytes from the start of the file are received without a gap: where a sender that sends in order
    /// resumes. The file's size once complete.
    public var resumeOffset: Int {
        guard let firstMissing = received.firstIndex(of: false) else { return manifest.byteCount }
        return firstMissing * manifest.chunkSize
    }

    /// The chunks not yet received, in order.
    public var missingChunkIndices: [Int] {
        received.indices.filter { !received[$0] }
    }

    /// Checks the whole file against the manifest's hash, which is the one expected, once every chunk is in.
    ///
    /// The file is read off the actor, so the assembler goes on answering while a large file is checked. The file
    /// stays where it is either way. After a ``MediaError/contentMismatch``, which only a manifest whose chunk hashes
    /// don't add up to its whole hash can cause, delete it and start again.
    ///
    /// - Throws: ``MediaError/incomplete`` while chunks are missing, ``MediaError/contentMismatch`` when the file's
    ///   SHA-256 isn't the manifest's, ``MediaError/fileAccessFailed`` when it can't be read, and
    ///   ``MediaError/cancelled``.
    public func finish() async throws(MediaError) {
        guard isComplete else {
            log.warning("Can't finish yet: \(missingChunkIndices.count) of \(manifest.chunkCount) chunks are missing")
            throw .incomplete
        }
        do {
            try handle.synchronize()
        } catch {
            log.error("Couldn't save the file to disk: \(error)")
            throw .fileAccessFailed
        }
        let hash: ContentHash
        do throws(MediaError) {
            hash = try await ContentHash(contentsOf: file)
        } catch {
            log.write("Couldn't read the file back to check it: \(error)", at: error.logLevel)
            throw error
        }
        guard hash == manifest.contentHash else {
            log.error("The whole file doesn't match the manifest's hash: it can't be used")
            throw .contentMismatch
        }
        log.info("Put together a file of \(manifest.byteCount) bytes from \(manifest.chunkCount) chunks")
    }
}
