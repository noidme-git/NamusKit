import SwiftUI

/// Values that change how large a scan overlay's aim frame is. ``ScanOverlay`` draws with them.
///
/// Every value is optional: nil keeps the theme's own.
///
/// ```swift
/// BarcodeScanner()
///     .componentTokens(\.scanOverlay, ScanOverlayTokens(aimShare: 0.9))
/// ```
public struct ScanOverlayTokens: Sendable, Hashable {
    /// The side of the square where to aim, as a share of the overlay's shorter side, above 0 and at most 1: larger
    /// for a long, thin code read across. Nil, or a share outside that: three fifths.
    public var aimShare: CGFloat?

    /// Creates scan overlay tokens; a value left out keeps the theme's.
    ///
    /// - Parameter aimShare: The side of the square where to aim, as a share of the overlay's shorter side.
    public init(aimShare: CGFloat? = nil) {
        self.aimShare = aimShare
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ScanOverlayTokens) -> ScanOverlayTokens {
        ScanOverlayTokens(aimShare: overrides.aimShare ?? aimShare)
    }
}
