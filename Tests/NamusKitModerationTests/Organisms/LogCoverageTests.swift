import Testing

/// NamusKitModeration's values and the checks on them are pure value code, which docs/KITS.md keeps silent; the report
/// desk and the services that keep its lists log what they do, under "moderation.<part>", and what a check throws.
///
/// So the kit's coverage starts with this list: every public type, either among the types that log, with the
/// categories it writes under, or silent, with the reason it doesn't log, checked against the sources, so a new type
/// can't arrive without a decision. The types that log have tests of what they write.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    @Test("Every public type either logs under its categories, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let logging = Set(LogCoverage.loggingTypes.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(try PublicTypes.declared(inKit: "NamusKitModeration") == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for (type, categories) in LogCoverage.loggingTypes {
            #expect(categories.isEmpty == false, "\(type) names no category")
        }
    }
}
