import NamusKitCore

// Following the settings: every change for code elsewhere in the app, and one setting's values for the kit that
// declared it, through NamusKitCore's seam.
extension SettingsModel: SettingsReader {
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

    /// The value of the setting under `key` now, then each value it changes to, in order, until whoever follows it
    /// stops or the model goes away: how a kit follows a setting it declared, through NamusKitCore's `SettingsReader`.
    ///
    /// The stream starts from the value the model holds as it's made, so it misses no change and is told none twice.
    /// For a key no section has, or a setting that holds no value, it ends at once without one, and the log says why.
    ///
    /// ```swift
    /// for await value in await settings.values(for: "privacy.read-receipts") {
    ///     receipts.areOn = value.boolValue ?? true
    /// }
    /// ```
    public func values(for key: SettingKey) -> AsyncStream<SettingValue> {
        guard let setting = try? valueSetting(for: key), let value = values[setting.key] else {
            return AsyncStream { $0.finish() }
        }
        return broadcast.values(for: key, startingWith: value)
    }
}
