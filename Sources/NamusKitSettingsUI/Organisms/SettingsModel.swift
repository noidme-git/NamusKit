import Foundation
import NamusKitCore
import Observation

/// The model behind an app's settings screens: every contributed section, in order, filtered by search and by what
/// each setting depends on, with the person's values kept in a `KeyValueStore`.
///
/// - **Values.** Read a setting with ``value(for:)`` or ``isOn(_:)``, and change it with ``set(_:for:)``, which checks
///   the value against the setting (its kind, range, options or length) and saves it at once. The store holds only
///   what the person changed away from the default, so a default the app changes in a later version reaches everyone
///   who never changed the setting. Values are read from the store when the model is made and again with ``load()``;
///   a stored value that no longer fits its setting, such as an option a newer version dropped, gives way to the
///   default.
/// - **What's shown.** ``sections`` hold the settings that match ``searchText`` and whose
///   ``Setting/shownWhen`` condition holds, leaving out sections with none.
/// - **Reset, export and import.** ``reset()`` puts every setting back to its default; ``exportValues()`` and
///   ``importValues(from:)`` carry what the person changed in the settings that aren't private to another device or
///   a backup.
/// - **Actions.** ``perform(_:)`` runs an action setting, once at a time, and ``runningActions`` says which are
///   running.
/// - **Updates.** The model is `@Observable` for SwiftUI, and ``updates()`` streams each change to code elsewhere,
///   such as a kit that follows one of its own settings.
///
/// ```swift
/// struct SettingsScreen: View {
///     @State private var settings: SettingsModel
///
///     init(settings: SettingsModel) {
///         _settings = State(initialValue: settings)
///     }
///
///     var body: some View {
///         List(settings.sections) { section in
///             Section(section.title) {
///                 ForEach(section.settings) { setting in
///                     if case .toggle = setting.kind {
///                         Toggle(setting.title, isOn: Binding(
///                             get: { settings.isOn(setting.key) },
///                             set: { try? settings.set(.bool($0), for: setting.key) }
///                         ))
///                     }
///                 }
///             }
///         }
///         .searchable(text: $settings.searchText)
///     }
/// }
/// ```
///
/// The model logs under "settings-ui": every change as a notice with the setting's key, with a switch's state when the
/// setting isn't private, and a choice's option ID only redacted; never a number, text, a title or what was searched
/// for.
@MainActor
@Observable
public final class SettingsModel {
    // MARK: What the screen shows

    /// The sections to show: each with the settings that match ``searchText`` and are shown by their conditions, lowest
    /// order first. A section with none of its settings to show is left out.
    public private(set) var sections: [SettingsSection] = []

    /// What the person typed in the search field; empty while they aren't searching. A change shows at once.
    public var searchText = "" {
        didSet { searchTextChanged(from: oldValue) }
    }

    /// The keys of the action settings running now, for a screen to show progress and disable their rows.
    public internal(set) var runningActions: Set<SettingKey> = []

    /// Every setting's value, by key, defaults included.
    private(set) var values: [SettingKey: SettingValue] = [:]

    /// The keys whose value the store holds: those the person changed away from the default.
    @ObservationIgnored private(set) var storedKeys: Set<SettingKey> = []

    /// The run of each action running now, for a second call to wait on.
    @ObservationIgnored var actionRuns: [SettingKey: Task<Void, any Error>] = [:]

    /// The words of every section and setting, folded on the first search.
    @ObservationIgnored private var searchIndex: SearchIndex?

    // MARK: Dependencies

    let registry: SettingsRegistry
    @ObservationIgnored let store: any KeyValueStore
    @ObservationIgnored let namespace: String
    @ObservationIgnored let locale: Locale
    @ObservationIgnored let log: Log
    @ObservationIgnored let broadcast: ChangeBroadcast

    /// Creates a model and reads the person's values from `store`.
    ///
    /// - Parameters:
    ///   - registry: The sections to show, with their settings.
    ///   - store: Where the values are kept, such as NamusKitCore's `UserDefaultsKeyValueStore`.
    ///   - namespace: The start of every key the model writes into the store, followed by a dot and the setting's key,
    ///     so settings never meet the app's other values: `"settings.privacy.read-receipts"`. `"settings"` by
    ///     default.
    ///   - locale: The language titles and keywords are searched in; the person's by default.
    ///   - log: Where the model writes what it does, under "settings-ui"; nothing by default.
    public init(
        registry: SettingsRegistry,
        store: any KeyValueStore,
        namespace: String = "settings",
        locale: Locale = .current,
        log: Log = .disabled
    ) {
        var log = log
        log.category = "settings-ui"
        self.registry = registry
        self.store = store
        self.namespace = namespace
        self.locale = locale
        self.log = log
        broadcast = ChangeBroadcast(log: log)
        for (key, problem) in registry.conditionProblems {
            log.warning("The condition of \(public: key) doesn't work: \(public: problem)")
        }
        let (values, storedKeys) = readStore()
        self.values = values
        self.storedKeys = storedKeys
        log.info("""
            Loaded \(values.count) settings in \(registry.sections.count) sections, \(storedKeys.count) of them set by \
            the person
            """)
        sections = shownSections()
    }

