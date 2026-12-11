import SwiftUI

/// The smallest area a control should take taps or clicks in: Apple's 44 points on iOS, 28 on macOS.
///
/// ```swift
/// Image(systemName: "info.circle")
///     .minimumHitArea()                        // taps over at least HitArea.minimumSize
/// Rectangle().frame(width: HitArea.minimumSize, height: HitArea.minimumSize)
/// ```
public enum HitArea {
    /// Apple's default minimum: 44 by 44 points on iOS, 28 by 28 on macOS.
    public static let minimumSize: CGFloat = {
        #if os(macOS)
        return 28
        #else
        return 44
        #endif
    }()

    /// How far a finger moves before a touch is a drag rather than a tap: a quarter of the minimum tap area, so a
    /// tap's natural wobble stays a tap. The one threshold every kit gesture that tells the two apart uses.
    static let dragDistance = minimumSize / 4

    /// `rect` grown about its centre to at least `minimum` in each direction; a side already that long is kept.
    static func area(around rect: CGRect, minimum: CGFloat) -> CGRect {
        rect.insetBy(dx: min(0, (rect.width - minimum) / 2), dy: min(0, (rect.height - minimum) / 2))
    }
}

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
