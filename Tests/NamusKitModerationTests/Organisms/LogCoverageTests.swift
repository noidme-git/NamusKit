import Testing

/// NamusKitModeration writes no logs: it's pure value code, the values of reporting and moderation and the checks on
/// them, which docs/KITS.md keeps silent. The code that files reports, keeps lists or reads catalogues logs what it
/// does with them, and what a check throws.
///
/// So the kit's coverage is this list: every public type, each with the reason it doesn't log, checked against the
/// sources, so a new type can't arrive without a decision. A type that logs moves from this list to the categories
/// it writes under, with tests of what it writes.
struct LogCoverageTests {
    @Test("Every public type is listed as silent, with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        #expect(try PublicTypes.declared(inKit: "NamusKitModeration") == Set(LogCoverage.silentTypes.keys))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
    }
}
