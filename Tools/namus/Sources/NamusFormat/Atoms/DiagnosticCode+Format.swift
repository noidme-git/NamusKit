import NamusSyntax

// MARK: - Format (spec 6.12)

extension DiagnosticCode {
    /// N1050: the file differs from its canonical form. Only `namus fmt --check` reports it.
    public static let notFormatted = Self(1050, "notFormatted")
    /// N1054: the file has no canonical form that keeps it. Printed in the format it would be over the size limit
    /// (4.13), or would read as another file (6.1), so `namus fmt` leaves it as it is.
    public static let notFormattable = Self(1054, "notFormattable")
}
