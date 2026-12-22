import SwiftUI

/// What a thumb draws: the slider thumb, with the theme's focus ring in its shape while it has the keyboard's focus.
struct RangeSliderThumbFace: View {
    /// Whether a person is dragging it.
    let isDragging: Bool
    /// Whether it has the keyboard's focus.
    let isFocused: Bool
    /// How large it grows while it's dragged, as a scale of its size: the slider's.
    let draggingScale: CGFloat

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        SliderThumb(isDragging: isDragging, draggingScale: draggingScale)
            .focusRing(isFocused: isFocused, in: theme.corners.squareControl)
    }
}

/// One thumb, as one adjustable element that takes the keyboard's focus and moves a step with the arrow keys, which
/// ``PositionInput`` maps to a direction as it does for every stepped control in the kit.
struct RangeSliderThumbView: View {
    let thumb: RangeSliderThumb
    let isDragging: Bool
    let draggingScale: CGFloat
    let accessibility: ViewAccessibility
    let move: (StepDirection, InputSource) -> Void

    @Environment(\.layoutDirection) private var layoutDirection
    @FocusState private var isFocused: Bool

    var body: some View {
        RangeSliderThumbFace(isDragging: isDragging, isFocused: isFocused, draggingScale: draggingScale)
            .focusable()
            .focused($isFocused)
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                guard let direction = PositionInput.direction(for: press.key, layoutDirection: layoutDirection) else {
                    return .ignored
                }
                move(direction, .keyboard)
                return .handled
            }
            .viewAccessibility(accessibility) { (direction: StepDirection) in
                move(direction, .accessibility)
            }
    }
}
