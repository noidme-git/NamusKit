import Foundation
import NamusKitCoreTesting
import Testing

/// The one writer of the vectors a relay's tests read: each area's file holds exactly what its suite makes, one case a
/// line, and is rewritten only when a run asks for it.
struct RelayVectorsTests {
    private let write = ["NAMUSKIT_WRITE_RELAY_VECTORS": "1"]

    private let cases = [
        RelayVectors.Case("one", input: ["text": "Café"], expect: ["folded": "cafe"]),
        RelayVectors.Case("two", input: ["text": "B/2"], expect: ["folded": "b/2"])
    ]

    /// What `cases` are as a file, written out by hand: one line each, keys sorted, nothing escaped that needn't be.
    private let file = """
        {"expect":{"folded":"cafe"},"input":{"text":"Café"},"name":"one","v":1}
        {"expect":{"folded":"b/2"},"input":{"text":"B/2"},"name":"two","v":1}

        """

    /// A package in a new temporary folder, and the path of a test file three folders inside it.
    private func package() throws -> (root: URL, testFile: String) {
        let root = FileManager.default.temporaryDirectory.appending(path: "relay-vectors-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("// swift-tools-version: 6.0\n".utf8).write(to: root.appending(path: "Package.swift"))
        let testFile = root.appending(path: "Tests/KitTests/Molecules/AreaVectorTests.swift")
        return (root, testFile.path(percentEncoded: false))
    }

    private func areaFile(in root: URL) -> URL {
        root.appending(path: "relay-vectors/fold.json")
    }

    /// Puts `contents` in the area's file, as a commit would.
    private func commit(_ contents: String, in root: URL) throws {
        let url = areaFile(in: root)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
    }

    private func contents(of url: URL) -> String? {
        (try? Data(contentsOf: url)).flatMap { String(bytes: $0, encoding: .utf8) }
    }

    @Test func aWriteRunMakesTheAreasFileAtThePackagesRootOneCaseALine() throws {
        let (root, testFile) = try package()
        defer { try? FileManager.default.removeItem(at: root) }
        try RelayVectors.check(area: "fold", cases, environment: write, filePath: testFile)
        #expect(contents(of: areaFile(in: root)) == file)
    }

    @Test func aFileHoldingWhatTheSuiteMakesPasses() throws {
        let (root, testFile) = try package()
        defer { try? FileManager.default.removeItem(at: root) }
        try commit(file, in: root)
        try RelayVectors.check(area: "fold", cases, environment: [:], filePath: testFile)
    }

    @Test func aChangedCaseFailsNamingItAndTheFileStaysAsItWas() throws {
        let (root, testFile) = try package()
        defer { try? FileManager.default.removeItem(at: root) }
        try commit(file, in: root)
        let changed = [cases[0], RelayVectors.Case("two", input: ["text": "B/2"], expect: ["folded": "B/2"])]
        let failure = #expect(throws: RelayVectors.Failure.changed(area: "fold", cases: ["two"])) {
            try RelayVectors.check(area: "fold", changed, environment: [:], filePath: testFile)
        }
        #expect(failure?.description.contains("two") == true)
        #expect(failure?.description.contains("Tools/relay-vectors/run.sh") == true)
        #expect(contents(of: areaFile(in: root)) == file)
    }

