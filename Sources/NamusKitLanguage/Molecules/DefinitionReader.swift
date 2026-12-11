import Foundation
import NamusKitCore
import NamusKitWire

/// Reads one file of a project strictly, treating every byte as untrusted.
///
/// Reading goes in a fixed order, and each step refuses the file with diagnostics that point at the problem:
/// 1. The size limit, before anything is parsed.
/// 2. Strict JSON through Wire's parser: a repeated key, a key in two Unicode forms, a lone surrogate, text that isn't
///    UTF-8, a number a double can't carry, or a byte order mark is refused.
/// 3. Nesting, and every key and string: control characters, DEL and bidi overrides are refused anywhere, and text
///    that looks like a secret is refused in definitions.
/// 4. The format version, always read: a newer one is refused, an older one migrated.
/// 5. The shape of the file's kind, closed at every depth, with exact numbers.
/// 6. The typed definition, its formulas parsed and its types read.
///
/// Reading checks one file alone; the ``Validator`` checks how files refer to each other.
public struct DefinitionReader: Sendable {
    /// The limits files are held to.
    public let limits: Limits
    /// The kit's own migrations, which older files go through: the format is the kit's, so its migrations are too.
    let migrator: Migrator
    private let log: Log

    /// A reader held to `limits`, bringing files in older format versions up to date with the kit's migrations.
    ///
    /// - Parameters:
    ///   - limits: The bounds every file is held to.
    ///   - log: Where the reader notes each file read, migrated or refused, under "language.reader": the file's kind,
    ///     version and diagnostic codes, never its content.
    public init(limits: Limits = .standard, log: Log = .disabled) {
        self.init(limits: limits, migrator: .standard, log: log)
    }

    /// A reader with its own migrations, for testing the steps a later format version adds.
    init(limits: Limits = .standard, migrator: Migrator, log: Log = .disabled) {
        self.limits = limits
        self.migrator = migrator
        var log = log
        log.category = "language.reader"
        self.log = log
    }

    /// The definition in `data`, the file at `path` in its project.
    ///
    /// - Parameters:
    ///   - data: The file's bytes.
    ///   - path: Where the file is, relative to the project's folder, for diagnostics.
    /// - Throws: ``LanguageError/invalid(_:)`` with the file's diagnostics.
    public func read(_ data: Data, path: String) throws(LanguageError) -> Definition {
        try readFile(data, path: path).definition
    }

    /// The definition in `data`, and the version it was written in before any migration, logging the outcome.
    func readFile(
        _ data: Data,
        path: String
    ) throws(LanguageError) -> (definition: Definition, writtenIn: FormatVersion) {
        do {
            let file = try parseFile(data, path: path)
            if file.writtenIn != migrator.current {
                log.notice(
                    """
                    Migrated a \(public: file.definition.kind) file from format \(public: file.writtenIn) to \
                    \(public: migrator.current)
                    """
                )
            }
            log.debug("Read a \(public: file.definition.kind) file of \(data.count) bytes")
            return file
        } catch {
            log.warning("Refused a file of \(data.count) bytes: \(error)")
            throw error
        }
    }

    /// The definition in `data`, and the version it was written in before any migration.
    private func parseFile(
        _ data: Data,
        path: String
    ) throws(LanguageError) -> (definition: Definition, writtenIn: FormatVersion) {
        func refuse(_ code: Diagnostic.Code, at pointer: JSONPointer = .root, _ message: String) -> LanguageError {
            .invalid([Diagnostic(code, file: path, at: pointer, message)])
        }
        guard data.count <= limits.fileBytes else {
            throw refuse(
                .fileTooLarge,
                "The file has \(data.count) bytes; a file has at most \(limits.fileBytes). Split it."
            )
        }
        let document: JSONValue
        do {
            document = try JSONValue(parsing: data)
        } catch {
            throw .invalid([Self.diagnostic(for: error, file: path)])
        }
        let kind: String
        if case .object(let members) = document, case .string(let text)? = members["kind"] {
            kind = text
        } else {
            kind = ""
        }
        var scan = TextScan(file: path, limits: limits, looksForSecrets: kind != "lock")
        _ = scan.scan(document)
        guard scan.diagnostics.isEmpty else { throw .invalid(scan.diagnostics) }

        guard case .object(let members) = document else {
            throw refuse(
                .wrongKind,
                "A file is a JSON object, beginning with \"\(FileFormat.versionKey)\", \"kind\" and \"id\"."
            )
        }
        guard case .string(let versionText)? = members[FileFormat.versionKey] else {
            throw refuse(
                .missingKey,
                """
                Every file begins with "\(FileFormat.versionKey)": the format version, such as \
                "\(FormatVersion.current)".
                """
            )
        }
        guard let version = FormatVersion(versionText) else {
            throw refuse(
                .invalidFormat,
                at: JSONPointer.root.appending(FileFormat.versionKey),
                "Expected a version: major.minor, such as \(FormatVersion.current)."
            )
        }
        let current: JSONValue
        do {
            current = try migrator.migrate(document, from: version)
        } catch {
            throw .invalid(error.diagnostics.map { $0.inFile(path) })
        }
        guard let shape = Grammar.files[kind] else {
            throw refuse(
                .notOneOf, at: JSONPointer.root.appending("kind"),
                "\"kind\" is one of: \(Grammar.kinds.joined(separator: ", "))."
            )
        }
        var checker = ShapeChecker(file: path)
        checker.check(current, against: shape)
        guard checker.diagnostics.isEmpty else { throw .invalid(checker.diagnostics) }

        var decoder = DefinitionDecoder(file: path, limits: limits)
        guard let definition = decoder.decode(current, kind: kind) else { throw .invalid(decoder.diagnostics) }
        return (definition, version)
    }

    /// The diagnostic for a parse failure.
    static func diagnostic(for error: WireError, file: String) -> Diagnostic {
        switch error {
        case .duplicateKey(let offset):
            Diagnostic(
                .duplicateKey,
                file: file,
                at: .root,
                "An object repeats a key, or holds one key in two Unicode forms, at byte \(offset). Keep one."
            )
        case .depthExceedsMaximum(let maximum):
            Diagnostic(.tooDeep, file: file, at: .root, "Arrays and objects nest more than \(maximum) deep.")
        case .invalidCharacter(let offset):
            Diagnostic(.invalidJSON, file: file, at: .root, "The file isn't valid JSON at byte \(offset).")
        case .truncated:
            Diagnostic(.invalidJSON, file: file, at: .root, "The file ends inside a JSON value.")
        case .trailingBytes:
            Diagnostic(.invalidJSON, file: file, at: .root, "The file holds more than one JSON value.")
        case .invalidUTF8:
            Diagnostic(.invalidJSON, file: file, at: .root, "The file isn't UTF-8.")
        case .unrepresentableNumber:
            Diagnostic(
                .invalidJSON,
                file: file,
                at: .root,
                "A number can't be read exactly. Write large identifiers as strings."
            )
        default:
            Diagnostic(.invalidJSON, file: file, at: .root, "The file isn't strict JSON.")
        }
    }
}

extension Diagnostic {
    /// The same diagnostic, in `file`.
    func inFile(_ file: String) -> Diagnostic {
        Diagnostic(code, severity, file: file, at: pointer, message)
    }
}
