import NamusKitCore

/// A setting's value changed: what the settings model's change stream delivers to whoever follows it.
///
/// It carries the new value, private or not: it stays in the app, and only the log is kept free of private values.
public struct SettingChange: Hashable, Sendable {
    /// What made a setting change.
    public enum Cause: Hashable, Sendable {
        /// The person, or the app, set it.
        case set
        /// It went back to its default in a reset.
        case reset
        /// It came from an imported export.
        case `import`
        /// It was read again from the store, which something else changed.
        case load
    }

    /// The setting that changed.
    public var key: SettingKey
    /// Its new value.
    public var value: SettingValue
    /// What changed it.
    public var cause: Cause

    /// Creates a change.
    public init(key: SettingKey, value: SettingValue, cause: Cause) {
        self.key = key
        self.value = value
        self.cause = cause
    }
}
