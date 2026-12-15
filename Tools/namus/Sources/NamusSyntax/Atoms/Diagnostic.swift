/// One problem a compiler or a formatter reports (spec 7.1): its stable code, how serious it is, where it is, the
/// rule behind it, and a message that says what is wrong and how to fix it.
///
/// The message, ``found``, ``candidates``, the notes of ``related`` and the texts of ``fix`` may quote a source file:
/// they're for the author's own tools. A log, or anything else that leaves the device, carries only the code, the file
/// and the location (7.11).
public struct Diagnostic: Hashable, Sendable {
    /// How serious a problem is (7.3).
    public enum Severity: String, Hashable, Sendable {
        /// The project is refused.
        case error
        /// Something is likely wrong; the project is still accepted.
        case warning
    }

    /// Where a problem is (7.2).
    public enum Location: Hashable, Sendable {
        /// A span of a source file.
        case span(SourceSpan)
        /// An RFC 6901 JSON Pointer into a file read as JSON; the empty pointer is the whole file.
        case pointer(String)
    }

    /// A second place that explains the problem, such as where a name was first declared.
    public struct Related: Hashable, Sendable {
        /// The file the place is in, as ``Diagnostic/file`` writes it.
        public let file: String
        /// The place.
        public let location: Location
        /// A short English phrase, such as `first declared here`.
        public let note: String

        package init(file: String, location: Location, note: String) {
            self.file = file
            self.location = location
            self.note = note
        }
    }

    /// An edit that certainly removes the problem (7.6).
    public struct Fix: Hashable, Sendable {
        /// One replacement: the bytes of ``span`` give way to ``text``.
        public struct Edit: Hashable, Sendable {
            /// The bytes replaced.
            public let span: SourceSpan
            /// What replaces them.
            public let text: String

            package init(span: SourceSpan, text: String) {
                self.span = span
                self.text = text
            }
        }

        /// The edits, in one file, ordered by their start and not overlapping.
        public let edits: [Edit]

        package init(edits: [Edit]) {
            self.edits = edits.sorted { $0.span.start < $1.span.start }
        }
    }

    /// The most names ``candidates`` holds, and the most places ``related`` holds.
    static let listLimit = 8
    /// The most Unicode scalars ``found`` keeps.
    static let foundLimit = 64

    /// The stable code.
    public let code: DiagnosticCode
    /// How serious the problem is.
    public let severity: Severity
    /// The file's path from the project's folder, folders joined by `/`.
    public let file: String
    /// Where the problem is: a span in a source file, a pointer in a JSON file, or nil for a whole file.
    public let location: Location?
    /// The section that defines the rule, such as `4.9`, or `0.1 §8` for a rule of the 0.1 format.
    public let rule: String
    /// The word or token as written, when the problem is one word or token, cut to its first 64 Unicode scalars.
    public let found: String?
    /// For a name nothing declares, the names its place has, nearest first, at most 8.
    public let candidates: [String]
    /// Other places that explain the problem, at most 8.
    public let related: [Related]
    /// An edit that removes the problem, when one is certain.
    public let fix: Fix?
    /// What is wrong and how to fix it, in plain English.
    public let message: String

    package init(
        _ code: DiagnosticCode,
        _ severity: Severity = .error,
        file: String,
        at location: Location?,
        rule: String,
        found: String? = nil,
        candidates: [String] = [],
        related: [Related] = [],
        fix: Fix? = nil,
        message: String
    ) {
        self.code = code
        self.severity = severity
        self.file = file
        self.location = location
        self.rule = rule
        self.found = found.map { String(String.UnicodeScalarView($0.unicodeScalars.prefix(Self.foundLimit))) }
        self.candidates = Array(candidates.prefix(Self.listLimit))
        self.related = Array(related.sorted { $0.precedes($1) }.prefix(Self.listLimit))
        self.fix = fix
        self.message = message
    }

    /// The same diagnostic with `fix`, for a fix that is known only after the problem is reported.
    package func fixed(by fix: Fix) -> Self {
        Self(code, severity, file: file, at: location, rule: rule, found: found, candidates: candidates,
             related: related, fix: fix, message: message)
    }

    /// The same diagnostic with `severity`, for a code whose severity the build decides (7.3).
    package func with(_ severity: Severity) -> Self {
        Self(code, severity, file: file, at: location, rule: rule, found: found, candidates: candidates,
             related: related, fix: fix, message: message)
    }
}
