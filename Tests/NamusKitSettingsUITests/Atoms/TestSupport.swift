import Foundation
import NamusKitCore
import Synchronization
@testable import NamusKitSettingsUI

/// The keys of the sample settings the tests share.
enum Keys {
    static let theme: SettingKey = "appearance.theme"
    static let textSize: SettingKey = "appearance.text-size"
    static let status: SettingKey = "profile.status"
    static let readReceipts: SettingKey = "privacy.read-receipts"
    static let typing: SettingKey = "privacy.typing"
    static let notificationsOn: SettingKey = "notifications.on"
    static let preview: SettingKey = "notifications.preview"
    static let previewLines: SettingKey = "notifications.preview-lines"
    static let safetyContact: SettingKey = "safety.contact"
    static let safetyAlerts: SettingKey = "safety.alerts"
    static let clearCache: SettingKey = "storage.clear-cache"
    static let help: SettingKey = "help.guide"
    static let version: SettingKey = "about.version"
}

/// A small app's settings: one of every kind, a chain of dependencies, and private settings.
enum Sample {
    static let helpURL = URL(string: "https://example.com/help")!

    static let appearance = SettingsSection(
        "appearance",
        title: "Appearance",
        order: 100,
        keywords: ["Look"],
        settings: [
            .choice(Keys.theme, title: "Theme", options: [
                SettingOption("system", title: "Automatic"),
                SettingOption("light", title: "Light"),
                SettingOption("dark", title: "Dark")
            ], default: "system", keywords: ["Dark mode"]),
            .number(Keys.textSize, title: "Text size", in: 0.5...2, step: 0.25, default: 1)
        ]
    )

    static let profile = SettingsSection("profile", title: "Profile", order: 150, settings: [
        .text(Keys.status, title: "Status", default: "Available", maximumLength: 20, allowsEmpty: false)
    ])

    static let privacy = SettingsSection(
        "privacy",
        title: "Privacy",
        footer: "Receipts go both ways.",
        order: 200,
        settings: [
            .toggle(Keys.readReceipts, title: "Read receipts", default: true, keywords: ["Seen", "Café"]),
            .toggle(Keys.typing, title: "Typing indicator", default: false)
        ]
    )

    static let notifications = SettingsSection("notifications", title: "Notifications", order: 300, settings: [
        .toggle(Keys.notificationsOn, title: "Show notifications", default: true),
        .toggle(Keys.preview, title: "Show previews", default: true, shownWhen: .isOn(Keys.notificationsOn)),
        .number(
            Keys.previewLines, title: "Preview lines", in: 1...5, step: 1, default: 2, shownWhen: .isOn(Keys.preview)
        )
    ])

    static let safety = SettingsSection("safety", title: "Safety", order: 400, settings: [
        .text(Keys.safetyContact, title: "Emergency contact", default: "", isPrivate: true),
        .toggle(Keys.safetyAlerts, title: "Safety alerts", default: false, isPrivate: true)
    ])

    static func about(clearCache: @escaping @Sendable () async throws -> Void = {}) -> SettingsSection {
        SettingsSection("about", title: "About", order: 900, settings: [
            .action(Keys.clearCache, title: "Clear cache", role: .destructive, perform: clearCache),
            .link(Keys.help, title: "Help", url: helpURL),
            .info(Keys.version, title: "Version", value: "1.0")
        ])
    }

    /// Every sample section, added in an order unlike their own, so the registry's ordering shows.
    static func sections(clearCache: @escaping @Sendable () async throws -> Void = {}) -> [SettingsSection] {
        [about(clearCache: clearCache), privacy, appearance, safety, notifications, profile]
    }
}

/// An in-memory store, a log over an in-memory sink, and the sample settings, for one test.
struct World {
    let store = InMemoryKeyValueStore()
    let sink = InMemoryLogSink()
    let redactor = Redactor()
    let locale = Locale(identifier: "en_US")

    /// A log that writes everything, down to debug, to ``sink``.
    var log: Log {
        Log(category: "test", sink: sink, minimumLevel: .debug, redactor: redactor)
    }

    /// A registry of `sections`, the samples by default, logging to ``sink``.
    func registry(_ sections: [SettingsSection] = Sample.sections()) -> SettingsRegistry {
        SettingsRegistry(sections: sections, log: log)
    }

    /// A model over the store, logging to ``sink``.
    @MainActor
    func model(_ sections: [SettingsSection] = Sample.sections()) -> SettingsModel {
        SettingsModel(registry: registry(sections), store: store, locale: locale, log: log)
    }

    /// Stores `value` under `key` as the model does.
    func storeValue(_ value: SettingValue, for key: SettingKey) throws {
        store.save(try JSONEncoder().encode(value), to: "settings." + key.rawValue)
    }

    /// Waits until the sink holds an entry whose message holds `fragment`, giving other tasks on the main actor their
    /// turn; the suite's time limit ends a wait for an entry that never comes.
    @MainActor
    func waitForEntry(containing fragment: String) async {
        while !sink.entries.contains(where: { $0.message.contains(fragment) }) {
            await Task.yield()
        }
    }

    /// The value stored under `key`, read as the model reads it.
    func storedValue(for key: SettingKey) -> SettingValue? {
        store.load("settings." + key.rawValue).flatMap { try? JSONDecoder().decode(SettingValue.self, from: $0) }
    }
}

/// An action a test holds open until it lets it finish, counting its runs.
final class ActionProbe: Sendable {
    /// One element each time a run starts.
    let started: AsyncStream<Void>
    private let startedContinuation: AsyncStream<Void>.Continuation
    private let release: AsyncStream<Void>
    private let releaseContinuation: AsyncStream<Void>.Continuation
    private let runCount = Mutex(0)
    private let finishCount = Mutex(0)
    private let failure: (any Error & Sendable)?

    /// Creates a probe whose runs throw `failure` once released, or finish.
    init(failing failure: (any Error & Sendable)? = nil) {
        (started, startedContinuation) = AsyncStream.makeStream()
        (release, releaseContinuation) = AsyncStream.makeStream()
        self.failure = failure
    }

    /// How many runs started.
    var runs: Int { runCount.withLock { $0 } }

    /// How many runs were let go and came to their end, failing or not.
    var finishes: Int { finishCount.withLock { $0 } }

    /// Lets one run finish; a run that starts later finishes at once.
    func finishOne() {
        releaseContinuation.yield()
    }

    /// The action: counts, says it started, and waits to be let go; throws `CancellationError` when cancelled first.
    func run() async throws {
        runCount.withLock { $0 += 1 }
        startedContinuation.yield()
        for await _ in release {
            break
        }
        try Task.checkCancellation()
        finishCount.withLock { $0 += 1 }
        if let failure { throw failure }
    }
}

/// An error an action throws.
struct ActionFailed: Error, Equatable {}
