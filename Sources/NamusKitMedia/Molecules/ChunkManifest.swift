import Foundation
import NamusKitWire

/// A file's list of chunks for sending it in pieces: its size, the chunk size, every chunk's SHA-256 and the whole
/// file's.
///
/// Every chunk but the last is ``chunkSize`` bytes; the last holds what's left. A receiver checks each chunk as it
/// arrives and the whole file at the end, so a damaged or forged chunk is refused on its own and sent again, and a
/// transfer can resume from where it stopped.
///
/// The manifest travels with the chunks, so it proves nothing on its own: whoever passes them on could send a
/// manifest and chunks of another file. Send the whole file's hash over a channel the receiver trusts, as a
/// ``MediaDescriptor``'s ``MediaDescriptor/contentHash``, and the ``ChunkAssembler`` refuses a manifest that lists
/// another.
///
/// Make one with ``FileChunker/manifest(of:)``, send its ``rawRepresentation`` ahead of the chunks, and give it to a
/// ``ChunkAssembler`` on the other side with the hash the receiver trusts.
public struct ChunkManifest: Sendable, Hashable {
    /// The largest chunk size accepted: 16 MiB.
    public static let maximumChunkSize = 16 << 20

    /// The file's size, in bytes.
    public let byteCount: Int
    /// How many bytes each chunk is, all but the last.
    public let chunkSize: Int
    /// Each chunk's SHA-256, in order.
    public let chunkHashes: [ContentHash]
    /// The whole file's SHA-256.
    public let contentHash: ContentHash

    /// A manifest of a file of `byteCount` bytes, cut into chunks of `chunkSize`, with their hashes.
    ///
    /// - Throws: ``MediaError/malformedData`` when `byteCount` is negative, `chunkSize` is outside
    ///   1...``maximumChunkSize``, or there isn't one hash for each chunk.
    public init(
        byteCount: Int,
        chunkSize: Int,
        chunkHashes: [ContentHash],
        contentHash: ContentHash
    ) throws(MediaError) {
        guard byteCount >= 0, (1...Self.maximumChunkSize).contains(chunkSize),
              chunkHashes.count == Self.chunkCount(byteCount: byteCount, chunkSize: chunkSize) else {
            throw .malformedData
        }
        self.byteCount = byteCount
        self.chunkSize = chunkSize
        self.chunkHashes = chunkHashes
        self.contentHash = contentHash
    }

    /// How many chunks the file is cut into: none for an empty file.
    public var chunkCount: Int {
        chunkHashes.count
    }

    /// Where chunk `index` lies in the file, in bytes.
    ///
    /// - Throws: ``MediaError/chunkOutOfRange(index:)`` when there's no such chunk.
    public func byteRange(ofChunk index: Int) throws(MediaError) -> Range<Int> {
        guard chunkHashes.indices.contains(index) else { throw .chunkOutOfRange(index: index) }
        let start = index * chunkSize
        return start..<min(byteCount, start + chunkSize)
    }

    /// The chunks to send to resume a transfer at `offset`, the number of bytes the receiver already holds in order:
    /// from the chunk that holds that byte to the last. All of them for an offset of zero or less, none for one at or
    /// past the end.
    public func chunkIndices(resumingAt offset: Int) -> Range<Int> {
        guard offset < byteCount else { return chunkCount..<chunkCount }
        let first = min(chunkCount, max(0, offset) / chunkSize)
        return first..<chunkCount
    }

    static func chunkCount(byteCount: Int, chunkSize: Int) -> Int {
        byteCount / chunkSize + (byteCount % chunkSize == 0 ? 0 : 1)
    }

    // MARK: Encoding

    private enum Tag: UInt64, CaseIterable {
        case byteCount = 1, chunkSize, contentHash, chunkHashes
    }

    /// The manifest in its compact binary form: a format version, then the size, the chunk size, the whole file's
    /// hash and every chunk's hash, 32 bytes each.
    public var rawRepresentation: Data {
        var fields = TLVFieldWriter()
        fields.append(Tag.byteCount.rawValue, varints: UInt64(byteCount))
        fields.append(Tag.chunkSize.rawValue, varints: UInt64(chunkSize))
        fields.append(Tag.contentHash.rawValue, contentHash.rawRepresentation)
        var hashes = Data(capacity: chunkHashes.count * ContentHash.byteCount)
        for hash in chunkHashes { hashes.append(hash.rawRepresentation) }
        fields.append(Tag.chunkHashes.rawValue, hashes)
        return RecordLayout.encode(fields.records)
    }

    /// The manifest `rawRepresentation` holds.
    ///
    /// - Throws: ``MediaError/unsupportedVersion`` when it was written in a newer format, and
    ///   ``MediaError/malformedData`` when it can't be read, lacks a field, or its hashes don't match its chunks.
    public init(rawRepresentation: some DataProtocol) throws(MediaError) {
        let fields = try RecordLayout.decode(rawRepresentation, knownTags: 1..<UInt64(Tag.allCases.count + 1))
        let byteCount = try fields.requiredInt(Tag.byteCount.rawValue)
        let chunkSize = try fields.requiredInt(Tag.chunkSize.rawValue, maximum: Self.maximumChunkSize)
        let hashes = try fields.required(Tag.chunkHashes.rawValue)
        guard chunkSize > 0, hashes.count % ContentHash.byteCount == 0 else { throw .malformedData }
        var chunkHashes: [ContentHash] = []
        chunkHashes.reserveCapacity(hashes.count / ContentHash.byteCount)
        var start = hashes.startIndex
        while start < hashes.endIndex {
            let end = start + ContentHash.byteCount
            chunkHashes.append(try ContentHash(rawRepresentation: hashes[start..<end]))
            start = end
        }
        try self.init(
            byteCount: byteCount,
            chunkSize: chunkSize,
            chunkHashes: chunkHashes,
            contentHash: ContentHash(rawRepresentation: fields.required(Tag.contentHash.rawValue))
        )
    }
}

/// One piece of a file: its place in the file's ``ChunkManifest``, and its bytes.
public struct Chunk: Sendable, Hashable {
    /// Which chunk it is, counting from zero.
    public var index: Int
    /// Its bytes.
    public var data: Data

    /// Chunk `index`, holding `data`.
    public init(index: Int, data: Data) {
        self.index = index
        self.data = data
    }
}
