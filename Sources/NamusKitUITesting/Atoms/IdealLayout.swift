import CoreGraphics

/// How a test lays a view out at its ideal size: again until that size holds, since a view can change it as it's laid
/// out.
enum IdealLayout {
    /// The most times ``laidOut(rounded:ideal:layOut:)`` lays a view out: one that measures itself changes its size
    /// once or twice.
    static let passes = 5

    /// Lays a view out, with `layOut`, in its `ideal` size, rounded up to whole points where `rounded`, until its
    /// ideal size holds, and gives that size back.
    ///
    /// A view can change its ideal size as it's laid out: words cut to a few lines measure themselves, then add
    /// Read More. Each layout runs what the last one changed, so the ideal size is read again after it.
    @discardableResult
    static func laidOut(rounded: Bool, ideal: () -> CGSize, layOut: (CGSize) -> Void) -> CGSize {
        var settled = ideal()
        for _ in 0..<passes {
            layOut(rounded ? wholePoints(settled) : settled)
            let measured = ideal()
            guard measured != settled else { break }
            settled = measured
        }
        return settled
    }

    /// `size` rounded up to whole points.
    static func wholePoints(_ size: CGSize) -> CGSize {
        CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
    }
}
