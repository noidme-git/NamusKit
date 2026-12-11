import SwiftUI

/// What a thumb draws: the slider thumb, with the theme's focus ring in its shape while it has the keyboard's focus.
struct RangeSliderThumbFace: View {
    /// Whether a person is dragging it.
    let isDragging: Bool
    /// Whether it has the keyboard's focus.
    let isFocused: Bool

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        SliderThumb(isDragging: isDragging)
            .focusRing(isFocused: isFocused, in: theme.corners.squareControl)
    }
}

/// One thumb, as one adjustable element that takes the keyboard's focus and moves a step with the arrow keys.
struct RangeSliderThumbView: View {
    let thumb: RangeSliderThumb
    let isDragging: Bool
    let accessibility: ViewAccessibility
    let move: (Int, InputSource) -> Void

    @Environment(\.layoutDirection) private var layoutDirection
    @FocusState private var isFocused: Bool

    var body: some View {
        RangeSliderThumbFace(isDragging: isDragging, isFocused: isFocused)
            .focusable()
            .focused($isFocused)
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                move(RangeSliderKeys.steps(for: press.key, layoutDirection: layoutDirection), .keyboard)
                return .handled
            }
            .viewAccessibility(accessibility) { (steps: Int) in
                move(steps, .accessibility)
            }
    }
}

/// How the arrow keys move a thumb: towards the trailing edge, or up, a step more; the other way, a step less.
enum RangeSliderKeys {
    /// The steps `key` moves a thumb in `layoutDirection`.
    static func steps(for key: KeyEquivalent, layoutDirection: LayoutDirection) -> Int {
        switch key {
        case .upArrow: 1
        case .downArrow: -1
        case .rightArrow: layoutDirection == .rightToLeft ? -1 : 1
        default: layoutDirection == .rightToLeft ? 1 : -1
        }
    }
}
