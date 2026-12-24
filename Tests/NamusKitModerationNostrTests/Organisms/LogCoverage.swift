/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "CatalogueSource": "moderation-nostr.catalogue",
        "OperatorFeed": "moderation-nostr.feed",
        "NostrReportService": "moderation-nostr.reports"
    ]

    /// The category the catalogue's signed document is read under, NamusKitNostr's own.
    static let documentCategory = "nostr.operator-documents"

    /// The public types that don't log, and why: none yet, as every public type reads the relays or keeps files.
    static let silentTypes: [String: String] = [:]
}
