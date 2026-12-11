import Foundation
import NamusKitCore

/// What checking a project found.
public struct ValidationReport: Hashable, Sendable {
    /// Every problem found, errors and warnings, sorted by file, then where in it, then code.
    public let diagnostics: [Diagnostic]
    /// How many screens the project has.
    public let screenCount: Int
    /// How many nodes its screens hold, with fragments inserted; zero when the project has errors.
    public let nodeCount: Int

    /// The errors: each stops the app loading.
    public var errors: [Diagnostic] { diagnostics.filter { $0.severity == .error } }
    /// The warnings: each is worth fixing, and none stops the app loading.
    public var warnings: [Diagnostic] { diagnostics.filter { $0.severity == .warning } }
    /// Whether the project has no errors.
    public var isValid: Bool { !diagnostics.contains { $0.severity == .error } }
}

/// Checks a project folder on a developer's Mac, for tools: the entry the build plugin and a command-line tool call.
///
/// It runs every check an app runs at launch and reports what it found; it never hands out a ``ValidatedApp``, which
/// only ``AppLoader`` makes from an app's own bundle. The kit has no command-line target; a later tool wraps this.
///
/// ```swift
/// let check = ProjectCheck(vocabulary: vocabulary, log: log)
/// let report = check.validate(projectAt: folder)
/// if report.isValid {
///     let lock = try check.lockFile(forProjectAt: folder, renderer: "0.1.0")
/// }
/// ```
public struct ProjectCheck: Sendable {
    private let vocabulary: Vocabulary
    private let limits: Limits
    private let configuration: BuildConfiguration
    private let log: Log

    /// A check against `vocabulary`, for a build of `configuration`, noting what it does under "language.check" and
    /// the parts it uses.
    public init(
        vocabulary: Vocabulary,
        limits: Limits = .standard,
        configuration: BuildConfiguration = .release,
        log: Log = .disabled
    ) {
        self.vocabulary = vocabulary
        self.limits = limits
        self.configuration = configuration
        self.log = log
    }

    /// What's wrong with the project in `folder`, if anything.
    ///
    /// - Parameters:
    ///   - folder: The project's folder: `app.namus.json` at the top, then `screens/`, `fragments/`, `themes/`,
    ///     `data/`, the settings file, the String Catalog and the lock.
    ///   - checksLock: Whether the lock must list every file with its exact digest, as at launch. Pass false while
    ///     editing, before the lock is written again.
    public func validate(projectAt folder: URL, checksLock: Bool = true) -> ValidationReport {
        var log = log
        log.category = "language.check"
        let report: ValidationReport
        do {
            let files = try ProjectFolder(url: folder, limits: limits, log: self.log).read()
            report = check(files, checksLock: checksLock)
        } catch {
            report = ValidationReport(diagnostics: Validator.sorted(error.diagnostics), screenCount: 0, nodeCount: 0)
        }
        if report.isValid {
            log.info("The project is valid, with \(report.warnings.count) warning(s)")
        } else {
            log.notice("The project has \(report.errors.count) error(s) and \(report.warnings.count) warning(s)")
        }
        return report
    }

    /// The lock for the project in `folder`, written only when the project is valid apart from its lock.
    ///
    /// - Parameter renderer: The version of the renderer the project was checked for, `major.minor.patch`.
    /// - Throws: ``LanguageError/invalid(_:)`` with the errors, when there are any.
    public func lockFile(forProjectAt folder: URL, renderer: String) throws(LanguageError) -> Data {
        let files = try ProjectFolder(url: folder, limits: limits, log: log).read()
        let report = check(files, checksLock: false)
        guard report.isValid else { throw .invalid(report.diagnostics) }
        return HashLock(log: log).lockFile(for: files.contents, renderer: renderer)
    }

    private func check(_ files: ProjectFiles, checksLock: Bool) -> ValidationReport {
        let lockProblems =
            checksLock ? HashLock(log: log).verify(files, reader: DefinitionReader(limits: limits, log: log)) : []
        let validator = Validator(vocabulary: vocabulary, limits: limits, configuration: configuration, log: log)
        do {
            let app = try validator.validate(files)
            return ValidationReport(
                diagnostics: Validator.sorted(lockProblems + app.warnings),
                screenCount: app.screens.count,
                nodeCount: lockProblems.isEmpty ? app.nodeCount : 0
            )
        } catch {
            let screens = files.paths.count {
                if case .definition("screen", _) = FileRole(path: $0) { true } else { false }
            }
            return ValidationReport(
                diagnostics: Validator.sorted(lockProblems + error.diagnostics),
                screenCount: screens,
                nodeCount: 0
            )
        }
    }
}
