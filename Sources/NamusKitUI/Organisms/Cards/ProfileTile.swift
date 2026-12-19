import NamusKitCore
import SwiftUI

/// A person's tile in a grid of profiles, such as those who liked the person using the app, those they saved, the
/// day's picks or new matches: a photo, the name and age over it with what's been checked, and under it whether the
/// person is around and how far, the profile's first highlight, and the time left where the app gives one.
///
/// A tap opens the profile. The photo is the profile's first, where the person viewing may see it; a concealed first
/// photo shows a lock over the preview the app made, and a profile with no photos a placeholder. A photo that fails to
/// load shows the failed placeholder, and the tile keeps every tap. The presence shows in a conversation's words,
/// "Online", "Active today" or when the person was last seen, and the distance in whole units with a floor (see
/// ``DistanceText``). A pick that stays for a while counts down to the end the app gives, then says "Expired". A new
/// profile carries "New" over its photo. The words over the photo sit on a scrim, so they read on any picture.
///
/// Where the app keeps the whole profile hidden, such as a like the person may see only on a paid plan, the tile is
/// ``GatedContent``: a locked picture, the app's reason in the name's place, "Hidden profile" where it gives none, and
/// the way forward where it gives one, such as "See plans", which says "Requested" once asked. It never shows the name,
/// a photo, the presence, the distance or the time left, which the app should keep off the device until it may show
/// them. Once the app shows the profile, the tile is the profile's button again.
///
/// ```swift
/// LazyVGrid(columns: [GridItem(.adaptive(minimum: 160))]) {
///     ForEach(likes) { like in
///         ProfileTile(
///             like.profile,
///             isNew: like.isNew,
///             access: plan.showsLikes ? .unlocked : .locked,
///             message: Text("Upgrade to see who liked you"),
///             requestTitle: Text("See plans"),
///             onRequest: { path.append(Plans()) },
///             onOpen: { path.append(like.profile.id) }
///         )
///     }
/// }
/// ```
///
/// - States: shown or hidden, asked for; new; with a photo, a concealed one, a failed one, or none; with or without
///   presence, a distance, a highlight and a time left, which runs out.
/// - Interactions: a tap opens the profile; a hidden tile's way forward; VoiceOver's "Try Again" on a failed photo.
///
/// VoiceOver reads a shown tile as one button: "New" first where it's new, then the name and age, what's been checked,
/// the presence, the distance, the highlight and the time left, with "Try Again" among its actions once its photo
/// failed to load. The photo is decoration to it, since the name says who. A hidden tile is a group: "New" first, then
/// the app's reason and its way forward as a button, never the name. The tile mirrors in right-to-left languages, and
/// shows the theme's focus ring under a keyboard. Its padding, spacing and the photo's shape come from
/// ``ProfileTileTokens``; a shown tile's surface and corners from the theme's card, and a hidden one's message and
/// button from ``GatedContentTokens``.
///
/// It writes to the log under "ui.profile-tile": at info each tap that opens it, with the profile's identifier
/// redacted. Never the name, the presence, the distance or the app's message. A hidden tile's gate writes under
/// "ui.gated-content", the time left under "ui.countdown", and the photo's loads under "ui.loaded-image".
///
/// Don't use it for a profile people swipe through one at a time: that's a card in a ``CardStack``.
///
/// - Made of: a ``LoadedImage`` or an ``ImagePlaceholder``, words with a ``VerificationBadge`` over a legibility
///   scrim, the presence with an ``IndicatorDot`` and a ``DistanceText``, a highlight, a ``CountdownText``, a
///   ``Badge``, and the ``CardSurfaceButtonStyle``; ``GatedContent`` while it's hidden.
/// - Used by: an app's grids of likes, saved profiles, picks and new matches.
public struct ProfileTile: View {
    private let profile: ProfileSummary
    private let isNew: Bool
    private let expiresAt: Date?
    private let access: GateState
    private let reason: GateReason
    private let message: Text?
    private let requestTitle: Text?
    private let onRequest: (() -> Void)?
    private let onOpen: () -> Void

    /// Creates a profile's tile.
    ///
    /// - Parameters:
    ///   - profile: The person. Its identifier is the one the tile's log entries redact.
    ///   - isNew: Whether the person hasn't seen the profile here yet: it carries "New". Not by default.
    ///   - expiresAt: When the profile leaves the grid, such as the end of the day's picks: the tile counts down to it,
    ///     then says "Expired". None by default.
    ///   - access: Whether the app keeps the whole profile hidden from the person viewing (``GateState/locked``), the
    ///     person asked to see it (``GateState/requested``), or it shows: shown by default.
    ///   - reason: Why it's hidden, which the log writes: until the person's plan allows it, by default.
    ///   - message: Why it's hidden, in the app's words, such as "Upgrade to see who liked you", shown in the name's
    ///     place; "Hidden profile" by default.
    ///   - requestTitle: The way forward, such as "See plans"; none by default.
    ///   - onRequest: What the way forward does; no button without it. None by default.
    ///   - onOpen: What a tap on the shown tile opens, such as the profile.
    public init(
        _ profile: ProfileSummary,
        isNew: Bool = false,
        expiresAt: Date? = nil,
        access: GateState = .unlocked,
        reason: GateReason = .plan,
        message: Text? = nil,
        requestTitle: Text? = nil,
        onRequest: (() -> Void)? = nil,
        onOpen: @escaping () -> Void
    ) {
        self.profile = profile
        self.isNew = isNew
        self.expiresAt = expiresAt
        self.access = access
        self.reason = reason
        self.message = message
        self.requestTitle = requestTitle
        self.onRequest = onRequest
        self.onOpen = onOpen
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.imageLoader) private var loader
    @EnvironmentLog private var log
    /// Where the photo's load is, as the photo reports it.
    @State private var photoStage = LoadedImageStage.loading
    /// The times VoiceOver's "Try Again" asked to load the photo again.
    @State private var retries = 0

