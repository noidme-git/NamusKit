import CryptoKit
import Foundation
import NamusKitCore
import NamusKitWire

/// The SHA-256 of some bytes: what a receiver checks media against, and what names it in a cache.
///
/// Two files with the same hash have the same bytes, whatever their names. A ``MediaDescriptor`` carries the whole
/// file's hash and a ``ChunkManifest`` one for each chunk too.
public struct ContentHash: Sendable, Hashable, CustomStringConvertible {
    /// How many bytes a hash is.
    public static let byteCount = 32

    /// The hash's 32 bytes.
    public let rawRepresentation: Data

    /// The SHA-256 of `bytes`.
    public init(of bytes: some DataProtocol) {
        rawRepresentation = Data(SHA256.hash(data: bytes))
    }

    /// The SHA-256 of the file at `url`, read a megabyte at a time so a large file never sits in memory whole.
    ///
    /// The file is read off the caller's actor, so hashing a large file from the main actor keeps the interface
    /// responsive.
    ///
    /// - Parameters:
    ///   - url: The file.
    ///   - log: Where to write how many bytes were hashed, or why they couldn't be, under "media.hashes"; never the
    ///     file's name or its hash.
    /// - Throws: ``MediaError/fileAccessFailed`` when the file can't be read, or ``MediaError/cancelled`` when the
    ///   task is cancelled while it's read.
    @concurrent
    public init(contentsOf url: URL, log: Log = .disabled) async throws(MediaError) {
        var log = log
        log.category = "media.hashes"
        var hasher = SHA256()
        var byteCount = 0
        do throws(MediaError) {
            try FileReading.forEachBlock(of: url) { block throws(MediaError) in
                try MediaError.checkCancellation()
                hasher.update(data: block)
                byteCount += block.count
            }
        } catch {
            log.write("Couldn't hash a file: \(error)", at: error.logLevel)
            throw error
        }
        rawRepresentation = Data(hasher.finalize())
        log.debug("Hashed a file of \(byteCount) bytes")
    }

    /// The hash whose 32 bytes are `rawRepresentation`.
    ///
    /// - Throws: ``MediaError/malformedData`` when there aren't exactly 32 bytes.
    public init(rawRepresentation: some DataProtocol) throws(MediaError) {
        guard rawRepresentation.count == Self.byteCount else { throw .malformedData }
        self.rawRepresentation = Data(rawRepresentation)
    }

    /// The hash spelled as 64 hex digits, either letter case.
    ///
    /// - Throws: ``MediaError/malformedData`` when `text` isn't 64 hex digits.
    public init(hexEncoded text: some StringProtocol) throws(MediaError) {
        let bytes: Data
        do { bytes = try Hex.decode(text) } catch { throw .malformedData }
        try self.init(rawRepresentation: bytes)
    }

    /// The hash as 64 lowercase hex digits.
    public func hexEncodedString() -> String {
        Hex.encode(rawRepresentation)
    }

    /// The same as ``hexEncodedString()``.
    public var description: String {
        hexEncodedString()
    }
}

/// Reads files in blocks, so large media is never held in memory whole.
enum FileReading {
    /// How many bytes each block is: a megabyte.
    static let blockSize = 1 << 20

    /// Calls `body` with each block of the file at `url`, in order.
    static func forEachBlock(
        of url: URL,
        blockSize: Int = blockSize,
        _ body: (Data) throws(MediaError) -> Void
    ) throws(MediaError) {
        let handle: FileHandle
        do { handle = try FileHandle(forReadingFrom: url) } catch { throw .fileAccessFailed }
        defer { try? handle.close() }
        while true {
            let block: Data?
            do { block = try handle.read(upToCount: blockSize) } catch { throw .fileAccessFailed }
            guard let block, !block.isEmpty else { return }
            try body(block)
        }
    }

    /// The size of the file at `url`, in bytes.
    static func byteCount(of url: URL) throws(MediaError) -> Int {
        do {
            let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values.isRegularFile == true, let size = values.fileSize else { throw MediaError.fileAccessFailed }
            return size
        } catch {
            throw .fileAccessFailed
        }
    }
}
