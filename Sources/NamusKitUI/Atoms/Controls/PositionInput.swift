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
    /// The position, from 0, under a touch `x` points from the row's left edge, in a row `width` points wide of
    /// `count` equal positions laid out in `layoutDirection`: the first position is at the leading edge, the right in
    /// a right-to-left layout, where a touch's place is still measured from the left. A touch past either end takes
    /// the position at that end; a row with no width or no positions gives 0.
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

/// One touch on a row of positions: the position it started from, and whether the finger has moved far enough to be
/// a drag across the row rather than a tap on one position.
struct PositionTouch: Equatable {
    /// How far a finger moves before a touch is a drag, in points: a tap's natural wobble stays under it.
    static let dragDistance: CGFloat = 8

    /// The control's position when the finger went down, such as the rating then.
    let startingPosition: Int
    /// Whether the finger has moved at least ``dragDistance``.
    private(set) var isDrag = false

    /// A touch starting while the control is at `startingPosition`.
    init(startingPosition: Int) {
        self.startingPosition = startingPosition
    }

    /// The finger is `translation` from where it went down.
    mutating func moved(by translation: CGSize) {
        if hypot(translation.width, translation.height) >= Self.dragDistance {
            isDrag = true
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
                is the position, the second the total.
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
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focusable(isEnabled)
            .focused($isFocused)
            .focusRing(isFocused: isFocused, in: shape)
            .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { press in
                guard let direction = PositionInput.direction(for: press.key, layoutDirection: layoutDirection) else {
                    return .ignored
                }
                step(direction)
                return .handled
            }
    }
}
