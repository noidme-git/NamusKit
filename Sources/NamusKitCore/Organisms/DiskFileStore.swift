import Foundation

/// A file store that keeps its files on disk, in one directory.
///
/// Saves are atomic: the data goes to a temporary file that then replaces the old one, so a crash mid-save leaves
/// the old contents. Directories are created as paths need them, with the same protection as the files.
///
/// ```swift
/// let drafts = DiskFileStore(
///     directory: .applicationSupportDirectory.appending(path: "Drafts"),
///     protection: .completeUntilFirstUserAuthentication,
///     isExcludedFromBackup: true
/// )
/// try drafts.save(data, to: "today.json")
/// ```
public struct DiskFileStore: FileStore {
    /// The directory the store keeps its files in. It's created with the first save.
    public let directory: URL
    /// The data protection class files and directories are created with, or nil for the one the system gives the
    /// app's new files.
    ///
    /// `.completeUntilFirstUserAuthentication` lets background work, such as a push handled while the device is
    /// locked, read the files; `.complete` keeps them unreadable whenever the device is locked.
    public let protection: FileProtectionType?
    /// Whether ``directory`` is left out of iCloud and computer backups, so its files stay on this device.
    public let isExcludedFromBackup: Bool

    private let log: Log

    /// Creates a store for the files in `directory`.
    ///
    /// - Parameters:
    ///   - directory: Where the files are kept. Nothing is created until the first save.
    ///   - protection: The data protection class for the files, or nil for the system's choice.
    ///   - isExcludedFromBackup: Whether to leave the directory out of backups.
    ///   - log: Where the store writes what it reads, writes and removes, and what fails, under "core.disk-files".
    ///     Paths are written redacted, as their names can be personal.
    public init(
        directory: URL,
        protection: FileProtectionType? = nil,
        isExcludedFromBackup: Bool = false,
        log: Log = .disabled
    ) {
        self.directory = directory
        self.protection = protection
        self.isExcludedFromBackup = isExcludedFromBackup
        var log = log
        log.category = "core.disk-files"
        self.log = log
    }

    /// The file URL of `path`, for code that reads or writes the file itself, such as a video player.
    /// Creates nothing.
    ///
    /// - Throws: ``CoreError/invalidPath(_:)``.
    public func url(for path: String) throws -> URL {
        try reportingFailure(of: .resolve, at: path) {
            url(for: try StorePath.names(in: path))
        }
    }

    /// The contents of the file at `path`, or nil when there's no file there.
    public func load(_ path: String) throws -> Data? {
        let data = try reportingFailure(of: .load, at: path) { () throws -> Data? in
            let url = url(for: try StorePath.names(in: path))
            do {
                return try Data(contentsOf: url)
            } catch {
                switch Self.kind(of: url) {
                case .missing: return nil
                case .directory: throw CoreError.pathConflict(path)
                case .file: throw Self.coreError(for: error, at: url)
                }
            }
        }
        if let data {
            log.debug("Loaded \(data.count) bytes from \(redacted: path)")
        } else {
            log.debug("No file at \(redacted: path)")
        }
        return data
    }

    /// Saves `data` to the file at `path` atomically, creating the directories on the way.
    public func save(_ data: Data, to path: String) throws {
        try reportingFailure(of: .save, at: path) {
            let names = try StorePath.names(in: path)
            let url = self.url(for: names)
            try createDirectories(for: names, path: path)
            // Checked first: an atomic write must never put a file in a directory's place.
            if Self.kind(of: url) == .directory {
                throw CoreError.pathConflict(path)
            }
            do {
                try data.write(to: url, options: writingOptions)
            } catch {
                throw Self.coreError(for: error, at: url)
            }
            if let protection, Self.writingOption(for: protection) == nil {
                // A class the write options can't express is set once the file is in place.
                do {
                    try FileManager.default.setAttributes(
                        [.protectionKey: protection],
                        ofItemAtPath: url.path(percentEncoded: false)
                    )
                } catch {
                    throw Self.coreError(for: error, at: url)
                }
                log.debug("Set the protection class of \(redacted: path) once the file was in place")
            }
        }
        log.debug("Saved \(data.count) bytes to \(redacted: path)")
    }

