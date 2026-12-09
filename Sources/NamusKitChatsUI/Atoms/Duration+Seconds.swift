import Foundation

extension Duration {
    /// The duration in seconds, as dates are moved by.
    var timeInterval: TimeInterval {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
