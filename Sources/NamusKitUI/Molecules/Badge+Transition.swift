import SwiftUI

/// How a count badge changes when the app animates a change of its count: moving, as the theme moves things, or in
/// place.
///
/// Set it for the badges in a part of an app with `badgeTransition(_:)`:
///
/// ```swift
/// InboxList()
///     .badgeTransition(.none)
/// ```
public struct BadgeTransition: Sendable, Hashable {
    /// Whether the badge moves as its count changes.
    let moves: Bool

    /// Inside a change the app animates, the digits roll to the new count, up or down as it moves, and the badge grows
    /// for a moment, timed by that animation; a count set without animation, or where motion is reduced, changes in
    /// place. The default.
    public static let automatic = BadgeTransition(moves: true)

    /// The count changes in place, without moving, even inside a change the app animates: for badges that change
    /// often, such as many in a list that updates as people scroll.
    public static let none = BadgeTransition(moves: false)
}

extension View {
    /// Sets how the count badges in this view change when the app animates a change of their count: moving, the
    /// default, or in place.
    ///
    /// ```swift
    /// ConversationList()
    ///     .badgeTransition(.none)
    /// ```
    ///
    /// It only sets how badges move, so VoiceOver reads them as it does without it, and it writes nothing to the log.
    /// Reduce Motion, and a theme whose motion is reduced, keep every badge still whatever it says.
    ///
    /// - Made of: the setting the badges under it read.
    /// - Used by: an app's lists and bars whose badges change often.
    public func badgeTransition(_ transition: BadgeTransition) -> some View {
        environment(\.badgeTransition, transition)
    }
}

extension EnvironmentValues {
    /// How the count badges here change when their count does: ``BadgeTransition/automatic`` unless a view above set
    /// another with `badgeTransition(_:)`.
    @Entry var badgeTransition = BadgeTransition.automatic
}

/// How a count badge moves as its count changes: the one value the badge draws the change with, from its tokens, the
/// theme's motion and the badges' transition. Pure value code.
///
/// The badge has no animation of its own: it moves only inside a change the app animates, for as long as that
/// animation lasts. Its digits roll and it grows for a moment, most halfway through the last number before the new
/// count. A count the app sets without animation changes in place; so does every count where Reduce Motion is on, the
/// theme's motion is reduced, or `badgeTransition(.none)` keeps the badges still, even inside the app's animation.
struct BadgeCountMotion: Hashable {
    /// Whether the badge moves as its count changes in an animated change: its digits roll and it grows.
    let moves: Bool
    /// How large the badge grows at the height of an animated change, as a scale of its size: the tokens' scale, or
    /// the kit's, never below 1; and 1, no grow, where the badge keeps still.
    let growScale: CGFloat

    /// How a badge with `tokens` moves in `motion` under `transition`.
    init(tokens: BadgeTokens, motion: Theme.MotionStyle, transition: BadgeTransition) {
        moves = transition.moves && !motion.fadesTransitions
        let scale = tokens.changeScale ?? BadgeMetrics.changeScale
        growScale = moves && !scale.isNaN ? max(scale, 1) : 1
    }

    /// Times a change of the count in `transaction`: by the app's animation where the badge moves, if the app gave
    /// one, and at once where it keeps still, so not even its width eases.
    func time(_ transaction: inout Transaction) {
        if !moves {
            transaction.animation = nil
        }
    }

    /// How large a badge is while a change carries its count through `position` to `target`, growing at most to
    /// `peak`: its own size at rest and through all but the last number, and grown most halfway through that last
    /// one, so a change by one grows and settles once, and a larger change grows only as it arrives.
    static func scale(peak: CGFloat, position: Double, target: Double) -> CGFloat {
        let distance = min(abs(target - position), 1)
        guard distance.isFinite else { return 1 }
        return 1 + (peak - 1) * 4 * distance * (1 - distance)
    }
}

/// A count badge's grow as its count changes, driven by the change's own animation: the count is its animatable value,
/// so an animated change carries it through the numbers between and the badge grows on the way, and a change without
/// animation lands at once, at the badge's own size. It grows about its centre, so it drifts in neither direction.
struct BadgeGrowEffect: GeometryEffect {
    /// The number the count is at on its way to ``target``: the shown number, which an animated change moves.
    var position: Double
    /// The number the change ends at.
    var target: Double
    /// How large the badge grows at the height of the change (``BadgeCountMotion/growScale``).
    var peak: CGFloat

    /// The grow of a badge showing `count`, growing at most to `peak`; at rest until a change animates its count.
    nonisolated init(count: Double, peak: CGFloat) {
        position = count
        target = count
        self.peak = peak
    }

    nonisolated var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    /// How large the badge is now, as a scale of its size.
    nonisolated var scale: CGFloat {
        BadgeCountMotion.scale(peak: peak, position: position, target: target)
    }

    nonisolated func effectValue(size: CGSize) -> ProjectionTransform {
        let scale = scale
        let centring = CGAffineTransform(
            translationX: size.width * (1 - scale) / 2,
            y: size.height * (1 - scale) / 2
        )
        return ProjectionTransform(centring.scaledBy(x: scale, y: scale))
    }
}
