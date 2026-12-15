import NamusSyntax

/// The diagnostics a check finds, by the step of 8.1 that finds them, and which of them count.
///
/// A file with a lexical or syntax error reports that error alone (2.3): once a file's reading error is reported,
/// nothing else is reported about the file. The rules of the IR (step 5) count only when steps 1 to 3 find no error.
/// Each diagnostic has the severity the build gives it (7.3), so a warning of a debug build stops nothing.
struct Findings: Sendable {
    /// What the project is checked for.
    let build: Build
    private var source: [Diagnostic] = []
    private var intermediateRepresentation: [Diagnostic] = []
    private var stopped: Set<String> = []

    /// Reports what reading `tree` found: its first lexical or syntax error alone, or else its value checks.
    mutating func reportReading(of tree: SyntaxTree) {
        source += tree.diagnostics
        if tree.firstError != nil { stopped.insert(tree.source.path) }
    }

    /// Findings of a check for `build`.
    init(build: Build) {
        self.build = build
    }

    /// Reports `diagnostic`, found by `step`, with the severity the build gives it, unless its file stopped at a
    /// reading error.
    mutating func report(_ diagnostic: Diagnostic, at step: Step = .source) {
        guard !stopped.contains(diagnostic.file) else { return }
        switch step {
        case .source: source.append(build.holding(diagnostic))
        case .intermediateRepresentation: intermediateRepresentation.append(build.holding(diagnostic))
        }
    }

    /// Whether steps 1 to 3 found an error.
    var hasSourceError: Bool { source.contains { $0.severity == .error } }

    /// The diagnostics that count (8.1): those of steps 1 to 3, and the IR's too when those found no error.
    var counted: [Diagnostic] {
        hasSourceError ? source : source + intermediateRepresentation
    }

    /// The diagnostics of step 5 that count: none when steps 1 to 3 found an error.
    var countedOfStep5: [Diagnostic] {
        hasSourceError ? [] : intermediateRepresentation
    }
}
