import CryptoKit
import Foundation

/// Puts a file back together from its chunks as they arrive, in any order, checking each against the file's
/// ``ChunkManifest`` and the whole file at the end.
///
/// Chunks are written straight to their place in the file, so the assembler keeps no more than one chunk in memory.
/// When the transfer stops, through a lost connection or the app quitting, a new assembler on the same file finds the
/// chunks already there and checks them again, so it resumes without any state of its own: send the sender its
/// ``resumeOffset``, or ask for the ``missingChunkIndices``.
///
/// ```swift
/// let assembler = try await ChunkAssembler(manifest: manifest, file: partialURL, maximumByteCount: 200 << 20)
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

    /// An assembler that writes `manifest`'s chunks to `file`, keeping the chunks already there.
    ///
    /// A new file is created. An existing one is cut to the manifest's size, and each whole chunk in it is checked
    /// against its hash: those that match count as received, and the rest are written again as they arrive.
    ///
    /// - Parameters:
    ///   - manifest: The file's manifest, as the sender sent it.
    ///   - file: Where the file is put together.
    ///   - maximumByteCount: The largest file accepted, in bytes. A manifest describing a larger one is refused
    ///     before anything is created.
    /// - Throws: ``MediaError/exceedsByteLimit`` when the manifest describes a file larger than `maximumByteCount`,
    ///   ``MediaError/fileAccessFailed`` when the file can't be created, read or written, and
    ///   ``MediaError/cancelled`` when the task is cancelled while existing chunks are checked.
    public init(manifest: ChunkManifest, file: URL, maximumByteCount: Int) async throws(MediaError) {
        guard manifest.byteCount <= maximumByteCount else { throw .exceedsByteLimit }
        self.manifest = manifest
        self.file = file
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: file.path) {
            guard fileManager.createFile(atPath: file.path, contents: nil) else { throw .fileAccessFailed }
        }
        let opened: FileHandle
        do {
            opened = try FileHandle(forUpdating: file)
        } catch {
            throw .fileAccessFailed
        }
        do {
            received = try await Self.chunksAlreadyReceived(in: opened, manifest: manifest)
        } catch {
            try? opened.close()
            throw error
        }
        handle = opened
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
        let range = try manifest.byteRange(ofChunk: chunk.index)
        guard !received[chunk.index] else { return }
        guard chunk.data.count == range.count, ContentHash(of: chunk.data) == manifest.chunkHashes[chunk.index] else {
            throw .chunkMismatch(index: chunk.index)
        }
        do {
            try handle.seek(toOffset: UInt64(range.lowerBound))
            try handle.write(contentsOf: chunk.data)
        } catch {
            throw .fileAccessFailed
        }
        received[chunk.index] = true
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

    /// Checks the whole file against the manifest's hash, once every chunk is in.
    ///
    /// The file is read off the actor, so the assembler goes on answering while a large file is checked. The file
    /// stays where it is either way. After a ``MediaError/contentMismatch``, which only a manifest whose chunk hashes
    /// don't add up to its whole hash can cause, delete it and start again.
    ///
    /// - Throws: ``MediaError/incomplete`` while chunks are missing, ``MediaError/contentMismatch`` when the file's
    ///   SHA-256 isn't the manifest's, ``MediaError/fileAccessFailed`` when it can't be read, and
    ///   ``MediaError/cancelled``.
    public func finish() async throws(MediaError) {
        guard isComplete else { throw .incomplete }
        do {
            try handle.synchronize()
        } catch {
            throw .fileAccessFailed
        }
        guard try await ContentHash(contentsOf: file) == manifest.contentHash else { throw .contentMismatch }
    }
}
