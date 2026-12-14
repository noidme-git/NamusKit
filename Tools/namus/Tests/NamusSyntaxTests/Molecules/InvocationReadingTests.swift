import Testing
@testable import namus

/// The command line, read: `namus check [--json] <folder or file>…` and `namus help`.
struct InvocationReadingTests {
    @Test func checkTakesPathsAndJSONInAnyOrder() {
        #expect(Invocation.reading(["check", "--json", "shop"]) == .success(.check(paths: ["shop"], json: true)))
        #expect(Invocation.reading(["check", "shop", "--json", "lib.nms"])
            == .success(.check(paths: ["shop", "lib.nms"], json: true)))
        #expect(Invocation.reading(["check", "shop"]) == .success(.check(paths: ["shop"], json: false)))
    }

    @Test func pathsAfterTwoDashesAreNeverOptions() {
        #expect(Invocation.reading(["check", "--", "--json"]) == .success(.check(paths: ["--json"], json: false)))
    }

    @Test func helpSaysHowToUseTheTool() {
        #expect(Invocation.reading(["help"]) == .success(.help))
        #expect(Invocation.reading(["--help"]) == .success(.help))
        #expect(Invocation.usage.hasPrefix("usage: namus check [--json] <folder or file>..."))
    }

    @Test(arguments: [
        ([], "no command: try `namus check <folder>`"),
        (["check"], "`check` needs a folder or a file"),
        (["check", "--yaml", "shop"], "unknown option: --yaml"),
        (["build", "shop"], "unknown command: build")
    ])
    func aCommandLineTheToolCantReadSaysWhy(arguments: [String], message: String) {
        #expect(Invocation.reading(arguments) == .failure(UsageError(message: message)))
    }
}
