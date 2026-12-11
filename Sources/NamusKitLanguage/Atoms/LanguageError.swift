import NamusKitCore

/// What went wrong while reading, checking or running part of a project.
///
/// Every input is untrusted, so every failure is one of these, never a trap. Each case's log summary holds only codes
/// and counts, never a document's text or a value.
public enum LanguageError: Error, Hashable, Sendable {
    /// Why a formula has no value at run time. Each makes the formula unavailable, which fails closed: an optional
    /// property gets nothing, a required one of any type replaces its node with the node's fallback, or with the
    /// renderer's neutral placeholder when there's none, and an `if` counts as false.
    public enum FormulaFailure: String, Error, Hashable, Sendable {
        /// A number was divided by zero, or its remainder taken.
        case divisionByZero
        /// A list was read at an index it doesn't have.
        case indexOutOfRange
        /// Money in two currencies was added, subtracted, compared or divided.
        case currencyMismatch
        /// Text given to `date` isn't an RFC 3339 date, or money's amount or currency isn't valid.
        case invalidArgument
        /// The evaluation used up its step budget.
        case budgetExhausted
        /// A name, member or value the formula reads isn't there, or is null where a value is needed.
        case missingValue
        /// A value isn't of the type the formula needs: the scope doesn't match what was validated.
        case typeMismatch
        /// Arithmetic overflowed: an integer past its range, or a decimal past its digits.
        case overflow
    }

    /// Why a URL can't be built for an endpoint or a link.
    public enum URLFailure: String, Error, Hashable, Sendable {
        /// No endpoint or link has the name, or its backend isn't declared.
        case unknownName
        /// A parameter the URL needs has no value.
        case missingArgument
        /// A value isn't one that can go into a URL, such as a list or a record.
        case notScalar
        /// A path value is empty, `.` or `..`, which would name no segment or walk out of the path.
        case dotSegment
        /// The URL would leave its base URL's scheme, host, port or path.
        case outsideBase
    }

    /// Why remote settings were refused as a whole, keeping every bundled default.
    public enum SettingsRejection: String, Error, Hashable, Sendable {
        /// The app declares no remote settings, or none of its settings may be set remotely.
        case notDeclared
        /// The payload is larger than the limit.
        case tooLarge
        /// The payload isn't the signed envelope: strict JSON with exactly `payload` and `signature`, the payload an
        /// object of exactly `app`, `expires`, `sequence` and `values`.
        case malformed
        /// The payload isn't canonical JSON, so the bytes signed could be read two ways.
        case notCanonical
        /// The signature doesn't verify with the settings file's key.
        case signatureInvalid
        /// The payload was signed for another app.
        case wrongApp
        /// The payload's expiry has passed.
        case expired
        /// The payload's expiry is further off than ``Limits/remoteSettingsLifetime``.
        case expiresTooLate
        /// The payload's sequence is lower than the last one accepted: an older payload, replayed.
        case replayed
    }

    /// The project has errors: each diagnostic says what and where. Warnings come with them.
    case invalid([Diagnostic])
    /// A formula has no value: see the failure.
    case formulaUnavailable(FormulaFailure)
    /// Remote settings were refused as a whole: see the reason.
    case settingsRejected(SettingsRejection)
    /// Content doesn't fit its declared type at the top, so there's no value to show.
    case contentMismatch
    /// A URL can't be built for an endpoint or a link: see the reason.
    case urlUnavailable(URLFailure)

    /// Every diagnostic of ``invalid(_:)``, errors and the warnings that came with them; empty for the other cases.
    public var diagnostics: [Diagnostic] {
        if case .invalid(let diagnostics) = self { return diagnostics }
        return []
    }
}

extension LanguageError: LoggableError {
    /// The case, then only counts and codes: the number of errors and the first error's code.
    public var logDescription: String {
        switch self {
        case .invalid(let diagnostics):
            let errors = diagnostics.filter { $0.severity == .error }
            let first = errors.first.map { " first=\($0.code.number)" } ?? ""
            return "LanguageError.invalid errors=\(errors.count)\(first)"
        case .formulaUnavailable(let failure):
            return "LanguageError.formulaUnavailable \(failure.rawValue)"
        case .settingsRejected(let reason):
            return "LanguageError.settingsRejected \(reason.rawValue)"
        case .contentMismatch:
            return "LanguageError.contentMismatch"
        case .urlUnavailable(let reason):
            return "LanguageError.urlUnavailable \(reason.rawValue)"
        }
    }
}
