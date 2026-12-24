import NamusKitTesting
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

    @Test("When the item showing goes as one arrives before it, the item after it shows, not the one at its index")
    func currentGoneWithInsertion() {
        let newest = makeItem("x")
        let viewer = ViewerHarness(items: [first, second, third, fourth], showing: third.id).model
        viewer.update([newest, first, second, fourth])
        #expect(viewer.currentID == fourth.id)
        #expect(viewer.currentIndex == 3)
    }

    @Test("When the item showing and all after it go, the nearest before it that's left shows")
    func currentGoneWithFollowers() {
        let newest = makeItem("x")
        let viewer = ViewerHarness(items: [first, second, third, fourth], showing: second.id).model
        viewer.update([newest, first])
        #expect(viewer.currentID == first.id)
    }

    @Test("When none of the pages is left, the page at the old place shows, or the last")
    func allPagesReplaced() {
        let viewer = ViewerHarness(items: [first, second], showing: second.id).model
        viewer.update([third, fourth, makeItem("x")])
        #expect(viewer.currentID == fourth.id)
        viewer.update([makeItem("y")])
        #expect(viewer.currentID == "zebra-y")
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

    @Test("A download stops, and is forgotten, when an update conceals its item; ending later changes nothing")
    func concealedStopsDownload() async {
        let app = ViewerHarness(items: [first, second])
        app.service.ignoresCancellation = true
        app.model.download()
        #expect(await app.waitForDownload(of: first.id))
        var hidden = first
        hidden.isConcealed = true
        app.model.update([hidden, second])
        #expect(await eventually { app.service.cancelledDownloads == [first.id] })
        #expect(app.model.transferState(of: first.id) == .notStarted(byteCount: 1_000))
        #expect(app.model.isRunning(.download) == false)

        app.service.finishDownload(first.id)
        await settle()
        #expect(app.model.currentItem?.isOnDevice == false)
        #expect(app.model.transferState(of: first.id) == .notStarted(byteCount: 1_000))
    }

    @Test("The file in the share sheet is taken back when its item goes, is concealed or stops allowing export")
    func sharingEnds() async {
        let here = makeItem("a", isOnDevice: true)
        let other = makeItem("b", isOnDevice: true)
        var hidden = here
        hidden.isConcealed = true
        var keptInApp = here
        keptInApp.allowsExport = false
        for change in [[other], [hidden, other], [keptInApp, other]] {
            let app = ViewerHarness(items: [here, other])
            await app.model.share()
            #expect(app.model.sharingFile?.item == here)
            app.model.update([here, other, third])
            #expect(app.model.sharingFile?.item == here)
            app.model.update(change)
            #expect(app.model.sharingFile == nil)
        }
    }

    @Test("A file ready after an update concealed its item isn't handed to the share sheet")
    func sharingConcealedWhileGetting() async {
        let here = makeItem("a", isOnDevice: true)
        let app = ViewerHarness(items: [here])
        app.service.hold(.share)
        let sharing = Task { await app.model.share() }
        #expect(await eventually { app.service.isWaiting(.share) })
        var hidden = here
        hidden.isConcealed = true
        app.model.update([hidden])
        app.service.release(.share)
        await sharing.value
        #expect(app.model.sharingFile == nil)
        #expect(app.model.failure == nil)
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