    @Test func aCaseAddedOrGoneIsNamedToo() throws {
        let (root, testFile) = try package()
        defer { try? FileManager.default.removeItem(at: root) }
        try commit(file, in: root)
        let three = RelayVectors.Case("three", input: ["text": "C"], expect: ["folded": "c"])
        #expect(throws: RelayVectors.Failure.changed(area: "fold", cases: ["three", "two"])) {
            try RelayVectors.check(area: "fold", [cases[0], three], environment: [:], filePath: testFile)
        }
    }

    /// The committed file with every case's line as it should be, but laid out otherwise.
    private static let relaidFiles = [
        "a trailing blank line": """
            {"expect":{"folded":"cafe"},"input":{"text":"Café"},"name":"one","v":1}
            {"expect":{"folded":"b/2"},"input":{"text":"B/2"},"name":"two","v":1}


            """,
        "a line that isn't a case": """
            {"expect":{"folded":"cafe"},"input":{"text":"Café"},"name":"one","v":1}
            <<<<<<< HEAD
            {"expect":{"folded":"b/2"},"input":{"text":"B/2"},"name":"two","v":1}

            """,
        "the cases in another order": """
            {"expect":{"folded":"b/2"},"input":{"text":"B/2"},"name":"two","v":1}
            {"expect":{"folded":"cafe"},"input":{"text":"Café"},"name":"one","v":1}

            """
    ]

    @Test(arguments: relaidFiles.keys.sorted())
    func aFileWhoseCasesAllMatchButNotItsLayoutSaysSoNamingNoCase(layout: String) throws {
        let (root, testFile) = try package()
        defer { try? FileManager.default.removeItem(at: root) }
        try commit(try #require(Self.relaidFiles[layout]), in: root)
        let failure = #expect(throws: RelayVectors.Failure.changed(area: "fold", cases: [])) {
            try RelayVectors.check(area: "fold", cases, environment: [:], filePath: testFile)
        }
        #expect(failure?.description.contains(
            "in its layout (the order of its cases, or a line that isn't a case)"
        ) == true)
    }

    @Test(arguments: [[:], ["NAMUSKIT_WRITE_RELAY_VECTORS": "0"]])
    func aMissingFileFailsWithTheHintAndNothingIsWritten(environment: [String: String]) throws {
        let (root, testFile) = try package()
        defer { try? FileManager.default.removeItem(at: root) }
        let failure = #expect(throws: RelayVectors.Failure.missing(area: "fold")) {
            try RelayVectors.check(area: "fold", cases, environment: environment, filePath: testFile)
        }
        #expect(failure?.description.contains("Tools/relay-vectors/run.sh") == true)
        #expect(FileManager.default.fileExists(atPath: areaFile(in: root).path(percentEncoded: false)) == false)
    }

    @Test func aWriteRunReplacesAStaleFileAndTheNextCompareRunPasses() throws {
        let (root, testFile) = try package()
        defer { try? FileManager.default.removeItem(at: root) }
        try commit("{\"v\":1,\"name\":\"old\"}\n", in: root)
        try RelayVectors.check(area: "fold", cases, environment: write, filePath: testFile)
        #expect(contents(of: areaFile(in: root)) == file)
        try RelayVectors.check(area: "fold", cases, environment: [:], filePath: testFile)
    }

    @Test func twoCasesWithOneNameFailBeforeAnythingIsWritten() throws {
        let (root, testFile) = try package()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(throws: RelayVectors.Failure.repeatedName(area: "fold", name: "one")) {
            try RelayVectors.check(area: "fold", cases + [cases[0]], environment: write, filePath: testFile)
        }
        #expect(FileManager.default.fileExists(atPath: areaFile(in: root).path(percentEncoded: false)) == false)
    }

    @Test(arguments: ["", "Café Test", "two words", "Upper", "snake_case", "trailing-", "-leading", "double--hyphen"])
    func aCaseNameThatIsntLowercaseWordsWithHyphensFailsBeforeAnythingIsWritten(name: String) throws {
        let (root, testFile) = try package()
        defer { try? FileManager.default.removeItem(at: root) }
        let odd = RelayVectors.Case(name, input: ["text": "C"], expect: ["folded": "c"])
        let failure = #expect(throws: RelayVectors.Failure.invalidName(area: "fold", name: name)) {
            try RelayVectors.check(area: "fold", cases + [odd], environment: write, filePath: testFile)
        }
        #expect(failure?.description.contains("words joined by hyphens") == true)
        let folder = root.appending(path: "relay-vectors")
        #expect(FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) == false)
    }

    @Test(arguments: ["", "../fold", "Fold", "manifest", "fold.json", "fold area"])
    func anAreaNameThatIsntLowercaseWordsWithHyphensFails(area: String) throws {
        let (root, testFile) = try package()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(throws: RelayVectors.Failure.invalidArea(area)) {
            try RelayVectors.check(area: area, cases, environment: write, filePath: testFile)
        }
        let folder = root.appending(path: "relay-vectors")
        #expect(FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) == false)
    }

    @Test func aTestFileOutsideAnyPackageFails() {
        let outside = FileManager.default.temporaryDirectory
            .appending(path: "no-package-\(UUID().uuidString)/Tests/AreaVectorTests.swift")
        #expect(throws: RelayVectors.Failure.noPackage) {
            try RelayVectors.check(area: "fold", cases, environment: [:], filePath: outside.path(percentEncoded: false))
        }
    }
}