    /// Creates an empty file at `path` unless something is there already, creating the directories on the way: in
    /// one step, so of two processes creating it at once, one makes it and the other leaves it, and a file another
    /// process made or wrote to in the meantime is never replaced. The file gets the store's protection class, as a
    /// save gives it.
    ///
    /// - Returns: Whether it made the file: false when there was one already.
    /// - Throws: ``CoreError/invalidPath(_:)``; ``CoreError/pathConflict(_:)`` when `path` is a directory or runs
    ///   through a file; or a failure of the store's own, such as ``CoreError/deviceLocked``.
    @discardableResult
    package func createEmptyFile(at path: String) throws -> Bool {
        let isCreated = try reportingFailure(of: .create, at: path) {
            let names = try StorePath.names(in: path)
            let url = self.url(for: names)
            try createDirectories(for: names, path: path)
            let location = url.path(percentEncoded: false)
            let descriptor = open(location, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o666)
            guard descriptor >= 0 else {
                let number = errno
                guard number == EEXIST else {
                    throw Self.coreError(for: POSIXError(POSIXErrorCode(rawValue: number) ?? .EIO), at: url)
                }
                if Self.kind(of: url) == .directory {
                    throw CoreError.pathConflict(path)
                }
                return false
            }
            close(descriptor)
            if let protection {
                do {
                    try FileManager.default.setAttributes([.protectionKey: protection], ofItemAtPath: location)
                } catch {
                    throw Self.coreError(for: error, at: url)
                }
            }
            return true
        }
        if isCreated {
            log.debug("Created an empty file at \(redacted: path)")
        } else {
            log.debug("Left the file already at \(redacted: path)")
        }
        return isCreated
    }

    /// Removes the file or directory at `path`, with everything in it. Does nothing when there's nothing there.
    public func remove(_ path: String) throws {
        let removed = try reportingFailure(of: .remove, at: path) {
            let url = url(for: try StorePath.names(in: path))
            do {
                try FileManager.default.removeItem(at: url)
                return true
            } catch {
                guard Self.kind(of: url) == .missing else { throw Self.coreError(for: error, at: url) }
                return false
            }
        }
        if removed {
            log.debug("Removed \(redacted: path)")
        } else {
            log.debug("Nothing to remove at \(redacted: path)")
        }
    }

    /// The names of the files and directories directly inside the directory at `path`, sorted; hidden files are left
    /// out.
    public func contentsOfDirectory(at path: String) throws -> [String] {
        let names = try reportingFailure(of: .list, at: path) { () throws -> [String]? in
            let url = path.isEmpty ? directory : url(for: try StorePath.names(in: path))
            do {
                return try FileManager.default
                    .contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
                    .map(\.lastPathComponent)
                    .sorted()
            } catch {
                switch Self.kind(of: url) {
                case .missing: return nil
                case .file: throw CoreError.pathConflict(path)
                case .directory: throw Self.coreError(for: error, at: url)
                }
            }
        }
        guard let names else {
            log.debug("No directory at \(redacted: path)")
            return []
        }
        log.debug("Listed \(names.count) items in \(redacted: path)")
        return names
    }

    /// Removes every file and directory in ``directory``, hidden ones included, and keeps the directory itself.
    ///
    /// It removes all it can before throwing the first failure.
    public func removeAll() throws {
        let fileManager = FileManager.default
        let items: [URL]
        do {
            items = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        } catch {
            guard Self.kind(of: directory) == .missing else {
                let failure = Self.coreError(for: error, at: directory)
                log.error("Couldn't list the store's directory to remove everything: \(failure)")
                throw failure
            }
            log.debug("Nothing to remove: the store's directory isn't there")
            return
        }
        var failedCount = 0
        var firstFailure: CoreError?
        for item in items {
            do {
                try fileManager.removeItem(at: item)
            } catch {
                guard Self.kind(of: item) != .missing else { continue }
                failedCount += 1
                if firstFailure == nil {
                    firstFailure = Self.coreError(for: error, at: item)
                }
            }
        }
        if let firstFailure {
            log.error("Couldn't remove \(failedCount) of \(items.count) items, the first with \(firstFailure)")
            throw firstFailure
        }
        log.info("Removed every item: \(items.count)")
    }

    // MARK: - Logging

    /// What the store was doing when it failed, as the log says it.
    private enum Operation: String {
        case resolve = "find the URL of"
        case load
        case save
        case create
        case remove
        case list
    }

    /// Runs `body` and returns what it returns; logs what it throws before throwing it on: a path the store rejects as
    /// a warning, any other failure as an error.
    private func reportingFailure<Value>(
        of operation: Operation,
        at path: String,
        _ body: () throws -> Value
    ) throws -> Value {
        do {
            return try body()
        } catch {
            let isRejectedPath = if case .invalidPath? = error as? CoreError { true } else { false }
            log.write(
                "Couldn't \(public: operation.rawValue) \(redacted: path): \(error)",
                at: isRejectedPath ? .warning : .error
            )
            throw error
        }
    }