    deinit {
        broadcast.finishAll()
    }

    // MARK: Values

    /// The value of the setting under `key`: what the person set, or its default. Nil when no section has a setting
    /// under `key`, or the setting holds no value, as links, actions and info don't.
    public func value(for key: SettingKey) -> SettingValue? {
        values[key]
    }

    /// Whether the switch under `key` is on; false when it's off, or there's no switch under `key`.
    public func isOn(_ key: SettingKey) -> Bool {
        values[key]?.boolValue ?? false
    }

    /// Whether the setting under `key` is shown by its condition, whatever is searched for; false when no section has
    /// a setting under `key`.
    public func isShown(_ key: SettingKey) -> Bool {
        guard let setting = registry.setting(for: key) else { return false }
        return registry.isShown(setting) { values[$0] }
    }

    /// Changes the setting under `key` to `value`, and saves it.
    ///
    /// The value is checked against the setting first, and kept as the setting keeps it: a number rounded to its step,
    /// text on one line. A value the setting already holds changes nothing, and the setting's default removes the
    /// person's value from the store.
    ///
    /// - Throws: ``SettingsError`` when no section has a setting under `key`, it holds no value, or the value doesn't
    ///   fit it. Nothing changes then.
    public func set(_ value: SettingValue, for key: SettingKey) throws(SettingsError) {
        let setting = try valueSetting(for: key)
        let checked: SettingValue
        do {
            checked = try setting.validated(value)
        } catch {
            log.warning("Refused a value for \(public: key): \(error)")
            throw error
        }
        guard values[key] != checked else {
            log.debug("\(public: key) already holds that value; nothing saved")
            return
        }
        save(checked, for: setting)
        commit([SettingChange(key: key, value: checked, cause: .set)])
    }

    /// Reads every value from the store again, for when something else changed it, such as an extension sharing the
    /// store. Each value that differs is a change.
    public func load() {
        let (stored, storedKeys) = readStore()
        self.storedKeys = storedKeys
        let changes = stored.keys.sorted().compactMap { key -> SettingChange? in
            guard let value = stored[key], values[key] != value else { return nil }
            return SettingChange(key: key, value: value, cause: .load)
        }
        log.info("""
            Read \(stored.count) settings again, \(storedKeys.count) set by the person; \(changes.count) changed
            """)
        commit(changes)
    }

    // MARK: Reset

    /// Puts every setting, private ones too, back to its default, and removes the person's values from the store.
    public func reset() {
        let settings = registry.allSettings.filter(\.holdsValue)
        log.info("Resetting \(settings.count) settings to their defaults")
        commit(settings.compactMap(resetChange(for:)))
    }

    /// Puts the setting under `key` back to its default, and removes the person's value from the store.
    ///
    /// - Throws: ``SettingsError`` when no section has a setting under `key`, or it holds no value.
    public func reset(_ key: SettingKey) throws(SettingsError) {
        let setting = try valueSetting(for: key)
        log.info("Resetting \(public: key) to its default")
        commit([resetChange(for: setting)].compactMap(\.self))
    }

    // MARK: Updates

    /// A stream of every change from now on, in order, until whoever follows it stops or the model goes away.
    ///
    /// Each call makes a stream of its own, so several parts of an app can follow the settings at once.
    ///
    /// ```swift
    /// for await change in settings.updates() where change.key == "privacy.read-receipts" {
    ///     receipts.isEnabled = change.value.boolValue ?? true
    /// }
    /// ```
    public nonisolated func updates() -> AsyncStream<SettingChange> {
        broadcast.stream()
    }

    // MARK: Inner workings

    /// The setting under `key` when it holds a value; logs and throws when it doesn't.
    func valueSetting(for key: SettingKey) throws(SettingsError) -> Setting {
        guard let setting = registry.setting(for: key) else {
            log.warning("Refused \(public: key): no section has it")
            throw .unknownKey(key)
        }
        guard setting.holdsValue else {
            log.warning("Refused \(public: key): it holds no value")
            throw .holdsNoValue(key)
        }
        return setting
    }

    /// Where the setting under `key` is kept in the store.
    func storeKey(for key: SettingKey) -> String {
        namespace + "." + key.rawValue
    }

    /// Saves a value checked against `setting`; its default removes the stored value instead, so the store holds only
    /// what the person changed.
    func save(_ value: SettingValue, for setting: Setting) {
        let key = setting.key
        guard value != setting.defaultValue else {
            removeStoredValue(of: setting)
            return
        }
        do {
            store.save(try JSONEncoder().encode(value), to: storeKey(for: key))
            storedKeys.insert(key)
        } catch {
            // A checked value is a finite number, a Boolean or text, which always encode.
            log.error("Couldn't save \(public: key): \(error)")
        }
    }

