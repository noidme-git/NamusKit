import SwiftUI

/// Values that change how number pads look: the size of their keys, the space between them, whether the keys show
/// their letters, and how far the pad shakes at a wrong code. ``NumberPad`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the pad is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them. Whatever the values, every key takes taps over at least
/// ``HitArea/minimumSize``.
///
/// ```swift
/// LockScreen()
///     .componentTokens(\.numberPad, NumberPadTokens(showsLetters: false))
/// ```
public struct NumberPadTokens: Sendable, Hashable {
    /// The control size of the keys. Nil: extra large.
    public var keyControlSize: ControlSize?
    /// The space between the keys, and between the dots and the keys. Nil: the theme's large space.
    public var spacing: CGFloat?
    /// Whether a digit's key shows the letters a phone's keypad gives it, "ABC" under 2. Nil: shown.
    public var showsLetters: Bool?
    /// How far the dots move each way as they shake at a wrong code. Nil: the theme's small space. Where motion is
    /// reduced they fade instead.
    public var shakeDistance: CGFloat?

    /// Creates number pad tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - keyControlSize: The control size of the keys.
    ///   - spacing: The space between the keys, and between the dots and the keys.
    ///   - showsLetters: Whether a digit's key shows its letters.
    ///   - shakeDistance: How far the dots move each way as they shake at a wrong code.
    public init(
        keyControlSize: ControlSize? = nil,
        spacing: CGFloat? = nil,
        showsLetters: Bool? = nil,
        shakeDistance: CGFloat? = nil
    ) {
        self.keyControlSize = keyControlSize
        self.spacing = spacing
        self.showsLetters = showsLetters
        self.shakeDistance = shakeDistance
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: NumberPadTokens) -> NumberPadTokens {
        NumberPadTokens(
            keyControlSize: overrides.keyControlSize ?? keyControlSize,
            spacing: overrides.spacing ?? spacing,
            showsLetters: overrides.showsLetters ?? showsLetters,
            shakeDistance: overrides.shakeDistance ?? shakeDistance
        )
    }
}
