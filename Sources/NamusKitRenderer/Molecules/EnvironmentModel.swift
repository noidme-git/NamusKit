import Foundation
import NamusKitLanguage
import Observation

/// The read-only context formulas read under `env`: the person's locale and settings, the device's state, the time.
///
/// Each value is observed on its own, so a formula that reads `env.isAccessibilitySize` draws again when text grows
/// past the accessibility sizes, and not when the minute changes. The host fills it from SwiftUI's environment, and
/// moves `now` on with the app's clock.
@MainActor
@Observable
final class EnvironmentModel {
    /// The locale's identifier, such as `en_IN`.
    var locale: String
    /// `leftToRight` or `rightToLeft`.
    var layoutDirection: String
    /// `light` or `dark`.
    var colorScheme: String
    /// The text size's name, such as `large` or `accessibility3`.
    var dynamicTypeSize: String
    /// Whether text is at one of the accessibility sizes.
    var isAccessibilitySize: Bool
    /// Whether the person asked for less motion.
    var reduceMotion: Bool
    /// `compact` or `regular`.
    var horizontalSizeClass: String
    /// Whether the device is online; nil while it isn't known, which a formula reads as no value.
    var isOnline: Bool?
    /// The time, moved on each tick of the app's clock.
    var now: Date

    /// The context before the host has read SwiftUI's environment: English, left to right, light, the default text
    /// size, the network not known, at `now`.
    init(now: Date) {
        locale = "en"
        layoutDirection = "leftToRight"
        colorScheme = "light"
        dynamicTypeSize = "large"
        isAccessibilitySize = false
        reduceMotion = false
        horizontalSizeClass = "compact"
        isOnline = nil
        self.now = now
    }

    /// The locale formulas and words read.
    var resolvedLocale: Locale {
        Locale(identifier: locale)
    }

    /// The values named by `keys` as a record a formula reads, reading only those, so a view draws again only when one
    /// of them changes.
    func record(of keys: some Sequence<String>) -> Value {
        var fields: [String: Value] = [:]
        for key in keys {
            switch key {
            case "locale": fields[key] = .string(locale)
            case "layoutDirection": fields[key] = .string(layoutDirection)
            case "colorScheme": fields[key] = .string(colorScheme)
            case "dynamicTypeSize": fields[key] = .string(dynamicTypeSize)
            case "isAccessibilitySize": fields[key] = .bool(isAccessibilitySize)
            case "reduceMotion": fields[key] = .bool(reduceMotion)
            case "horizontalSizeClass": fields[key] = .string(horizontalSizeClass)
            case "isOnline": if let isOnline { fields[key] = .bool(isOnline) }
            case "now": fields[key] = .date(now)
            default: break
            }
        }
        return .record(fields)
    }
}
