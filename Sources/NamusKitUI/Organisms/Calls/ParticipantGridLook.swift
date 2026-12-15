import NamusKitCore
import SwiftUI

/// How a call's grid lays its people out.
enum ParticipantArrangement: Sendable, Hashable, CaseIterable {
    /// One other person fills the space, and your own tile floats in a corner.
    case oneToOne
    /// Everyone in tiles of one size, one or two to a row.
    case grid
    /// The person focused, or a shared screen, large, and the rest in a row of small tiles under them.
    case focused
}

/// One place in a call's grid or in the row under someone focused.
enum ParticipantSlot: Hashable, Sendable {
    /// The app's participant at this position among the others.
    case participant(Int)
    /// A count of the people there's no room for.
    case overflow(Int)
    /// Your own tile.
    case you
}

/// How a call's grid arranges its people, which tiles show where, what a tap does, and what VoiceOver hears: pure
/// value code, which writes nothing to the log.
enum ParticipantGridLook {
    /// How many tiles the grid shows at once, and the row under someone focused.
    static let capacity = 4

    /// How the grid lays out `others` people besides you, while someone's focused or not: the focused one large, one
    /// to one with a single other person, or else a grid.
    static func arrangement(others: Int, isFocused: Bool) -> ParticipantArrangement {
        if isFocused {
            .focused
        } else if others == 1 {
            .oneToOne
        } else {
            .grid
        }
    }

    /// The places of `others` people and your own tile in a space of `capacity` tiles: the others in the app's order,
    /// then, where they don't all fit, a count of the rest, then you, last, as VoiceOver reads them.
    static func slots(others: Int, hasYou: Bool, capacity: Int) -> [ParticipantSlot] {
        let room = max(capacity - (hasYou ? 1 : 0), 1)
        let fits = others <= room
        let shown = fits ? others : max(room - 1, 0)
        var slots = (0..<shown).map(ParticipantSlot.participant)
        if !fits {
            slots.append(.overflow(others - shown))
        }
        if hasYou {
            slots.append(.you)
        }
        return slots
    }

    /// How many tiles a grid row holds: one each for one or two, stacked on a phone, two for three or four.
    static func columns(tiles: Int) -> Int {
        tiles <= 2 ? 1 : 2
    }

    /// What a tap on the person with `id`, at `index` among those shown, does: focuses them, or shows everyone again
    /// where they're focused already, and writes which.
    static func tap<ID: Hashable>(_ id: ID, at index: Int, focused: Binding<ID?>, events: ParticipantGridEvents) {
        if focused.wrappedValue == id {
            events.unpinned()
            focused.wrappedValue = nil
        } else {
            events.pinned(index: index)
            focused.wrappedValue = id
        }
    }

    /// What VoiceOver adds to a tile, which reads as the app's tile does, as a button: selected while it's focused,
    /// and what activating it does.
    static func tileAccessibility(isFocused: Bool) -> ViewAccessibility {
        ViewAccessibility(
            hint: .kit(isFocused ? showEveryoneHint : focusHint),
            traits: isFocused ? .isSelected : []
        )
    }

    /// What VoiceOver reads for the count of people there's no room for: "3 more people".
    static func overflowAccessibility(_ count: Int) -> ViewAccessibility {
        .reading(.kit(KitWords.morePeople(count)))
    }

    /// "Shows this person large".
    private static var focusHint: LocalizedStringResource {
        LocalizedStringResource(
            "Shows this person large",
            bundle: #bundle,
            comment: """
                VoiceOver's hint on a person's tile in a call: activating it shows that person, or the screen they \
                share, large, with everyone else small under them.
                """
        )
    }

    /// "Shows everyone again".
    private static var showEveryoneHint: LocalizedStringResource {
        LocalizedStringResource(
            "Shows everyone again",
            bundle: #bundle,
            comment: """
                VoiceOver's hint on the tile of the person shown large in a call: activating it shows everyone's \
                tiles at one size again.
                """
        )
    }
}

/// The lengths a call's grid of people draws with, from its tokens over the theme's.
struct ParticipantGridMetrics {
    /// The space between tiles.
    let spacing: CGFloat
    /// The width of your own tile in its corner.
    let yourWidth: CGFloat
    /// The height of the row of small tiles under someone shown large.
    let stripHeight: CGFloat

    /// The metrics `tokens` give in `theme`.
    init(_ tokens: ParticipantGridTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.densityLength(tokens.spacing, otherwise: theme.spacing.xSmall, in: theme)
        yourWidth = TokenSafety.densityLength(
            tokens.yourWidth,
            otherwise: (ParticipantGridTokens.standardYourWidth * theme.density.scale).rounded(),
            in: theme
        )
        stripHeight = TokenSafety.densityLength(
            tokens.stripHeight,
            otherwise: (ParticipantGridTokens.standardStripHeight * theme.density.scale).rounded(),
            in: theme
        )
    }
}

/// What a call's grid writes to the log, under "ui.participant-grid": how it arranges the people as it appears and
/// as that changes, with how many tiles; a person focused, by position, or everyone shown again; and where your own
/// tile was moved. Never a name or an identifier.
struct ParticipantGridEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.participant-grid"

    /// Events written to `log`, under the participant grid's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The grid laid out `count` tiles, you among them, in `arrangement`.
    func arranged(count: Int, arrangement: ParticipantArrangement) {
        log.debug("layout count=\(count) arrangement=\(name: arrangement)")
    }

    /// A person tapped the tile at `index` among those shown, which shows that person large.
    func pinned(index: Int) {
        log.info("pinned index=\(index)")
    }

    /// A person tapped the tile shown large, which shows everyone at one size again.
    func unpinned() {
        log.info("unpinned")
    }

    /// Your own tile was moved to `corner`, by a drag or VoiceOver's action.
    func moved(to corner: ScreenCorner) {
        log.info("selfMoved corner=\(name: corner)")
    }
}
