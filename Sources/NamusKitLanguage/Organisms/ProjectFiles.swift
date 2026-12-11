import Foundation
import NamusKitCore

/// The files of a project, by their path in its folder, such as `screens/product.namus.json`.
///
/// Internal on purpose: a project becomes a ``ValidatedApp`` only through ``AppLoader``, which reads an app's bundle,
/// so no public API turns bytes from anywhere else into something a renderer runs.
struct ProjectFiles: Sendable {
    /// The files' bytes, by path.
    var contents: [String: Data]

    init(_ contents: [String: Data] = [:]) {
        self.contents = contents
    }

    /// The paths, sorted, so every pass over a project goes in the same order.
    var paths: [String] { contents.keys.sorted() }

    /// The folder fixtures sit in: sample responses for previews and tests, never shipped, never read at launch.
    static let fixturesFolder = "fixtures"
}

/// Reads a project from a folder on disk: every file in it, bounded before anything is read, never following a link
/// out of the folder.
struct ProjectFolder {
    let url: URL
    let limits: Limits
    let log: Log

    init(url: URL, limits: Limits, log: Log) {
        self.url = url
        self.limits = limits
        var log = log
        log.category = "language.project"
        self.log = log
    }

    /// The files in the folder. Hidden files and the fixtures folder are passed over; a link, a file too large or
    /// a path outside the project's grammar refuses the project.
    func read() throws(LanguageError) -> ProjectFiles {
        do {
            let files = try readFiles()
            log.debug("Read a project of \(files.contents.count) file(s)")
            return files
        } catch {
            log.error("Couldn't read a project: \(error)")
            throw error
        }
    }

    private func readFiles() throws(LanguageError) -> ProjectFiles {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
        let root = url.standardizedFileURL.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path(percentEncoded: false), isDirectory: &isDirectory),
              isDirectory.boolValue,
              let enumerator = FileManager.default.enumerator(
                  at: root,
                  includingPropertiesForKeys: keys,
                  options: [.skipsHiddenFiles, .skipsPackageDescendants]
              ) else {
            throw refusal(.missingManifest, "", "The project's folder isn't there.")
        }
        var found: [(path: String, url: URL)] = []
        var problems: [Diagnostic] = []
        var totalBytes = 0
        for case let file as URL in enumerator {
            let path = relativePath(of: file, in: root)
            let values = try? file.resourceValues(forKeys: Set(keys))
            if values?.isSymbolicLink == true {
                problems.append(
                    Diagnostic(
                        .unexpectedFile,
                        file: path,
                        at: .root,
                        "A project holds files, not links. Replace the link with the file."
                    )
                )
                continue
            }
            if values?.isDirectory == true {
                if path == ProjectFiles.fixturesFolder { enumerator.skipDescendants() }
                continue
            }
            guard values?.isRegularFile == true else { continue }
            let size = values?.fileSize ?? 0
            guard size <= max(limits.fileBytes, limits.stringCatalogBytes) else {
                problems.append(
                    Diagnostic(
                        .fileTooLarge,
                        file: path,
                        at: .root,
                        "The file has \(size) bytes, more than any project file may."
                    )
                )
                continue
            }
            totalBytes += size
            found.append((path, file))
        }
        guard found.count <= limits.files, totalBytes <= limits.projectBytes else {
            throw refusal(
                .projectTooLarge, "",
                """
                The project has \(found.count) files and \(totalBytes) bytes; it has at most \(limits.files) files \
                and \(limits.projectBytes) bytes.
                """
            )
        }
        guard problems.isEmpty else { throw .invalid(problems) }
        var files = ProjectFiles()
        for (path, file) in found {
            guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else {
                problems.append(Diagnostic(.unreadableFile, file: path, at: .root, "The file couldn't be read."))
                continue
            }
            files.contents[path] = data
        }
        guard problems.isEmpty else { throw .invalid(problems) }
        return files
    }

    /// The path of `file` in the project. The enumerator builds each URL from the resolved root, so a link keeps its
    /// own path here rather than its target's.
    private func relativePath(of file: URL, in root: URL) -> String {
        let base = root.standardizedFileURL.pathComponents
        let components = file.standardizedFileURL.pathComponents
        guard components.starts(with: base) else { return file.lastPathComponent }
        return components.dropFirst(base.count).joined(separator: "/")
    }

    private func refusal(_ code: Diagnostic.Code, _ file: String, _ message: String) -> LanguageError {
        .invalid([Diagnostic(code, file: file, at: .root, message)])
    }
}
