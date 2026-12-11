import NamusKitWire

/// One step that rewrites a file from one format version to the next.
///
/// A migration works on the parsed JSON, before the file's shape is checked, so it can rename and move keys freely.
/// The ``Migrator`` writes the target version into the file after each step, so a step needn't.
struct Migration: Sendable {
    /// The version the step reads.
    let source: FormatVersion
    /// The version the step writes; newer than ``source``.
    let target: FormatVersion
    /// The rewrite. Throwing refuses the file.
    let rewrite: @Sendable (JSONValue) throws -> JSONValue

    /// A step from `source` to `target`.
    init(
        from source: FormatVersion,
        to target: FormatVersion,
        rewrite: @escaping @Sendable (JSONValue) throws -> JSONValue
    ) {
        self.source = source
        self.target = target
        self.rewrite = rewrite
    }
}

/// Brings files written in older format versions up to the version this kit reads, one step at a time.
///
/// The tools that rewrite a project's files and the apps that run one use the same steps, so a file reads the same
/// either way. A file newer than ``current`` is refused by name; an older one with no chain of steps to ``current`` is
/// refused too, never read under the newer meanings.
///
/// The format belongs to the kit, so its migrations do too: every reader uses ``standard``, and no app supplies its
/// own. Version 0.1 is the first format, so ``standard`` has no steps yet.
struct Migrator: Sendable {
    /// The kit's migrations, which every reader applies.
    static let standard = Migrator()

    /// The version files are brought to.
    let current: FormatVersion
    /// The steps, by the version each reads.
    let migrations: [Migration]

    /// A migrator to `current` through `migrations`.
    init(current: FormatVersion = .current, migrations: [Migration] = []) {
        self.current = current
        self.migrations = migrations
    }

    /// `document`, written in `version`, rewritten to ``current``.
    ///
    /// - Throws: ``LanguageError/invalid(_:)`` with `unsupportedVersion` for a version newer than ``current``, or
    ///   `unknownVersion` when no chain of steps leads from `version` to ``current`` or a step throws.
    func migrate(_ document: JSONValue, from version: FormatVersion) throws(LanguageError) -> JSONValue {
        guard version <= current else {
            throw Self.refusal(
                .unsupportedVersion,
                """
                The file is written in format \(version), and this app reads up to \(current). Update the app, or \
                write the file in \(current).
                """
            )
        }
        var document = document
        var version = version
        while version < current {
            guard let step = migrations.first(where: { $0.source == version }), step.target > version,
                step.target <= current
            else {
                throw Self.refusal(
                    .unknownVersion,
                    "No migration brings format \(version) up to \(current). Rewrite the file in \(current)."
                )
            }
            do {
                document = try step.rewrite(document)
            } catch {
                throw Self.refusal(.unknownVersion, "The migration from \(version) to \(step.target) refused the file.")
            }
            version = step.target
            if case .object(var members) = document {
                members[FileFormat.versionKey] = .string(version.description)
                document = .object(members)
            }
        }
        return document
    }

    private static func refusal(_ code: Diagnostic.Code, _ message: String) -> LanguageError {
        .invalid([Diagnostic(code, file: "", at: JSONPointer.root.appending(FileFormat.versionKey), message)])
    }
}
