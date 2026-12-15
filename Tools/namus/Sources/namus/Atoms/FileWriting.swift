/// Where the command writes, by path: `namus fmt` replaces a source file with its canonical form. The tool writes the
/// disk; a test writes files it holds in memory. Only the command that writes is given it: `namus check` reads.
protocol FileWriting: Sendable {
    /// Replaces the bytes of the file at `path`, which exists and holds `original`, with `bytes`, all at once: a reader
    /// sees the old bytes or the new, never part of them.
    ///
    /// The write is refused when the file now holds anything but `original`, as when an editor saved it after the
    /// command read it, so that change isn't lost; and when the file may not be written, such as a file its owner
    /// made read-only. A write that fails leaves the file as it was and says why.
    func write(_ bytes: [UInt8], to path: String, replacing original: [UInt8]) throws(WriteRefusal)
}

/// Why a file can't be written, as the user reads it after the file's path.
struct WriteRefusal: Error, Hashable, Sendable {
    /// What keeps the file from being written, such as "it names no file".
    let reason: String
}
