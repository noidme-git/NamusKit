import SwiftUI

extension Avatar {
    /// Marks the avatar with a dot while the person is online: an ``IndicatorDot`` at the circle's bottom trailing
    /// edge, cut out of the picture in the colour of the surface the avatar sits on.
    ///
    /// The dot shows for ``Presence/online`` and while the person is composing something, which means they're online
    /// too; every other state, "Active today" or a time last seen, is said in words, such as a row's subtitle, so the
    /// dot never stands for a time. The dot is sized by the avatar's named size, small beside a line of text and large
    /// on a profile, and grows with Dynamic Type as the dot does; its centre sits where the circle's edge, or the
    /// ring's with ``DecoratedAvatar/ring(_:)``, crosses the diagonal, inside the avatar's frame. Its tone, success
    /// unless the tokens say otherwise, and the surface of the cut-out around it, the screen's background unless the
    /// avatar sits on another, come from ``AvatarPresenceTokens``. It sits at the trailing edge in every layout
    /// direction, so on the left in right-to-left languages.
    ///
    /// ```swift
    /// Avatar(contact.name, image: contact.photo)
    ///     .presence(contact.presence)
    ///
    /// // On a card, the cut-out around the dot takes the card's colour.
    /// Avatar(profile.name, size: .large)
    ///     .presence(.online)
    ///     .componentTokens(\.avatarPresence, AvatarPresenceTokens(cutOutSurface: .card))
    /// ```
    ///
    /// VoiceOver reads the avatar and its dot as one element: the name, then "Online" while the dot shows; an avatar
    /// whose name the row around it says adds only "Online" to the row. It writes nothing to the log: presence comes
    /// from the app, which writes what changes it.
    ///
    /// Don't use the dot alone to say someone is online where it matters, such as before a call: say it in words too.
    ///
    /// It returns a ``DecoratedAvatar``, so a ring and an edit button can be added to the same avatar.
    ///
    /// - Made of: an ``Avatar``, an ``IndicatorDot`` and a cut-out in the colour of the surface around it.
    /// - Used by: an app's conversation rows, contact lists, profile cards and chat headers.
    ///
    /// - Parameter presence: Whether the person is around, as the app may show it.
    public func presence(_ presence: Presence) -> DecoratedAvatar {
        DecoratedAvatar(self).presence(presence)
    }
}

/// How an avatar's presence dot is sized and placed, and what VoiceOver hears of it.
enum AvatarPresenceLook {
    /// The dot's size on an avatar of `size`: small beside a line of text, regular in a list row, and large on a
    /// profile. It's picked by the avatar's named size, not its drawn diameter, since the dot grows with Dynamic Type
    /// itself.
    static func dotSize(for size: Avatar.Size) -> IndicatorDot.Size {
        switch size.named {
        case .small: .small
        case .medium, .large, .custom: .regular
        case .extraLarge: .large
        }
    }

    /// How far in from the bottom and the trailing edges of its square a circle `diameter` points across crosses the
    /// diagonal: where the dot's centre goes.
    static func centreInset(forDiameter diameter: CGFloat) -> CGFloat {
        max(diameter, 0) / 2 * (1 - 1 / 2.0.squareRoot())
    }

    /// The alignment guide that puts the centre of a dot `dotLength` points across `centreInset` points in from the
    /// avatar's edge, or less where that would take the dot past the edge: never past it.
    static func guide(dotLength: CGFloat, centreInset: CGFloat) -> CGFloat {
        dotLength / 2 + max(centreInset, dotLength / 2)
    }

    /// The width of the cut-out that parts the dot from the picture: the theme's emphasized edge, which is at least
    /// thin.
    static func cutOutWidth(_ borders: Theme.Borders) -> Theme.BorderWidth {
        borders.emphasized
    }

    /// What VoiceOver hears of `presence` after the avatar's name: "Online" while the dot shows, else nothing.
    static func value(_ presence: Presence) -> ViewAccessibility.Words? {
        presence.isOnline ? .kit(onlineWords) : nil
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
