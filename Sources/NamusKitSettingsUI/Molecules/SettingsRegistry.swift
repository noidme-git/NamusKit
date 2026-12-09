import Foundation
import NamusKitCore

/// Every settings section the kits and the app contribute, in order, with search and the rules for what's shown.
///
/// Build one at start-up from the sections each contributor adds, then give it to a ``SettingsModel``:
///
/// ```swift
/// var registry = SettingsRegistry(log: log)
/// registry.add(SettingsSection("privacy", title: "Privacy", order: 200, settings: privacySettings))
/// registry.add(SettingsSection("about", title: "About", order: 900, settings: [
///     .info("about.version", title: "Version", value: version)
/// ]))
/// let model = SettingsModel(registry: registry, store: UserDefaultsKeyValueStore(), log: log)
/// ```
///
/// Contributors that add their sections to NamusKitCore's `Registry` are read back the same way:
/// `SettingsRegistry(sections: registry.entries(of: SettingsSection.self), log: log)`.
///
/// - **Order.** ``sections`` go by each section's ``SettingsSection/order``, lowest first; sections with the same order
///   keep the order they were added in. A section added with the ID of one already there replaces it in its place.
/// - **One key, one setting.** Settings are stored by key, so a key is used once in the whole registry: a second
///   setting with a key that's taken is left out, and so is one made wrongly, such as with a default outside its own
///   range. Each is written to the log as a warning.
/// - **Search.** ``sections(matching:locale:)`` keeps the settings whose words hold every word searched for.
/// - **Dependencies.** ``isShown(_:values:)`` says whether a setting's ``Setting/shownWhen`` condition holds, following
///   chains of them.
///
/// The registry logs under "settings-ui.registry": section IDs and setting keys, which name settings, and never a
/// title, a value or what was searched for.
public struct SettingsRegistry: Sendable {
    /// The sections, as added and checked, in the order they were first added.
    private var added: [SettingsSection] = []
    /// Every setting kept, by its key.
    private var settingsByKey: [SettingKey: Setting] = [:]
    private let log: Log

    /// The sections, lowest order first, each with the settings that were kept.
    public private(set) var sections: [SettingsSection] = []

    /// Creates a registry holding `sections`, added in the order given.
    ///
    /// - Parameters:
    ///   - sections: The sections to start with; none by default.
    ///   - log: Where the registry writes what it keeps and leaves out, under "settings-ui.registry"; nothing by
    ///     default.
    public init(sections: [SettingsSection] = [], log: Log = .disabled) {
        var log = log
        log.category = "settings-ui.registry"
        self.log = log
        for section in sections {
            add(section)
        }
    }

    /// Adds a section, or replaces the one with its ID where it is.
    ///
    /// Settings made wrongly, or with a key another section already uses, are left out, and the log says so.
    public mutating func add(_ section: SettingsSection) {
        let replaced = added.firstIndex { $0.id == section.id }
        if let replaced {
            for setting in added[replaced].settings {
                settingsByKey[setting.key] = nil
            }
        }
        var kept = section
        kept.settings = []
        for setting in section.settings {
            if let problem = setting.definitionProblem {
                log.warning("""
                    Left out \(public: setting.key) from section \(public: section.id): \(public: problem.rawValue)
                    """)
            } else if settingsByKey[setting.key] != nil {
                log.warning("Left out \(public: setting.key) from section \(public: section.id): its key is taken")
            } else {
                settingsByKey[setting.key] = setting
                kept.settings.append(setting)
            }
        }
        if let replaced {
            added[replaced] = kept
            log.debug("Replaced section \(public: section.id), now with \(kept.settings.count) settings")
        } else {
            added.append(kept)
            log.debug("Added section \(public: section.id) with \(kept.settings.count) settings")
        }
        sections = added.enumerated()
            .sorted { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) }
            .map(\.element)
    }

    /// The setting under `key`, or nil when no section has one.
    public func setting(for key: SettingKey) -> Setting? {
        settingsByKey[key]
    }

    /// Every setting kept, in the order of the sections and of the settings in each.
    var allSettings: [Setting] {
        sections.flatMap(\.settings)
    }

    // MARK: Search

    /// The sections, each with only the settings that match `query`, leaving out those with none.
    ///
    /// The query is split into words, and a setting matches when every word is part of its words: its title, its
    /// subtitle, its keywords, its options' titles, and its section's title and keywords. Case, accents and the width
    /// of characters are ignored, in `locale`'s way. A section whose own title and keywords hold every word keeps all
    /// its settings. An empty query, or one of only spaces, matches everything.
    ///
    /// The log gets how many settings matched, never the query.
    public func sections(matching query: String, locale: Locale = .current) -> [SettingsSection] {
        let found = matches(for: query, locale: locale)
        log.debug("Search matched \(found.reduce(0) { $0 + $1.settings.count }) settings in \(found.count) sections")
        return found
    }

    /// The sections that match `query`, as ``sections(matching:locale:)`` finds them, without logging.
    func matches(for query: String, locale: Locale) -> [SettingsSection] {
        let words = SearchText.words(of: query, locale: locale)
        guard !words.isEmpty else { return sections }
        return sections.compactMap { section in
            let sectionText = SearchText(section: section, locale: locale)
            if sectionText.holdsAll(words) { return section }
            var found = section
            found.settings = section.settings.filter { setting in
                SearchText(setting: setting, locale: locale, after: sectionText).holdsAll(words)
            }
            return found.settings.isEmpty ? nil : found
        }
    }

    // MARK: Dependencies

    /// Whether `setting` is shown, when the settings hold the `values` given.
    ///
    /// A setting with no ``Setting/shownWhen`` condition is always shown. One with a condition is shown while the
    /// setting it names is shown itself and holds what the condition asks for, so hiding a setting hides those that
    /// depend on it too. A condition that names a key no section has, or that leads back to itself, never holds.
    public func isShown(_ setting: Setting, values: (SettingKey) -> SettingValue?) -> Bool {
        var visited: Set<SettingKey> = [setting.key]
        var current = setting
        while let condition = current.shownWhen {
            guard let other = settingsByKey[condition.key], visited.insert(other.key).inserted else { return false }
            guard condition.isMet(by: values(other.key)) else { return false }
            current = other
        }
        return true
    }

    /// Why each setting whose condition can never hold can't: it names a key no section has, or one that holds no
    /// value, or its chain of conditions goes round in a circle.
    var conditionProblems: [(key: SettingKey, problem: String)] {
        allSettings.compactMap { setting in
            guard let condition = setting.shownWhen else { return nil }
            guard let other = settingsByKey[condition.key] else {
                return (setting.key, "it depends on a key no section has")
            }
            guard other.holdsValue else { return (setting.key, "it depends on a setting that holds no value") }
            return isCycle(from: setting) ? (setting.key, "its chain of conditions goes round in a circle") : nil
        }
    }

    /// Whether following `setting`'s conditions comes back to a setting already passed.
    private func isCycle(from setting: Setting) -> Bool {
        var visited: Set<SettingKey> = [setting.key]
        var current = setting
        while let condition = current.shownWhen, let other = settingsByKey[condition.key] {
            guard visited.insert(other.key).inserted else { return true }
            current = other
        }
        return false
    }
}
