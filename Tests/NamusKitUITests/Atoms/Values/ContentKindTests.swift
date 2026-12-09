import SwiftUI
import Testing
@testable import NamusKitUI

struct ContentKindTests {
    @Test("A clip's length is part of its kind, and an unknown length differs from a known one")
    func lengths() {
        #expect(ContentKind.voice(.seconds(42)) == .voice(.seconds(42)))
        #expect(ContentKind.voice(.seconds(42)) != .voice(.seconds(43)))
        #expect(ContentKind.video(nil) != .video(.seconds(5)))
        #expect(ContentKind.voice(.seconds(5)) != .video(.seconds(5)))
    }

    @Test("An app's own kind changes with its symbol or its words")
    func custom() {
        let gift = ContentKind.custom(systemImage: "gift", title: Text("Gift card"))
        #expect(gift == .custom(systemImage: "gift", title: Text("Gift card")))
        #expect(gift != .custom(systemImage: "gift.fill", title: Text("Gift card")))
        #expect(gift != .custom(systemImage: "gift", title: Text("Voucher")))
    }
}
