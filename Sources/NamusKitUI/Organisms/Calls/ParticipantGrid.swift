import NamusKitCore
import SwiftUI

/// The people in a call, arranged by how many there are: one other person large with your own tile in a corner, up to
/// four in tiles of one size, or the person focused, or the screen they share, large, with everyone else small in a
/// row under them.
///
/// ```swift
/// @State private var focused: CallParticipant.ID?
/// @State private var corner = ScreenCorner.bottomTrailing
///
/// ParticipantGrid(call.others, you: call.you, focused: $focused, yourCorner: $corner) { person in
///     ParticipantTile(person.name, video: person.video, isMuted: person.isMuted, isPinned: person.id == focused) {
///         CallVideo(person.stream)
///     }
/// }
/// ```
///
/// The app gives the other people in its order, such as who joined first, its own tile for each, and your own
/// participant; the grid lays them out and never plays video. Someone still joining is the app's tile too, such as a
/// tile whose video is off. A screen being shared is the tile of the person sharing it, focused.
///
/// - States: one to one, the other person filling the space and your tile in a corner; two people stacked, three or
///   four two to a row; the person focused large, everyone else in a row under them; past four, a count of the people
///   there's no room for, "+3", takes the last place before your own tile. The tiles are spaced by
///   ``ParticipantGridTokens``, and a change of arrangement moves in the theme's motion.
/// - Interactions: a tap on a tile shows that person large, and a tap on the one shown large shows everyone again; on
///   a one-to-one call, a drag moves your tile to another corner, where it settles.
///
/// VoiceOver reads the tiles in the app's order, then the count of people there's no room for, then your own tile,
/// last. Each tile reads as the app's tile does, as a button, selected while it's shown large, with a hint that says
/// what activating it does; your tile in its corner offers VoiceOver's actions that move it to the other corners. The
/// tiles mirror in right-to-left languages.
///
/// It writes to the log under "ui.participant-grid": at debug, how it arranges the people as it appears and as that
/// changes, with how many tiles; at info, a person shown large, by position, everyone shown again, and the corner your
/// tile moves to. Never a name or an identifier.
///
/// Don't use it for a list of the people in a call, which is a list of rows, or for a call shown small while people
/// use the rest of the app, which is an ``OngoingBar``.
///
/// - Made of: the app's tiles, each a button, in a `Grid`, a `VStack` or a `ZStack`; your own tile in
///   `snapsToCorners(allowed:corner:)`; a count in the title text role on the card surface, cut to a tile's corners.
/// - Used by: an app's call screens.
public struct ParticipantGrid<Participant: Identifiable, Tile: View>: View {
    private let participants: [Participant]
    private let you: Participant?
    private let focused: Binding<Participant.ID?>
    private let yourCorner: Binding<ScreenCorner>
    private let tile: (Participant) -> Tile

