import SwiftUI

/// The ring drawn around an avatar: the person's updates, as arcs seen or not, or how far something has gone, such as
/// the time left on a match.
///
/// ```swift
/// Avatar(person.name).ring(.segments(seen: person.updates.map(\.isSeen)))
/// Avatar(match.name).ring(.progress(match.timeLeftShare, tone: .warning))
/// ```
public enum AvatarRing: Sendable, Hashable {
    /// One arc per update, in order: whether the person viewing has seen it.
    case segments(seen: [Bool])
    /// An arc from the top, clockwise, to `fraction`, from 0 to 1, in `tone`, over a track all the way round.
    case progress(Double, tone: Tone)
}

extension Avatar {
    /// Draws a ring around the avatar: its updates, as a ``SegmentedRing`` draws them, or how far something has gone,
    /// such as the time left on a match or an active boost.
    ///
    /// The ring runs round the picture, a small gap between them, so the avatar takes a little more room than the
    /// circle alone. Its arcs are as thick as the theme's emphasized edge and run clockwise from the top in every
    /// layout direction, as a clock does. Updates are drawn as the segmented ring draws them; progress is an arc in its
    /// tone's colour over the palette's fill, kept within 0 and 1. The gap comes from ``AvatarRingTokens``.
    ///
    /// ```swift
    /// Avatar(person.name, image: person.photo)
    ///     .ring(.segments(seen: person.updates.map(\.isSeen)))
    ///
    /// Avatar(match.name, image: match.photo, size: .large)
    ///     .ring(.progress(match.timeLeftShare, tone: .warning))
    /// ```
    ///
    /// VoiceOver reads the avatar and its ring as one element: the name, then the ring's value, such as "3 new" for
    /// updates or "40 percent" for progress, rounded down. It writes nothing to the log: the view that shows the
    /// updates or the match writes what people open.
    ///
    /// Don't use the progress ring alone to say how long is left: say it in words too, such as "Expires in 3 h".
    ///
    /// - Made of: an ``Avatar`` and a ``SegmentedRing``, or the kit's ring renderer as the progress ring draws it.
    /// - Used by: an app's update lists, chat headers and new-matches strips.
    ///
    /// - Parameter ring: What the ring shows.
    public func ring(_ ring: AvatarRing) -> some View {
        AvatarRingView(avatar: self, ring: ring)
    }
}

/// An avatar inside its ring.
private struct AvatarRingView: View {
    let avatar: Avatar
    let ring: AvatarRing

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let tokens = theme.components.avatarRing
        let thickness = theme.borders.emphasized.points(displayScale: displayScale)
        let gap = TokenSafety.spacing(tokens.gap, in: theme, standard: theme.spacing.xxSmall)
        avatar
            .padding(gap + thickness)
            .overlay {
                switch ring {
                case .segments(let seen):
                    SegmentedRing(seen: seen)
                case .progress(let fraction, let tone):
                    RingRenderer(
                        track: theme.palette.fill,
                        trackThickness: .points(thickness),
                        arcs: [
                            RingRenderer.Arc(
                                start: 0,
                                end: AvatarRingLook.shownFraction(fraction),
                                color: theme.palette[tone].text,
                                thickness: .points(thickness)
                            )
                        ]
                    )
                }
            }
            .viewAccessibility(AvatarRingLook.accessibility(ring))
    }
}

/// What an avatar's ring fills to, and what VoiceOver hears of it.
enum AvatarRingLook {
    /// The share a progress ring fills to: `fraction` within 0 and 1, and 0 where it isn't a number.
    static func shownFraction(_ fraction: Double) -> Double {
        fraction.shownFraction ?? 0
    }

    /// What VoiceOver hears of an avatar in `ring`: its name and the ring as one element. Updates read the segmented
    /// ring's own value, joined in; progress reads its share as a whole percentage.
    @MainActor
    static func accessibility(_ ring: AvatarRing) -> ViewAccessibility {
        switch ring {
        case .segments:
            ViewAccessibility(element: .combined)
        case .progress(let fraction, _):
            ViewAccessibility(element: .combined, value: .given(PercentReading.spokenText(shownFraction(fraction))))
        }
    }
}

#Preview("Avatar ring") {
    ThemesPreview {
        Avatar("Ada Lovelace").ring(.segments(seen: [true, false, false]))
        Avatar("Grace Hopper").ring(.segments(seen: [true]))
        Avatar("Alan Turing", size: .large).ring(.progress(0.4, tone: .warning))
    }
}
