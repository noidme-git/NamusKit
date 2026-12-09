import Foundation

/// A file being written to replace another: written in a temporary directory of its own on the destination's volume,
/// and moved into place only once it's whole, so a failure never costs the file that was there, and anything the
/// writer leaves beside its file goes with the directory.
struct OutputFile {
    /// Where the file ends up.
    let destination: URL
    /// Where it's written until then.
    let temporary: URL
    private let directory: URL

    /// A temporary file to replace `destination` with.
    ///
    /// - Throws: ``MediaError/fileAccessFailed`` when there's nowhere on the destination's volume to write it.
    init(replacing destination: URL) throws(MediaError) {
        do {
            directory = try FileManager.default.url(
                for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination, create: true
            )
        } catch {
            throw .fileAccessFailed
        }
        self.destination = destination
        temporary = directory.appending(path: destination.lastPathComponent)
    }

    /// Moves the finished file into place, replacing what was at the destination, and removes the temporary
    /// directory.
    ///
    /// - Throws: ``MediaError/fileAccessFailed`` when it can't be moved.
    func moveIntoPlace() throws(MediaError) {
        let fileManager = FileManager.default
        defer { discard() }
        do {
            if fileManager.fileExists(atPath: destination.path) {
                _ = try fileManager.replaceItemAt(destination, withItemAt: temporary)
            } else {
                try fileManager.moveItem(at: temporary, to: destination)
            }
        } catch {
            throw .fileAccessFailed
        }
    }

    /// Removes the temporary directory and whatever is in it.
    func discard() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Whether `first` and `second` name the same file: the same path once standardised and resolved, or, for files
    /// that exist, the same file on disk, as two spellings of one name on a case-insensitive volume do.
    static func isSameFile(_ first: URL, _ second: URL) -> Bool {
        let resolved = [first, second].map { $0.standardizedFileURL.resolvingSymlinksInPath() }
        if resolved[0] == resolved[1] { return true }
        let key = URLResourceKey.fileResourceIdentifierKey
        guard let firstIdentifier = try? resolved[0].resourceValues(forKeys: [key]).fileResourceIdentifier,
              let secondIdentifier = try? resolved[1].resourceValues(forKeys: [key]).fileResourceIdentifier else {
            return false
        }
        return firstIdentifier.isEqual(secondIdentifier)
    }
}
