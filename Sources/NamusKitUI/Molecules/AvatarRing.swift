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
    /// It returns a ``DecoratedAvatar``, so a presence dot, which then sits on the ring's edge, and an edit button can
    /// be added to the same avatar.
    ///
    /// - Made of: an ``Avatar`` and a ``SegmentedRing``, or the kit's ring renderer as the progress ring draws it.
    /// - Used by: an app's update lists, chat headers and new-matches strips.
    ///
    /// - Parameter ring: What the ring shows.
    public func ring(_ ring: AvatarRing) -> DecoratedAvatar {
        DecoratedAvatar(self).ring(ring)
    }
}

/// What an avatar's ring fills to, and what VoiceOver hears of it.
enum AvatarRingLook {
    /// The share a progress ring fills to: `fraction` within 0 and 1, and 0 where it isn't a number.
    static func shownFraction(_ fraction: Double) -> Double {
        fraction.shownFraction ?? 0
    }

    /// What VoiceOver hears of `ring` after the avatar's name: for updates, the segmented ring's words, such as "3 new"
    /// or "All seen", and nothing for no updates; for progress, its share as a whole percentage.
    static func value(_ ring: AvatarRing) -> Text? {
        switch ring {
        case .segments(let seen):
            SegmentedRingLook.valueWords(seen: seen).map { Text($0) }
        case .progress(let fraction, _):
            PercentReading.spokenText(shownFraction(fraction))
        }
    }

    /// How thick `ring` draws at its widest with `borders`: the room the avatar leaves for it outside its gap. A ring
    /// of updates thickens its new arcs with Differentiate Without Color; progress is the emphasized edge.
    static func widestThickness(
        of ring: AvatarRing,
        borders: Theme.Borders,
        differentiatesWithoutColor: Bool
    ) -> Theme.BorderWidth {
        switch ring {
        case .segments:
            SegmentedRingLook.widestThickness(borders: borders, differentiatesWithoutColor: differentiatesWithoutColor)
        case .progress:
            borders.emphasized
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