    /// Removes the stored value of `setting`, if any.
    private func removeStoredValue(of setting: Setting) {
        store.remove(storeKey(for: setting.key))
        if storedKeys.remove(setting.key) != nil {
            log.debug("Removed the stored value of \(public: setting.key): it's back to its default")
        }
    }

    /// Takes the changes in, shows them, logs each, and hands them to whoever follows the changes.
    func commit(_ changes: [SettingChange]) {
        guard !changes.isEmpty else { return }
        let shownBefore = shownCount
        for change in changes {
            values[change.key] = change.value
            logChange(change)
        }
        sections = shownSections()
        if shownCount != shownBefore {
            log.debug("Showing \(shownCount) settings, \(shownBefore) before")
        }
        broadcast.send(changes)
    }

    /// The change that resetting `setting` makes, after removing its stored value; nil when it already holds its
    /// default.
    private func resetChange(for setting: Setting) -> SettingChange? {
        // Removed whether or not it's known to be there, so a stored value that no longer fits goes too.
        store.remove(storeKey(for: setting.key))
        storedKeys.remove(setting.key)
        guard let defaultValue = setting.defaultValue, values[setting.key] != defaultValue else { return nil }
        return SettingChange(key: setting.key, value: defaultValue, cause: .reset)
    }

    /// Every setting's value from the store, or its default where the store has none that fits; and the keys whose
    /// value came from the store.
    private func readStore() -> (values: [SettingKey: SettingValue], storedKeys: Set<SettingKey>) {
        var values: [SettingKey: SettingValue] = [:]
        var storedKeys: Set<SettingKey> = []
        for setting in registry.allSettings {
            guard let defaultValue = setting.defaultValue else { continue }
            values[setting.key] = defaultValue
            guard let data = store.load(storeKey(for: setting.key)) else { continue }
            guard let stored = try? JSONDecoder().decode(SettingValue.self, from: data) else {
                log.warning("The stored value of \(public: setting.key) can't be read; using its default")
                continue
            }
            do {
                values[setting.key] = try setting.validated(stored)
                storedKeys.insert(setting.key)
            } catch {
                log.warning("The stored value of \(public: setting.key) doesn't fit it (\(error)); using its default")
            }
        }
        return (values, storedKeys)
    }

    /// Writes a change: the key always; a switch's state when the setting isn't private, and a choice's option ID only
    /// redacted; never a number, which can be an amount, a weight or an age, nor text.
    private func logChange(_ change: SettingChange) {
        let cause = change.cause.logName
        guard let setting = registry.setting(for: change.key), !setting.isPrivate else {
            log.notice("Changed \(public: change.key) by \(public: cause); its value is private")
            return
        }
        switch (setting.kind, change.value) {
        case (.toggle, .bool(let isOn)):
            log.notice("Turned \(public: change.key) \(public: isOn ? "on" : "off") by \(public: cause)")
        case (.choice, .text(let id)):
            // An app may build option IDs from what identifies an account or a person, so they're only redacted.
            log.notice("Set \(public: change.key) to option \(redacted: id) by \(public: cause)")
        default:
            log.notice("Changed \(public: change.key) by \(public: cause)")
        }
    }

    private func searchTextChanged(from oldValue: String) {
        guard searchText != oldValue else { return }
        sections = shownSections()
        if searchText.allSatisfy(\.isWhitespace) {
            log.debug("Search cleared; showing \(shownCount) settings")
        } else {
            log.debug("Search shows \(shownCount) settings in \(sections.count) sections")
        }
    }

    /// The sections that match the search, each with only the settings shown by their conditions.
    private func shownSections() -> [SettingsSection] {
        matchingSections().compactMap { section in
            var shown = section
            shown.settings = section.settings.filter { setting in registry.isShown(setting) { values[$0] } }
            return shown.settings.isEmpty ? nil : shown
        }
    }

    /// The sections that match the search, through the index, which is folded on the first search.
    private func matchingSections() -> [SettingsSection] {
        let words = SearchText.words(of: searchText, locale: locale)
        guard !words.isEmpty else { return registry.sections }
        if searchIndex == nil {
            searchIndex = SearchIndex(sections: registry.sections, locale: locale)
            log.debug("Folded the words of \(registry.sections.count) sections for search")
        }
        return searchIndex?.sections(matching: words) ?? registry.sections
    }

    /// How many settings ``sections`` show.
    private var shownCount: Int {
        sections.reduce(0) { $0 + $1.settings.count }
    }
}

extension SettingChange.Cause {
    /// The cause's name in the log.
    var logName: String {
        switch self {
        case .set: "setting"
        case .reset: "reset"
        case .import: "import"
        case .load: "reading the store"
        }
    }
}
