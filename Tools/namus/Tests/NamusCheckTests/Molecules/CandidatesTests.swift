import Testing
@testable import NamusCheck

/// The candidates of a name nothing declares (spec 7.5).
struct CandidatesTests {
    @Test func theNearestComeFirstThenCodePointOrder() {
        let candidates = Candidates(for: "cuont", among: ["settings", "app", "env", "count"])
        #expect(candidates.names == ["count", "env", "app", "settings"])
    }

    @Test func caseIsIgnoredInTheDistanceButNotInTheOrder() {
        let candidates = Candidates(for: "sizes", among: ["Tone", "tone", "SIZES", "list"])
        #expect(candidates.names == ["SIZES", "Tone", "list", "tone"])
    }

    @Test func atMostEightNamesEachOnce() {
        let names = (0..<12).map { "name\($0)" } + ["name0"]
        let candidates = Candidates(for: "name", among: names)
        #expect(candidates.names.count == 8)
        #expect(Set(candidates.names).count == 8)
    }

    @Test func noNamesGiveNoEnding() {
        #expect(Candidates(for: "x", among: []).names.isEmpty)
        #expect(Candidates(for: "x", among: []).ending == nil)
    }

    @Test func aNearNameIsMeantAndAFarOneIsOnlyTheNearest() {
        #expect(Candidates(for: "cout", among: ["count"]).ending == "Did you mean count?")
        // `cuont` is two edits from `count`, and ⌊5 / 3⌋ is 1.
        #expect(Candidates(for: "cuont", among: ["count"]).ending == "The nearest name is count.")
        // A name of one or two characters may still be one edit away.
        #expect(Candidates(for: "x", among: ["y"]).ending == "Did you mean y?")
    }
}
