import Testing

/// NamusKitModeration writes no logs: it's pure value code, the values of reporting and moderation and the checks on
/// them, which docs/KITS.md keeps silent. The code that files reports, keeps lists or reads catalogues logs what it
/// does with them, and what a check throws.
///
/// So the kit's coverage is this list: every public type, each with the reason it doesn't log, checked against the
/// sources, so a new type can't arrive without a decision. The kit's code ends at the molecules, so the list sits
/// with them.
struct LogCoverageTests {
    @Test("Every public type is listed as silent, with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        #expect(try PublicTypes.declared(inKit: "NamusKitModeration") == Set(LogCoverage.silentTypes.keys))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
    }
}

/// What this kit's logging covers: nothing logs, and each public type says why.
enum LogCoverage {
    /// The public types, which don't log, and why.
    static let silentTypes: [String: String] = [
        "ContentID": "A value: an identifier, which code that logs writes only redacted.",
        "ReportSubject": "A value: what a person reports, by identifiers code that logs writes only redacted.",
        "Report": "A value: a report, whose words are the person's own; its check throws for its caller to log.",
        "Evidence": "A value: what a report attaches.",
        "ReportTicket": "A value: a filed report and its number, worked out by pure functions.",
        "ModerationDecision": "A value: what an operator decided, in its words.",
        "ModerationError": "A value: the error the checks throw, which their callers log by its case name.",
        "ResponseClock": "A value: how soon an operator promises to answer.",
        "ContentLabel": "A value: a label on a subject, in its issuer's words.",
        "ContentWarning": "A value: a warning, in the words of whoever set it.",
        "DenyList": "A value: what an operator denies, checked by a pure function.",
        "ReportCatalogue": "A value: the operator's reasons, checked and listed by pure functions; its check throws."
    ]
}
