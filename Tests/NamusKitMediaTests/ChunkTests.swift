import Foundation
import Testing
@testable import NamusKitMedia

/// Bytes that differ from place to place, so a chunk in the wrong place is caught.
func sampleBytes(_ count: Int) -> Data {
    Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 7 &+ $0 >> 8) })
}

@Suite("Chunk manifests")
struct ChunkManifestTests {
    @Test("A file is cut into whole chunks and a shorter last one, each hashed, with the whole file's hash")
    func cutsIntoChunks() async throws {
        let directory = try TemporaryDirectory()
        let bytes = sampleBytes(10)
        let file = try directory.write(bytes, to: "file.bin")

        let manifest = try await FileChunker(chunkSize: 4).manifest(of: file).output
        #expect(manifest.byteCount == 10)
        #expect(manifest.chunkSize == 4)
        #expect(manifest.chunkCount == 3)
        #expect(try manifest.byteRange(ofChunk: 0) == 0..<4)
        #expect(try manifest.byteRange(ofChunk: 2) == 8..<10)
        #expect(manifest.chunkHashes == [
            ContentHash(of: bytes[0..<4]), ContentHash(of: bytes[4..<8]), ContentHash(of: bytes[8..<10])
        ])
        #expect(manifest.contentHash == ContentHash(of: bytes))
    }

    @Test("A file of whole chunks has no empty chunk at the end")
    func exactMultiple() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.write(sampleBytes(8), to: "file.bin")
        let manifest = try await FileChunker(chunkSize: 4).manifest(of: file).output
        #expect(manifest.chunkCount == 2)
        #expect(try manifest.byteRange(ofChunk: 1) == 4..<8)
    }

    @Test("An empty file has no chunks, and the hash of nothing")
    func emptyFile() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.write(Data(), to: "empty.bin")
        let manifest = try await FileChunker().manifest(of: file).output
        #expect(manifest.chunkCount == 0)
        #expect(manifest.byteCount == 0)
        #expect(manifest.contentHash == ContentHash(of: Data()))
        #expect(manifest.chunkIndices(resumingAt: 0).isEmpty)
    }

    @Test("Chunks larger than a read block are hashed whole")
    func chunksLargerThanBlocks() async throws {
        let directory = try TemporaryDirectory()
        let chunkSize = FileReading.blockSize * 2
        let bytes = sampleBytes(chunkSize + 100)
        let file = try directory.write(bytes, to: "file.bin")
        let manifest = try await FileChunker(chunkSize: chunkSize).manifest(of: file).output
        let expected = [ContentHash(of: bytes.prefix(chunkSize)), ContentHash(of: bytes.dropFirst(chunkSize))]
        #expect(manifest.chunkHashes == expected)
    }

    @Test("Hashing reports progress up to 1")
    func reportsProgress() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.write(sampleBytes(100_000), to: "file.bin")
        let operation = FileChunker(chunkSize: 1000).manifest(of: file)
        let progress = Task {
            var values: [Double] = []
            for await value in operation.progress { values.append(value) }
            return values
        }
        _ = try await operation.output
        let values = await progress.value
        #expect(values.last == 1)
        #expect(values == values.sorted())
    }

    @Test("A missing file can't be accessed")
    func missingFile() async throws {
        let directory = try TemporaryDirectory()
        await #expect(throws: MediaError.fileAccessFailed) {
            try await FileChunker().manifest(of: directory.file("missing")).output
        }
    }

    @Test("Resuming starts at the chunk holding the first byte the receiver lacks", arguments: [
        (-3, 0..<3), (0, 0..<3), (3, 0..<3), (4, 1..<3), (5, 1..<3), (8, 2..<3), (10, 3..<3), (1000, 3..<3)
    ])
    func resumes(offset: Int, expected: Range<Int>) throws {
        let manifest = try ChunkManifest(
            byteCount: 10, chunkSize: 4,
            chunkHashes: Array(repeating: ContentHash(of: Data()), count: 3),
            contentHash: ContentHash(of: Data())
        )
        #expect(manifest.chunkIndices(resumingAt: offset) == expected)
    }

    @Test("A chunk past the last is out of range")
    func outOfRange() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.write(sampleBytes(10), to: "file.bin")
        let manifest = try await FileChunker(chunkSize: 4).manifest(of: file).output
        #expect(throws: MediaError.chunkOutOfRange(index: 3)) { try manifest.byteRange(ofChunk: 3) }
        #expect(throws: MediaError.chunkOutOfRange(index: -1)) { try manifest.byteRange(ofChunk: -1) }
    }

    @Test("A manifest comes back from its bytes unchanged")
    func roundTrips() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.write(sampleBytes(1000), to: "file.bin")
        let manifest = try await FileChunker(chunkSize: 64).manifest(of: file).output
        #expect(try ChunkManifest(rawRepresentation: manifest.rawRepresentation) == manifest)
    }

    @Test("A manifest whose hashes don't match its chunks is refused")
    func refusesInconsistent() throws {
        let hash = ContentHash(of: Data())
        #expect(throws: MediaError.invalidEncoding) {
            try ChunkManifest(byteCount: 10, chunkSize: 4, chunkHashes: [hash, hash], contentHash: hash)
        }
        #expect(throws: MediaError.invalidEncoding) {
            try ChunkManifest(byteCount: 10, chunkSize: 0, chunkHashes: [], contentHash: hash)
        }
        #expect(throws: MediaError.invalidEncoding) {
            try ChunkManifest(byteCount: -1, chunkSize: 4, chunkHashes: [], contentHash: hash)
        }
        #expect(throws: MediaError.invalidEncoding) {
            try ChunkManifest(
                byteCount: 1, chunkSize: ChunkManifest.maximumChunkSize + 1, chunkHashes: [hash], contentHash: hash
            )
        }
    }

    @Test("Bytes with a partial hash, a missing field or an oversized chunk are refused")
    func refusesMalformedBytes() throws {
        let hash = Array(ContentHash(of: Data()).rawRepresentation)
        func record(_ tag: UInt8, _ value: [UInt8]) -> [UInt8] { [tag, UInt8(value.count)] + value }
        // 4 bytes in chunks of 4: one chunk.
        let valid: [UInt8] = [0x01] + record(1, [4]) + record(2, [4]) + record(3, hash) + record(4, hash)
        #expect(try ChunkManifest(rawRepresentation: valid).chunkCount == 1)

        let sizes = record(1, [4]) + record(2, [4])
        let partialHash: [UInt8] = [0x01] + sizes + record(3, hash) + record(4, Array(hash.prefix(31)))
        let noChunkSize: [UInt8] = [0x01] + record(1, [4]) + record(3, hash) + record(4, hash)
        // A chunk size of 32 MiB, twice the maximum.
        let oversized: [UInt8] = [0x01] + record(1, [4]) + record(2, [0x80, 0x80, 0x80, 0x10]) + record(3, hash)
            + record(4, hash)
        for bytes in [partialHash, noChunkSize, oversized] {
            #expect(throws: MediaError.invalidEncoding) { try ChunkManifest(rawRepresentation: bytes) }
        }
        let newer = [0x07] + valid.dropFirst()
        #expect(throws: MediaError.unsupportedVersion(7)) { try ChunkManifest(rawRepresentation: newer) }
    }
}

