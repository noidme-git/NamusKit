import NamusKitCore
import SwiftUI

/// What a profile's tile shows of the person's photo, what VoiceOver hears of it, and what its tap does.
enum ProfileTileLook {
    /// What the tile's picture shows.
    enum Photo: Hashable {
        /// The profile's first photo.
        case visible(ImageReference)
        /// A lock, over the blurred preview the app made, where there is one.
        case concealed(preview: ImageReference?)
        /// A placeholder: the profile has no photos.
        case none
    }

    /// What the picture shows of `profile`: its first photo where the person viewing may see it, a lock where the
    /// photo or the whole profile is hidden, which never shows the photo itself, and a placeholder where there's none.
    static func photo(of profile: ProfileSummary, isConcealed: Bool) -> Photo {
        switch (profile.photos.first, isConcealed) {
        case (.visible(_, let image), false): .visible(image)
        case (.concealed(_, let preview), _): .concealed(preview: preview)
        case (nil, false): .none
        case (.visible, true), (nil, true): .concealed(preview: nil)
        }
    }

    /// What VoiceOver hears of the tile's button: its parts, "New" first, where it's shown; "Hidden profile" where
    /// it's hidden, never the name, with "New" as its value where it's new.
    static func accessibility(isConcealed: Bool, isNew: Bool) -> ViewAccessibility {
        guard isConcealed else {
            return ViewAccessibility()
        }
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(.kit(hiddenWords)),
            value: isNew ? .kit(newWords) : nil
        )
    }

    /// What VoiceOver hears of the "New" badge: read first, before the name.
    static let newBadgeAccessibility = ViewAccessibility(sortPriority: 1)

    /// What VoiceOver hears of the photo: nothing, since the name says who.
    static let photoAccessibility = ViewAccessibility.hidden

    /// What a tap on the tile does: writes it, with the profile's `id` redacted, then runs `onOpen`.
    static func open(_ id: String, events: ProfileTileEvents, onOpen: () -> Void) {
        events.opened(id: id)
        onOpen()
    }

    /// "Hidden profile": what a tile the app keeps hidden says under its lock, and what VoiceOver reads for it.
    static var hiddenWords: LocalizedStringResource {
        LocalizedStringResource(
            "Hidden profile",
            bundle: #bundle,
            comment: """
                A person's tile in a grid of profiles, such as those who liked the person, while the app keeps the \
                profile hidden: shown under a lock in place of the name and photo, and read by VoiceOver.
                """
        )
    }

    /// "New": the badge on a profile the person hasn't seen here yet. Keyed: other languages make "New" agree with
    /// what it describes, so a new profile's may differ from a new message's.
    static var newWords: LocalizedStringResource {
        LocalizedStringResource(
            "profile-tile.new",
            defaultValue: "New",
            bundle: #bundle,
            comment: """
                A badge over the photo on a person's tile in a grid of profiles: the person using the app hasn't seen \
                this profile there yet. An adjective, as in a new match.
                """
        )
    }
}

/// What a profile's tile writes to the log, under "ui.profile-tile": each tap that opens it, with the profile's
/// identifier redacted. Never the name.
struct ProfileTileEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.profile-tile"

    /// Events written to `log`, under the tile's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person opened the profile `id`.
    func opened(id: String) {
        log.info("opened id=\(redacted: id)")
    }
}

/// A profile tile's sizes where it's drawn: its tokens over the theme's.
struct ProfileTileMetrics: Hashable {
    /// The space inside its parts, around the words over the photo and under it.
    let padding: CGFloat
    /// The space between the name and the marks beside it.
    let spacing: CGFloat
    /// The photo's width over its height.
    let photoAspectRatio: CGFloat

    /// The metrics of a tile with `tokens` in `theme`.
    init(_ tokens: ProfileTileTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.small)
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xxSmall)
        let ratio = tokens.photoAspectRatio ?? Self.portrait
        photoAspectRatio = ratio.isFinite && ratio > 0 ? ratio : Self.portrait
    }

    /// A portrait photo's shape, three wide to four high, as people's photos are taken.
    private static let portrait: CGFloat = 3.0 / 4.0
}
