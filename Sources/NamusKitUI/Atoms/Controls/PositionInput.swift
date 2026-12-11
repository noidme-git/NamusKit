import SwiftUI

/// Which way a control that moves through numbered positions steps: a rating's stars, a page indicator's pages.
enum StepDirection: Hashable, Sendable, CaseIterable {
    /// Up a position: one more star, the next page.
    case increment
    /// Down a position: one star fewer, the page before.
    case decrement
}

/// How a row of equal positions, such as a rating's stars or a page indicator's dots, turns a touch, an arrow key and
/// a step into a position: the one place it's worked out, so every such control answers alike, in both layout
/// directions. Pure value code: it writes nothing to the log; the control that calls it does.
enum PositionInput {
    /// The position, from 0, under a touch `x` points from the row's left edge as the screen shows it, in a row
    /// `width` points wide of `count` equal positions laid out in `layoutDirection`: the first position is at the
    /// leading edge, the right in a right-to-left layout. A touch past either end takes the position at that end; a
    /// row with no width or no positions gives 0.
    ///
    /// `x` comes from ``PositionInputLook/touchSpace``, where SwiftUI measures frames and touches as the screen shows
    /// them in either direction, so the left is the left in right-to-left layouts too.
    static func position(atX x: CGFloat, width: CGFloat, count: Int, layoutDirection: LayoutDirection) -> Int {
        guard count > 0, width > 0, x.isFinite else { return 0 }
        let fromLeading = layoutDirection == .rightToLeft ? width - x : x
        let index = Int((fromLeading / width * CGFloat(count)).rounded(.down))
        return min(max(index, 0), count - 1)
    }

    /// The step an arrow key asks for in `layoutDirection`: up and the arrow pointing to the trailing edge step up,
    /// down and the arrow pointing to the leading edge step down; nil for any other key.
    static func direction(for key: KeyEquivalent, layoutDirection: LayoutDirection) -> StepDirection? {
        let isRightToLeft = layoutDirection == .rightToLeft
        switch key {
        case .upArrow: return .increment
        case .downArrow: return .decrement
        case .rightArrow: return isRightToLeft ? .decrement : .increment
        case .leftArrow: return isRightToLeft ? .increment : .decrement
        default: return nil
        }
    }

    /// `value` stepped once in `direction`, kept within `range`.
    static func stepped(_ value: Int, _ direction: StepDirection, in range: ClosedRange<Int>) -> Int {
        let next = direction == .increment ? value + 1 : value - 1
        return min(max(next, range.lowerBound), range.upperBound)
    }
}

/// A row of equal positions as it's drawn: how wide it is, which positions it shows, from its leading edge, its
/// layout direction, and where its left edge is in ``PositionInputLook/touchSpace``. What a touch on it lands on;
/// pure value code.
struct PositionRow: Equatable {
    /// The drawn row's width, in points: the positions, not the wider area it takes taps in.
    var width: CGFloat
    /// The positions it shows, first at the leading edge: all of a rating's stars, or the pages whose dots show.
    var positions: ClosedRange<Int>
    /// The direction it's laid out in.
    var layoutDirection: LayoutDirection
    /// The drawn row's left edge as the screen shows it, in points from the left of the area it takes taps in: more
    /// than 0 where that area is wider than the row.
    var left: CGFloat = 0

    /// The position under a touch at `x` in ``PositionInputLook/touchSpace``. A touch in the area the row takes taps
    /// in beyond either end, or past it, takes the position at that end.
    func position(atX x: CGFloat) -> Int {
        positions.lowerBound + PositionInput.position(
            atX: x - left,
            width: width,
            count: positions.count,
            layoutDirection: layoutDirection
        )
    }
}

/// One drag on a row of positions, from its first move to the finger lifting: where it started, the control's position
/// then, the positions the row showed then, and whether it scrubs or belongs to a scroll view around the row.
///
/// The positions are kept from the start, so a row that changes what it shows as its position moves, such as a page
/// indicator's window of dots, never moves under a finger that hasn't. A drag whose first decisive movement is more up
/// or down than sideways is the scroll view's: it never sets a position. Pure value code.
struct PositionTouch: Equatable {
    /// What a drag is doing.
    enum Phase: Equatable {
        /// It hasn't moved ``HitArea/dragDistance`` yet.
        case undecided
        /// It moved sideways first: it scrubs across the row.
        case scrubbing
        /// It moved up or down first: the scroll view's, which the row leaves alone until it ends.
        case ignored
    }

