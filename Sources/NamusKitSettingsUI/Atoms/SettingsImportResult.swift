import NamusKitCore

/// What importing an export did, setting by setting, for a screen to tell the person.
///
/// Every outcome is the list of the keys it holds, in key order, so a screen can count them or name the settings.
public struct SettingsImportResult: Hashable, Sendable {
    /// The settings the import changed.
    public var changed: [SettingKey]
    /// The settings that already held the imported value.
    public var unchanged: [SettingKey]
    /// The settings whose imported value doesn't fit them any more, such as an option this version no longer
    /// offers; each kept its value.
    public var rejected: [SettingKey]
    /// The keys no setting here has, or whose setting holds no value, as an export from another version of the app
    /// can carry.
    public var unknown: [SettingKey]
    /// The private settings the export carried a value for, which were left as they are: an export of this kit never
    /// carries one.
    public var refusedPrivate: [SettingKey]

    /// Creates a result.
    public init(
        changed: [SettingKey] = [],
        unchanged: [SettingKey] = [],
        rejected: [SettingKey] = [],
        unknown: [SettingKey] = [],
        refusedPrivate: [SettingKey] = []
    ) {
        self.changed = changed
        self.unchanged = unchanged
        self.rejected = rejected
        self.unknown = unknown
        self.refusedPrivate = refusedPrivate
    }
}
