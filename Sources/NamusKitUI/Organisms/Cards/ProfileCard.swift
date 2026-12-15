import NamusKitCore
import SwiftUI

/// A person's card in a deck people swipe through, or in a feed: their photos, and under them their name and age with
/// what's been checked, whether they're around and how far, their highlights, a line about them, their tags and a few
/// facts.
///
/// A tap on a photo's trailing half shows the next one and on its leading half the one before; a swipe is left to the
/// deck around the card, such as a ``CardStack``, which decides what it means. A photo the person viewing may not see
/// yet shows a lock over the preview the app made, never the photo. The details show as much as fits the card's
/// height: the facts go first, then the tags and the line about the person, then the highlights, the presence and the
/// distance, so the name and age always show; the whole profile, which "View profile" opens where the app gives the
/// action, shows the rest. The distance shows in whole units with a floor (see ``DistanceText``), and the presence in
/// a conversation's words: "Online", "Active today" or when the person was last seen.
///
/// ```swift
/// CardStack(profiles, state: deck, directions: [.left: .pass, .right: .like]) { swipe in
///     model.record(swipe)
/// } card: { profile in
///     ProfileCard(profile, photoAccess: model.photoAccess(for: profile.id)) {
///         path.append(profile.id)
///     }
/// } empty: {
///     Text("You've seen everyone nearby")
/// }
/// ```
///
/// - States: photos visible or concealed, loading; with or without presence, distance, highlights, a headline, tags
///   and facts; as much detail as fits.
/// - Interactions: a tap on a photo's half; "View profile".
///
/// VoiceOver reads the card as one element: the name and age, what's been checked, the presence, the distance, the
/// highlights, the line about the person, the tags and the facts, with "View profile" as its action; in a deck, the
/// deck's actions join it. The photos are decoration to it, since the name says who. The card mirrors in
/// right-to-left languages. Its padding and the space between its details come from ``ProfileCardTokens``.
///
/// It draws no surface of its own: in a ``CardStack`` the deck draws each card on the theme's card surface, and
/// elsewhere it goes on the card `surface(_:)`. It clips its photos to the card's corners.
///
/// It writes to the log under "ui.profile-card": at debug each time it appears, and at info each tap on "View
/// profile", both with the profile's identifier redacted. Never the name or what the card shows. Its photos write under
/// "ui.profile-photo-gallery", "ui.carousel" and "ui.loaded-image".
///
/// Don't use it for a person in a grid, which is a ``ProfileTile``, or for the whole profile, which is made of
/// ``ProfileSection``s.
///
/// - Made of: a ``ProfilePhotoGallery`` whose photos page by taps, the name and age with ``VerificationBadge``s, the
///   presence in words with an ``IndicatorDot``, a ``DistanceText``, highlights, the headline, a ``TagList``,
///   ``FactRow``s, and an ``IconButton``.
/// - Used by: an app's decks and feeds of profiles.
public struct ProfileCard: View {
    private let profile: ProfileSummary
    private let photoAccess: GateState
    private let onExpand: (() -> Void)?

    /// Creates a person's card.
    ///
    /// - Parameters:
    ///   - profile: The person. Its identifier is the one the card's log entries redact.
    ///   - photoAccess: Where the profile's concealed photos stand: hidden by default.
    ///   - onExpand: What "View profile" opens, such as the whole profile; no button without it. None by default.
    public init(_ profile: ProfileSummary, photoAccess: GateState = .locked, onExpand: (() -> Void)? = nil) {
        self.profile = profile
        self.photoAccess = photoAccess
        self.onExpand = onExpand
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var photo = 0

    /// The card.
    public var body: some View {
        let metrics = ProfileCardMetrics(theme.components.profileCard, in: theme)
        VStack(spacing: 0) {
            ProfilePhotoGallery(profile.photos, selection: $photo, access: photoAccess)
                // The deck around the card owns swipes: the photos page by taps on their halves.
                .scrollDisabled(true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .viewAccessibility(ProfileCardLook.photosAccessibility)
            ViewThatFits(in: .vertical) {
                ForEach(ProfileCardLook.Detail.allCases, id: \.self) { detail in
                    details(detail, metrics: metrics)
                }
            }
            .layoutPriority(1)
        }
        .clipShape(theme.corners.shape(for: .card))
        .viewAccessibility(ProfileCardLook.accessibility(canExpand: onExpand != nil)) { (_: ProfileCardAction) in
            expand()
        }
        .onAppear {
            ProfileCardEvents(log: log).appeared(id: profile.id)
        }
    }

    /// The details under the photos, at `detail`.
    private func details(_ detail: ProfileCardLook.Detail, metrics: ProfileCardMetrics) -> some View {
        VStack(alignment: .leading, spacing: metrics.spacing) {
            nameLine
            if detail.showsPresence {
                presenceLine
            }
            ForEach(Array(ProfileCardLook.shown(profile.highlights, limit: detail.highlightLimit).enumerated()),
                    id: \.offset) { _, highlight in
                HighlightLabel(highlight: highlight)
            }
            if detail.showsHeadline, let headline = profile.headline {
                headline
                    .textRole(.body)
                    .lineLimit(3)
            }
            let tags = ProfileCardLook.shown(profile.tags, limit: detail.tagLimit)
            if !tags.isEmpty {
                TagList(Array(tags.indices)) { tags[$0] }
            }
            ForEach(ProfileCardLook.shown(profile.facts, limit: detail.factLimit)) { fact in
                FactRow(fact)
            }
        }
        .padding(metrics.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The name and age with what's been checked, and the button that opens the whole profile.
    private var nameLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall) {
            profile.nameAndAge
                .textRole(.title)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(profile.verifications, id: \.self) { kind in
                VerificationBadge(kind)
            }
            Spacer(minLength: 0)
            if onExpand != nil {
                IconButton(ProfileCardLook.viewProfileWords, systemImage: "chevron.up") {
                    expand()
                }
                .viewAccessibility(ProfileCardLook.expandButtonAccessibility)
            }
        }
    }

    /// Whether the person is around, in words, and how far away they are.
    @ViewBuilder private var presenceLine: some View {
        let line = ProfileCardLook.presenceLine(profile.presence)
        if line != nil || profile.distance != nil {
            FlowStack(spacing: \.small) {
                switch line {
                case .online:
                    HStack(spacing: theme.spacing.xxSmall) {
                        IndicatorDot(tone: .success, size: .small)
                        Text(AvatarPresenceLook.onlineWords)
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

    /// Writes the tap, then opens the whole profile, where the app gives the action.
    private func expand() {
        guard let onExpand else { return }
        ProfileCardLook.expand(profile.id, events: ProfileCardEvents(log: log), onExpand: onExpand)
    }
}

#Preview("Profile card") {
    let asha = ProfileSummary(
        id: "1",
        name: "Asha",
        age: 29,
        headline: Text(verbatim: "Architect who paints on weekends"),
        photos: [.visible(id: "a", image: ImageReference(id: "a")), .concealed(id: "b", preview: nil)],
        verifications: [.photo],
        tags: ["Painting", "Hiking", "Jazz"].map { Text(verbatim: $0) },
        highlights: [Highlight(Text(verbatim: "Liked you"), systemImage: "heart")],
        distance: Measurement(value: 3, unit: .kilometers),
        presence: .online
    )
    ThemesPreview {
        ProfileCard(asha) {}
            .surface(.card)
            .frame(width: 320, height: 560)
    }
}