    /// The tile.
    public var body: some View {
        let metrics = ProfileTileMetrics(theme.components.profileTile, in: theme)
        if GatedContentLook.isHidden(access) {
            hidden(metrics: metrics)
        } else {
            shown(metrics: metrics)
        }
    }

    /// The profile's button: the photo with the name over it, and the details under it.
    private func shown(metrics: ProfileTileMetrics) -> some View {
        let photo = LoadedImageReading(
            photoStage,
            of: ProfileTileLook.photo(of: profile, access: access).image,
            hasLoader: loader != nil
        )
        return Button {
            ProfileTileLook.open(profile.id, events: ProfileTileEvents(log: log), onOpen: onOpen)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                picture(metrics: metrics)
                    .overlay(alignment: .bottom) {
                        nameLine(metrics: metrics)
                    }
                    .overlay(alignment: .topLeading) {
                        newBadge(metrics: metrics)
                    }
                    .clipped()
                if ProfileTileLook.showsDetails(of: profile, expiresAt: expiresAt) {
                    details(metrics: metrics)
                }
            }
        }
        .buttonStyle(.cardSurface)
        .hearsLoadedImage($photoStage)
        .viewAccessibility(ProfileTileLook.accessibility(photo: photo)) { (_: ProfileTileAction) in
            LoadedImageLook.retry(attempt: $retries, events: LoadedImageEvents(log: log))
        }
    }

    /// The profile held back: a locked picture in the gate, with the app's reason and its way forward, and "New" over
    /// the picture, outside the concealment, where it's new.
    private func hidden(metrics: ProfileTileMetrics) -> some View {
        // The gate insets its content by its own padding: "New" sits as far inside the picture's corner as it does
        // on a shown tile's photo.
        let gate = theme.components.gatedContent.padding(in: theme)
        return GatedContent(
            state: access,
            reason: reason,
            message: message ?? Text(ProfileTileLook.hiddenWords),
            actionTitle: requestTitle,
            action: onRequest
        ) {
            picture(metrics: metrics)
                .clipped()
        }
        .overlay(alignment: .topLeading) {
            newBadge(metrics: metrics)
                .padding(.top, gate.vertical)
                .padding(.leading, gate.horizontal)
        }
        .viewAccessibility(ProfileTileLook.hiddenAccessibility)
    }

    /// The picture in the tile's shape: the profile's first photo, a lock where it's hidden, or a placeholder where
    /// there's none.
    private func picture(metrics: ProfileTileMetrics) -> some View {
        Color.clear
            .aspectRatio(metrics.photoAspectRatio, contentMode: .fit)
            .overlay {
                Group {
                    switch ProfileTileLook.photo(of: profile, access: access) {
                    // The failed placeholder alone: a button of its own would take the tile's taps.
                    case .visible(let image): LoadedImage(image, failure: .placeholder, retries: retries)
                    case .concealed(let preview): LoadedImage(nil, preview: preview)
                    case .none: ProfilePhotoPlaceholder()
                    }
                }
                .viewAccessibility(ProfileTileLook.photoAccessibility)
            }
    }

    /// "New" over the picture's corner, read first, where the profile is new.
    @ViewBuilder
    private func newBadge(metrics: ProfileTileMetrics) -> some View {
        if isNew {
            Badge(Text(ProfileTileLook.newWords))
                .viewAccessibility(ProfileTileLook.newBadgeAccessibility)
                .padding(metrics.padding)
        }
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

    /// Under the photo: whether the person is around and how far, the profile's first highlight, and the time left,
    /// each where there is one.
    private func details(metrics: ProfileTileMetrics) -> some View {
        VStack(alignment: .leading, spacing: metrics.spacing) {
            ProfilePresenceLine(profile: profile)
            if let highlight = profile.highlights.first {
                HighlightLabel(highlight: highlight)
            }
            if let expiresAt {
                CountdownText(until: expiresAt, endedText: Text(ProfileTileLook.expiredWords))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(metrics.padding)
    }
}

#Preview("Profile tile") {
    let asha = ProfileSummary(
        id: "1",
        name: "Asha",
        age: 29,
        verifications: [.photo],
        highlights: [Highlight(Text(verbatim: "Liked you"), systemImage: "heart")],
        distance: Measurement(value: 3, unit: .kilometers),
        presence: .online
    )
    ThemesPreview {
        HStack(alignment: .top, spacing: 12) {
            ProfileTile(asha, isNew: true, expiresAt: .now.addingTimeInterval(5 * 3_600)) {}
            ProfileTile(
                asha,
                access: .locked,
                message: Text(verbatim: "Upgrade to see who liked you"),
                requestTitle: Text(verbatim: "See plans"),
                onRequest: {},
                onOpen: {}
            )
        }
        .frame(width: 360)
    }
}
