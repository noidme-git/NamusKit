import Foundation
import NamusSyntax
import Testing
@testable import NamusCheck

/// The compiler's check vectors of the conformance corpus (spec 12.1.3): each project gives its first diagnostic.
struct CheckVectorTests {
    /// The sections whose rules the checker implements: a vector of any of them gives exactly its first diagnostic.
    /// They are 8.1 to 8.5 with the reading rules they rest on, marks and sensitive values (8.6), the declarations
    /// of 8.8 with bundled content, the calls and modifiers of 8.9, the views of 8.10, effects and the statements of
    /// actions (8.11.2, 8.11.3), text places and words (8.7.1 to 8.7.3), the rules of the IR (8.12), and the
    /// constructs of chapter 10 (10.1, 10.2, 10.4).
    static let implemented: Set<String> = [
        "4.4", "4.9", "4.11.1", "4.11.6", "5.2", "5.4", "8", "8.3", "8.4.1", "8.4.3", "8.4.4", "8.4.5", "8.5.2",
        "8.5.3", "8.5.4", "8.5.5", "8.5.6", "8.5.7", "8.5.8", "8.6", "8.7.1", "8.7.2", "8.7.3", "8.8", "8.8.1",
        "8.8.2", "8.8.4", "8.8.5", "8.8.6", "8.9.1", "8.9.2", "8.9.3", "8.10.1", "8.10.2", "8.10.5", "8.11.2",
        "8.11.3", "8.12", "10.1", "10.2", "10.4"
    ]

    /// Vectors of an implemented section whose rule the checker does not implement yet, and why. They are run, but
    /// not held to their expectation.
    static let pending: [String: String] = [
        "check-N0118-match-arm-patterns": "The size of the formula lowering builds from a `match` arm's patterns "
            + "(9.6, 11.10) is not measured yet.",
        "check-N0801-bundled-content-of-another-type": "Bundled content is not yet held to the rules of static "
            + "content (11.10)."
    ]

    /// Why a folder of the draft on main lost a file: its files were written on a file system that ignores letter
    /// case, where a library file and a screen whose names differ only in case are one file (5.2's note).
    private static let caseCollision = "Its folder holds a library file and a screen whose names differ only in "
        + "letter case, and one of them was lost when the corpus was written on a file system that ignores case, "
        + "so its first error is N1046 (5.2). A revision of the draft names the library otherwise."

    /// Vectors that the draft on main gets wrong, and why. They are run, but not held to their expectation.
    static let knownWrong: [String: String] = [
        "check-N1107-socket-endpoint-in-an-expression":
            "Its folder holds only `live.nms`, which declares `screen Live`. " + caseCollision,
        "check-N0505-spec-8-6-5":
            "Its folder holds only `journal.nms`, which declares `screen Journal`. " + caseCollision,
        "check-N0505-load-more-under-another-sensitive-value":
            "Its folder holds only `journal.nms`, which declares `screen Journal`. " + caseCollision
    ]

    /// Lower vectors whose project the draft on main gets wrong, and why.
    static let knownWrongProjects: [String: String] = [
        "lower-load-more-under-its-own-status":
            "Its folder holds only `journal.nms`, which declares `screen Journal`. " + caseCollision
    ]

    static let implementedVectors = CheckVectors.compiler.filter {
        implemented.contains($0.rule) && knownWrong[$0.id] == nil && pending[$0.id] == nil
    }

    static let acceptedProjects = CheckVectors.accepted.filter { knownWrongProjects[$0.id] == nil }

    @Test func theManifestReads() throws {
        #expect(try CheckVectors.load().count > 200)
        #expect(try CheckVectors.loadAccepted().count > 30)
    }

    @Test(arguments: implementedVectors)
    func aVectorOfAnImplementedRuleGivesItsFirstDiagnostic(_ vector: CheckVector) {
        #expect(vector.outcome() == vector.expected)
    }

    /// `namus check --json` writes the first diagnostic as the vector writes its expectation (7.10): the JSON the
    /// command prints, read back, has the vector's code, file, span or pointer, and candidates.
    @Test(arguments: implementedVectors)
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
    /// Printed for the report; the sections the checker implements are held by the test above.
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
