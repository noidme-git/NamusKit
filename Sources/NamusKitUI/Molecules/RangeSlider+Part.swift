import SwiftUI

extension RangeSlider {
    /// Creates a slider for one value that's a part of another control, such as a player's position: `part` says how
    /// it behaves there. The title names its thumb for VoiceOver, and doesn't show.
    init(
        _ title: Text,
        value: Binding<Double>,
        in bounds: ClosedRange<Double>,
        step: Double,
        format: Format,
        part: RangeSliderPart
    ) {
        self.init(title: title, selection: .single(value), bounds: bounds, step: step, format: format, part: part)
    }
}

/// How a slider for one value behaves as a part of another control that shows the value its own way and acts once it
/// settles, such as a player's position: no title or value over the track; no selection haptic, since the value also
/// moves on its own, as a playing video's position does; a swipe or an arrow key moving it `stepsPerMove` steps; and
/// `onSettle` told the value each time it settles, once a drag ends or is cancelled, and after each swipe or arrow key.
struct RangeSliderPart {
    /// How many steps a swipe up or down, or an arrow key, moves the value: at least one.
    let stepsPerMove: Int
    /// Runs with the value where it settled.
    let onSettle: (Double) -> Void

    /// A part whose swipes and arrow keys move `stepsPerMove` steps, at least one, and which tells `onSettle` where the
    /// value settled.
    init(stepsPerMove: Int, onSettle: @escaping (Double) -> Void) {
        self.stepsPerMove = max(stepsPerMove, 1)
        self.onSettle = onSettle
    }
}
