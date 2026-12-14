import Darwin
import Foundation

extension LocalFileSystem: FileWriting {
    /// A file the disk didn't let the command write.
    struct Unwritable: Error {
        /// The file's path.
        let path: String
    }

    /// Replaces the file at `path` with `bytes` all at once, so a reader sees the old text or the new, never part of
    /// one. The new text is written to a file of its own beside the file, which then takes its place; a failed write
    /// leaves the file as it was and removes the file beside it. A link is followed to the file it names, and the
    /// link stays. The file keeps its owner and group, its permissions, its access control list and its extended
    /// attributes. A file that another hard link names is refused, since replacing it would leave that link with the
    /// old text.
    ///
    /// The file beside it is named after it with a leading `.`, so a folder walk skips it if the tool is stopped
    /// before it takes the file's place.
    func write(_ bytes: [UInt8], to path: String) throws {
        guard let resolved = realpath(path, nil) else { throw Unwritable(path: path) }
        let target = String(cString: resolved)
        free(resolved)
        let original = open(target, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard original >= 0 else { throw Unwritable(path: path) }
        defer { close(original) }
        var info = stat()
        guard fstat(original, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else {
            throw Unwritable(path: path)
        }
        let folder = (target as NSString).deletingLastPathComponent
        let name = (target as NSString).lastPathComponent
        var template = Array("\(folder)/.\(name).namus-XXXXXX".utf8CString)
        let replacement = template.withUnsafeMutableBufferPointer { mkstemp($0.baseAddress!) }
        guard replacement >= 0 else { throw Unwritable(path: path) }
        let temporary = template.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        var isInPlace = false
        defer {
            close(replacement)
            if !isInPlace { unlink(temporary) }
        }
        guard Self.writeAll(bytes, to: replacement), Self.keep(info, of: original, on: replacement),
              fsync(replacement) == 0, rename(temporary, target) == 0
        else { throw Unwritable(path: path) }
        isInPlace = true
    }

    /// Gives the file `replacement` is open on what the file `original` is open on holds besides its bytes, `info`
    /// being its status: its owner and group, its permissions, its access control list and its extended attributes.
    /// False when the disk refuses one of them.
    private static func keep(_ info: stat, of original: Int32, on replacement: Int32) -> Bool {
        var made = stat()
        guard fstat(replacement, &made) == 0 else { return false }
        if made.st_uid != info.st_uid || made.st_gid != info.st_gid {
            guard fchown(replacement, info.st_uid, info.st_gid) == 0 else { return false }
        }
        return fchmod(replacement, info.st_mode & 0o7777) == 0
            && fcopyfile(original, replacement, nil, copyfile_flags_t(COPYFILE_ACL | COPYFILE_XATTR)) == 0
    }

    /// Writes all of `bytes` to the file `descriptor` is open on; false when the disk refuses.
    private static func writeAll(_ bytes: [UInt8], to descriptor: Int32) -> Bool {
        var written = 0
        while written < bytes.count {
            let count = bytes[written...].withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return false }
            written += count
        }
        return true
    }
}
