import NamusKitCore
import SwiftUI

/// How a call's grid lays its people out.
enum ParticipantArrangement: Sendable, Hashable, CaseIterable {
    /// One other person fills the space, and your own tile floats in a corner.
    case oneToOne
    /// Everyone in tiles of one size, in the columns the space suits.
    case grid
    /// The person focused, or a shared screen, large, and the rest in a row of small tiles under them.
    case focused
}

/// One place in a call's grid, or in the row under someone focused, by what it shows: so a person's tile keeps its
/// identity, and the app's view in it its state, as others come and go and as the arrangement changes.
enum ParticipantSlot<ID: Hashable>: Hashable {
    /// The tile of the app's participant with this identifier.
    case participant(ID)
    /// The count of the people there's no room for.
    case overflow
    /// Your own tile.
    case you
}

extension ParticipantSlot: Sendable where ID: Sendable {}

/// What a call's grid shows: how it arranges its places, and the places, in the order VoiceOver reads them and the
/// grid places them.
struct ParticipantGridPlan<ID: Hashable>: Equatable {
    /// How the places are laid out.
    let arrangement: ParticipantArrangement
    /// The places: the one shown large first, while someone is; the others in the app's order; the count of those
    /// there's no room for; and your own tile, last.
    let slots: [ParticipantSlot<ID>]
    /// How many people the count stands for; 0 where everyone fits.
    let overflowCount: Int
}

/// How a call's grid arranges its people, which tiles show where, what a tap does, and what VoiceOver hears: pure
/// value code, which writes nothing to the log.
enum ParticipantGridLook {
    /// The fewest tiles the grid, and the row under someone focused, make room for, whatever their size: four, as a
    /// phone shows.
    static let minimumCapacity = 4

    /// How the grid lays out `others` people besides you, while someone's focused or not: one to one with a single
    /// other person, focused or not, as there's no one else to show smaller; the one focused large while there are
    /// more; or else a grid.
    static func arrangement(others: Int, isFocused: Bool) -> ParticipantArrangement {
        if others == 1 {
            .oneToOne
        } else if isFocused && others > 1 {
            .focused
        } else {
            .grid
        }
    }

    /// What the grid shows of `others`, the app's people in its order, and of `you`: the one `focused` large where
    /// it's one of them and there are other people to show under them; everyone else in room for `capacity` tiles, or
    /// `stripCapacity` in the row under the one focused. A person the app lists twice shows once.
    static func plan<ID: Hashable>(
        others: [ID],
        you: ID?,
        focused: ID?,
        capacity: Int,
        stripCapacity: Int
    ) -> ParticipantGridPlan<ID> {
        var seen = Set<ID>()
        let others = others.filter { seen.insert($0).inserted }
        let large = focused.flatMap { id in id == you || others.contains(id) ? id : nil }
        switch (arrangement(others: others.count, isFocused: large != nil), large) {
        case (.oneToOne, _):
            return ParticipantGridPlan(
                arrangement: .oneToOne,
                slots: others.map(ParticipantSlot.participant) + (you == nil ? [] : [.you]),
                overflowCount: 0
            )
        case (.focused, let large?):
            let isYou = large == you
            let rest = others.filter { $0 != large }
            let strip = Self.slots(rest, hasYou: you != nil && !isYou, capacity: stripCapacity)
            return ParticipantGridPlan(
                arrangement: .focused,
                slots: [isYou ? ParticipantSlot<ID>.you : .participant(large)] + strip,
                overflowCount: overflow(of: rest, in: strip)
            )
        case (.grid, _), (.focused, nil):
            let places = Self.slots(others, hasYou: you != nil, capacity: capacity)
            return ParticipantGridPlan(
                arrangement: .grid,
                slots: places,
                overflowCount: overflow(of: others, in: places)
            )
        }
    }

