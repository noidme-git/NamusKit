import NamusFormat
import NamusSyntax

/// `namus fmt`: puts every source file under the paths it is given (``SourceFiles``) in the canonical format (spec
/// chapter 6).
///
/// A file already in its canonical form is not written. Any other is written over with its canonical form, or, with
/// `check`, reported as N1050 and left as it is. A file with a lexical or syntax error has no canonical form: it is
/// reported with its first error and left as it is (2.3), as is a file whose canonical form wouldn't keep it (N1054).
///
/// A path that names nothing, or a file given by a path that doesn't end in `.nms`, stops the run before any file is
/// read. A file the command can't read or write is said on standard error, and the run goes on with the next.
struct FormatCommand {
    /// Where the files are read from and written to.
    let fileSystem: any FileSystem & FileWriting

    /// Formats the files under `paths`, or with `check` only reports those not in the canonical format, as text
    /// (spec 7.9) or as JSON (7.10). The status is 2 when a path or a file can't be read or written, else 1 when
    /// anything is reported.
    func run(paths: [String], check: Bool, json: Bool) -> CommandResult {
        let files = SourceFiles(fileSystem: fileSystem, selection: .sourceFiles)
        let sources: [SourceFiles.Source]
        do throws(SourceFiles.Refusal) {
            sources = try files.sources(at: paths)
        } catch {
            return .refused(error.message)
        }
        var diagnostics: [Diagnostic] = []
        var refusals: [String] = []
        for source in sources {
            do throws(SourceFiles.Refusal) {
                let file = SourceFile(path: source.reported, bytes: try files.bytes(of: source))
                if let diagnostic = check ? CanonicalFormat.check(file) : try format(file, at: source.path) {
                    diagnostics.append(diagnostic)
                }
            } catch {
                refusals.append(error.message)
            }
        }
        return .reporting(diagnostics, json: json, refusals: refusals)
    }

    /// Writes `file`'s canonical form over it at `path` when the two differ; the error that keeps it from having
    /// one, if any.
    private func format(_ file: SourceFile, at path: String) throws(SourceFiles.Refusal) -> Diagnostic? {
        switch CanonicalFormat.format(file) {
        case .refused(let error):
            return error
        case .formatted(let canonical):
            guard canonical != file.bytes else { return nil }
            do throws(WriteRefusal) {
                try fileSystem.write(canonical, to: path, replacing: file.bytes)
            } catch {
                throw SourceFiles.Refusal(message: "can't write \(path): \(error.reason)")
            }
            return nil
        }
    }
}
