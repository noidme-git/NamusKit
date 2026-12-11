import Testing
@testable import NamusKitUI

struct PasteboardTests {
    @Test("What the kit copies leaves the pasteboard on iOS after two minutes, long enough to paste it")
    func lifetime() {
        #expect(Pasteboard.lifetime == .seconds(120))
    }
}