    /// Where the finger went down, in the row's space: what tells this drag from the next, since a drag the system
    /// cancels never ends.
    let start: CGPoint
    /// The control's position when the finger went down, such as the rating then.
    let startingPosition: Int
    /// The row as it was drawn when the finger went down.
    let row: PositionRow
    /// What the drag is doing.
    private(set) var phase = Phase.undecided

    /// A drag that went down at `start` while the control was at `startingPosition` and `row` was drawn.
    init(start: CGPoint, startingPosition: Int, row: PositionRow) {
        self.start = start
        self.startingPosition = startingPosition
        self.row = row
    }

    /// The finger is `translation` from where it went down. The first movement of at least ``HitArea/dragDistance``
    /// decides the phase for good: sideways scrubs, up or down is ignored.
    mutating func moved(by translation: CGSize) {
        guard phase == .undecided, hypot(translation.width, translation.height) >= HitArea.dragDistance else { return }
        phase = abs(translation.width) >= abs(translation.height) ? .scrubbing : .ignored
    }

    /// The position under a finger at `x` while the drag scrubs, among the positions the row showed as it began; nil
    /// while it's undecided or ignored.
    func scrubbedPosition(atX x: CGFloat) -> Int? {
        phase == .scrubbing ? row.position(atX: x) : nil
    }
}

/// The drags on a row of positions, as a control keeps them: the one in progress, if any. Pure value code, which the
/// tests drive with the moves a drag makes.
struct PositionScrub: Equatable {
    /// A drag that scrubbed, as it ended.
    struct Ended: Equatable {
        /// The control's position when the drag began.
        let from: Int
        /// The position under the finger as it lifted.
        let to: Int
    }

    /// The drag in progress, or nil.
    private(set) var touch: PositionTouch?

    /// No drag yet.
    init() {}

    /// A drag that went down at `start` moved by `translation`, to `x`, while the control is at `current` and `row` is
    /// drawn: the position to set, or nil while the drag is undecided or ignored. A drag that went down somewhere other
    /// than the one held starts afresh, so one the system cancelled never carries into the next.
    mutating func moved(from start: CGPoint, by translation: CGSize, toX x: CGFloat, current: Int, row: PositionRow)
        -> Int? {
        var held = touch.flatMap { $0.start == start ? $0 : nil }
            ?? PositionTouch(start: start, startingPosition: current, row: row)
        held.moved(by: translation)
        touch = held
        return held.scrubbedPosition(atX: x)
    }

    /// The drag that went down at `start` ended `translation` from it, at `x`: where it scrubbed from and to, or nil
    /// for a drag that never scrubbed. The drag is forgotten either way.
    mutating func ended(from start: CGPoint, by translation: CGSize, atX x: CGFloat, current: Int, row: PositionRow)
        -> Ended? {
        defer { touch = nil }
        guard let position = moved(from: start, by: translation, toX: x, current: current, row: row),
              let touch else { return nil }
        return Ended(from: touch.startingPosition, to: position)
    }
}

/// The moves a person makes on a control of positions, counted for its selection haptic: the haptic plays for each
/// position a person moves the control to, never for a change the app makes to its selection, as the system's page
/// control and slider give no feedback for those. Pure value code; the control keeps it and plays the haptic on it.
struct PositionMoves: Equatable {
    /// How many moves a person has made.
    private(set) var count = 0

    /// A person moves the control to `value`: sets `selection` to it, and counts a move where that changes it.
    mutating func move(_ selection: Binding<Int>, to value: Int) {
        let old = selection.wrappedValue
        selection.wrappedValue = value
        if old != value {
            count += 1
        }
    }
}

extension View {
    /// Lets this row of equal positions take a tap on a position and a sideways drag across them, over at least
    /// ``HitArea/minimumSize`` in each direction, the extra area at either end taking the position at that end: the
    /// one place a rating's stars and a page indicator's dots take touches.
    ///
    /// `positions` are the positions the row shows now, first at the leading edge. The row and each touch are measured
    /// in ``PositionInputLook/touchSpace``, so a touch lands on the position drawn under it in either layout
    /// direction. A tap hands `tapped` the position under it. A drag that moves sideways first hands `scrubbed` each
    /// position it passes over, among the positions shown as it began, then `ended` where it began and ended; one that
    /// moves up or down first is left to the scroll view around the row, and sets nothing. Disabled, the row takes no
    /// touches.
    ///
    /// It draws nothing, and writes nothing to the log: the control's closures do.
    func takesPositionTouches(
        _ positions: ClosedRange<Int>,
        current: Int,
        tapped: @escaping (Int) -> Void,
        scrubbed: @escaping (Int) -> Void,
        ended: @escaping (PositionScrub.Ended) -> Void
    ) -> some View {
        modifier(PositionTouches(
            positions: positions,
            current: current,
            tapped: tapped,
            scrubbed: scrubbed,
            ended: ended
        ))
    }
}

