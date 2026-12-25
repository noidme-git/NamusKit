/// What this kit's logging covers: the types that log and their categories, and the public types that don't, each
/// with why.
enum LogCoverage {
    /// The public types that log, each with the categories it writes under.
    static let loggingTypes: [String: Set<String>] = [
        "ReportDesk": ["moderation.desk", "moderation.transport", "sync"],
        "BlockList": ["moderation.blocks"],
        "FileBlockListStore": ["moderation.block-file"]
    ]

    /// The public types that don't log, and why.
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
        "ReportCatalogue": "A value: the operator's reasons, checked and listed by pure functions; its check throws.",
        "TextScreen": "A value: detectors and lists, read and written as a document and matched by pure functions.",
        "ReportService": "A protocol: the seam to an operator's desk; its adapters log what they send.",
        "InMemoryReportService": "A stand-in for tests and previews.",
        "BlockListStore": "A seam: where a block list is kept, which its adapters and the list log.",
        "InMemoryBlockListStore": "A stand-in for tests and previews, which doesn't log, as no stand-in does.",
        "ContentVisibility": "A value: whether to show a subject, and why not.",
        "VisibilityPolicy": "A value: what to show, decided by a pure function its callers log."
    ]
}
