/// The tool, wired: a command line read, and the command it asks for run.
enum Tool {
    /// Runs the command line `arguments`, the tool's name left out, reading files from `fileSystem` and writing them
    /// there. A command line the tool can't read gives what is wrong and the usage on standard error, with status 2.
    static func run(_ arguments: [String], fileSystem: any FileSystem & FileWriting) -> CommandResult {
        switch Invocation.reading(arguments) {
        case .success(.check(let paths, let json)):
            CheckCommand(fileSystem: fileSystem).run(paths: paths, json: json)
        case .success(.format(let paths, let check, let json)):
            FormatCommand(fileSystem: fileSystem).run(paths: paths, check: check, json: json)
        case .success(.help):
            CommandResult(output: Invocation.usage, errorOutput: "", status: CommandResult.success)
        case .failure(let error):
            .refused(error.message, then: Invocation.usage)
        }
    }
}
