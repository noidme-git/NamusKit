import SwiftUI
import Testing
@testable import NamusKitUI

struct HighlightTests {
    @Test("A highlight's symbol and tone are part of it, and it takes the accent with no symbol unless given")
    func defaults() {
        let plain = Highlight(Text("Bestseller"))
        #expect(plain.systemImage == nil)
        #expect(plain.tone == .accent)
        #expect(plain != Highlight(Text("Bestseller"), systemImage: "flame"))
        #expect(plain != Highlight(Text("Bestseller"), tone: .success))
    }
}
