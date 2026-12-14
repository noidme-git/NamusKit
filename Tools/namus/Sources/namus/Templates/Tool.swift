/// The tool, wired: a command line read, and the command it asks for run.
enum Tool {
    /// Runs the command line `arguments`, the tool's name left out, reading files from `fileSystem`. A command line
    /// the tool can't read gives what is wrong and the usage on standard error, with status 2.
    static func run(_ arguments: [String], fileSystem: any FileSystem) -> CommandResult {
        switch Invocation.reading(arguments) {
        case .success(.check(let paths, let json)):
            CheckCommand(fileSystem: fileSystem).run(paths: paths, json: json)
        case .success(.help):
            CommandResult(output: Invocation.usage, errorOutput: "", status: CommandResult.success)
        case .failure(let error):
            CommandResult(output: "", errorOutput: "namus: \(error.message)\n" + Invocation.usage,
                          status: CommandResult.usageError)
        }
    }
}
