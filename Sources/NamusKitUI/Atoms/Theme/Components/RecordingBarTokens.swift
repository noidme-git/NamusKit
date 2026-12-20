import SwiftUI

/// Values that change how a voice recording's bar looks: the padding around its parts and the space between them.
/// ``RecordingBar`` draws with them; its waveform follows the theme's density and the app's player its own tokens.
///
/// Every value is optional: nil keeps the theme's own, worked out where the bar is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// ConversationScreen()
///     .componentTokens(\.recordingBar, RecordingBarTokens(padding: 12))
/// ```
public struct RecordingBarTokens: Sendable, Hashable {
    /// The padding around the bar's parts. Nil: the theme's small space.
    public var padding: CGFloat?
    /// The space between the bar's parts, and between its status and its buttons. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates recording bar tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The padding around the bar's parts.
    ///   - spacing: The space between the bar's parts.
    public init(padding: CGFloat? = nil, spacing: CGFloat? = nil) {
        self.padding = padding
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: RecordingBarTokens) -> RecordingBarTokens {
        RecordingBarTokens(padding: overrides.padding ?? padding, spacing: overrides.spacing ?? spacing)
    }
}
