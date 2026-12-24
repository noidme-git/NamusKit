import SwiftUI

/// The ring that parts a round part from what it's drawn over, so a face over a photo, a face over the one beside
/// it, or a dot over a face reads as cut out of what's under it.
///
/// The view is padded by the theme's emphasized edge, at least thin, and drawn over the surface the theme gives
/// `role`, in `shape`: give it the role of the surface the part sits on, so the ring takes that surface's colour and
/// the part seems to stand on it.
///
/// ```swift
/// face
///     .cutOut(on: .background, in: .circle)
/// ```
///
/// It only draws, and writes nothing to the log; what VoiceOver reads of the view doesn't change.
///
/// - Made of: padding of the emphasized edge (``Theme/Borders/emphasized``), over `surface(_:in:)` in `shape`.
/// - Used by: ``AvatarStack``'s faces and count, ``DecoratedAvatar``'s presence dot, and ``ThreadRow``'s avatar on a
///   subject's photo.
struct CutOut: ViewModifier {
    /// The surface the part is drawn over, whose colour the ring takes.
    let role: SurfaceRole
    /// The ring's shape, as the part's: a circle for a face or a dot, a capsule for a count.
    let shape: SurfaceShape

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        content
            .padding(CutOutLook.width(theme.borders, displayScale: displayScale))
            .background {
                Color.clear.surface(SurfaceRequest(role: role), in: shape)
            }
    }
}

extension View {
    /// Parts this view from what it's drawn over by a ring in `role`'s surface, in `shape`. See ``CutOut``.
    func cutOut(on role: SurfaceRole, in shape: SurfaceShape) -> some View {
        modifier(CutOut(role: role, shape: shape))
    }
}

/// How wide a cut-out's ring is: pure value code, which writes nothing to the log.
enum CutOutLook {
    /// The ring's width in points on a screen of `displayScale` pixels a point: the theme's emphasized edge, which is
    /// at least thin.
    static func width(_ borders: Theme.Borders, displayScale: CGFloat) -> CGFloat {
        borders.emphasized.points(displayScale: displayScale)
    }
}
