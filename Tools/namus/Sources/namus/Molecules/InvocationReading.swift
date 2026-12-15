extension Invocation {
    /// How to use the tool, as `namus help` prints it.
    static let usage = """
        usage: namus check [--json] <folder or file>...
               namus fmt [--check] [--json] <folder or file>...

          check   Check each folder as a project (its files, and the folders inside it), read each .nms
                  file given alone, and report what is wrong: as text, or as JSON with --json. The exit
                  status is 1 when anything is wrong, and 2 when the command line or a path can't be read.

          fmt     Put every .nms file in each folder (and the folders inside it) and each file given in
                  the canonical format, writing each one that isn't. A file with an error is reported
                  and left as it is. With --check, write nothing and report each file that isn't in the
                  format. The exit status is 1 when anything is reported, and 2 when the command line or
                  a path can't be read or written.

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
            return options(of: command, in: arguments.dropFirst(), taking: ["--json"])
                .map { .check(paths: $0.paths, json: $0.flags.contains("--json")) }
        case "fmt":
            return options(of: command, in: arguments.dropFirst(), taking: ["--check", "--json"])
                .map { .format(paths: $0.paths, check: $0.flags.contains("--check"),
                               json: $0.flags.contains("--json")) }
        default:
            return .failure(UsageError(message: "unknown command: \(command)"))
        }
    }

    /// Reads the arguments of `command`, which takes the options `flags`: the paths, and the flags given.
    private static func options(
        of command: String, in arguments: ArraySlice<String>, taking flags: Set<String>
    ) -> Result<(paths: [String], flags: Set<String>), UsageError> {
        var paths: [String] = []
        var given: Set<String> = []
        var optionsEnded = false
        for argument in arguments {
            if optionsEnded || !argument.hasPrefix("-") || argument == "-" {
                paths.append(argument)
            } else if argument == "--" {
                optionsEnded = true
            } else if flags.contains(argument) {
                given.insert(argument)
            } else {
                return .failure(UsageError(message: "unknown option: \(argument)"))
            }
        }
        guard !paths.isEmpty else { return .failure(UsageError(message: "`\(command)` needs a folder or a file")) }
        return .success((paths, given))
    }
}
