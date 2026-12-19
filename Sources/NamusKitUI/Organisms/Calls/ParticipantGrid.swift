import NamusKitCore
import SwiftUI

/// The people in a call, arranged by how many there are: one other person large with your own tile in a corner, the
/// rest in tiles of one size, or the person focused, or the screen they share, large, with everyone else small in a
/// row under them.
///
/// ```swift
/// @State private var focused: CallParticipant.ID?
///
/// ParticipantGrid(call.others, you: call.you, focused: $focused) { person in
///     ParticipantTile(person.name, video: person.video, isMuted: person.isMuted, isPinned: person.id == focused) {
///         CallVideo(person.stream)
///     }
/// }
/// ```
///
/// The app gives the other people in its order, such as who joined first, its own tile for each, and your own
/// participant; the grid lays them out and never plays video. Someone still joining is the app's tile too, such as a
/// tile whose video is off. A screen being shared is the tile of the person sharing it, focused. Each tile is the
/// person's, by their identifier, so the app's view in it keeps its state as others join and leave and as the
/// arrangement changes.
///
/// Give `focused` to let people focus someone with a tap; leave it out and the tiles take no taps, so a tap anywhere
/// on the grid is the screen's, such as one that shows a call's hidden controls. Where people can focus, a screen
/// that also shows its controls again on a tap adds it with `simultaneousGesture(_:)`, so it runs beside a tile's own,
/// as ``CallControls`` shows; in a ``CallTemplate``, the grid goes in the stage, and a tile's tap keeps to the tile.
///
/// - States: one to one, the other person filling the space and your tile in a corner; more people in tiles of one
///   size, in the columns the space suits, as many as fit at the tokens' smallest tile, never fewer than four, so a
///   phone held upright stacks two and puts three or four two to a row and a tablet shows more; the person focused
///   large, everyone else in a row under them; past the room, a count of the people there's no room for, "+3", takes
///   the last place before your own tile. The tiles are spaced by ``ParticipantGridTokens``, and a change of
///   arrangement moves the tiles to their new places in the theme's motion.
/// - Interactions: given `focused`, a tap on a tile shows that person large, and a tap on the one shown large shows
///   everyone again; one to one, there's no one else to show, and the tiles take no taps. Your tile in its corner
///   moves to another corner with a drag, where it settles: the bottom trailing corner by default, under a call's
///   controls where a screen lays them over the grid, so such a screen gives `yourCorner` a top corner.
///
/// VoiceOver reads the tiles in the app's order, then the count of people there's no room for, then your own tile,
/// last. Where people can focus, each tile reads as one element, the app's tile's words, as a button, selected while
/// it's shown large, with a hint that says what activating it does; Full Keyboard Access and a keyboard reach it, with
/// the theme's focus ring. Your tile in its corner offers VoiceOver's actions that move it to the other corners. The
/// tiles mirror in right-to-left languages.
///
/// It writes to the log under "ui.participant-grid": at debug, how it arranges the people as it appears and as that
/// changes, with how many tiles; at info, a person shown large, by position, everyone shown again, and the corner your
/// tile moves to. Never a name or an identifier.
///
/// Don't use it for a list of the people in a call, which is a list of rows, or for a call shown small while people
/// use the rest of the app, which is an ``OngoingBar``.
///
/// - Made of: the app's tiles, one by person, in a layout of its own; your own tile in
///   `snapsToCorners(allowed:corner:)` one to one; a count in the title text role on the card surface, in a tile's
///   shape; the theme's focus ring.
/// - Used by: an app's call screens.
public struct ParticipantGrid<Participant: Identifiable, Tile: View>: View {
    private let participants: [Participant]
    private let you: Participant?
    private let focused: Binding<Participant.ID?>?
    private let yourCorner: Binding<ScreenCorner>?
    private let tile: (Participant) -> Tile

