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

    /// Creates a store for the files in `directory`.
    ///
    /// - Parameters:
    ///   - directory: Where the files are kept. Nothing is created until the first save.
    ///   - protection: The data protection class for the files, or nil for the system's choice.
    ///   - isExcludedFromBackup: Whether to leave the directory out of backups.
    public init(directory: URL, protection: FileProtectionType? = nil, isExcludedFromBackup: Bool = false) {
        self.directory = directory
        self.protection = protection
        self.isExcludedFromBackup = isExcludedFromBackup
    }

    /// The file URL of `path`, for code that reads or writes the file itself, such as a video player.
    /// Creates nothing.
    ///
    /// - Throws: ``CoreError/invalidPath(_:)``.
    public func url(for path: String) throws -> URL {
        url(for: try StorePath.names(in: path))
    }

    /// The contents of the file at `path`, or nil when there's no file there.
    public func load(_ path: String) throws -> Data? {
        let url = try self.url(for: path)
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

    /// Saves `data` to the file at `path` atomically, creating the directories on the way.
    public func save(_ data: Data, to path: String) throws {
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
        }
    }

    /// Removes the file or directory at `path`, with everything in it. Does nothing when there's nothing there.
    public func remove(_ path: String) throws {
        let url = try self.url(for: path)
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            guard Self.kind(of: url) == .missing else { throw Self.coreError(for: error, at: url) }
        }
    }

    /// The names of the files and directories directly inside the directory at `path`, sorted; hidden files are left
    /// out.
    public func contentsOfDirectory(at path: String) throws -> [String] {
        let url = try path.isEmpty ? directory : self.url(for: path)
        do {
            return try FileManager.default
                .contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
                .map(\.lastPathComponent)
                .sorted()
        } catch {
            switch Self.kind(of: url) {
            case .missing: return []
            case .file: throw CoreError.pathConflict(path)
            case .directory: throw Self.coreError(for: error, at: url)
            }
        }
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
            guard Self.kind(of: directory) == .missing else { throw Self.coreError(for: error, at: directory) }
            return
        }
        var firstFailure: CoreError?
        for item in items {
            do {
                try fileManager.removeItem(at: item)
            } catch {
                if firstFailure == nil, Self.kind(of: item) != .missing {
                    firstFailure = Self.coreError(for: error, at: item)
                }
            }
        }
        if let firstFailure { throw firstFailure }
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

    // MARK: - Diagnosing failures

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
