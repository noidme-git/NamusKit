/// When a setting is shown, by the value of another: a setting that only matters while a switch is on, say.
///
/// ```swift
/// Setting.toggle("notifications.preview", title: "Show previews", default: true, shownWhen: .isOn("notifications.on"))
/// Setting.number("media.quality", title: "Quality", in: 0...1, default: 0.8,
///                shownWhen: .equals("media.mode", "custom"))
/// ```
///
/// A condition holds when the other setting is itself shown and has the value asked for. So a chain hides together:
/// when a switch goes off, what depends on it hides, and so does what depends on those. A condition on a key no
/// section has never holds, and the settings model writes a warning about it; so does a condition that asks for a value
/// its setting can't hold, such as an option it doesn't offer.
public struct SettingCondition: Hashable, Sendable {
    /// What the other setting must hold.
    private enum Requirement: Hashable, Sendable {
        case equals(SettingValue)
        case differs(SettingValue)
    }

    /// The setting this condition reads.
    public let key: SettingKey
    private let requirement: Requirement

    /// The value the condition compares the other setting's with, for the settings registry to check that the other
    /// setting can hold it.
    package var comparedValue: SettingValue {
        switch requirement {
        case .equals(let value), .differs(let value): value
        }
    }

    /// Holds while the switch under `key` is on.
    public static func isOn(_ key: SettingKey) -> SettingCondition {
        SettingCondition(key: key, requirement: .equals(.bool(true)))
    }

    /// Holds while the switch under `key` is off.
    public static func isOff(_ key: SettingKey) -> SettingCondition {
        SettingCondition(key: key, requirement: .equals(.bool(false)))
    }

    /// Holds while the setting under `key` holds `value`, such as a choice's option ID.
    public static func equals(_ key: SettingKey, _ value: SettingValue) -> SettingCondition {
        SettingCondition(key: key, requirement: .equals(value))
    }

    /// Holds while the setting under `key` holds anything but `value`.
    public static func differs(_ key: SettingKey, _ value: SettingValue) -> SettingCondition {
        SettingCondition(key: key, requirement: .differs(value))
    }

    /// Whether the condition holds for `value`, the other setting's value; nil when it has none, which never holds.
    public func isMet(by value: SettingValue?) -> Bool {
        guard let value else { return false }
        switch requirement {
        case .equals(let required): return value == required
        case .differs(let excluded): return value != excluded
        }
    }
}