    /// Creates a call's grid of people.
    ///
    /// - Parameters:
    ///   - participants: The other people in the call, in the app's order.
    ///   - you: Your own participant, whose tile comes last; nil, the default, for a grid without it.
    ///   - focused: The person shown large, such as one sharing their screen; nil while everyone shows at one size. A
    ///     tap on a tile sets it, and a tap on the one shown large clears it. Nil, the default, for a grid whose tiles
    ///     take no taps.
    ///   - yourCorner: The corner your own tile rests in on a one-to-one call, which a drag changes; give a binding the
    ///     app keeps to start it elsewhere or keep it across screens. Nil, the default, for the bottom trailing
    ///     corner, which the grid keeps for as long as it shows.
    ///   - tile: The app's tile for a person, such as a ``ParticipantTile`` with their video.
    public init(
        _ participants: [Participant],
        you: Participant? = nil,
        focused: Binding<Participant.ID?>? = nil,
        yourCorner: Binding<ScreenCorner>? = nil,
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
    /// The corner your own tile rests in while the app keeps none.
    @State private var ownCorner = ScreenCorner.bottomTrailing
    /// The grid's size, which says how many tiles it has room for.
    @State private var size = CGSize.zero

    /// The grid.
    public var body: some View {
        let metrics = ParticipantGridMetrics(theme.components.participantGrid, in: theme)
        let plan = ParticipantGridLook.plan(
            others: participants.map(\.id),
            you: you?.id,
            focused: focused?.wrappedValue,
            capacity: ParticipantGridLook.capacity(
                in: size,
                spacing: metrics.spacing,
                minimumSide: metrics.minimumTileSide
            ),
            stripCapacity: ParticipantGridLook.stripCapacity(
                width: size.width,
                stripHeight: metrics.stripHeight,
                spacing: metrics.spacing
            )
        )
        let shape = ArrangementShape(count: participants.count + (you == nil ? 0 : 1), arrangement: plan.arrangement)
        let corner = yourCorner ?? $ownCorner
        ParticipantGridLayout(
            arrangement: plan.arrangement,
            spacing: metrics.spacing,
            stripHeight: metrics.stripHeight
        ) {
            ForEach(Array(plan.slots.enumerated()), id: \.element) { place in
                cell(place.element, at: place.offset, plan: plan, metrics: metrics, corner: corner)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            self.size = size
        }
        .motion(.standard, value: plan)
        .onAppear {
            ParticipantGridEvents(log: log).arranged(count: shape.count, arrangement: shape.arrangement)
        }
        .onChange(of: shape) { _, shape in
            ParticipantGridEvents(log: log).arranged(count: shape.count, arrangement: shape.arrangement)
        }
        .onChange(of: corner.wrappedValue) { _, corner in
            ParticipantGridEvents(log: log).moved(to: corner)
        }
    }

    /// What shows at `slot`, at `position` among the places shown: a person's tile, the count of people there's no
    /// room for, or your own tile, floating in its corner one to one.
    @ViewBuilder
    private func cell(
        _ slot: ParticipantSlot<Participant.ID>,
        at position: Int,
        plan: ParticipantGridPlan<Participant.ID>,
        metrics: ParticipantGridMetrics,
        corner: Binding<ScreenCorner>
    ) -> some View {
        switch slot {
        case .participant(let id):
            if let participant = participants.first(where: { $0.id == id }) {
                personCell(participant, at: position, arrangement: plan.arrangement)
            }
        case .overflow:
            overflow(plan.overflowCount)
        case .you:
            if let you {
                let isFloating = plan.arrangement == .oneToOne
                personCell(you, at: position, arrangement: plan.arrangement)
                    .frame(
                        width: isFloating ? metrics.yourSize.width : nil,
                        height: isFloating ? metrics.yourSize.height : nil
                    )
                    .snapsToCorners(allowed: .all, corner: corner, isFloating: isFloating)
            }
        }
    }

    /// The app's tile for `participant`, at `position` among the places shown: where people can focus and someone else
    /// is there to show, a tap shows them large, or everyone again.
    private func personCell(
        _ participant: Participant,
        at position: Int,
        arrangement: ParticipantArrangement
    ) -> ParticipantGridCell<Tile> {
        let isFocused = arrangement == .focused && focused?.wrappedValue == participant.id
        let isTappable = focused != nil && arrangement != .oneToOne
        let accessibility = isTappable
            ? ParticipantGridLook.tileAccessibility(isFocused: isFocused)
            : ParticipantGridLook.plainTileAccessibility(isFocusing: focused != nil)
        let focused = focused
        let log = log
        return ParticipantGridCell(content: tile(participant), accessibility: accessibility, isTappable: isTappable) {
            guard let focused else { return }
            let events = ParticipantGridEvents(log: log)
            ParticipantGridLook.tap(participant.id, at: position, focused: focused, events: events)
        }
    }

    /// The count of people there's no room for, "+3", on the card surface in a tile's shape, as a tile without video
    /// is.
    private func overflow(_ count: Int) -> some View {
        Text(KitWords.overflow(count))
            .textRole(.title)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .surface(.card, in: ParticipantTileLook.shape(in: theme))
            .clipShape(ParticipantTileLook.shape(in: theme))
            .viewAccessibility(ParticipantGridLook.overflowAccessibility(count))
    }
}

/// A person's tile in the grid, filling its place: where `isTappable`, a tap, Return or Space with keyboard focus, or
/// activating it runs `tap`, and keyboard focus shows the theme's ring. A tile that isn't takes no taps of its own, so
/// they reach the screen around the grid, and a button in the app's tile works either way. Whether it takes taps
/// changes only values, so the tile keeps its identity, and the app's view its state, as the arrangement changes.
private struct ParticipantGridCell<Content: View>: View {
    let content: Content
    let accessibility: ViewAccessibility
    let isTappable: Bool
    let tap: () -> Void

    @Environment(\.resolvedTheme) private var theme
    @FocusState private var hasKeyboardFocus: Bool

    var body: some View {
        let shape = ParticipantTileLook.shape(in: theme)
        let isTappable = isTappable
        let tap = tap
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(shape)
            .gesture(TapGesture().onEnded { tap() }, including: isTappable ? .all : .subviews)
            .focusable(isTappable)
            .focused($hasKeyboardFocus)
            .onKeyPress(keys: [.return, .space]) { _ in
                guard isTappable else { return .ignored }
                tap()
                return .handled
            }
            .focusRing(isFocused: hasKeyboardFocus, in: shape)
            .viewAccessibility(accessibility) { (_: ParticipantGridAction) in
                if isTappable {
                    tap()
                }
            }
    }
}

/// Places a call's grid's places, in reading order, where `ParticipantGridLook.frames` says: it takes all the space
/// it's given, and a right-to-left layout mirrors it.
private struct ParticipantGridLayout: Layout {
    let arrangement: ParticipantArrangement
    let spacing: CGFloat
    let stripHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = ParticipantGridLook.frames(
            count: subviews.count,
            arrangement: arrangement,
            in: bounds.size,
            spacing: spacing,
            stripHeight: stripHeight
        )
        for (subview, frame) in zip(subviews, frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }
}

/// How many people a grid shows and how it arranges them: what the log writes.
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
