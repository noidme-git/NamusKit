import Foundation
import NamusSyntax
import Testing
@testable import NamusCheck

/// The compiler's check vectors of the conformance corpus (spec 12.1.3): each project gives its first diagnostic.
/// Every vector is held to it, except those listed below with the reason they can't be yet.
struct CheckVectorTests {
    /// Vectors whose rule the checker does not implement yet, and why. They are run, and must not pass: one that
    /// does is taken off this list.
    static let pending: [String: String] = [
        "check-N0118-match-arm-patterns": "The size of the formula lowering builds from a `match` arm's patterns "
            + "(9.6, 11.10) is measured at lowering, the next job.",
        "check-N0118-formula-nodes": "The size of a lowered formula (11.10) is measured at lowering, the next job.",
        "check-N0118-formula-depth": "The size of a lowered formula (11.10) is measured at lowering, the next job.",
        "check-N0118-formula-length": "The size of a lowered formula (11.10) is measured at lowering, the next job.",
        "check-N0801-bundled-content-of-another-type": "Bundled content is not yet held to the rules of static "
            + "content (11.10).",
        "check-N0116-in-a-resource-file": "Resource files are not yet read under the rules of the 0.1 format, with "
            + "pointers (8.3, 8.7.4).",
        "check-N0110-zero-refresh": "Resource files are not yet read under the rules of the 0.1 format, with "
            + "pointers (8.3): the settings file's `remote.refresh` (11.10)."
    ]

    /// Why a folder of the draft on main lost a file. The vector is right: with both its files, a library and a
    /// screen whose names differ only in letter case, the check gives the vector's first diagnostic, and N1046 only
    /// after it (5.2, 7.4). But the corpus was written on a file system that ignores case, where the two are one
    /// file, so one was lost. Naming the library otherwise only keeps it from being lost there.
    private static let caseCollision = "Its folder lost one of two files whose names differ only in letter case "
        + "when the corpus was written on a file system that ignores case; with both, the vector holds."

    /// Vectors whose folder on main lost a file, and why. They are run, and must not pass until the restored or
    /// renamed files reach main; then they are taken off this list.
    static let knownWrong: [String: String] = [
        "check-N1107-socket-endpoint-in-an-expression":
            "Its folder holds only `live.nms`, which declares `screen Live`. " + caseCollision,
        "check-N0505-spec-8-6-5":
            "Its folder holds only `journal.nms`, which declares `screen Journal`. " + caseCollision,
        "check-N0505-load-more-under-another-sensitive-value":
            "Its folder holds only `journal.nms`, which declares `screen Journal`. " + caseCollision
    ]

    /// Lower vectors whose project lost a file in the same way, and why.
    static let knownWrongProjects: [String: String] = [
        "lower-load-more-under-its-own-status":
            "Its folder holds only `journal.nms`, which declares `screen Journal`. " + caseCollision
    ]

    /// The vectors held to their first diagnostic: all but the pending and the known wrong.
    static let heldVectors = CheckVectors.compiler.filter { knownWrong[$0.id] == nil && pending[$0.id] == nil }

    /// The vectors run but not held: the pending and the known wrong.
    static let listedVectors = CheckVectors.compiler.filter { knownWrong[$0.id] != nil || pending[$0.id] != nil }

    /// The projects of the lower vectors held to being accepted: all but the known wrong.
    static let acceptedProjects = CheckVectors.accepted.filter { knownWrongProjects[$0.id] == nil }

    /// The projects of the lower vectors run but not held: the known wrong.
    static let listedProjects = CheckVectors.accepted.filter { knownWrongProjects[$0.id] != nil }

    @Test func theManifestReads() throws {
        #expect(try CheckVectors.load().count > 200)
        #expect(try CheckVectors.loadAccepted().count > 30)
    }

    @Test(arguments: heldVectors)
    func aVectorGivesItsFirstDiagnostic(_ vector: CheckVector) {
        #expect(vector.outcome() == vector.expected)
    }

    /// A vector listed as pending or known wrong that gives its first diagnostic is taken off its list, so the lists
    /// say only what is true.
    @Test(arguments: listedVectors)
    func aListedVectorDoesNotYetGiveItsFirstDiagnostic(_ vector: CheckVector) {
        #expect(vector.outcome() != vector.expected, "\(vector.id) passes: take it off its list")
    }

    /// A lower vector's project listed as known wrong that is accepted is taken off its list, as a listed check vector
    /// that passes is, so the list can't hide a project that the corpus has put right.
    @Test(arguments: listedProjects)
    func aListedProjectIsNotYetAccepted(_ project: AcceptedProject) {
        #expect(project.outcome() != "accepted", "\(project.id) is accepted: take it off its list")
    }

