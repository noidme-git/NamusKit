import SwiftUI

extension View {
    /// Lets this view take taps over at least `size` by `size` points around its centre, without drawing it bigger.
    ///
    /// Use it on small controls such as an icon or a close button. Taps still stop at the edge of the views that
    /// contain this one, such as a list row or a scroll view. It draws nothing, and writes nothing to the log.
    ///
    /// ```swift
    /// Button { showInfo() } label: {
    ///     Image(systemName: "info.circle")
    ///         .minimumHitArea()
    /// }
    /// .accessibilityLabel("More Information")
    /// ```
    ///
    /// Don't use it to make a control look bigger: it only widens where taps land, so neighbours must leave room.
    ///
    /// - Made of: a content shape grown to the size; nothing drawn.
    /// - Used by: ``IconButton``, ``Swatch``, the chip toggle, and an app's small controls.
    public func minimumHitArea(_ size: CGFloat = HitArea.minimumSize) -> some View {
        contentShape(MinimumHitAreaShape(minimum: size))
    }
}

/// The rectangle a view takes taps in: its own, grown to the minimum.
struct MinimumHitAreaShape: Shape {
    let minimum: CGFloat

    nonisolated func path(in rect: CGRect) -> Path {
        Path(HitArea.area(around: rect, minimum: minimum))
    }
}
