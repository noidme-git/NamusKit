import SwiftUI

extension Avatar {
    /// Adds a button at the avatar's bottom trailing corner that changes the picture, such as on a profile or a
    /// group's settings: the kit's ``IconButton`` with a camera, on the accent's fill.
    ///
    /// The button is small beside the circle and overlaps its edge, at the trailing side in every layout direction, so
    /// on the left in right-to-left languages; taps count over at least the platform's minimum area, as an icon
    /// button's do. Its symbol and tone come from ``AvatarEditableTokens``, the rest of its look from
    /// ``IconButtonTokens``. The kit doesn't pick or crop photos: the action opens the app's own picker.
    ///
    /// ```swift
    /// Avatar(profile.name, image: profile.photo, size: .extraLarge)
    ///     .editable { isChoosingPhoto = true }
    /// ```
    ///
    /// VoiceOver reads the avatar, then the button, "Edit photo", which Voice Control also answers to as "Change
    /// photo"; the button shows the theme's focus ring under a keyboard. The icon button writes its taps to the log;
    /// this adds nothing.
    ///
    /// Don't put it on an avatar people can't change, such as another person's.
    ///
    /// It returns a ``DecoratedAvatar``, so a ring and a presence dot can be added to the same avatar.
    ///
    /// - Made of: an ``Avatar`` and an ``IconButton`` on the tone's fill.
    /// - Used by: an app's profile editors and group settings.
    ///
    /// - Parameter action: What the button does, such as opening the app's photo picker.
    public func editable(action: @escaping () -> Void) -> DecoratedAvatar {
        DecoratedAvatar(self).editable(action: action)
    }
}

/// How an avatar's edit button looks and what it's called.
enum AvatarEditableLook {
    /// The button's symbol, unless the tokens give another.
    static let systemImage = "camera.fill"

    /// What VoiceOver hears of the avatar and its button: each on its own, the picture and then the button.
    static let accessibility = ViewAccessibility(element: .container)

    /// The button's size beside an avatar of `size`, by its named size: mini beside a small one, small beside a
    /// medium or a large one, regular beside a profile's.
    static func controlSize(for size: Avatar.Size) -> ControlSize {
        switch size.named {
        case .small: .mini
        case .medium, .large, .custom: .small
        case .extraLarge: .regular
        }
    }

    /// The button that changes the picture: the kit's icon button named "Edit photo", which Voice Control also
    /// answers to as "Change photo", with the tokens' symbol on the fill of their tone.
    @MainActor
    static func button(tokens: AvatarEditableTokens, action: @escaping () -> Void) -> IconButton {
        IconButton(
            title: editName,
            otherNames: [otherEditName],
            systemImage: tokens.systemImage ?? systemImage,
            style: .primary(tokens.tone ?? .accent),
            role: nil,
            action: action
        )
    }

    /// "Edit photo": the button's name.
    static var editName: Text {
        Text(
            "Edit photo",
            bundle: #bundle,
            comment: "The name of the camera button on a person's or a group's picture that changes the picture."
        )
    }

    /// "Change photo": another name Voice Control answers to for the button.
    static var otherEditName: Text {
        Text(
            "Change photo",
            bundle: #bundle,
            comment: "Another name Voice Control answers to for the camera button on a picture that changes it."
        )
    }
}

#Preview("Avatar editable") {
    ThemesPreview {
        Avatar("Ada Lovelace", size: .large).editable {}
        Avatar("Grace Hopper", size: .extraLarge).editable {}
    }
}
