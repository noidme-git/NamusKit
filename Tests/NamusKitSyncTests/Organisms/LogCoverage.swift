import Testing

// MARK: - What doesn't log

extension LogCoverageTests {
    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitSync")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /sync(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }

    @Test("Every branch no test drives still logs, as the sources say")
    func everyUndrivenBranchIsStillInTheSources() throws {
        let sources = try PublicTypes.sourceText(ofKit: "NamusKitSync")
        for (fragment, reason) in LogCoverage.undriven {
            #expect(sources.contains(fragment), "No longer in the sources: \(fragment)")
            #expect(reason.isEmpty == false, "\(fragment) has no reason")
        }
    }

    @Test("Every log call in the sources is asserted by a log coverage test, or listed as undriven")
    func everyLogCallIsAssertedOrListed() throws {
        let asserted = try LogCall.assertedText(ofKit: "NamusKitSync")
        for call in try LogCall.all(inKit: "NamusKitSync") {
            let isListed = LogCoverage.undriven.keys.contains { $0.contains(call.fragment) }
            #expect(asserted.contains(call.fragment) || isListed, "Neither asserted nor listed as undriven: \(call)")
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "Outbox": "sync"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "DeliveryState": "A value: an item's state, which the outbox logs by its name as it changes.",
        "DuplicateFilter": "A value: the code that receives items logs the copies it drops."
    ]

    /// The logging lines that no test brings about, as they're written in the sources, each with the reason: none.
    /// Each would hold the longest piece of literal text of its line's message, which is how ``LogCall`` knows the
    /// line.
    static let undriven: [String: String] = [:]
}
