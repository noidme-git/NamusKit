import Foundation

/// The moment the gallery dates its samples at, which the tests at every level that draw a date or a time draw at too.
extension AccessibilityCoverageTests {
    /// Monday, 30 November 2026, 00:53 UTC: the gallery's fixed moment for its dated samples.
    nonisolated static let moment = Date(timeIntervalSince1970: 1_796_000_000)
}
