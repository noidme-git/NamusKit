import Foundation
import Testing
@testable import NamusKitMedia

/// A file sent in chunks: its bytes, its manifest and its chunks.
struct ChunkedSource {
    var bytes: Data
    var manifest: ChunkManifest
    var chunks: [Chunk]
}

@Suite("Chunk assembler")
struct ChunkAssemblerTests {
    /// The largest file the tests' assemblers accept.
    static let limit = 1 << 20

    /// A file of `count` sample bytes, its manifest in chunks of `chunkSize`, and its chunks.
    func chunkedSource(_ count: Int, chunkSize: Int, in directory: TemporaryDirectory) async throws -> ChunkedSource {
        let bytes = sampleBytes(count)
        let file = try directory.write(bytes, to: "source.bin")
        let chunker = FileChunker(chunkSize: chunkSize)
        let manifest = try await chunker.manifest(of: file).output
        let chunks = try manifest.chunkHashes.indices.map { index throws(MediaError) in
            try chunker.chunk(index, of: file, manifest: manifest)
        }
        return ChunkedSource(bytes: bytes, manifest: manifest, chunks: chunks)
    }

    @Test("Chunks received in order make the file again")
    func assemblesInOrder() async throws {
        let directory = try TemporaryDirectory()
        let sent = try await chunkedSource(1000, chunkSize: 128, in: directory)
        let bytes = sent.bytes
        let manifest = sent.manifest
        let chunks = sent.chunks
        let target = directory.file("target.bin")
        let assembler = try await ChunkAssembler(manifest: manifest, file: target, maximumByteCount: Self.limit)
        #expect(await assembler.resumeOffset == 0)

        for chunk in chunks { try await assembler.receive(chunk) }
        #expect(await assembler.isComplete)
        #expect(await assembler.resumeOffset == 1000)
        #expect(await assembler.receivedByteCount == 1000)
        try await assembler.finish()
        #expect(try Data(contentsOf: target) == bytes)
    }

    @Test("Chunks received out of order, some twice, make the file again")
    func assemblesOutOfOrder() async throws {
        let directory = try TemporaryDirectory()
        let sent = try await chunkedSource(1000, chunkSize: 128, in: directory)
        let bytes = sent.bytes
        let manifest = sent.manifest
        let chunks = sent.chunks
        let target = directory.file("target.bin")
        let assembler = try await ChunkAssembler(manifest: manifest, file: target, maximumByteCount: Self.limit)

        for index in [7, 2, 2, 0, 5, 1, 7, 3, 6, 4] { try await assembler.receive(chunks[index]) }
        try await assembler.finish()
        #expect(try Data(contentsOf: target) == bytes)
    }

    @Test("The resume offset is the received run from the start; the missing chunks are the gaps")
    func tracksGaps() async throws {
        let directory = try TemporaryDirectory()
        let sent = try await chunkedSource(1000, chunkSize: 128, in: directory)
        let manifest = sent.manifest
        let chunks = sent.chunks
        let assembler = try await ChunkAssembler(
            manifest: manifest,
            file: directory.file("target.bin"),
            maximumByteCount: Self.limit
        )

        try await assembler.receive(chunks[0])
        try await assembler.receive(chunks[1])
        try await assembler.receive(chunks[3])
        #expect(await assembler.resumeOffset == 256)
        #expect(await assembler.missingChunkIndices == [2, 4, 5, 6, 7])
        #expect(await assembler.receivedByteCount == 384)
        #expect(await !assembler.isComplete)
        await #expect(throws: MediaError.incomplete) { try await assembler.finish() }

        try await assembler.receive(chunks[7])
        #expect(await assembler.receivedByteCount == 384 + 1000 - 7 * 128, "the last chunk is shorter")
    }

