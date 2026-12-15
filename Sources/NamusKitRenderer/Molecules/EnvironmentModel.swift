import Foundation
import NamusKitLanguage
import Observation
import SwiftUI

/// The read-only context formulas read under `env`: the person's locale and settings, the device's state, the time.
///
/// Each value is observed on its own, so a formula that reads `env.isAccessibilitySize` draws again when text grows
/// past the accessibility sizes, and not when the minute changes. What SwiftUI's environment holds comes in through
/// ``follow(_:)`` alone, as an ``EnvironmentSnapshot`` names it, whether a host follows its own environment or an
/// outline is drawn under its settings; the runtime moves `now` on with the app's clock.
@MainActor
@Observable
package final class EnvironmentModel {
    /// The locale's identifier, such as `en_IN`.
    package private(set) var locale: String
    /// `leftToRight` or `rightToLeft`.
    package private(set) var layoutDirection: String
    /// `light` or `dark`.
    package private(set) var colorScheme: String
    /// The text size's name, such as `large` or `accessibility3`.
    package private(set) var dynamicTypeSize: String
    /// Whether text is at one of the accessibility sizes.
    private(set) var isAccessibilitySize: Bool
    /// Whether the person asked for less motion.
    private(set) var reduceMotion: Bool
    /// `compact` or `regular`.
    private(set) var horizontalSizeClass: String
    /// Whether the device is online. NamusKitLanguage types `env.isOnline` as a `bool` that always has a value, so
    /// until a network monitor reports otherwise, and with none at all, the device is assumed online.
    var isOnline: Bool
    /// The time, moved on each tick of the app's clock.
    var now: Date

    /// The context before the host has read SwiftUI's environment: English, left to right, light, the default text
    /// size, full motion, a compact width, assumed online, at `now`.
    init(now: Date) {
        locale = "en"
        layoutDirection = "leftToRight"
        colorScheme = "light"
        dynamicTypeSize = "large"
        isAccessibilitySize = false
        reduceMotion = false
        horizontalSizeClass = "compact"
        isOnline = true
        self.now = now
    }

    /// The locale formulas and words read.
    var resolvedLocale: Locale {
        Locale(identifier: locale)
    }

    /// Takes on what `snapshot` holds, member by member, so a formula draws again only when what it reads changed.
    package func follow(_ snapshot: EnvironmentSnapshot) {
        if locale != snapshot.locale { locale = snapshot.locale }
        if layoutDirection != snapshot.layoutDirection { layoutDirection = snapshot.layoutDirection }
        if colorScheme != snapshot.colorScheme { colorScheme = snapshot.colorScheme }
        if dynamicTypeSize != snapshot.dynamicTypeSize { dynamicTypeSize = snapshot.dynamicTypeSize }
        if isAccessibilitySize != snapshot.isAccessibilitySize { isAccessibilitySize = snapshot.isAccessibilitySize }
        if reduceMotion != snapshot.reduceMotion { reduceMotion = snapshot.reduceMotion }
        if horizontalSizeClass != snapshot.horizontalSizeClass { horizontalSizeClass = snapshot.horizontalSizeClass }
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
            case "isOnline": fields[key] = .bool(isOnline)
            case "now": fields[key] = .date(now)
            default: break
            }
        }
        return .record(fields)
    }
}

/// What formulas read of SwiftUI's environment, each value as the language names it: the one place SwiftUI's values
/// become what `env` holds, for a host following its environment and for an outline drawn under its settings alike.
package struct EnvironmentSnapshot: Equatable, Sendable {
    let locale: String
    let layoutDirection: String
    let colorScheme: String
    let dynamicTypeSize: String
    let isAccessibilitySize: Bool
    let reduceMotion: Bool
    let horizontalSizeClass: String

    /// What formulas read while SwiftUI's environment holds these values. Whether text is at an accessibility size
    /// follows from `dynamicTypeSize`, as SwiftUI decides it, so the two never disagree; a width SwiftUI doesn't name
    /// is compact.
    package init(
        locale: Locale,
        layoutDirection: LayoutDirection,
        colorScheme: ColorScheme,
        dynamicTypeSize: DynamicTypeSize,
        reduceMotion: Bool,
        horizontalSizeClass: UserInterfaceSizeClass?
    ) {
        self.locale = locale.identifier
        self.layoutDirection = layoutDirection == .rightToLeft ? "rightToLeft" : "leftToRight"
        self.colorScheme = colorScheme == .dark ? "dark" : "light"
        self.dynamicTypeSize = "\(dynamicTypeSize)"
        isAccessibilitySize = dynamicTypeSize.isAccessibilitySize
        self.reduceMotion = reduceMotion
        self.horizontalSizeClass = horizontalSizeClass == .regular ? "regular" : "compact"
    }
}
