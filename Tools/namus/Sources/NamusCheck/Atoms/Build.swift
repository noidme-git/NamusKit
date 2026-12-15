import NamusSyntax

/// What a project is checked for (spec 7.3): a debug build, to try the app, or a release build, to ship it. Three
/// codes differ by build: a screen nothing reaches (N0601), a text not yet translated (N0702) and a name not yet
/// read (N1110) are errors in a release build and warnings in a debug build. Nothing else differs.
public enum Build: Sendable {
    /// A build to try the app: those three codes are warnings, and the debug build writes the format string as
    /// each missing translation (8.7.3).
    case debug
    /// A build to ship: those three codes are errors, as every other error is.
    case release

    /// The codes whose severity the build decides.
    static let decidesSeverity: Set<DiagnosticCode> = [.unreachableScreen, .missingLocalization, .unreadName]

    /// `diagnostic` with the severity this build gives it: one of the three codes is a warning in a debug build.
    func holding(_ diagnostic: Diagnostic) -> Diagnostic {
        guard self == .debug, Self.decidesSeverity.contains(diagnostic.code) else { return diagnostic }
        return diagnostic.with(.warning)
    }
}