/// What a control of positions applies to take touches: what VoiceOver and touch get from the area that takes them.
enum PositionInputLook {
    /// The view the gestures are attached to takes taps over at least ``HitArea/minimumSize``; nothing VoiceOver reads
    /// of its own, since the control around it is the element.
    static let target = ViewAccessibility.control

    /// The space a row's frame and the touches on it are both measured in: the area that takes the taps, named, so
    /// the two always agree, and measured as the screen shows it in either layout direction.
    static var touchSpace: NamedCoordinateSpace {
        .named("namuskit.position-input")
    }
}

/// The taps and drags on a row of positions, in its measured width, over the minimum tap area.
private struct PositionTouches: ViewModifier {
    let positions: ClosedRange<Int>
    let current: Int
    let tapped: (Int) -> Void
    let scrubbed: (Int) -> Void
    let ended: (PositionScrub.Ended) -> Void

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var frame = CGRect.zero
    @State private var scrub = PositionScrub()

    func body(content: Content) -> some View {
        content
            // The drawn row, in the space the touches are measured in, so a touch and the row agree on where the
            // left is, whatever the layout direction.
            .onGeometryChange(for: CGRect.self) { $0.frame(in: PositionInputLook.touchSpace) } action: { frame = $0 }
            // The minimum area goes on the view the gestures are attached to: an area added further out takes no
            // touches for them.
            .viewAccessibility(PositionInputLook.target)
            .gesture(tap, including: isEnabled ? .all : .subviews)
            // Beside the scroll view's own pan, so a drag that starts on the row and goes up or down still scrolls.
            .simultaneousGesture(drag, including: isEnabled ? .all : .subviews)
            .coordinateSpace(PositionInputLook.touchSpace)
    }

    private var row: PositionRow {
        PositionRow(width: frame.width, positions: positions, layoutDirection: layoutDirection, left: frame.minX)
    }

    private var tap: some Gesture {
        SpatialTapGesture(coordinateSpace: PositionInputLook.touchSpace).onEnded { value in
            guard isEnabled else { return }
            tapped(row.position(atX: value.location.x))
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: HitArea.dragDistance, coordinateSpace: PositionInputLook.touchSpace)
            .onChanged { value in
                guard isEnabled else { return }
                let position = scrub.moved(
                    from: value.startLocation,
                    by: value.translation,
                    toX: value.location.x,
                    current: current,
                    row: row
                )
                if let position {
                    scrubbed(position)
                }
            }
            .onEnded { value in
                guard isEnabled else { return }
                let result = scrub.ended(
                    from: value.startLocation,
                    by: value.translation,
                    atX: value.location.x,
                    current: current,
                    row: row
                )
                if let result {
                    ended(result)
                }
            }
    }
}

/// The kit's words for a position among a total, shared by every control that steps through positions.
enum PositionWords {
    /// "3 of 5": the position, then the total, as a rating's or a page's value is read.
    static func ofTotal(_ position: Int, _ total: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(position) of \(total)",
            bundle: #bundle,
            comment: """
                A position among a total, read after a control's name: 3 of 5 stars, page 2 of 6. The first number \
                is the position, the second the total. Use %1$lld and %2$lld to change their order.
                """
        )
    }
}

extension View {
    /// Lets a hardware keyboard and Full Keyboard Access reach this control and step it with the arrow keys, drawing
    /// the theme's focus ring in `shape` while it has focus: for a control drawn from its own parts that moves through
    /// positions, such as a rating or a page indicator. A disabled control can't take focus.
    ///
    /// It draws only the ring, which VoiceOver doesn't read, and writes nothing to the log: `step` does, as the
    /// control's action.
    func steppedByArrowKeys(
        isEnabled: Bool,
        in shape: some InsettableShape,
        step: @escaping (StepDirection) -> Void
    ) -> some View {
        modifier(ArrowKeyStepping(isEnabled: isEnabled, shape: shape, step: step))
    }
}

/// The focus, its ring, and the arrow keys of a control that steps through positions.
private struct ArrowKeyStepping<Outline: InsettableShape>: ViewModifier {
    let isEnabled: Bool
    let shape: Outline
    let step: (StepDirection) -> Void

    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.forcedAccessibility) private var forced
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focusable(isEnabled)
            .focused($isFocused)
            .focusRing(isFocused: isFocused || isEnabled && forced.contains(.keyboardFocus), in: shape)
            .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { press in
                guard let direction = PositionInput.direction(for: press.key, layoutDirection: layoutDirection) else {
                    return .ignored
                }
                step(direction)
                return .handled
            }
    }
}
