import NamusKitCore
import SwiftUI

/// What VoiceOver's action on a person's card runs.
enum ProfileCardAction: Hashable, Sendable {
    /// Opens the whole profile, as the card's button does.
    case expand
}

/// How much of a profile a person's card shows, what VoiceOver hears, and what its button does: pure value code, which
/// writes nothing to the log but through the events it's given.
enum ProfileCardLook {
    /// How much of the profile the details under the photos show, the most first: the card shows the most that fits
    /// its height, so at the largest text sizes it keeps the name and leaves the rest to the whole profile.
    enum Detail: CaseIterable, Hashable {
        /// Everything the card shows: up to two highlights, the headline, six tags and three facts.
        case full
        /// All but the facts.
        case withoutFacts
        /// The name, the presence and distance, and the first highlight.
        case essentials
        /// The name and age alone, with what's been checked.
        case name

        /// How many of the profile's facts show.
        var factLimit: Int {
            self == .full ? 3 : 0
        }

        /// How many of the profile's tags show.
        var tagLimit: Int {
            switch self {
            case .full, .withoutFacts: 6
            case .essentials, .name: 0
            }
        }

        /// How many of the profile's highlights show.
        var highlightLimit: Int {
            switch self {
            case .full, .withoutFacts: 2
            case .essentials: 1
            case .name: 0
            }
        }

        /// Whether the headline shows.
        var showsHeadline: Bool {
            self == .full || self == .withoutFacts
        }

        /// Whether the presence and the distance show.
        var showsPresence: Bool {
            self != .name
        }
    }

    /// The first `limit` of `items`, in order.
    static func shown<Item>(_ items: [Item], limit: Int) -> [Item] {
        Array(items.prefix(max(limit, 0)))
    }

    /// What VoiceOver hears of the card: one element, its details' words in order, with "View profile" as its action
    /// where the card can open the whole profile.
    static func accessibility(canExpand: Bool) -> ViewAccessibility {
        let expand = ViewAccessibility.NamedAction(.kit(viewProfileWords), runs: ProfileCardAction.expand)
        return ViewAccessibility(element: .combined, actions: canExpand ? [expand] : [])
    }

    /// What VoiceOver hears of the button that opens the whole profile: nothing, since the card's action says it.
    static let expandButtonAccessibility = ViewAccessibility.hidden

    /// What VoiceOver hears of the photos: nothing, since the name says who; the whole profile shows them one by one.
    static let photosAccessibility = ViewAccessibility.hidden

    /// What a tap on "View profile" does: writes it, with the profile's `id` redacted, then runs `onExpand`.
    static func expand(_ id: String, events: ProfileCardEvents, onExpand: () -> Void) {
        events.expandTapped(id: id)
        onExpand()
    }

    /// "View profile": the button on a person's card that opens their whole profile, and VoiceOver's action for it.
    static var viewProfileWords: LocalizedStringResource {
        LocalizedStringResource(
            "View profile",
            bundle: #bundle,
            comment: """
                A button on a person's card, in a deck people swipe through or a feed, that opens the person's whole \
                profile; also the name of VoiceOver's action for it.
                """
        )
    }
}

/// The lengths a person's card draws its details with, and the share of its height its photos keep, from its tokens
/// over the theme's.
struct ProfileCardMetrics: Hashable {
    /// The padding around the details under the photos.
    let padding: CGFloat
    /// The space between the details.
    let spacing: CGFloat
    /// The least share of the card's height its photos keep, from 0 to 1.
    let photoShare: CGFloat

    /// The metrics `tokens` give in `theme`.
    init(_ tokens: ProfileCardTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.medium)
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
        photoShare = TokenSafety.share(tokens.photoShare ?? ProfileCardTokens.standardPhotoShare)
    }
}

/// A person's card from top to bottom: its photos, then its details. The photos keep at least their share of the
/// card's height; the details get the rest, where the card's `ViewThatFits` picks the fullest level of detail that
/// fits it, and only the last level, the name and age, takes more where even it doesn't fit, up to the card's whole
/// height. Asked for its ideal height, the card is its photos' and its fullest details' together.
struct ProfileCardLayout: Layout {
    /// The least share of the card's height its photos keep, from 0 to 1.
    let photoShare: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        let height = proposal.height.flatMap { $0.isFinite ? $0 : nil }
        if let width, let height {
            return CGSize(width: width, height: height)
        }
        let ideal = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
        return CGSize(
            width: width ?? ideal.map(\.width).max() ?? 0,
            height: height ?? ideal.map(\.height).reduce(0, +)
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let photos = subviews.first, let details = subviews.dropFirst().first else { return }
        let room = Self.room(in: bounds.height, photoShare: photoShare)
        let detailsProposal = ProposedViewSize(width: bounds.width, height: room)
        let photosHeight = Self.photosHeight(
            in: bounds.height,
            details: details.sizeThatFits(detailsProposal).height
        )
        photos.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: photosHeight)
        )
        details.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY + photosHeight),
            anchor: .topLeading,
            proposal: detailsProposal
        )
    }

    /// The height the details may take in a card `height` tall whose photos keep `photoShare` of it: the rest.
    static func room(in height: CGFloat, photoShare: CGFloat) -> CGFloat {
        guard height.isFinite else { return 0 }
        return max(height * (1 - TokenSafety.share(photoShare)), 0)
    }

    /// The photos' height in a card `height` tall over details `details` tall: what the details leave, which is at
    /// least the photos' share unless the details had to go past their room, and never below zero.
    static func photosHeight(in height: CGFloat, details: CGFloat) -> CGFloat {
        guard height.isFinite else { return 0 }
        return max(height - min(max(details, 0), height), 0)
    }
}

/// What a person's card writes to the log, under "ui.profile-card": at debug each time it appears, and at info each
/// tap that opens the whole profile, both with the profile's identifier redacted. Never the name or what it shows.
struct ProfileCardEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.profile-card"

    /// Events written to `log`, under the card's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The card of the profile `id` appeared.
    func appeared(id: String) {
        log.debug("appeared id=\(redacted: id)")
    }

    /// A person asked to see the whole profile `id`.
    func expandTapped(id: String) {
        log.info("expandTapped id=\(redacted: id)")
    }
}
