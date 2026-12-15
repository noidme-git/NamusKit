import NamusKitCore
import SwiftUI

/// A person's tile in a grid of profiles, such as those who liked the person using the app, those they saved, the
/// day's picks or new matches: a photo, the name and age over it with what's been checked, and the profile's first
/// highlight under it.
///
/// A tap opens the profile. The photo is the profile's first, where the person viewing may see it; a concealed first
/// photo shows a lock over the preview the app made, and a profile with no photos a placeholder. Where the app keeps
/// the whole profile hidden, such as a like the person may see only on a paid plan, the tile shows the lock and "Hidden
/// profile", and never the name or a photo, which the app should keep off the device until it may show them. A new
/// profile carries "New" over its photo. The words over the photo sit on a scrim, so they read on any picture.
///
/// ```swift
/// LazyVGrid(columns: [GridItem(.adaptive(minimum: 160))]) {
///     ForEach(likes) { like in
///         ProfileTile(like.profile, isConcealed: !plan.showsLikes, isNew: like.isNew) {
///             path.append(like.profile.id)
///         }
///     }
/// }
/// ```
///
/// - States: shown, hidden; new; with a photo, a concealed one, or none; with a highlight or without.
/// - Interactions: a tap opens the profile.
///
/// VoiceOver reads the tile as one button: "New" first where it's new, then the name and age, what's been checked and
/// the highlight; a hidden profile as "Hidden profile", never its name. The photo is decoration to it, since the name
/// says who. The tile mirrors in right-to-left languages, and shows the theme's focus ring under a keyboard. Its
/// padding, spacing and the photo's shape come from ``ProfileTileTokens``; its surface and corners from the theme's
/// card.
///
/// It writes to the log under "ui.profile-tile": at info each tap that opens it, with the profile's identifier
/// redacted. Never the name. Its photo's loads write under "ui.loaded-image".
///
/// Don't use it for a profile people swipe through one at a time: that's a card in a ``CardStack``.
///
/// - Made of: a ``LoadedImage`` or an ``ImagePlaceholder``, words with a ``VerificationBadge`` over a legibility
///   scrim, a highlight, a ``Badge``, and the ``CardSurfaceButtonStyle``.
/// - Used by: an app's grids of likes, saved profiles, picks and new matches.
public struct ProfileTile: View {
    private let profile: ProfileSummary
    private let isConcealed: Bool
    private let isNew: Bool
    private let onOpen: () -> Void

    /// Creates a profile's tile.
    ///
    /// - Parameters:
    ///   - profile: The person. Its identifier is the one the tile's log entries redact.
    ///   - isConcealed: Whether the app keeps the whole profile hidden from the person viewing: the tile shows a lock
    ///     and "Hidden profile", never the name or a photo. Shown by default.
    ///   - isNew: Whether the person hasn't seen the profile here yet: it carries "New". Not by default.
    ///   - onOpen: What a tap on the tile opens, such as the profile, or the plan that shows it.
    public init(
        _ profile: ProfileSummary,
        isConcealed: Bool = false,
        isNew: Bool = false,
        onOpen: @escaping () -> Void
    ) {
        self.profile = profile
        self.isConcealed = isConcealed
        self.isNew = isNew
        self.onOpen = onOpen
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The tile.
    public var body: some View {
        let metrics = ProfileTileMetrics(theme.components.profileTile, in: theme)
        Button {
            ProfileTileLook.open(profile.id, events: ProfileTileEvents(log: log), onOpen: onOpen)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear
                    .aspectRatio(metrics.photoAspectRatio, contentMode: .fit)
                    .overlay {
                        photo
                    }
                    .overlay(alignment: .bottom) {
                        if !isConcealed {
                            nameLine(metrics: metrics)
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        if isNew {
                            Badge(Text(ProfileTileLook.newWords))
                                .viewAccessibility(ProfileTileLook.newBadgeAccessibility)
                                .padding(metrics.padding)
                        }
                    }
                    .clipped()
                details(metrics: metrics)
            }
        }
        .buttonStyle(.cardSurface)
        .viewAccessibility(ProfileTileLook.accessibility(isConcealed: isConcealed, isNew: isNew))
    }

    /// The profile's first photo, a lock where it's hidden, or a placeholder where there's none.
    private var photo: some View {
        Group {
            switch ProfileTileLook.photo(of: profile, isConcealed: isConcealed) {
            case .visible(let image): LoadedImage(image)
            case .concealed(let preview): LoadedImage(nil, preview: preview)
            case .none: ImagePlaceholder(.empty)
            }
        }
        .viewAccessibility(ProfileTileLook.photoAccessibility)
    }

    /// The name and age, with what's been checked, over a scrim along the photo's bottom edge.
    private func nameLine(metrics: ProfileTileMetrics) -> some View {
        HStack(spacing: metrics.spacing) {
            // The font alone: the scrim colours the words, so they read on any picture.
            profile.nameAndAge
                .textStyle(.headline)
                .lineLimit(theme.labelLineLimit)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(profile.verifications, id: \.self) { kind in
                VerificationBadge(kind)
            }
        }
        .padding(metrics.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .legibilityScrim(edge: .bottom)
    }

    /// Under the photo: "Hidden profile" where it's hidden; else the profile's first highlight, where it has one.
    @ViewBuilder
    private func details(metrics: ProfileTileMetrics) -> some View {
        if isConcealed {
            Text(ProfileTileLook.hiddenWords)
                .textRole(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(metrics.padding)
        } else if let highlight = profile.highlights.first {
            HighlightLabel(highlight: highlight)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(metrics.padding)
        }
    }
}

#Preview("Profile tile") {
    let asha = ProfileSummary(
        id: "1",
        name: "Asha",
        age: 29,
        verifications: [.photo],
        highlights: [Highlight(Text(verbatim: "Liked you"), systemImage: "heart")]
    )
    ThemesPreview {
        HStack(spacing: 12) {
            ProfileTile(asha, isNew: true) {}
            ProfileTile(asha, isConcealed: true) {}
        }
        .frame(width: 360)
    }
}
