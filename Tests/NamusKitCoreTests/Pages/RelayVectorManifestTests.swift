import CryptoKit
import Foundation
import Testing

/// relay-vectors/MANIFEST.json, checked on every test run: it lists every area file the kits' vector suites wrote, with
/// the file's SHA-256 and count of cases, so a relay's tests can tell they read the files the kits made. The vector
/// suites check that each file is what its kit makes; this checks that the manifest describes the files.
///
/// It reads the package's whole folder of vectors, whichever kits made them, so it sits with the highest level.
struct RelayVectorManifestTests {
    /// The package's folder of relay vectors.
    static let folder = PackageLayoutTests.root.appending(path: "relay-vectors")

    private let one = #"{"expect":{"folded":"a"},"input":{"text":"A"},"name":"one","v":1}"# + "\n"
    private let two = #"{"expect":{"folded":"b"},"input":{"text":"B"},"name":"two","v":1}"# + "\n"
    /// The SHA-256 of `one` and `two` together, and of `one` alone, worked out with `shasum -a 256`.
    private let bothHash = "6047f0403c8dd79484f6746682854a0a1c791b1f107cb073bb1616033af9d574"
    private let oneHash = "5eec2dc13bb10819b1d027e34a3259e6ab0a31c4d68850115b245e2e29874667"

    // MARK: The package

    @Test("The manifest lists every area file with its SHA-256 and its count of cases")
    func theManifestDescribesTheFiles() throws {
        #expect(try RelayVectorManifest.problems(in: Self.folder) == [], "run Tools/relay-vectors/run.sh")
    }

    // MARK: The check

    /// A new temporary folder of vectors holding `files`, by name.
    private func folder(_ files: [String: String]) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "relay-vectors-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, contents) in files {
            try Data(contents.utf8).write(to: folder.appending(path: name))
        }
        return folder
    }

    /// A manifest listing `areas`, each with its SHA-256 and count of cases.
    private func manifest(_ areas: [String: (sha256: String, cases: Int)]) -> String {
        let entries = areas.map { area, entry in
            #""\#(area)": {"cases": \#(entry.cases), "madeOn": "macOS 26.0 (25A0)", "sha256": "\#(entry.sha256)"}"#
        }
        return #"{"areas": {\#(entries.joined(separator: ", "))}, "v": 1}"#
    }

    @Test func aManifestThatDescribesEveryFileHasNoProblems() throws {
        let folder = try folder([
            "fold.json": one + two,
            "tokens.json": one,
            "MANIFEST.json": manifest(["fold": (bothHash, 2), "tokens": (oneHash, 1)])
        ])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try RelayVectorManifest.problems(in: folder) == [])
    }

    @Test func aFileChangedSinceTheManifestWasWrittenIsNamed() throws {
        let changed = one.replacingOccurrences(of: #""a""#, with: #""z""#) + two
        let folder = try folder(["fold.json": changed, "MANIFEST.json": manifest(["fold": (bothHash, 2)])])
        defer { try? FileManager.default.removeItem(at: folder) }
        let problems = try RelayVectorManifest.problems(in: folder)
        #expect(problems == ["fold.json's SHA-256 isn't the one MANIFEST.json records"])
    }

    @Test func aCountOfCasesThatDiffersIsNamed() throws {
        let folder = try folder(["fold.json": one + two, "MANIFEST.json": manifest(["fold": (bothHash, 3)])])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try RelayVectorManifest.problems(in: folder) == ["fold.json holds 2 cases; MANIFEST.json records 3"])
    }

    @Test func aFileTheManifestDoesntListIsNamed() throws {
        let folder = try folder([
            "fold.json": one + two,
            "tokens.json": one,
            "MANIFEST.json": manifest(["fold": (bothHash, 2)])
        ])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try RelayVectorManifest.problems(in: folder) == ["tokens.json isn't in MANIFEST.json"])
    }

    @Test func anAreaTheManifestListsWithoutItsFileIsNamed() throws {
        let folder = try folder(["MANIFEST.json": manifest(["fold": (bothHash, 2)])])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try RelayVectorManifest.problems(in: folder) == ["MANIFEST.json lists fold, which has no file"])
    }

    @Test func aFolderWithoutAManifestIsAProblem() throws {
        let folder = try folder(["fold.json": one])
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try RelayVectorManifest.problems(in: folder) == ["MANIFEST.json is missing"])
    }
}

/// Reads a folder of relay vectors and its MANIFEST.json, which `Tools/relay-vectors/run.sh` writes.
enum RelayVectorManifest {
    /// What's wrong with the manifest of the vectors in `folder`: a file it doesn't list, a file whose SHA-256 or count
    /// of cases isn't what it records, an area it lists with no file, or no manifest at all.
    static func problems(in folder: URL) throws -> [String] {
        let manifestFile = folder.appending(path: "MANIFEST.json")
        guard let data = try? Data(contentsOf: manifestFile) else { return ["MANIFEST.json is missing"] }
        let manifest = try JSONDecoder().decode(RelayVectorManifestFile.self, from: data)
        guard manifest.version == 1 else {
            return ["MANIFEST.json is version \(manifest.version); this check reads version 1"]
        }
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
            .filter { $0.hasSuffix(".json") && $0 != "MANIFEST.json" }
            .sorted()
        var problems: [String] = []
        for file in files {
            let area = String(file.dropLast(".json".count))
            guard let entry = manifest.areas[area] else {
                problems.append("\(file) isn't in MANIFEST.json")
                continue
            }
            let contents = try Data(contentsOf: folder.appending(path: file))
            let hash = SHA256.hash(data: contents).map { String(format: "%02x", $0) }.joined()
            let cases = contents.count(where: { $0 == UInt8(ascii: "\n") })
            if hash != entry.sha256 {
                problems.append("\(file)'s SHA-256 isn't the one MANIFEST.json records")
            }
            if cases != entry.cases {
                problems.append("\(file) holds \(cases) cases; MANIFEST.json records \(entry.cases)")
            }
        }
        let areas = Set(files.map { String($0.dropLast(".json".count)) })
        for area in manifest.areas.keys.sorted() where !areas.contains(area) {
            problems.append("MANIFEST.json lists \(area), which has no file")
        }
        return problems
    }
}

/// MANIFEST.json, version 1: the format's version, and each area by name.
private struct RelayVectorManifestFile: Decodable {
    /// An area: its file's SHA-256 in lowercase hex, its count of cases (one a line) and the system that made it.
    struct Area: Decodable {
        let cases: Int
        let madeOn: String
        let sha256: String
    }

    let version: Int
    let areas: [String: Area]

    enum CodingKeys: String, CodingKey {
        case version = "v", areas
    }
}
