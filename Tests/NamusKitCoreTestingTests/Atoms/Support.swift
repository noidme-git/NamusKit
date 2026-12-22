import Foundation

/// An error a test throws on purpose.
struct PlannedFailure: Error, Equatable {}

extension Data {
    /// The bytes in lowercase hexadecimal.
    var hex: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
