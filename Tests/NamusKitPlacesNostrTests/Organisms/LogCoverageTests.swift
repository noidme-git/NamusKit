import Testing

/// The kit's logging, checked against its sources: every public type either logs under its category or is listed as
/// silent with its reason, so a new type can't arrive without a decision.
///
/// The check reads the whole kit, and its services are organisms, so it sits with them.
struct LogCoverageTests {
    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitPlacesNostr")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /places-nostr(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}
