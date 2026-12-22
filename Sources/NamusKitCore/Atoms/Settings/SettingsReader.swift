/// Where a kit follows the person's values of the settings it declared, without knowing the screens that change them.
///
/// A kit that adds a ``SettingsSection`` to the app's ``Registry`` takes a reader in its initialiser, and acts on each
/// value as it comes. The app passes NamusKitSettingsUI's settings model, which is one; a reader only reads, and the
/// person changes the values on the settings screens.
///
/// ```swift
/// actor ReadReceipts {
///     private var areOn = true
///
///     func follow(_ settings: some SettingsReader) async {
///         for await value in await settings.values(for: "privacy.read-receipts") {
///             areOn = value.boolValue ?? true
///         }
///     }
/// }
/// ```
public protocol SettingsReader: Sendable {
    /// The value of the setting under `key` now, then each value it changes to, in order, until whoever follows it
    /// stops or the settings go away.
    ///
    /// None is missed or told twice between the first value and the changes after it. For a key no section has, or a
    /// setting that holds no value, as links, actions and info don't, the stream ends at once without one, and the kit
    /// keeps its own default.
    func values(for key: SettingKey) async -> AsyncStream<SettingValue>
}