    // MARK: - Writing

    private func url(for names: [String]) -> URL {
        names.reduce(directory) { $0.appending(component: $1) }
    }

    /// Creates the directories `names` runs through, and ``directory`` itself.
    private func createDirectories(for names: [String], path: String) throws {
        let parent = url(for: Array(names.dropLast()))
        let attributes = protection.map { [FileAttributeKey.protectionKey: $0] }
        do {
            try FileManager.default.createDirectory(
                at: parent,
                withIntermediateDirectories: true,
                attributes: attributes
            )
        } catch {
            let runsThroughFile = StorePath.ancestors(of: names).contains { ancestor in
                Self.kind(of: directory.appending(path: ancestor)) == .file
            }
            throw runsThroughFile ? CoreError.pathConflict(path) : Self.coreError(for: error, at: parent)
        }
        if isExcludedFromBackup {
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var directory = directory
            do {
                try directory.setResourceValues(values)
            } catch {
                throw Self.coreError(for: error, at: directory)
            }
        }
    }

    private var writingOptions: Data.WritingOptions {
        var options: Data.WritingOptions = .atomic
        if let protection, let option = Self.writingOption(for: protection) {
            options.insert(option)
        }
        return options
    }

    /// The write option for a protection class, or nil for a class the write options don't name.
    static func writingOption(for protection: FileProtectionType) -> Data.WritingOptions? {
        switch protection {
        case .complete: .completeFileProtection
        case .completeUnlessOpen: .completeFileProtectionUnlessOpen
        case .completeUntilFirstUserAuthentication: .completeFileProtectionUntilFirstUserAuthentication
        case .none: .noFileProtection
        default: nil
        }
    }
}

// MARK: - Diagnosing failures

extension DiskFileStore {
    /// What's at a URL.
    enum ItemKind {
        case missing, file, directory
    }

    static func kind(of url: URL) -> ItemKind {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isDirectory) else {
            return .missing
        }
        return isDirectory.boolValue ? .directory : .file
    }

    /// What a file system failure at `url` means for the caller.
    static func coreError(for error: any Error, at url: URL) -> CoreError {
        coreError(for: error, isProtectedWhileLocked: isProtectedWhileLocked(url))
    }

    /// What a file system failure means for the caller.
    ///
    /// - Parameter isProtectedWhileLocked: Whether data protection can explain a refusal of the item that failed.
    static func coreError(for error: any Error, isProtectedWhileLocked: Bool) -> CoreError {
        let nsError = error as NSError
        let posixCode = posixCode(of: nsError)
        if posixCode == ENOSPC
            || (nsError.domain == NSCocoaErrorDomain && nsError.code == CocoaError.fileWriteOutOfSpace.rawValue) {
            return .outOfSpace
        }
        // A file under data protection can't be opened while the device is locked; the system says so with EPERM,
        // as it does for a file locked against changes, a sandbox or a privacy setting, which no unlock changes.
        if posixCode == EPERM, isProtectedWhileLocked {
            return .deviceLocked
        }
        if posixCode == EPERM || posixCode == EACCES {
            return .permissionDenied
        }
        return .unexpected(domain: nsError.domain, code: nsError.code)
    }

    /// Whether data protection can explain a refusal of the item at `url`, or of the directory it goes in when it
    /// isn't there yet: the item has a protection class that locks with the device, and isn't locked against changes,
    /// which refuses whatever the device does.
    ///
    /// Never on the Mac: an app there starts once the person has logged in, and a refusal comes from a permission,
    /// such as a sandbox or privacy setting, or from a file locked against changes.
    static func isProtectedWhileLocked(_ url: URL) -> Bool {
        #if os(macOS)
        return false
        #else
        let fileManager = FileManager.default
        let attributes = (try? fileManager.attributesOfItem(atPath: url.path(percentEncoded: false)))
            ?? (try? fileManager.attributesOfItem(atPath: url.deletingLastPathComponent().path(percentEncoded: false)))
        guard let attributes,
              attributes[.immutable] as? Bool != true,
              let protection = attributes[.protectionKey] as? FileProtectionType
        else { return false }
        return protection != FileProtectionType.none
        #endif
    }

    /// The POSIX code of the failure, or of the failure beneath it.
    private static func posixCode(of error: NSError) -> Int32? {
        if error.domain == NSPOSIXErrorDomain {
            return Int32(error.code)
        }
        guard let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError,
              underlying.domain == NSPOSIXErrorDomain
        else { return nil }
        return Int32(underlying.code)
    }
}
