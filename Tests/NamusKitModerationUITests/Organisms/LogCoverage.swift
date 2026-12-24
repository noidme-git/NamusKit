/// What this kit's logging covers: the types that log and their categories, and the public types that don't, each
/// with why.
enum LogCoverage {
    /// The public types that log, each with the categories it writes under.
    static let loggingTypes: [String: Set<String>] = [
        "ReportFiling": ["moderation-ui.filing"]
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [:]
}