    /// The places of `others` and your own tile in room for `capacity` tiles: the others in the app's order, then,
    /// where they don't all fit, the count of the rest, then you, last, as VoiceOver reads them.
    static func slots<ID: Hashable>(_ others: [ID], hasYou: Bool, capacity: Int) -> [ParticipantSlot<ID>] {
        let room = max(capacity - (hasYou ? 1 : 0), 1)
        let fits = others.count <= room
        let shown = fits ? others.count : max(room - 1, 0)
        var slots = others.prefix(shown).map(ParticipantSlot.participant)
        if !fits {
            slots.append(.overflow)
        }
        if hasYou {
            slots.append(.you)
        }
        return slots
    }

    /// How many of `others` have no place among `slots`.
    private static func overflow<ID: Hashable>(of others: [ID], in slots: [ParticipantSlot<ID>]) -> Int {
        others.count - slots.filter { if case .participant = $0 { true } else { false } }.count
    }

    /// How many tiles a grid of `size` makes room for, `spacing` apart: as many as fit with each tile's shorter side at
    /// least `minimumSide`, in the columns that suit them, counting up from ``minimumCapacity``, which it never shows
    /// fewer than. A phone shows four; a tablet or a large window, more.
    static func capacity(in size: CGSize, spacing: CGFloat, minimumSide: CGFloat) -> Int {
        guard size.width.isFinite, size.height.isFinite, minimumSide > 0 else { return minimumCapacity }
        var capacity = minimumCapacity
        // A bound past any screen's room, so a size that fits everything still ends the count.
        while capacity < 64 {
            let next = capacity + 1
            let columnCount = columns(tiles: next, in: size, spacing: spacing)
            let frames = gridFrames(count: next, columns: columnCount, in: size, spacing: spacing)
            guard frames.allSatisfy({ min($0.width, $0.height) >= minimumSide }) else { break }
            capacity = next
        }
        return capacity
    }

    /// How many tiles the row under someone focused makes room for in `width`, `spacing` apart: as many as fit at
    /// least three quarters of `stripHeight` wide, the shape of your own tile, never fewer than ``minimumCapacity``.
    static func stripCapacity(width: CGFloat, stripHeight: CGFloat, spacing: CGFloat) -> Int {
        let side = stripHeight * 3 / 4 + spacing
        guard width.isFinite, side > 0 else { return minimumCapacity }
        return max(minimumCapacity, Int(((width + spacing) / side).rounded(.down)))
    }

    /// How many columns `tiles` tiles take in `size`, `spacing` apart: the count whose tiles come out nearest square,
    /// on average, by how many times longer each tile's longer side is than its shorter; of two counts alike, the
    /// fewer. A phone held upright stacks two and puts three or four two to a row; a wide space puts two side by side.
    static func columns(tiles: Int, in size: CGSize, spacing: CGFloat) -> Int {
        guard tiles > 1, size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else { return 1 }
        var best = (columns: 1, stretch: CGFloat.infinity)
        for columns in 1...tiles {
            let frames = gridFrames(count: tiles, columns: columns, in: size, spacing: spacing)
            let stretch = frames.map { frame in
                guard frame.width > 0, frame.height > 0 else { return CGFloat.infinity }
                return max(frame.width / frame.height, frame.height / frame.width)
            }
            .reduce(0, +) / CGFloat(tiles)
            if stretch < best.stretch {
                best = (columns, stretch)
            }
        }
        return best.columns
    }

