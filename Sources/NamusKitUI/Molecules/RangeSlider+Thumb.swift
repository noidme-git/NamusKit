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
/// ``PositionInput`` maps to a direction as it does for every stepped control in the kit, and that follows a finger:
/// each thumb keeps its own drag, so a finger on each of a range's thumbs moves both, and one lifting ends only its
/// own.
struct RangeSliderThumbView: View {
    let thumb: RangeSliderThumb
    let isDragging: Bool
    let draggingScale: CGFloat
    let accessibility: ViewAccessibility
    let move: (StepDirection, InputSource) -> Void
    /// Runs with how far, in points across the screen, the finger on it has moved since it went down.
    let drag: (CGFloat) -> Void
    /// Runs as the finger on it lifts (false) or the system takes its drag over (true), as for an alert or a scroll.
    let endDrag: (Bool) -> Void

    @Environment(\.layoutDirection) private var layoutDirection
    @FocusState private var isFocused: Bool
    /// Whether a finger is down on it: it turns false whenever its drag ends, also where the system cancelled it and
    /// `onEnded` never runs.
    @GestureState private var isTouched = false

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
            // In global space, so the drag's direction is the screen's, which the slider flips for right-to-left.
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .updating($isTouched) { _, isTouched, _ in isTouched = true }
                    .onChanged { gesture in drag(gesture.translation.width) }
                    .onEnded { _ in endDrag(false) }
            )
            .onChange(of: isTouched) { _, isTouched in
                // A drag the system cancelled ends without `onEnded`: it ends here, so the next one doesn't start from
                // it. After `onEnded`, the drag has already ended, and this ends nothing.
                guard !isTouched else { return }
                endDrag(true)
            }
    }
}
