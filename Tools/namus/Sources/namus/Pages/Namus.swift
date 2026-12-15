import Foundation

/// The `namus` command: `namus check [--json] <folder or file>…` and
/// `namus fmt [--check] [--json] <folder or file>…`.
@main
struct Namus {
    static func main() {
        let result = Tool.run(Array(CommandLine.arguments.dropFirst()), fileSystem: LocalFileSystem())
        FileHandle.standardOutput.write(Data(result.output.utf8))
        FileHandle.standardError.write(Data(result.errorOutput.utf8))
        exit(result.status)
    }
}
