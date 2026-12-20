import NamusKitCore
import SwiftUI

/// What VoiceOver's action on a profile's tile runs.
enum ProfileTileAction: Hashable, Sendable {
    /// Loads the photo again once it failed: VoiceOver's "Try Again", as on every control a photo is drawn in.
    case retry
}

/// What a profile's tile shows of the person's photo and under it, what VoiceOver hears of it, and what its tap does.
enum ProfileTileLook {
    /// What the tile's picture shows.
    enum Photo: Hashable {
        /// The profile's first photo.
        case visible(ImageReference)
        /// A lock, over the blurred preview the app made, where there is one.
        case concealed(preview: ImageReference?)
        /// A placeholder: the profile has no photos.
        case none

        /// The photo the tile loads: the visible one; nil for a lock or a placeholder, which load nothing of it.
        var image: ImageReference? {
            if case .visible(let image) = self { image } else { nil }
        }
    }

    /// What the picture shows of `profile` at `access`: its first photo where the person viewing may see it, a lock
    /// where the photo or the whole profile is hidden, which never shows the photo itself, and a placeholder where
    /// there's none.
    static func photo(of profile: ProfileSummary, access: GateState) -> Photo {
        switch (profile.photos.first, GatedContentLook.isHidden(access)) {
        case (.visible(_, let image), false): .visible(image)
        case (.concealed(_, let preview), _): .concealed(preview: preview)
        case (nil, false): .none
        case (.visible, true), (nil, true): .concealed(preview: nil)
        }
    }

    /// Whether a shown tile has details under its photo: the presence or distance, a highlight, or a time left.
    static func showsDetails(of profile: ProfileSummary, expiresAt: Date?) -> Bool {
        ProfilePresenceLine.shows(profile) || !profile.highlights.isEmpty || expiresAt != nil
    }

    /// What VoiceOver hears of a shown tile besides its words, which its button reads: "Try Again" among its actions
    /// once its photo, as `photo` reads it, failed to load.
    static func accessibility(photo: LoadedImageReading) -> ViewAccessibility {
        ViewAccessibility(actions: photo.actions(retry: ProfileTileAction.retry))
    }

    /// What VoiceOver hears of a hidden tile: a group, so "New" is read first in it, then the gate's reason and its
    /// way forward.
    static let hiddenAccessibility = ViewAccessibility(element: .container)

    /// What VoiceOver hears of the "New" badge: read first, before the name, or before a hidden tile's reason.
    static let newBadgeAccessibility = ViewAccessibility(sortPriority: 1)

    /// What VoiceOver hears of the photo: nothing, since the name says who.
    static let photoAccessibility = ViewAccessibility.hidden

    /// What a tap on the tile does: writes it, with the profile's `id` redacted, then runs `onOpen`.
    static func open(_ id: String, events: ProfileTileEvents, onOpen: () -> Void) {
        events.opened(id: id)
        onOpen()
    }

    /// "Hidden profile": what a tile the app keeps hidden says beside its lock where the app gives no words of its
    /// own, and what VoiceOver reads for it.
    static var hiddenWords: LocalizedStringResource {
        LocalizedStringResource(
            "Hidden profile",
            bundle: #bundle,
            comment: """
                A person's tile in a grid of profiles, such as those who liked the person, while the app keeps the \
                profile hidden and gives no reason of its own: shown beside a lock in place of the name and photo, and \
                read by VoiceOver.
                """
        )
    }

    /// "Expired": what a tile counting down says once its time runs out. Keyed: an adjective about the profile, which
    /// other languages may make agree with it, where a request's "Expired" is about the request.
    static var expiredWords: LocalizedStringResource {
        LocalizedStringResource(
            "profile-tile.expired",
            defaultValue: "Expired",
            bundle: #bundle,
            comment: """
                Under the photo on a person's tile in a grid of profiles that stays only for a while, such as one of \
                the day's picks: shown in place of its time left once that runs out. An adjective about the profile.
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
    /// The space between the name and the marks beside it, and between the lines under the photo.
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