    @Test("A damaged chunk is refused and not written; the right one is taken after it")
    func refusesDamagedChunk() async throws {
        let directory = try TemporaryDirectory()
        let sent = try await chunkedSource(300, chunkSize: 100, in: directory)
        let bytes = sent.bytes
        let manifest = sent.manifest
        let chunks = sent.chunks
        let target = directory.file("target.bin")
        let assembler = try await ChunkAssembler(manifest: manifest, file: target, maximumByteCount: Self.limit)

        var damaged = chunks[1]
        damaged.data[10] ^= 0x01
        await #expect(throws: MediaError.chunkMismatch(index: 1)) { try await assembler.receive(damaged) }
        await #expect(throws: MediaError.chunkMismatch(index: 1)) {
            try await assembler.receive(Chunk(index: 1, data: chunks[1].data.dropLast()))
        }
        await #expect(throws: MediaError.chunkMismatch(index: 0)) {
            try await assembler.receive(Chunk(index: 0, data: chunks[1].data))
        }
        await #expect(throws: MediaError.chunkOutOfRange(index: 3)) {
            try await assembler.receive(Chunk(index: 3, data: Data()))
        }
        #expect(await assembler.missingChunkIndices == [0, 1, 2])

        for chunk in chunks { try await assembler.receive(chunk) }
        try await assembler.finish()
        #expect(try Data(contentsOf: target) == bytes)
    }

    @Test("A new assembler on a partial file keeps the chunks already there, checked again")
    func resumesAfterRestart() async throws {
        let directory = try TemporaryDirectory()
        let sent = try await chunkedSource(1000, chunkSize: 128, in: directory)
        let bytes = sent.bytes
        let manifest = sent.manifest
        let chunks = sent.chunks
        let target = directory.file("target.bin")

        do {
            let first = try await ChunkAssembler(manifest: manifest, file: target, maximumByteCount: Self.limit)
            for index in [0, 1, 2, 5] { try await first.receive(chunks[index]) }
        }

        let second = try await ChunkAssembler(manifest: manifest, file: target, maximumByteCount: Self.limit)
        #expect(await second.missingChunkIndices == [3, 4, 6, 7])
        #expect(await second.resumeOffset == 384)
        for index in [3, 4, 6, 7] { try await second.receive(chunks[index]) }
        try await second.finish()
        #expect(try Data(contentsOf: target) == bytes)
    }

    @Test("A chunk damaged on disk while the transfer was stopped is asked for again")
    func rechecksAfterRestart() async throws {
        let directory = try TemporaryDirectory()
        let sent = try await chunkedSource(400, chunkSize: 100, in: directory)
        let bytes = sent.bytes
        let manifest = sent.manifest
        let chunks = sent.chunks
        let target = directory.file("target.bin")
        var partial = bytes.prefix(300)
        partial[partial.startIndex + 150] ^= 0xFF
        try Data(partial).write(to: target)

        let assembler = try await ChunkAssembler(manifest: manifest, file: target, maximumByteCount: Self.limit)
        #expect(await assembler.missingChunkIndices == [1, 3])
        #expect(await assembler.resumeOffset == 100)
        try await assembler.receive(chunks[1])
        try await assembler.receive(chunks[3])
        try await assembler.finish()
        #expect(try Data(contentsOf: target) == bytes)
    }

    @Test("A partial file longer than the manifest's size is cut to it")
    func truncatesLongerFile() async throws {
        let directory = try TemporaryDirectory()
        let sent = try await chunkedSource(250, chunkSize: 100, in: directory)
        let bytes = sent.bytes
        let manifest = sent.manifest
        let target = try directory.write(bytes + sampleBytes(50), to: "target.bin")

        let assembler = try await ChunkAssembler(manifest: manifest, file: target, maximumByteCount: Self.limit)
        #expect(await assembler.isComplete)
        try await assembler.finish()
        #expect(try Data(contentsOf: target) == bytes)
    }

    @Test("An empty file is complete at once")
    func emptyFile() async throws {
        let directory = try TemporaryDirectory()
        let sent = try await chunkedSource(0, chunkSize: 100, in: directory)
        let manifest = sent.manifest
        let chunks = sent.chunks
        #expect(chunks.isEmpty)
        let target = directory.file("target.bin")
        let assembler = try await ChunkAssembler(manifest: manifest, file: target, maximumByteCount: Self.limit)
        #expect(await assembler.isComplete)
        #expect(await assembler.resumeOffset == 0)
        try await assembler.finish()
        #expect(try Data(contentsOf: target).isEmpty)
    }

    @Test("A manifest whose chunk hashes don't add up to its whole hash fails at the end")
    func catchesWholeMismatch() async throws {
        let directory = try TemporaryDirectory()
        let sent = try await chunkedSource(300, chunkSize: 100, in: directory)
        let manifest = sent.manifest
        let chunks = sent.chunks
        let forged = try ChunkManifest(
            byteCount: manifest.byteCount,
            chunkSize: manifest.chunkSize,
            chunkHashes: manifest.chunkHashes,
            contentHash: ContentHash(of: Data("something else".utf8))
        )
        let assembler = try await ChunkAssembler(
            manifest: forged,
            file: directory.file("target.bin"),
            maximumByteCount: Self.limit
        )
        for chunk in chunks { try await assembler.receive(chunk) }
        await #expect(throws: MediaError.contentMismatch) { try await assembler.finish() }
    }

    @Test("A file in a directory that doesn't exist can't be accessed")
    func unwritableFile() async throws {
        let directory = try TemporaryDirectory()
        let sent = try await chunkedSource(10, chunkSize: 4, in: directory)
        let manifest = sent.manifest
        await #expect(throws: MediaError.fileAccessFailed) {
            try await ChunkAssembler(
                manifest: manifest,
                file: directory.file("missing/target.bin"),
                maximumByteCount: Self.limit
            )
        }
    }

    @Test("Chunks sent by a resuming sender complete the file")
    func senderAndReceiverResume() async throws {
        let directory = try TemporaryDirectory()
        let sent = try await chunkedSource(1000, chunkSize: 100, in: directory)
        let bytes = sent.bytes
        let manifest = sent.manifest
        let sourceFile = directory.file("source.bin")
        let target = directory.file("target.bin")
        let chunker = FileChunker(chunkSize: 100)

        let first = try await ChunkAssembler(manifest: manifest, file: target, maximumByteCount: Self.limit)
        for index in manifest.chunkIndices(resumingAt: 0).prefix(4) {
            try await first.receive(chunker.chunk(index, of: sourceFile, manifest: manifest))
        }
        let offset = await first.resumeOffset
        #expect(offset == 400)

        let second = try await ChunkAssembler(manifest: manifest, file: target, maximumByteCount: Self.limit)
        for index in manifest.chunkIndices(resumingAt: await second.resumeOffset) {
            try await second.receive(chunker.chunk(index, of: sourceFile, manifest: manifest))
        }
        try await second.finish()
        #expect(try Data(contentsOf: target) == bytes)
    }

    @Test("A manifest describing a file past the limit is refused before anything is created")
    func refusesOversizedManifest() async throws {
        let directory = try TemporaryDirectory()
        let sent = try await chunkedSource(1000, chunkSize: 128, in: directory)
        let manifest = sent.manifest
        let target = directory.file("target.bin")
        await #expect(throws: MediaError.exceedsByteLimit) {
            try await ChunkAssembler(manifest: manifest, file: target, maximumByteCount: 999)
        }
        #expect(!FileManager.default.fileExists(atPath: target.path))
        _ = try await ChunkAssembler(manifest: manifest, file: target, maximumByteCount: 1000)
    }

    @Test("A cancelled assembler stops checking the chunks already in the file")
    func cancelsWhileChecking() async throws {
        let directory = try TemporaryDirectory()
        let sent = try await chunkedSource(1000, chunkSize: 128, in: directory)
        let manifest = sent.manifest
        let target = try directory.write(sent.bytes, to: "target.bin")
        let opening = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await ChunkAssembler(manifest: manifest, file: target, maximumByteCount: Self.limit)
        }
        await #expect(throws: MediaError.cancelled) { _ = try await opening.value }
    }
}
