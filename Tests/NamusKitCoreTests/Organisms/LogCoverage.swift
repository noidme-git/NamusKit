import Testing

// MARK: - What doesn't log

extension LogCoverageTests {
    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitCore")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /core(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
/// Besides types, the kit's public API holds `jsonLines()` on sequences of entries: an encoder, which doesn't log.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "DataWipe": "core.data-wipe",
        "DiskFileStore": "core.disk-files",
        "KeychainSecretStore": "core.keychain",
        "UserDefaultsKeyValueStore": "core.user-defaults",
        "Redactor": "core.redactor"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "Log": "It's the log itself: what it writes is what others log.",
        "LogMessage": "A value: a message's text and the identifiers it redacts.",
        "LogLevel": "A value.",
        "LogEntry": "A value.",
        "LoggableError": "A protocol through which errors summarise themselves for a log.",
        "LogSink": "A protocol for sinks, which must not log: their entries would come back to them.",
        "FanOutLogSink": "A sink, which must not log: its entries would come back to it.",
        "InMemoryLogSink": "A sink, which must not log: its entries would come back to it.",
        "SystemLogSink": "A sink, which must not log: its entries would come back to it.",
        "CoreError": "A value: the error the stores throw, and log as they throw it.",
        "PersonID": "A value: the code that logs a person writes their ID with `redacted:`, never as its text.",
        "Registry": "A value built at start-up: the code that reads its entries logs what it does with them.",
        "Stopwatch": "A value that reads and waits on a clock: the code that measures or waits with it logs why.",
        "Deadline": "Scheduling that hands every decision back, as an error or a late end: its caller logs it.",
        "Backoff": "A value: the code that waits by it logs each wait.",
        "SecretStore": "A seam: the stores that implement it log.",
        "KeyValueStore": "A seam: the stores that implement it log.",
        "Setting": "A value a kit declares: the settings model logs refusals and changes by the setting's key.",
        "SettingKey": "A value: the name of a setting, which the settings registry and model write as it is.",
        "SettingValue": "A value: the settings model writes a switch's state and an option's ID redacted, no more.",
        "SettingOption": "A value: the settings model writes an option's ID only redacted, never its title.",
        "SettingCondition": "A value: the settings registry and model log conditions that never hold, and what shows.",
        "SettingActionRole": "A value: the settings model logs running the action, whatever its role.",
        "SettingsSection": "A value a kit adds: the settings registry logs adding, replacing and leaving out, by ID.",
        "SettingsReader": "A seam: the settings model that implements it logs who follows what, and refusals.",
        "FileStore": "A seam: the stores that implement it log.",
        "InMemorySecretStore": "A stand-in for tests and previews, silent like the fakes in NamusKitTesting.",
        "InMemoryKeyValueStore": "A stand-in for tests and previews, silent like the fakes in NamusKitTesting.",
        "InMemoryFileStore": "A stand-in for tests and previews, silent like the fakes in NamusKitTesting."
    ]
}
