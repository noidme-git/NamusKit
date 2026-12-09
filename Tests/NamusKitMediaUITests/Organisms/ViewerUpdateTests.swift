import Testing
@testable import NamusKitMediaUI

@MainActor
@Suite("A viewer's items changing", .timeLimit(.minutes(1)))
struct ViewerUpdateTests {
    let first = makeItem("a")
    let second = makeItem("b")
    let third = makeItem("c")
    let fourth = makeItem("d")

    @Test("The item showing keeps showing wherever it moves")
    func keepsCurrent() {
        let viewer = ViewerHarness(items: [first, second, third], showing: second.id).model
        viewer.update([fourth, third, first, second])
        #expect(viewer.currentID == second.id)
        #expect(viewer.currentIndex == 3)
        #expect(viewer.items == [fourth, third, first, second])
    }

    @Test("When the item showing goes, the one in its place shows, or the last page")
    func currentGone() {
        let viewer = ViewerHarness(items: [first, second, third], showing: second.id).model
        viewer.update([first, third])
        #expect(viewer.currentID == third.id)
        viewer.update([first])
        #expect(viewer.currentID == first.id)
        viewer.update([])
        #expect(viewer.currentID == nil)
        #expect(viewer.currentIndex == nil)
    }

    @Test("Items arriving in an empty viewer show from the first")
    func arriving() {
        let viewer = ViewerHarness(items: []).model
        viewer.update([second, third])
        #expect(viewer.currentID == second.id)
    }

    @Test("An item that repeats another's identifier is left out")
    func duplicates() {
        let viewer = ViewerHarness(items: [first]).model
        viewer.update([first, second, first, second])
        #expect(viewer.items == [first, second])
    }

    @Test("New values of an item show, and its file on the device makes it savable")
    func newValues() {
        let viewer = ViewerHarness(items: [first, second]).model
        #expect(viewer.allows(.save) == false)
        var here = first
        here.isOnDevice = true
        viewer.update([here, second])
        #expect(viewer.currentItem == here)
        #expect(viewer.allows(.save))
        #expect(viewer.transferState(of: first.id) == .complete)
    }

    @Test("An item the viewer downloaded stays on the device, whatever the update says")
    func downloadedStays() async {
        let app = ViewerHarness(items: [first, second])
        app.model.download()
        #expect(await app.waitForDownload(of: first.id))
        app.service.finishDownload(first.id)
        #expect(await app.waitForState(.complete, of: first.id))
        app.model.update([first, second])
        #expect(app.model.currentItem?.isOnDevice == true)
        #expect(app.model.transferState(of: first.id) == .complete)
    }

    @Test("The downloads of items that went stop, and those of the others go on")
    func stopsDownloadsOfGone() async {
        let app = ViewerHarness(items: [first, second])
        app.model.download()
        #expect(await app.waitForDownload(of: first.id))
        app.model.showNext()
        app.model.download()
        #expect(await app.waitForDownload(of: second.id))

        app.model.update([second, third])
        #expect(await eventually { app.service.cancelledDownloads == [first.id] })
        #expect(app.service.isDownloading(second.id))
        #expect(app.model.transferState(of: second.id) == .waiting)

        app.model.update([first, second, third])
        await settle()
        #expect(app.model.transferState(of: first.id) == .notStarted(byteCount: 1_000))
    }

    @Test("A download that ends after its item went changes nothing")
    func endAfterGone() async {
        let app = ViewerHarness(items: [first, second])
        app.service.ignoresCancellation = true
        app.model.download()
        #expect(await app.waitForDownload(of: first.id))
        app.model.update([second])
        app.service.finishDownload(first.id)
        await settle()
        #expect(app.model.items == [second])
        #expect(app.model.transferState(of: first.id) == .notStarted(byteCount: nil))
    }

    @Test("The item that takes the place of one that went downloads by itself, as the policy allows")
    func newCurrentDownloads() async {
        let app = ViewerHarness(items: [first, second], downloadPolicy: .standard)
        app.model.start()
        #expect(await app.waitForDownload(of: first.id))
        app.model.update([second])
        #expect(await app.waitForDownload(of: second.id))
    }
}
