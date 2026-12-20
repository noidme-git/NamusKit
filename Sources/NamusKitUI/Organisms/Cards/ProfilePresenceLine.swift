import NamusKitCore
import SwiftUI

/// Whether a person is around, in a conversation's words, and how far away they are: the line under a profile's name.
///
/// The one place the kit draws a profile's presence and distance, so a card and a tile say them alike: "Online" after
/// a dot in the success tone, "Active today", or when the person was last seen, then the distance in whole units with
/// a floor (see ``DistanceText``), in the secondary text role. The two wrap onto a second line rather than being cut,
/// and nothing shows where the profile shares neither. VoiceOver reads the words, skipping the dot, which says the
/// same thing. It only draws, and writes nothing to the log.
///
/// - Made of: an ``IndicatorDot`` beside "Online", a ``TimestampText`` for when the person was last seen, and a
///   ``DistanceText``, in a ``FlowStack``.
/// - Used by: ``ProfileCard`` and ``ProfileTile``.
struct ProfilePresenceLine: View {
    let profile: ProfileSummary

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        if Self.shows(profile) {
            FlowStack(spacing: \.small) {
                switch Self.line(profile.presence) {
                case .online:
                    HStack(spacing: theme.spacing.xxSmall) {
                        IndicatorDot(tone: .success, size: .small)
                        Text(KitWords.online)
                    }
                case .recentlyActive:
                    Text(PersonTitleLook.activeTodayWords)
                case .lastSeen(let date):
                    TimestampText(date, style: .lastSeen)
                case .composing, .subtitle, nil:
                    EmptyView()
                }
                DistanceText(profile.distance)
            }
            .textRole(.secondary)
        }
    }

    /// The presence the line says, in a conversation's words: online while the person composes something too, since
    /// what they compose is for someone else; nil where they don't share it.
    nonisolated static func line(_ presence: Presence) -> PersonTitleLook.Line? {
        presence.isOnline ? .online : PersonTitleLook.line(presence: presence, subtitle: nil)
    }

    /// Whether the line shows anything of `profile`: its presence where it shares it, or its distance.
    nonisolated static func shows(_ profile: ProfileSummary) -> Bool {
        line(profile.presence) != nil || profile.distance != nil
    }
}
