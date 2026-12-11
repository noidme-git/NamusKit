import SwiftUI

extension Avatar {
    /// Marks the avatar with a dot while the person is online: an ``IndicatorDot`` at the circle's bottom trailing
    /// edge, cut out of the picture by a ring in the colour of the surface the avatar sits on.
    ///
    /// The dot shows for ``Presence/online`` and while the person is composing something, which means they're online
    /// too; every other state, "Active today" or a time last seen, is said in words, such as a row's subtitle, so the
    /// dot never stands for a time. The dot is sized by the avatar, small beside a line of text and large on a profile,
    /// and grows with Dynamic Type as the dot does. Its tone, success unless the tokens say otherwise, and the surface
    /// the ring is drawn in, the screen's background unless the avatar sits on another, come from
    /// ``AvatarPresenceTokens``. It sits at the trailing edge in every layout direction, so on the left in
    /// right-to-left languages.
    ///
    /// ```swift
    /// Avatar(contact.name, image: contact.photo)
    ///     .presence(contact.presence)
    ///
    /// // On a card, the ring takes the card's colour.
    /// Avatar(profile.name, size: .large)
    ///     .presence(.online)
    ///     .componentTokens(\.avatarPresence, AvatarPresenceTokens(ring: .card))
    /// ```
    ///
    /// VoiceOver reads the avatar and its dot as one element: the name, then "Online" while the dot shows; an avatar
    /// whose name the row around it says adds only "Online" to the row. It writes nothing to the log: presence comes
    /// from the app, which writes what changes it.
    ///
    /// Don't use the dot alone to say someone is online where it matters, such as before a call: say it in words too.
    ///
    /// - Made of: an ``Avatar``, an ``IndicatorDot`` and a ring in the colour of the surface around it.
    /// - Used by: an app's conversation rows, contact lists, profile cards and chat headers.
    ///
    /// - Parameter presence: Whether the person is around, as the app may show it.
    public func presence(_ presence: Presence) -> some View {
        AvatarPresenceView(avatar: self, presence: presence)
    }
}

/// An avatar with the dot that says the person is online.
private struct AvatarPresenceView: View {
    let avatar: Avatar
    let presence: Presence

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale
    @TextScale(relativeTo: .body) private var textScale

    var body: some View {
        let tokens = theme.components.avatarPresence
        let diameter = avatar.size.diameter(density: theme.density, textScale: textScale)
        let ring = AvatarPresenceLook.ringWidth(theme.borders).points(displayScale: displayScale)
        avatar
            .overlay(alignment: .bottomTrailing) {
                if presence.isOnline {
                    IndicatorDot(tone: tokens.tone ?? .success, size: AvatarPresenceLook.dotSize(forDiameter: diameter))
                        .padding(ring)
                        .background {
                            Color.clear.surface(
                                SurfaceRequest(role: tokens.ring ?? .background),
                                in: SurfaceShape.circle
                            )
                        }
                        .padding(.trailing, AvatarPresenceLook.inset(forDiameter: diameter))
                        .padding(.bottom, AvatarPresenceLook.inset(forDiameter: diameter))
                }
            }
            .viewAccessibility(AvatarPresenceLook.accessibility(presence))
    }
}

/// How an avatar's presence dot is sized and placed, and what VoiceOver hears of it.
enum AvatarPresenceLook {
    /// How far in from the corner of the avatar's square the dot sits, as a share of the diameter: where the circle's
    /// edge crosses the diagonal, less a little so the dot overlaps the edge rather than sitting on it.
    static let insetShare: CGFloat = 0.06

    /// The dot's size for an avatar `diameter` points across: small beside a line of text, regular in a list row, and
    /// large in a card or a profile.
    static func dotSize(forDiameter diameter: CGFloat) -> IndicatorDot.Size {
        switch diameter {
        case ..<36: .small
        case ..<64: .regular
        default: .large
        }
    }

    /// How far the dot sits in from the corner of an avatar `diameter` points across.
    static func inset(forDiameter diameter: CGFloat) -> CGFloat {
        max(diameter, 0) * insetShare
    }

    /// The width of the ring that cuts the dot out of the picture: the theme's emphasized edge, which is at least thin.
    static func ringWidth(_ borders: Theme.Borders) -> Theme.BorderWidth {
        borders.emphasized
    }

    /// What VoiceOver hears of an avatar with `presence`: its name and the dot as one element, with "Online" as its
    /// value while the dot shows.
    static func accessibility(_ presence: Presence) -> ViewAccessibility {
        ViewAccessibility(element: .combined, value: presence.isOnline ? .kit(onlineWords) : nil)
    }

    /// "Online": what VoiceOver reads after the name while the dot shows.
    static var onlineWords: LocalizedStringResource {
        LocalizedStringResource(
            "Online",
            bundle: #bundle,
            comment: "VoiceOver's value for a person's picture with a green dot on it: the person is using the app now."
        )
    }
}

#Preview("Avatar presence") {
    ThemesPreview {
        Avatar("Ada Lovelace", size: .small).presence(.online)
        Avatar("Ada Lovelace").presence(.composing(.text))
        Avatar("Grace Hopper", size: .large).presence(.online)
        Avatar("Grace Hopper", size: .extraLarge).presence(.online)
        Avatar("Alan Turing").presence(.recentlyActive)
    }
}
