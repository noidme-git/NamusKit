import SwiftUI
import Testing
@testable import NamusKitUI

struct QuoteSummaryTests {
    @Test("A quote of an item that isn't on the device holds nothing of it, and differs from one its author deleted")
    func unavailable() {
        let missing = QuoteSummary(author: Text(verbatim: "A"), colorSeed: "author", content: .unavailable)
        let deleted = QuoteSummary(
            author: Text(verbatim: "A"), colorSeed: "author", content: .available(kind: .deleted)
        )
        #expect(missing != deleted)
        #expect(missing == QuoteSummary(author: Text(verbatim: "A"), colorSeed: "author", content: .unavailable))
    }

    @Test("An available item has no excerpt or thumbnail unless the app gives them")
    func availableDefaults() {
        #expect(
            QuoteSummary.Content.available(kind: .photo)
                == .available(kind: .photo, excerpt: nil, thumbnail: nil)
        )
        #expect(
            QuoteSummary.Content.available(kind: .photo)
                != .available(kind: .photo, thumbnail: ImageReference(id: "thumbnail"))
        )
    }
}
