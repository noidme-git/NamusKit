import SwiftUI

/// Values that change how an avatar's edit button looks: its symbol and its tone. `editable(action:)` on ``Avatar``
/// draws with them; the button takes the rest of its look from ``IconButtonTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the avatar is drawn.
///
/// ```swift
/// ProfileEditor()
///     .componentTokens(\.avatarEditable, AvatarEditableTokens(systemImage: "pencil"))
/// ```
///
/// Colours are tones, never colours, so the theme's checks cover them (``Theme/verify(overrides:)``).
public struct AvatarEditableTokens: Sendable, Hashable {
    /// The SF Symbol of the edit button. Nil: a camera, "camera.fill".
    public var systemImage: String?
    /// The tone the edit button is filled in. Nil: the accent.
    public var tone: Tone?

    /// Creates edit button tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - systemImage: The SF Symbol of the edit button.
    ///   - tone: The tone the edit button is filled in.
    public init(systemImage: String? = nil, tone: Tone? = nil) {
        self.systemImage = systemImage
        self.tone = tone
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: AvatarEditableTokens) -> AvatarEditableTokens {
        AvatarEditableTokens(systemImage: overrides.systemImage ?? systemImage, tone: overrides.tone ?? tone)
    }
}