@Suite("File chunker")
struct FileChunkerTests {
    @Test("A chunk holds its bytes of the file")
    func readsChunk() async throws {
        let directory = try TemporaryDirectory()
        let bytes = sampleBytes(10)
        let file = try directory.write(bytes, to: "file.bin")
        let chunker = FileChunker(chunkSize: 4)
        let manifest = try await chunker.manifest(of: file).output

        #expect(try chunker.chunk(1, of: file, manifest: manifest) == Chunk(index: 1, data: bytes[4..<8]))
        #expect(try chunker.chunk(2, of: file, manifest: manifest).data == bytes[8..<10])
        #expect(throws: MediaError.chunkOutOfRange(index: 3)) { try chunker.chunk(3, of: file, manifest: manifest) }
    }

    @Test("A chunk of a file changed since its manifest is refused")
    func refusesChangedFile() async throws {
        let directory = try TemporaryDirectory()
        var bytes = sampleBytes(10)
        let file = try directory.write(bytes, to: "file.bin")
        let chunker = FileChunker(chunkSize: 4)
        let manifest = try await chunker.manifest(of: file).output

        bytes[5] ^= 0xFF
        try bytes.write(to: file)
        #expect(throws: MediaError.chunkMismatch(index: 1)) { try chunker.chunk(1, of: file, manifest: manifest) }
        #expect(try chunker.chunk(0, of: file, manifest: manifest).data == bytes[0..<4])

        try bytes.prefix(9).write(to: file)
        #expect(throws: MediaError.chunkMismatch(index: 2)) { try chunker.chunk(2, of: file, manifest: manifest) }
    }
}
