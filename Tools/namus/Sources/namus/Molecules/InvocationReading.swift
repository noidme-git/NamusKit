extension Invocation {
    /// How to use the tool, as `namus help` prints it.
    static let usage = """
        usage: namus check [--json] <folder or file>...

          check   Check each folder as a project (its files, and the folders inside it), read each .nms
                  file given alone, and report what is wrong: as text, or as JSON with --json. The exit
                  status is 1 when anything is wrong, and 2 when the command line or a path can't be read.

        """

    /// Reads the arguments after the tool's name: a command, then its options and paths in any order. `--` ends the
    /// options, so every argument after it is a path.
    static func reading(_ arguments: [String]) -> Result<Invocation, UsageError> {
        guard let command = arguments.first else {
            return .failure(UsageError(message: "no command: try `namus check <folder>`"))
        }
        switch command {
        case "help", "--help", "-h":
            return .success(.help)
        case "check":
            return checking(arguments.dropFirst())
        default:
            return .failure(UsageError(message: "unknown command: \(command)"))
        }
    }

    /// Reads the arguments of `check`.
    private static func checking(_ arguments: ArraySlice<String>) -> Result<Invocation, UsageError> {
        var paths: [String] = []
        var json = false
        var optionsEnded = false
        for argument in arguments {
            if optionsEnded || !argument.hasPrefix("-") || argument == "-" {
                paths.append(argument)
            } else if argument == "--" {
                optionsEnded = true
            } else if argument == "--json" {
                json = true
            } else {
                return .failure(UsageError(message: "unknown option: \(argument)"))
            }
        }
        guard !paths.isEmpty else { return .failure(UsageError(message: "`check` needs a folder or a file")) }
        return .success(.check(paths: paths, json: json))
    }
}
