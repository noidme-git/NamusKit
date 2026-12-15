import Darwin
import Foundation

extension LocalFileSystem: FileWriting {
    /// Replaces the file at `path` with `bytes` all at once, so a reader sees the old text or the new, never part of
    /// one. The new text is written to a file of its own beside the file, which then takes its place; a failed write
    /// leaves the file as it was and removes the file beside it. A link is followed to the file it names, and the
    /// link stays. The file keeps its owner and group, its permissions, its access control list and its extended
    /// attributes.
    ///
    /// Refused: a file another hard link names, since replacing it would leave that link with the old text; a file
    /// that may not be written, though its folder may; and a file that no longer holds `original` just before it is
    /// replaced, or that another file has taken the place of, as when an editor saved it after it was read.
    ///
    /// The file beside it is named after it with a leading `.`, so a folder walk skips it if the tool is stopped
    /// before it takes the file's place.
    func write(_ bytes: [UInt8], to path: String, replacing original: [UInt8]) throws(WriteRefusal) {
        guard let resolved = realpath(path, nil) else { throw .namesNoFile }
        let target = String(cString: resolved)
        free(resolved)
        let opened = open(target, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard opened >= 0 else { throw .failed("reading it", errno) }
        defer { close(opened) }
        let info = try Self.replaceable(target, opened: opened)
        let folder = (target as NSString).deletingLastPathComponent
        let name = (target as NSString).lastPathComponent
        var template = Array("\(folder)/.\(name).namus-XXXXXX".utf8CString)
        let replacement = template.withUnsafeMutableBufferPointer { mkstemp($0.baseAddress!) }
        guard replacement >= 0 else { throw .failed("making a file beside it", errno) }
        let temporary = template.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        var isInPlace = false
        defer {
            close(replacement)
            if !isInPlace { unlink(temporary) }
        }
        guard Self.writeAll(bytes, to: replacement) else { throw .failed("writing the new text", errno) }
        try Self.keep(info, of: opened, on: replacement)
        guard fsync(replacement) == 0 else { throw .failed("writing the new text", errno) }
        guard Self.isUnchanged(target, opened: opened, info: info, holding: original) else { throw .changed }
        guard rename(temporary, target) == 0 else { throw .failed("putting the new text in its place", errno) }
        isInPlace = true
    }

    /// The status of the file `opened` is open on, `target` being its path, when it may be replaced: a regular file
    /// that no other hard link names, since that link would keep the old text, and that the user may write.
    private static func replaceable(_ target: String, opened: Int32) throws(WriteRefusal) -> stat {
        var info = stat()
        guard fstat(opened, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw .namesNoFile }
        guard info.st_nlink == 1 else {
            throw WriteRefusal(reason: "another hard link names it, and that link would keep the old text")
        }
        guard faccessat(AT_FDCWD, target, W_OK, AT_EACCESS) == 0 else {
            let code = errno
            throw [EACCES, EPERM, EROFS].contains(code) ? .readOnly : .failed("checking it may be written", code)
        }
        return info
    }

    /// Gives the file `replacement` is open on what the file `original` is open on holds besides its bytes, `info`
    /// being its status: its owner and group, its permissions, its access control list and its extended attributes.
    private static func keep(_ info: stat, of original: Int32, on replacement: Int32) throws(WriteRefusal) {
        var made = stat()
        guard fstat(replacement, &made) == 0 else { throw .failed("reading the new file's owner", errno) }
        let isOwnerKept = made.st_uid == info.st_uid && made.st_gid == info.st_gid
        guard isOwnerKept || fchown(replacement, info.st_uid, info.st_gid) == 0 else {
            throw .failed("keeping its owner and group", errno)
        }
        guard fchmod(replacement, info.st_mode & 0o7777) == 0 else { throw .failed("keeping its permissions", errno) }
        guard fcopyfile(original, replacement, nil, copyfile_flags_t(COPYFILE_ACL | COPYFILE_XATTR)) == 0 else {
            throw .failed("keeping its access control list and attributes", errno)
        }
    }

    /// Whether `target` still names the file `opened` is open on, `info` being its status then, and that file still
    /// holds `original`, no more and no less.
    private static func isUnchanged(_ target: String, opened: Int32, info: stat, holding original: [UInt8]) -> Bool {
        var now = stat()
        guard stat(target, &now) == 0, now.st_dev == info.st_dev, now.st_ino == info.st_ino else { return false }
        return contents(of: opened, upTo: original.count + 1) == original
    }

    /// At most `limit` bytes from the start of the file `descriptor` is open on, or nil when the disk refuses.
    private static func contents(of descriptor: Int32, upTo limit: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: limit)
        var count = 0
        while count < limit {
            let got = bytes.withUnsafeMutableBytes { buffer in
                pread(descriptor, buffer.baseAddress! + count, limit - count, off_t(count))
            }
            if got < 0, errno == EINTR { continue }
            guard got > 0 else { return got == 0 ? Array(bytes.prefix(count)) : nil }
            count += got
        }
        return bytes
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

private extension WriteRefusal {
    /// The path names nothing, or something other than a file.
    static let namesNoFile = WriteRefusal(reason: "it names no file")

    /// The file may not be written: its permissions, a lock, or a read-only disk.
    static let readOnly = WriteRefusal(reason: "it is read-only")

    /// The file holds other bytes than those read, or another file has taken its place.
    static let changed = WriteRefusal(reason: "it changed while it was formatted")

    /// A step of the write the disk refused, with the system's words for why: `code` is the error number it gave.
    static func failed(_ step: String, _ code: Int32) -> WriteRefusal {
        WriteRefusal(reason: "\(step) failed: \(String(cString: strerror(code)))")
    }
}
