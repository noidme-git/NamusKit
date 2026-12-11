import CryptoKit
import Foundation
import NamusKitCore
import NamusKitWire

/// The lock, `namus.lock.json`: the SHA-256 of every file a build checked, so an app runs exactly the files that
/// were validated, and a file the lock doesn't list is never read.
///
/// A build tool writes the lock with ``lockFile(for:renderer:)`` after validating a project; at launch, ``AppLoader``
/// checks every file against it before reading any. On a device the bundle's code signature protects the files; the
/// lock makes that boundary checkable, catches a stray or partly updated file, and makes code that tries to read
/// definitions from anywhere else fail a test rather than pass silently.
///
/// ```swift
/// let lock = HashLock(log: log)
/// let bytes = lock.lockFile(for: files, renderer: "0.1.0")
/// ```
public struct HashLock: Sendable {
    /// The lock's file name, at the top of the project.
    public static let fileName = "namus.lock.json"

    private let log: Log

    /// A lock that notes what it writes and checks under "language.lock": counts and codes, never a file's content.
    public init(log: Log = .disabled) {
        var log = log
        log.category = "language.lock"
        self.log = log
    }

    /// The digest the lock lists for `data`: `sha256-` and the SHA-256 in 43 characters of unpadded base64url.
    public static func digest(of data: Data) -> String {
        "sha256-" + Base64URL.encode(SHA256.hash(data: data))
    }

    /// The bytes of a lock listing every file in `files` but the lock itself and the fixtures, which never ship.
    ///
    /// The lock has no dates and no machine names, and its keys are sorted, so two builds of the same files write the
    /// same bytes.
    ///
    /// - Parameters:
    ///   - files: The project's files by their path in its folder.
    ///   - renderer: The version of the renderer the files were checked for, `major.minor.patch`.
    public func lockFile(for files: [String: Data], renderer: String) -> Data {
        var digests: [String: JSONValue] = [:]
        for (path, data) in files where Self.isLocked(path) {
            digests[path] = .string(Self.digest(of: data))
        }
        log.info("Wrote a lock for \(digests.count) file(s)")
        return JSONText.pretty([
            "namus": .string(FormatVersion.current.description),
            "kind": "lock",
            "renderer": .string(renderer),
            "files": .object(digests)
        ])
    }

    /// Whether the lock lists the file at `path`: every file but the lock and the fixtures.
    static func isLocked(_ path: String) -> Bool {
        path != fileName && !path.hasPrefix(ProjectFiles.fixturesFolder + "/")
    }

    /// The problems with `files` against the lock among them: no lock, a file it doesn't list, a file whose digest
    /// differs, or a file it lists that isn't there. Empty when every file is exactly the one the build checked.
    func verify(_ files: ProjectFiles, reader: DefinitionReader) -> [Diagnostic] {
        guard let lockData = files.contents[Self.fileName] else {
            log.error("Refused a project with no lock")
            return [
                Diagnostic(
                    .lockMissing,
                    file: Self.fileName,
                    at: .root,
                    "The project has no lock. Write it with the build tool after validating."
                )
            ]
        }
        let lock: LockFile
        do {
            guard case .lock(let read) = try reader.read(lockData, path: Self.fileName) else {
                log.error("Refused a project whose lock isn't a lock")
                return [
                    Diagnostic(
                        .kindMismatch,
                        file: Self.fileName,
                        at: JSONPointer.root.appending("kind"),
                        "The lock's kind is lock."
                    )
                ]
            }
            lock = read
        } catch {
            log.error("Refused a project whose lock can't be read: \(error)")
            return error.diagnostics
        }
        var problems: [Diagnostic] = []
        for path in files.paths where Self.isLocked(path) {
            guard let expected = lock.files[path] else {
                problems.append(
                    Diagnostic(
                        .unlockedFile,
                        file: path,
                        at: .root,
                        "The lock doesn't list this file, so it's never read. Write the lock again after validating."
                    )
                )
                continue
            }
            if let data = files.contents[path], Self.digest(of: data) != expected {
                problems.append(
                    Diagnostic(
                        .hashMismatch,
                        file: path,
                        at: .root,
                        "The file isn't the one the lock lists. Validate and write the lock again."
                    )
                )
            }
        }
        for path in lock.files.keys.sorted() where files.contents[path] == nil {
            problems.append(
                Diagnostic(.lockedFileMissing, file: path, at: .root, "The lock lists this file, and it isn't there.")
            )
        }
        if problems.isEmpty {
            log.info("Checked \(lock.files.count) file(s) against the lock")
        } else {
            log.error(
                "The lock refused the project: \(problems.count) problem(s), first \(public: problems[0].code.number)"
            )
        }
        return problems
    }
}
