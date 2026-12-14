import NamusFormat
import NamusSyntax

/// `namus fmt`: puts every source file under the paths it is given (``SourceFiles``) in the canonical format (spec
/// chapter 6).
///
/// A file already in its canonical form is not written. Any other is written over with its canonical form, or, with
/// `check`, reported as N1050 and left as it is. A file with a lexical or syntax error has no canonical form: it is
/// reported with its first error and left as it is (2.3). A path the command can't read or write stops the run.
struct FormatCommand {
    /// Where the files are read from and written to.
    let fileSystem: any FileSystem & FileWriting

    /// Formats the files under `paths`, or with `check` only reports those not in the canonical format, as text
    /// (spec 7.9) or as JSON (7.10). The status is 1 when anything is reported, and 2 when a path can't be read or
    /// written.
    func run(paths: [String], check: Bool, json: Bool) -> CommandResult {
        let files = SourceFiles(fileSystem: fileSystem)
        var diagnostics: [Diagnostic] = []
        do throws(SourceFiles.Refusal) {
            for source in try files.sources(at: paths) {
                let file = SourceFile(path: source.reported, bytes: try files.bytes(of: source))
                if let diagnostic = check ? CanonicalFormat.check(file) : try format(file, at: source.path) {
                    diagnostics.append(diagnostic)
                }
            }
        } catch {
            return .refused(error.message)
        }
        return .reporting(diagnostics, json: json)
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
                try fileSystem.write(canonical, to: path)
            } catch {
                throw SourceFiles.Refusal(message: "can't write \(path): \(error.reason)")
            }
            return nil
        }
    }
}