    @Test func everyListedVectorIsInTheCorpus() {
        let ids = Set(CheckVectors.compiler.map(\.id))
        #expect(Set(Self.pending.keys).subtracting(ids).isEmpty)
        #expect(Set(Self.knownWrong.keys).subtracting(ids).isEmpty)
        #expect(Set(Self.knownWrongProjects.keys).subtracting(CheckVectors.accepted.map(\.id)).isEmpty)
    }

    /// A known wrong vector with the file its folder lost: the screen under its own name, and beside it the library
    /// the screen reads, whose name differs only in letter case.
    struct Restored: Sendable, CustomTestStringConvertible {
        /// The vector.
        let id: String
        /// The screen's file, as the vector names it.
        let screen: String
        /// The library file's text.
        let library: String

        var testDescription: String { id }
    }

    /// The library of 8.6.5's counter-example, and a socket endpoint for `live.feed()`.
    static let restored = [
        Restored(id: "check-N0505-spec-8-6-5", screen: "Journal.nms", library: journal),
        Restored(id: "check-N0505-load-more-under-another-sensitive-value", screen: "Journal.nms", library: journal),
        Restored(id: "check-N1107-socket-endpoint-in-an-expression", screen: "Live.nms",
                 library: "endpoint feed() -> string {\n  socket: .api\n  path: \"feed\"\n}\n")
    ]

    private static let journal = "endpoint entries() -> list<string> sensitive {\n  backend: .api\n  method: .get\n"
        + "  path: \"entries\"\n  pageSize: 20\n}\n"

    /// With both its files, a known wrong vector gives its first diagnostic, and N1046 comes after it (5.2, 7.4):
    /// the vector is right, and only the file system that wrote the corpus lost a file.
    @Test(arguments: restored)
    func aKnownWrongVectorHoldsWithTheFileItsFolderLost(_ restored: Restored) throws {
        let vector = try #require(CheckVectors.compiler.first { $0.id == restored.id })
        let library = restored.screen.lowercased()
        let screen = try #require(vector.files.first { $0.path == library })
        let files = vector.files.filter { $0.path != library } + [
            ProjectFile(path: restored.screen, bytes: screen.bytes),
            ProjectFile(path: library, bytes: Array(restored.library.utf8))
        ]
        let checked = Checker.check(files, with: .conformance)
        #expect(checked.firstError.map { written($0, withCandidates: false) } == vector.expected)
        let all = checked.diagnostics.map { written($0, withCandidates: false) }
        #expect(all.contains { $0.hasPrefix("N1046 \(library)") })
    }

    /// `namus check --json` writes the first diagnostic as the vector writes its expectation (7.10): the JSON the
    /// command prints, read back, has the vector's code, file, span or pointer, and candidates.
    @Test(arguments: heldVectors)
    func theJSONOfTheFirstDiagnosticIsTheVectors(_ vector: CheckVector) throws {
        let first = Checker.check(vector.files, with: .conformance).firstError
        let json = Diagnostic.json(of: first.map { [$0] } ?? [])
        let written = try JSONDecoder().decode(CheckVectors.Output.self, from: Data(json.utf8)).diagnostics
        #expect(written.count == 1)
        #expect(written.first.map(vector.expect.isMet) == true)
    }

    /// Every project the corpus lowers is valid, so the check accepts it (12.1.4): no rule refuses a valid project.
    @Test(arguments: acceptedProjects)
    func theProjectOfALowerVectorIsAccepted(_ project: AcceptedProject) {
        #expect(project.outcome() == "accepted")
    }

    /// Every vector of the group, by section: how many give their first diagnostic, and what each other one gives.
    /// Printed for the report; the vectors are held by the tests above.
    @Test func theWholeGroupBySection() {
        var counts: [String: (passed: Int, total: Int)] = [:]
        var misses: [String] = []
        for vector in CheckVectors.compiler where knownWrongReason(vector) == nil {
            let outcome = vector.outcome()
            let passed = outcome == vector.expected
            counts[vector.rule, default: (0, 0)].total += 1
            if passed {
                counts[vector.rule, default: (0, 0)].passed += 1
            } else {
                misses.append("  \(vector.rule) \(vector.id): \(outcome); expected \(vector.expected)")
            }
        }
        let sections = counts.keys.sorted { $0.split(separator: ".").lexicographicallyPrecedes(
            $1.split(separator: "."), by: { (Int($0) ?? 0) < (Int($1) ?? 0) }) }
        let passed = counts.values.map(\.passed).reduce(0, +)
        let total = counts.values.map(\.total).reduce(0, +)
        print("Check vectors: \(passed) of \(total) give their first diagnostic; \(Self.knownWrong.count) known wrong.")
        for section in sections {
            let count = counts[section] ?? (0, 0)
            print("  \(section): \(count.passed) of \(count.total)")
        }
        print("Vectors that give another outcome:")
        for miss in misses { print(miss) }
        #expect(total > 0)
    }

    private func knownWrongReason(_ vector: CheckVector) -> String? { Self.knownWrong[vector.id] }
}
