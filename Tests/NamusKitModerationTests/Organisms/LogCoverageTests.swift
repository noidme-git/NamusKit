import Testing

/// NamusKitModeration's values and the checks on them are pure value code, which docs/KITS.md keeps silent; the report
/// desk and the services that keep its lists log what they do, under "moderation.<part>", and the desk's outbox under
/// "sync".
///
/// So the kit's coverage is two lists: every public type that logs, with its categories and tests of what it writes,
/// and every one that doesn't, with the reason, checked against the sources, so a new type can't arrive without a
/// decision.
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
            for category in categories where category != "sync" {
                #expect(category.wholeMatch(of: /moderation(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(type): \(category)")
            }
        }
    }
}
