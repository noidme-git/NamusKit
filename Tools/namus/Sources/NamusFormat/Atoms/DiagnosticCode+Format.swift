import NamusSyntax

// MARK: - Format (spec 6.12)

extension DiagnosticCode {
    /// N1050: the file differs from its canonical form. Only `namus fmt --check` reports it.
    public static let notFormatted = Self(1050, "notFormatted")
}
