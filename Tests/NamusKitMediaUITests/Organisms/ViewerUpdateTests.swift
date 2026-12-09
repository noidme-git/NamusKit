import Testing
@testable import NamusKitMediaUI

@MainActor
@Suite("A viewer's items changing", .timeLimit(.minutes(1)))
struct ViewerUpdateTests {
    let a = makeItem("a")
    let b = makeItem("b")
    let c = makeItem("c")
    let d = makeItem("d")

    @Test("The item showing keeps showing wherever it moves")
    func keepsCurrent() {
        let viewer = ViewerHarness(items: [a, b, c], showing: b.id).model
        viewer.update([d, c, a, b])
        #expect(viewer.currentID == b.id)
        #expect(viewer.currentIndex == 3)
        #expect(viewer.items == [d, c, a, b])
    }

    @Test("When the item showing goes, the one in its place shows, or the last page")
    func currentGone() {
        let viewer = ViewerHarness(items: [a, b, c], showing: b.id).model
        viewer.update([a, c])
        #expect(viewer.currentID == c.id)
        viewer.update([a])
        #expect(viewer.currentID == a.id)
        viewer.update([])
        #expect(viewer.currentID == nil)
        #expect(viewer.currentIndex == nil)
    }

    @Test("Items arriving in an empty viewer show from the first")
    func arriving() {
        let viewer = ViewerHarness(items: []).model
        viewer.update([b, c])
        #expect(viewer.currentID == b.id)
    }

    @Test("An item that repeats another's identifier is left out")
    func duplicates() {
        let viewer = ViewerHarness(items: [a]).model
        viewer.update([a, b, a, b])
        #expect(viewer.items == [a, b])
    }

    @Test("New values of an item show, and its file on the device makes it savable")
    func newValues() {
        let viewer = ViewerHarness(items: [a, b]).model
        #expect(viewer.allows(.save) == false)
        var here = a
        here.isOnDevice = true
        viewer.update([here, b])
        #expect(viewer.currentItem == here)
        #expect(viewer.allows(.save))
        #expect(viewer.transferState(of: a.id) == .complete)
    }

    @Test("An item the viewer downloaded stays on the device, whatever the update says")
    func downloadedStays() async {
        let app = ViewerHarness(items: [a, b])
        app.model.download()
        #expect(await app.waitForDownload(of: a.id))
        app.service.finishDownload(a.id)
        #expect(await app.waitForState(.complete, of: a.id))
        app.model.update([a, b])
        #expect(app.model.currentItem?.isOnDevice == true)
        #expect(app.model.transferState(of: a.id) == .complete)
    }

    @Test("The downloads of items that went stop, and those of the others go on")
    func stopsDownloadsOfGone() async {
        let app = ViewerHarness(items: [a, b])
        app.model.download()
        #expect(await app.waitForDownload(of: a.id))
        app.model.showNext()
        app.model.download()
        #expect(await app.waitForDownload(of: b.id))

        app.model.update([b, c])
        #expect(await eventually { app.service.cancelledDownloads == [a.id] })
        #expect(app.service.isDownloading(b.id))
        #expect(app.model.transferState(of: b.id) == .waiting)

        app.model.update([a, b, c])
        await settle()
        #expect(app.model.transferState(of: a.id) == .notStarted(byteCount: 1_000))
    }

    @Test("A download that ends after its item went changes nothing")
    func endAfterGone() async {
        let app = ViewerHarness(items: [a, b])
        app.service.ignoresCancellation = true
        app.model.download()
        #expect(await app.waitForDownload(of: a.id))
        app.model.update([b])
        app.service.finishDownload(a.id)
        await settle()
        #expect(app.model.items == [b])
        #expect(app.model.transferState(of: a.id) == .notStarted(byteCount: nil))
    }

    @Test("The item that takes the place of one that went downloads by itself, as the policy allows")
    func newCurrentDownloads() async {
        let app = ViewerHarness(items: [a, b], downloadPolicy: .standard)
        app.model.start()
        #expect(await app.waitForDownload(of: a.id))
        app.model.update([b])
        #expect(await app.waitForDownload(of: b.id))
    }
}
