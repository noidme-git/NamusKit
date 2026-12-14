import NamusSyntax

/// What a run of the tool gives: what it prints on standard output and on standard error, and its exit status.
struct CommandResult: Hashable, Sendable {
    /// The exit status when the run found no error.
    static let success: Int32 = 0
    /// The exit status when the run reported an error in what it read.
    static let errorsFound: Int32 = 1
    /// The exit status when the tool couldn't run as asked: a bad command line, or a path it can't read.
    static let usageError: Int32 = 2

    /// What goes to standard output.
    let output: String
    /// What goes to standard error.
    let errorOutput: String
    /// The exit status.
    let status: Int32

    /// A run that couldn't go ahead: `message`, what to tell the user, on one line of standard error, and `more`
    /// after it, such as the usage. The message may quote a path or an argument, so it is shown as written
    /// (``CharacterClasses/shownOnOneLine(_:)``): an escape or a line end in it can't act on the terminal.
    static func refused(_ message: String, then more: String = "") -> CommandResult {
        CommandResult(output: "", errorOutput: "namus: \(CharacterClasses.shownOnOneLine(message))\n" + more,
                      status: usageError)
    }

    /// A run that reported `diagnostics`: as text (spec 7.9), or as JSON (7.10), with status 1 when any is an error.
    static func reporting(_ diagnostics: [Diagnostic], json: Bool) -> CommandResult {
        CommandResult(
            output: json ? Diagnostic.json(of: diagnostics) : Diagnostic.text(of: diagnostics),
            errorOutput: "",
            status: diagnostics.contains { $0.severity == .error } ? errorsFound : success
        )
    }
}
