import Foundation
import NamusSyntax
import Testing
@testable import NamusCheck

/// The compiler's check vectors of the conformance corpus (spec 12.1.3): each project gives its first diagnostic,
/// checked as the build the vector names. Every vector is held to it, except those listed below with the reason they
/// can't be yet.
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
            + "pointers (8.3): the settings file's `remote.refresh` (11.10).",
        "check-N0601-unreached-screen-in-a-release-build": "Which screens navigation reaches (0.1 §14, 8.12) is "
            + "not yet computed: the walk over roots, tabs, screen calls and the components each screen draws."
    ]

    /// The vectors held to their first diagnostic: all but the pending.
    static let heldVectors = CheckVectors.compiler.filter { pending[$0.id] == nil }

    /// The vectors run but not held: the pending.
    static let listedVectors = CheckVectors.compiler.filter { pending[$0.id] != nil }

    @Test func theManifestReads() throws {
        #expect(try CheckVectors.load().count > 200)
        #expect(try CheckVectors.loadAccepted().count > 30)
    }

    @Test(arguments: heldVectors)
    func aVectorGivesItsFirstDiagnostic(_ vector: CheckVector) {
        #expect(vector.outcome() == vector.expected)
    }

    /// A pending vector that gives its first diagnostic is taken off the list, so the list says only what is true.
    @Test(arguments: listedVectors)
    func aListedVectorDoesNotYetGiveItsFirstDiagnostic(_ vector: CheckVector) {
        #expect(vector.outcome() != vector.expected, "\(vector.id) passes: take it off its list")
    }

    @Test func everyListedVectorIsInTheCorpus() {
        #expect(Set(Self.pending.keys).subtracting(CheckVectors.compiler.map(\.id)).isEmpty)
    }

    /// `namus check --json` writes the first diagnostic as the vector writes its expectation (7.10): the JSON the
    /// command prints, read back, has the vector's code, file, span or pointer, and candidates.
    @Test(arguments: heldVectors)
    func theJSONOfTheFirstDiagnosticIsTheVectors(_ vector: CheckVector) throws {
        let first = Checker.check(vector.files, with: .conformance, for: vector.build).firstError
        let json = Diagnostic.json(of: first.map { [$0] } ?? [])
        let written = try JSONDecoder().decode(CheckVectors.Output.self, from: Data(json.utf8)).diagnostics
        #expect(written.count == 1)
        #expect(written.first.map(vector.expect.isMet) == true)
    }

    /// Every project the corpus lowers is valid, so the check accepts it (12.1.4): no rule refuses a valid project.
    @Test(arguments: CheckVectors.accepted)
    func theProjectOfALowerVectorIsAccepted(_ project: AcceptedProject) {
        #expect(project.outcome() == "accepted")
    }

    /// Every vector of the group, by section: how many give their first diagnostic, and what each other one gives.
    /// Printed for the report; the vectors are held by the tests above.
    @Test func theWholeGroupBySection() {
        var counts: [String: (passed: Int, total: Int)] = [:]
        var misses: [String] = []
        for vector in CheckVectors.compiler {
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
        print("Check vectors: \(passed) of \(total) give their first diagnostic; \(Self.pending.count) pending.")
        for section in sections {
            let count = counts[section] ?? (0, 0)
            print("  \(section): \(count.passed) of \(count.total)")
        }
        print("Vectors that give another outcome:")
        for miss in misses { print(miss) }
        #expect(total > 0)
    }
}
