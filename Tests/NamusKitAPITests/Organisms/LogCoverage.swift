import Testing

// MARK: - What doesn't log

extension LogCoverageTests {
    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitAPI")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.allCategories {
            #expect(category.wholeMatch(of: /api(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }

    @Test("Every branch no test drives still logs, as the sources say")
    func everyUndrivenBranchIsStillInTheSources() throws {
        let sources = try PublicTypes.sourceText(ofKit: "NamusKitAPI")
        for (fragment, reason) in LogCoverage.undriven {
            #expect(sources.contains(fragment), "No longer in the sources: \(fragment)")
            #expect(reason.isEmpty == false, "\(fragment) has no reason")
        }
    }

    @Test("Every log call in the sources is asserted by a log coverage test, or listed as undriven")
    func everyLogCallIsAssertedOrListed() throws {
        let asserted = try LogCall.assertedText(ofKit: "NamusKitAPI")
        for call in try LogCall.all(inKit: "NamusKitAPI") {
            let isListed = LogCoverage.undriven.keys.contains { $0.contains(call.fragment) }
            #expect(asserted.contains(call.fragment) || isListed, "Neither asserted nor listed as undriven: \(call)")
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "APIClient": "api",
        "WriteBudget": "api.write-budget",
        "AuthorizationMiddleware": "api.authorization",
        "SigningMiddleware": "api.signing",
        "SwitchableRoute": "api.route"
    ]

    /// Every category the kit writes under: the public types' own, and "api.redirects", which the client's redirect
    /// guard writes under.
    static let allCategories = Set(categories.values).union(["api.redirects"])

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "APIError": "A value: the error this kit throws, which the client logs as its case and status.",
        "DirectRoute": "Hands out one session and decides nothing; the client logs every request it carries.",
        "Endpoint": "A value: what to send and how to read the answer, which the client logs by its method.",
        "HTTPMethod": "A value.",
        "Middleware": "A protocol: each middleware that decides something logs it.",
        "NetworkRoute": "A protocol: a route that decides something logs it, as a switchable route does.",
        "PrivateRoute": "A protocol: the app's private route logs its own readiness.",
        "RequestBody": "A value: an encoded body, which the client never logs.",
        "RequestPath": "A value: a path, which the client never logs.",
        "RetryPolicy": "A policy: pure decisions about waits, which the client logs as it takes them."
    ]

    /// The logging lines that no test brings about, as they're written in the sources, each with the reason: none.
    /// Each would hold the longest piece of literal text of its line's message, which is how ``LogCall`` knows the
    /// line.
    static let undriven: [String: String] = [:]
}
