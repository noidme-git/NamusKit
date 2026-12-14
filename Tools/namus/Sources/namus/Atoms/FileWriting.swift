/// Where the command writes, by path: `namus fmt` replaces a source file with its canonical form. The tool writes the
/// disk; a test writes files it holds in memory. Only the command that writes is given it: `namus check` reads.
protocol FileWriting: Sendable {
    /// Replaces the bytes of the file at `path`, which exists, with `bytes`, all at once: a reader sees the old bytes
    /// or the new, never part of them, and a write that fails leaves the file as it was and says why.
    func write(_ bytes: [UInt8], to path: String) throws(WriteRefusal)
}

/// Why a file can't be written, as the user reads it after the file's path.
struct WriteRefusal: Error, Hashable, Sendable {
    /// What keeps the file from being written, such as "it names no file".
    let reason: String
}
