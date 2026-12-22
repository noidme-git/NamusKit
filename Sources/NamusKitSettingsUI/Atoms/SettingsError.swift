import NamusKitCore

/// Why the settings model refused a value, an action or an import.
///
/// Each case that's about one setting carries its key, so a screen can show the problem beside it, in the words of
/// ``message``. The model writes the case to its log, never the value it refused.
public enum SettingsError: Error, Hashable, Sendable {
    /// No section has a setting under this key.
    case unknownKey(SettingKey)
    /// The setting is a link, an action or info, which holds no value.
    case holdsNoValue(SettingKey)
    /// The setting isn't an action, so it can't be run.
    case notAnAction(SettingKey)
    /// The value is the wrong kind for the setting, such as text for a switch.
    case typeMismatch(SettingKey)
    /// The number is outside the setting's range, or isn't a number at all.
    case outOfRange(SettingKey)
    /// The text isn't the ID of one of the choice's options.
    case unknownOption(SettingKey)
    /// The text is longer than the setting's `maximumLength` characters.
    case tooLong(SettingKey, maximumLength: Int)
    /// The text is empty, and the setting needs some.
    case empty(SettingKey)
    /// The data to import isn't a settings export, or it's damaged.
    case unreadableExport
    /// The export was made by a newer version of the kit, in a format this one can't read. Update the app.
    case unsupportedFormat
}