    /// Creates a call's grid of people.
    ///
    /// - Parameters:
    ///   - participants: The other people in the call, in the app's order.
    ///   - you: Your own participant, whose tile comes last; nil, the default, for a grid without it.
    ///   - focused: The person shown large, such as one sharing their screen; nil while everyone shows at one size. A
    ///     tap on a tile sets it, and a tap on the one shown large clears it.
    ///   - yourCorner: The corner your own tile rests in on a one-to-one call, which a drag changes; give a binding
    ///     the app keeps, so the tile stays where it was moved. The bottom trailing corner by default.
    ///   - tile: The app's tile for a person, such as a ``ParticipantTile`` with their video.
    public init(
        _ participants: [Participant],
        you: Participant? = nil,
        focused: Binding<Participant.ID?>,
        yourCorner: Binding<ScreenCorner> = .constant(.bottomTrailing),
        @ViewBuilder tile: @escaping (Participant) -> Tile
    ) {
        self.participants = participants
        self.you = you
        self.focused = focused
        self.yourCorner = yourCorner
        self.tile = tile
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The grid.
    public var body: some View {
        let metrics = ParticipantGridMetrics(theme.components.participantGrid, in: theme)
        let large = shownLarge
        let shape = ArrangementShape(
            count: participants.count + (you == nil ? 0 : 1),
            arrangement: ParticipantGridLook.arrangement(others: participants.count, isFocused: large != nil)
        )
        // A container of its own, not a group, so the log's modifiers below run once for the grid, not again for
        // each arrangement that comes in.
        ZStack {
            switch shape.arrangement {
            case .oneToOne: oneToOne(metrics)
            case .grid: grid(metrics)
            case .focused: focusedLayout(large, metrics: metrics)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .motion(.standard, value: shape)
        .onAppear {
            ParticipantGridEvents(log: log).arranged(count: shape.count, arrangement: shape.arrangement)
        }
        .onChange(of: shape) { _, shape in
            ParticipantGridEvents(log: log).arranged(count: shape.count, arrangement: shape.arrangement)
        }
        .onChange(of: yourCorner.wrappedValue) { _, corner in
            ParticipantGridEvents(log: log).moved(to: corner)
        }
    }

    /// The person shown large, and whether it's you; nil while no one is, or the one focused isn't in the call.
    private var shownLarge: (participant: Participant, isYou: Bool)? {
        guard let id = focused.wrappedValue else { return nil }
        if let you, you.id == id {
            return (you, true)
        }
        return participants.first { $0.id == id }.map { ($0, false) }
    }

    /// One other person filling the space, and your own tile floating in a corner over them.
    private func oneToOne(_ metrics: ParticipantGridMetrics) -> some View {
        ZStack {
            if let other = participants.first {
                cell(other, at: 0)
            }
            if let you {
                cell(you, at: 1)
                    .frame(width: metrics.yourWidth, height: (metrics.yourWidth * 4 / 3).rounded())
                    .snapsToCorners(corner: yourCorner)
            }
        }
    }

    /// Everyone in tiles of one size, one or two to a row, a short last row's tile spanning it.
    private func grid(_ metrics: ParticipantGridMetrics) -> some View {
        let slots = ParticipantGridLook.slots(
            others: participants.count,
            hasYou: you != nil,
            capacity: ParticipantGridLook.capacity
        )
        let columns = ParticipantGridLook.columns(tiles: slots.count)
        let rows = stride(from: 0, to: slots.count, by: columns).map { start in
            Array(slots.enumerated())[start..<min(start + columns, slots.count)]
        }
        return Grid(horizontalSpacing: metrics.spacing, verticalSpacing: metrics.spacing) {
            ForEach(rows.indices, id: \.self) { row in
                GridRow {
                    ForEach(rows[row], id: \.element) { place in
                        view(for: place.element, at: place.offset, among: participants)
                            .gridCellColumns(place.offset == rows[row].last?.offset ? columns - rows[row].count + 1 : 1)
                    }
                }
            }
        }
    }

    /// The person shown large, and everyone else small in a row under them.
    private func focusedLayout(
        _ large: (participant: Participant, isYou: Bool)?,
        metrics: ParticipantGridMetrics
    ) -> some View {
        let rest = participants.filter { $0.id != large?.participant.id }
        let slots = ParticipantGridLook.slots(
            others: rest.count,
            hasYou: you != nil && large?.isYou != true,
            capacity: ParticipantGridLook.capacity
        )
        return VStack(spacing: metrics.spacing) {
            if let large {
                cell(large.participant, at: 0)
            }
            if !slots.isEmpty {
                HStack(spacing: metrics.spacing) {
                    ForEach(Array(slots.enumerated()), id: \.element) { place in
                        view(for: place.element, at: place.offset + 1, among: rest)
                    }
                }
                .frame(height: metrics.stripHeight)
            }
        }
    }

    /// What shows at `slot`, at `position` among the tiles shown: a person among `shown`, the count of people there's
    /// no room for, or your own tile.
    @ViewBuilder
    private func view(for slot: ParticipantSlot, at position: Int, among shown: [Participant]) -> some View {
        switch slot {
        case .participant(let index):
            cell(shown[index], at: position)
        case .overflow(let count):
            overflow(count)
        case .you:
            if let you {
                cell(you, at: position)
            }
        }
    }

    /// The app's tile for `participant`, as a button that shows them large, or everyone again.
    private func cell(_ participant: Participant, at position: Int) -> some View {
        Button {
            ParticipantGridLook.tap(
                participant.id,
                at: position,
                focused: focused,
                events: ParticipantGridEvents(log: log)
            )
        } label: {
            tile(participant)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(MarkButtonStyle(focusShape: SurfaceShape.roundedRectangle(radius: theme.corners.medium)))
        .viewAccessibility(ParticipantGridLook.tileAccessibility(isFocused: focused.wrappedValue == participant.id))
    }

    /// The count of people there's no room for, "+3", on the card surface cut to a tile's corners, as a tile without
    /// video is.
    private func overflow(_ count: Int) -> some View {
        Text(KitWords.overflow(count))
            .textRole(.title)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .surface(.card)
            .clipShape(RoundedRectangle(cornerRadius: theme.corners.medium))
            .viewAccessibility(ParticipantGridLook.overflowAccessibility(count))
    }
}

/// How many tiles a grid shows and how it arranges them: what the log writes, and what its motion follows.
private struct ArrangementShape: Equatable {
    let count: Int
    let arrangement: ParticipantArrangement
}

#Preview("Participant grid") {
    struct Person: Identifiable {
        let id: String
    }
    let people = ["Asha Rao", "Ravi Kumar", "Meena Iyer", "Arjun Das", "Divya Nair"].map(Person.init)
    return ThemesPreview {
        ForEach([1, 3, 5], id: \.self) { count in
            ParticipantGrid(Array(people.prefix(count)), you: Person(id: "You"), focused: .constant(nil)) { person in
                ParticipantTile(person.id)
            }
            .frame(width: 240, height: 420)
        }
    }
}
