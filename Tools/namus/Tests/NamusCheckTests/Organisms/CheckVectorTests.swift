import Testing
@testable import NamusCheck

/// The compiler's check vectors of the conformance corpus (spec 12.1.3): each project gives its first diagnostic.
struct CheckVectorTests {
    /// The sections whose rules the checker implements: a vector of any of them gives exactly its first diagnostic.
    /// They are 8.1 to 8.5 with the reading rules they rest on, and the calls of 8.9.1 and 8.9.2 that 8.5.6 needs.
    static let implemented: Set<String> = [
        "4.4", "4.9", "4.11.1", "4.11.6", "5.2", "5.4", "8", "8.3", "8.4.1", "8.4.3", "8.4.4", "8.4.5", "8.5.2",
        "8.5.3", "8.5.4", "8.5.5", "8.5.6", "8.5.7", "8.5.8", "8.9.1", "8.9.2"
    ]

    /// Vectors that the draft on main gets wrong, and why. They are run, but not held to their expectation.
    static let knownWrong: [String: String] = [
        "check-N1107-socket-endpoint-in-an-expression":
            "Its folder holds only `live.nms`, which declares `screen Live`, so its first error is N1046. The "
            + "vector was meant to hold `Live.nms` and a library file with a socket endpoint; a revision of the "
            + "draft fixes its files."
    ]

    static let implementedVectors = CheckVectors.compiler.filter {
        implemented.contains($0.rule) && knownWrong[$0.id] == nil
    }

    @Test func theManifestReads() throws {
        #expect(try CheckVectors.load().count > 200)
    }

    @Test(arguments: implementedVectors)
    func aVectorOfAnImplementedRuleGivesItsFirstDiagnostic(_ vector: CheckVector) {
        #expect(vector.outcome() == vector.expected)
    }

    /// Every vector of the group, by section: how many give their first diagnostic. Printed for the report; the
    /// sections the checker implements are held by the test above.
    @Test func theWholeGroupBySection() {
        var counts: [String: (passed: Int, total: Int)] = [:]
        for vector in CheckVectors.compiler where knownWrongReason(vector) == nil {
            let passed = vector.outcome() == vector.expected
            counts[vector.rule, default: (0, 0)].total += 1
            if passed { counts[vector.rule, default: (0, 0)].passed += 1 }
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
        #expect(total > 0)
    }

    private func knownWrongReason(_ vector: CheckVector) -> String? { Self.knownWrong[vector.id] }
}
