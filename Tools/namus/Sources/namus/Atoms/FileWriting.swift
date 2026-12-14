/// Where the command writes, by path: `namus fmt` replaces a source file with its canonical form. The tool writes the
/// disk; a test writes files it holds in memory. Only the command that writes is given it: `namus check` reads.
protocol FileWriting: Sendable {
    /// Replaces the bytes of the file at `path`, which exists, with `bytes`.
    func write(_ bytes: [UInt8], to path: String) throws
}
