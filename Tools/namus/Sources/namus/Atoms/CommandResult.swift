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

    /// A run that couldn't go ahead, with what to tell the user.
    static func refused(_ message: String) -> CommandResult {
        CommandResult(output: "", errorOutput: "namus: \(message)\n", status: usageError)
    }
}