    /// Where each of a grid's `count` places goes in `size`, from its top leading corner, in reading order.
    ///
    /// One to one, each place fills the space: the other person's tile, and your own, which floats in a corner of it.
    /// In a grid, the places take the columns the space suits, a short last row's last place spanning the columns it
    /// leaves. Focused, the first place fills the space over a row `stripHeight` tall holding the rest, at one width.
    static func frames(
        count: Int,
        arrangement: ParticipantArrangement,
        in size: CGSize,
        spacing: CGFloat,
        stripHeight: CGFloat
    ) -> [CGRect] {
        guard count > 0 else { return [] }
        let whole = CGRect(origin: .zero, size: size)
        switch arrangement {
        case .oneToOne:
            return Array(repeating: whole, count: count)
        case .grid:
            let columnCount = columns(tiles: count, in: size, spacing: spacing)
            return gridFrames(count: count, columns: columnCount, in: size, spacing: spacing)
        case .focused:
            guard count > 1 else { return [whole] }
            let strip = min(stripHeight, size.height)
            let large = CGRect(x: 0, y: 0, width: size.width, height: max(size.height - strip - spacing, 0))
            let small = count - 1
            let width = max((size.width - CGFloat(small - 1) * spacing) / CGFloat(small), 0)
            return [large] + (0..<small).map { index in
                CGRect(x: CGFloat(index) * (width + spacing), y: size.height - strip, width: width, height: strip)
            }
        }
    }

    /// `count` places in `columns` columns filling `size`, `spacing` apart, row by row, the last place spanning the
    /// columns its row leaves.
    static func gridFrames(count: Int, columns: Int, in size: CGSize, spacing: CGFloat) -> [CGRect] {
        guard count > 0, columns > 0 else { return [] }
        let rows = (count + columns - 1) / columns
        let width = max((size.width - CGFloat(columns - 1) * spacing) / CGFloat(columns), 0)
        let height = max((size.height - CGFloat(rows - 1) * spacing) / CGFloat(rows), 0)
        return (0..<count).map { index in
            let column = index % columns
            let span = index == count - 1 ? columns - column : 1
            return CGRect(
                x: CGFloat(column) * (width + spacing),
                y: CGFloat(index / columns) * (height + spacing),
                width: CGFloat(span) * width + CGFloat(span - 1) * spacing,
                height: height
            )
        }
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

    /// What VoiceOver gets from a person's tile that a tap focuses, or that shows everyone again while it's focused:
    /// the app's tile's words as one element, read as a button, selected while it's focused, with a hint that says what
    /// activating it does, which a tap does too.
    static func tileAccessibility(isFocused: Bool) -> ViewAccessibility {
        ViewAccessibility(
            element: .combined,
            hint: .kit(isFocused ? showEveryoneHint : focusHint),
            traits: isFocused ? [.isButton, .isSelected] : .isButton,
            activation: ViewAccessibility.ActionValue(ParticipantGridAction.tap)
        )
    }

    /// What VoiceOver gets from a person's tile a tap doesn't act on: in a grid that focuses people, the app's tile's
    /// words as one element, as on a one-to-one call, where there's no one else to show; in a grid that doesn't, the
    /// tile as the app made it.
    static func plainTileAccessibility(isFocusing: Bool) -> ViewAccessibility {
        isFocusing ? ViewAccessibility(element: .combined) : ViewAccessibility()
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

/// What activating a person's tile asks for, through VoiceOver, Voice Control or Full Keyboard Access: its tap.
enum ParticipantGridAction: Hashable, Sendable {
    /// Run the tile's tap: focus the person, or show everyone again.
    case tap
}

/// The lengths a call's grid of people draws with, from its tokens over the theme's.
struct ParticipantGridMetrics {
    /// The space between tiles.
    let spacing: CGFloat
    /// The width of your own tile in its corner.
    let yourWidth: CGFloat
    /// The height of the row of small tiles under someone shown large.
    let stripHeight: CGFloat
    /// The shortest side a tile keeps as the grid makes room for more people.
    let minimumTileSide: CGFloat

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
        minimumTileSide = TokenSafety.densityLength(
            tokens.minimumTileSide,
            otherwise: (ParticipantGridTokens.standardMinimumTileSide * theme.density.scale).rounded(),
            in: theme
        )
    }

    /// Your own tile's size in its corner: a third taller than wide.
    var yourSize: CGSize {
        CGSize(width: yourWidth, height: (yourWidth * 4 / 3).rounded())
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
