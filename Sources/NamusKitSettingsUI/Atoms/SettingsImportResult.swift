/// What importing an export did, setting by setting, for a screen to tell the person.
public struct SettingsImportResult: Hashable, Sendable {
    /// The settings the import changed, in key order.
    public var changed: [SettingKey]
    /// How many settings already held the imported value.
    public var unchanged: Int
    /// The settings whose imported value doesn't fit them any more, such as an option this version no longer
    /// offers; each kept its value. In key order.
    public var rejected: [SettingKey]
    /// How many values were left out because no setting here has their key, or the setting holds no value, as an
    /// export from another version of the app can carry.
    public var unknown: Int
    /// How many values were left out because their setting is private, which an export never carries: one that does
    /// wasn't made by this kit.
    public var skippedPrivate: Int

    /// Creates a result.
    public init(
        changed: [SettingKey] = [],
        unchanged: Int = 0,
        rejected: [SettingKey] = [],
        unknown: Int = 0,
        skippedPrivate: Int = 0
    ) {
        self.changed = changed
        self.unchanged = unchanged
        self.rejected = rejected
        self.unknown = unknown
        self.skippedPrivate = skippedPrivate
    }
}
