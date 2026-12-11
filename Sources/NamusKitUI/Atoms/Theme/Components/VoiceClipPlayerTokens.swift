import SwiftUI

/// Values that change how voice clip players look and step: the size of the speaker's avatar, the space between the
/// player's parts, the speeds its chip steps through, and how far a swipe or an arrow key moves it.
/// ``VoiceClipPlayer`` draws and responds with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it. Speeds that aren't above zero are left out, and with none left the chip keeps 1×, 1.5×
/// and 2×; a step moves at least a second.
///
/// ```swift
/// Conversation()
///     .componentTokens(\.voiceClipPlayer, VoiceClipPlayerTokens(avatarSize: .small, rates: [1, 1.25, 1.5, 2]))
/// ```
///
/// The player's colours are its parts': the waveform's accent and marks, the button's style, the chip's surface, which
/// the theme's checks cover (``Theme/verify(overrides:)``). Whatever the values, its controls take taps over at least
/// ``HitArea/minimumSize``.
public struct VoiceClipPlayerTokens: Sendable, Hashable {
    /// The size of the speaker's avatar, when the player shows one. Nil: ``Avatar/Size/medium``.
    public var avatarSize: Avatar.Size?
    /// The space between the button, the waveform and the time. Nil: the theme's small space.
    public var spacing: CGFloat?
    /// The speeds the chip steps through, in order, such as 1.5 for one and a half times. Nil: 1×, 1.5× and 2×.
    public var rates: [Double]?
    /// How far a swipe up or down, or an arrow key, moves the position, in whole seconds. Nil: 5 seconds.
    public var skipInterval: Duration?

    /// Creates voice clip player tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - avatarSize: The size of the speaker's avatar.
    ///   - spacing: The space between the button, the waveform and the time.
    ///   - rates: The speeds the chip steps through, in order.
    ///   - skipInterval: How far a swipe or an arrow key moves the position.
    public init(
        avatarSize: Avatar.Size? = nil,
        spacing: CGFloat? = nil,
        rates: [Double]? = nil,
        skipInterval: Duration? = nil
    ) {
        self.avatarSize = avatarSize
        self.spacing = spacing
        self.rates = rates
        self.skipInterval = skipInterval
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: VoiceClipPlayerTokens) -> VoiceClipPlayerTokens {
        VoiceClipPlayerTokens(
            avatarSize: overrides.avatarSize ?? avatarSize,
            spacing: overrides.spacing ?? spacing,
            rates: overrides.rates ?? rates,
            skipInterval: overrides.skipInterval ?? skipInterval
        )
    }

    /// The avatar's size.
    var resolvedAvatarSize: Avatar.Size {
        avatarSize ?? .medium
    }

    /// The space between the player's parts in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.densityLength(spacing, otherwise: theme.spacing.small, in: theme)
    }

    /// The speeds the chip steps through: the tokens' that are above zero, or 1×, 1.5× and 2× where none are.
    var resolvedRates: [Double] {
        let rates = (rates ?? []).filter { $0.isFinite && $0 > 0 }
        return rates.isEmpty ? [1, 1.5, 2] : rates
    }

    /// How far a swipe or an arrow key moves the position, in whole seconds: at least one.
    var resolvedSkipSeconds: Int {
        max(Int(TokenSafety.seconds(skipInterval ?? .seconds(5)).rounded()), 1)
    }
}
