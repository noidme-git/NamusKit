/// What a command line asks the tool to do.
enum Invocation: Hashable, Sendable {
    /// `namus check [--json] <folder or file>…`: check each project folder and read each source file, and report
    /// what is wrong.
    case check(paths: [String], json: Bool)
    /// `namus help`: say how to use the tool.
    case help
    /// `namus fmt [--check] [--json] <folder or file>…`: put every source file in the canonical format, or with
    /// `--check`, report each one that isn't.
    case format(paths: [String], check: Bool, json: Bool)
}

/// A command line the tool can't read, with what is wrong with it.
struct UsageError: Error, Hashable, Sendable {
    /// What is wrong, as the user reads it.
    let message: String
}
