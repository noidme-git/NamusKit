import NamusKitCore
import SwiftUI

/// What VoiceOver's action on a person's card runs.
enum ProfileCardAction: Hashable, Sendable {
    /// Opens the whole profile, as the card's button does.
    case expand
}

/// How much of a profile a person's card shows, the presence it says, what VoiceOver hears, and what its button does:
/// pure value code, which writes nothing to the log but through the events it's given.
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

    /// The presence the card says, in a conversation's words: online while the person composes something too, since
    /// what they compose is for someone else; nil where they don't share it.
    static func presenceLine(_ presence: Presence) -> PersonTitleLook.Line? {
        presence.isOnline ? .online : PersonTitleLook.line(presence: presence, subtitle: nil)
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

/// The lengths a person's card draws its details with, from its tokens over the theme's.
struct ProfileCardMetrics: Hashable {
    /// The padding around the details under the photos.
    let padding: CGFloat
    /// The space between the details.
    let spacing: CGFloat

    /// The metrics `tokens` give in `theme`.
    init(_ tokens: ProfileCardTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.medium)
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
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
