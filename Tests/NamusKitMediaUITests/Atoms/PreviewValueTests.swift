import Foundation
import Testing
@testable import NamusKitMediaUI

/// The values a screen shows can be made by an app, for a preview or a test of its own share sheet or failure message.
@Suite("Values an app makes for previews")
struct PreviewValueTests {
    @Test("A file to share holds its item and address, with a new identifier each time")
    func shareableFile() {
        let item = makeItem("photo", isOnDevice: true)
        let url = URL(filePath: "/tmp/photo.jpg")
        let file = ShareableFile(item: item, url: url)
        let again = ShareableFile(item: item, url: url)
        #expect(file.item == item)
        #expect(file.url == url)
        #expect(file.id != again.id)
        #expect(file != again)
    }

    @Test("A failure names the operation and item, and is the same failure only as itself")
    func failure() {
        let failure = MediaViewerFailure(operation: .save, itemID: "photo", error: TestError.notAllowed)
        #expect(failure.operation == .save)
        #expect(failure.itemID == "photo")
        #expect(failure.error as? TestError == .notAllowed)
        #expect(failure == failure)
        #expect(failure != MediaViewerFailure(operation: .save, itemID: "photo", error: TestError.notAllowed))
    }
}
