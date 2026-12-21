import Foundation
import SwiftUI
import Testing
@testable import NamusKitUI

struct ReviewSummaryTests {
    /// When the review was written: a fixed moment, so no test reads the clock.
    static let written = Date(timeIntervalSince1970: 1_765_000_000)

    @Test("A review keeps the variant the app gave, none by default, and one of another variant is another value")
    func variant() {
        let plain = ReviewSummary(id: "review-1", rating: 4, author: Text(verbatim: "Asha"), date: Self.written)
        #expect(plain.variant == nil)
        let sized = ReviewSummary(
            id: "review-1",
            rating: 4,
            author: Text(verbatim: "Asha"),
            date: Self.written,
            variant: Text(verbatim: "Size M, Navy")
        )
        #expect(sized.variant == Text(verbatim: "Size M, Navy"))
        #expect(sized != plain, "a row redraws when the variant changes")
        var changed = sized
        changed.variant = Text(verbatim: "Size L, Navy")
        #expect(changed != sized)
    }
}
