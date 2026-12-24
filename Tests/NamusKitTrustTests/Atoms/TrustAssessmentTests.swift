import Foundation
import NamusKitTrust
import Testing

/// A standing is coded as its name, the text an app stores or sends, so renaming a case or its text changes what an
/// app reads back; only those names decode.
struct TrustAssessmentTests {
    /// Every standing and the text it's coded as.
    static let codedNames: [(TrustAssessment.Standing, String)] = [
        (.me, "me"),
        (.operator, "operator"),
        (.known, "known"),
        (.checked, "checked"),
        (.unknown, "unknown")
    ]

    @Test("Each standing is coded as its name, and decodes back", arguments: codedNames)
    func standingCodedAsItsName(standing: TrustAssessment.Standing, name: String) throws {
        // In an array, as a standing travels inside what an app codes.
        let coded = try JSONEncoder().encode([standing])
        #expect(String(bytes: coded, encoding: .utf8) == #"["\#(name)"]"#)
        #expect(try JSONDecoder().decode([TrustAssessment.Standing].self, from: coded) == [standing])
    }

    @Test("Every standing has its coded name pinned")
    func everyStandingIsPinned() {
        #expect(Set(Self.codedNames.map(\.0)) == Set(TrustAssessment.Standing.allCases))
        #expect(Self.codedNames.count == TrustAssessment.Standing.allCases.count)
    }

    @Test("A name that isn't a standing doesn't decode", arguments: [
        #"["stranger"]"#, #"["Operator"]"#, #"[""]"#, #"[1]"#
    ])
    func unknownNameDoesntDecode(coded: String) {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode([TrustAssessment.Standing].self, from: Data(coded.utf8))
        }
    }
}
