import SwiftUI

/// Values that change how avatar stacks look: how far the faces overlap, the surface of the cut-out around each one,
/// and the tone of the count of the rest. ``AvatarStack`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the stack is drawn.
///
/// ```swift
/// ProfileCard()
///     .componentTokens(\.avatarStack, AvatarStackTokens(overlap: 0.4, cutOutSurface: .card))
/// ```
///
/// Colours are tones and surface roles, never colours, so the theme's checks cover them
/// (``Theme/verify(overrides:)``).
public struct AvatarStackTokens: Sendable, Hashable {
    /// How much of each face the next one covers, as a share of a face's width, from 0 to 0.6. Nil: a third.
    public var overlap: CGFloat?
    /// The surface of the cut-out around each face, which parts it from the one it covers: the one the stack sits on.
    /// Nil: the screen's background. A stack in a ``PollCard`` takes the surface the card is given instead.
    public var cutOutSurface: SurfaceRole?
    /// The tone of the count of the people not shown, such as "+3". Nil: the accent.
    public var overflowTone: Tone?

    /// Creates avatar stack tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - overlap: How much of each face the next one covers, as a share of its width.
    ///   - cutOutSurface: The surface of the cut-out around each face.
    ///   - overflowTone: The tone of the count of the people not shown.
    public init(overlap: CGFloat? = nil, cutOutSurface: SurfaceRole? = nil, overflowTone: Tone? = nil) {
        self.overlap = overlap
        self.cutOutSurface = cutOutSurface
        self.overflowTone = overflowTone
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: AvatarStackTokens) -> AvatarStackTokens {
        AvatarStackTokens(
            overlap: overrides.overlap ?? overlap,
            cutOutSurface: overrides.cutOutSurface ?? cutOutSurface,
            overflowTone: overrides.overflowTone ?? overflowTone
        )
    }
}
