import NamusKitTesting
import Testing
@testable import NamusKitMediaUI

@MainActor
@Suite("A viewer's downloads by itself", .timeLimit(.minutes(1)))
struct ViewerAutomaticDownloadTests {
    let photo = makeItem("photo", byteCount: 2_000)
    let video = makeItem("video", kind: .video, byteCount: 9_000)
    let other = makeItem("other")

    // MARK: By itself

    @Test("Nothing downloads by itself until the viewer starts")
    func notBeforeStart() async {
        let app = ViewerHarness(items: [photo], downloadPolicy: .standard)
        await settle()
        #expect(app.service.downloadCalls.isEmpty)
        app.model.start()
        #expect(await app.waitForDownload(of: photo.id))
    }

    @Test("The page that shows downloads by itself as the policy allows, and the one beside it goes on downloading")
    func automaticOnPaging() async {
        let app = ViewerHarness(items: [photo, video, other], downloadPolicy: .standard, network: .metered)
        let viewer = app.model
        viewer.start()
        #expect(await app.waitForDownload(of: photo.id))

        viewer.showNext()
        await settle()
        #expect(app.service.downloadCalls == [photo.id])
        #expect(app.service.isDownloading(photo.id))
        #expect(viewer.transferState(of: video.id) == .notStarted(byteCount: 9_000))

        viewer.showNext()
        #expect(await app.waitForDownload(of: other.id))
        #expect(await eventually { app.service.cancelledDownloads == [photo.id] })
        #expect(viewer.transferState(of: photo.id) == .notStarted(byteCount: 2_000))
    }

    @Test("A download started by itself stops two pages away, and starts again when its page shows again")
    func automaticStopsWhenFar() async {
        let app = ViewerHarness(items: [photo, video, other], downloadPolicy: .standard, network: .unmetered)
        let viewer = app.model
        viewer.start()
        #expect(await app.waitForDownload(of: photo.id))
        viewer.currentID = other.id
        #expect(await app.waitForDownload(of: other.id))
        #expect(await eventually { app.service.cancelledDownloads == [photo.id] })

        viewer.currentID = photo.id
        #expect(await app.waitForDownload(of: photo.id))
        #expect(await eventually { app.service.cancelledDownloads == [photo.id, other.id] })
        #expect(app.service.downloadCalls == [photo.id, other.id, photo.id])
        #expect(viewer.transferState(of: photo.id) == .waiting)
    }

    @Test("A download the person asked for goes on however far they swipe")
    func askedGoesOnWhenFar() async {
        let app = ViewerHarness(items: [photo, video, other], downloadPolicy: .manual)
        let viewer = app.model
        viewer.start()
        viewer.download()
        #expect(await app.waitForDownload(of: photo.id))
        viewer.currentID = other.id
        await settle()
        #expect(app.service.cancelledDownloads.isEmpty)
        #expect(app.service.isDownloading(photo.id))
        #expect(viewer.transferState(of: photo.id) == .waiting)
    }

    @Test("An update that moves a page far from the one showing stops the download it started by itself")
    func automaticStopsWhenMovedFar() async {
        let app = ViewerHarness(items: [photo, other], downloadPolicy: .standard, network: .metered)
        app.model.start()
        #expect(await app.waitForDownload(of: photo.id))
        app.model.showNext()
        #expect(await app.waitForDownload(of: other.id))
        #expect(app.service.isDownloading(photo.id))

        app.model.update([photo, video, other])
        #expect(await eventually { app.service.cancelledDownloads == [photo.id] })
        #expect(app.service.isDownloading(other.id))
    }

    @Test("A cheaper network starts the download of the item that waited for one")
    func networkChange() async {
        let app = ViewerHarness(items: [video], downloadPolicy: .standard, network: .metered)
        app.model.start()
        await settle()
        #expect(app.service.downloadCalls.isEmpty)

        app.model.network = .constrained
        await settle()
        #expect(app.service.downloadCalls.isEmpty)

        app.model.network = .unmetered
        #expect(await app.waitForDownload(of: video.id))
    }

    @Test("Without a network nothing downloads by itself, until one comes")
    func noNetwork() async {
        let app = ViewerHarness(items: [photo], downloadPolicy: .standard, network: nil)
        app.model.start()
        await settle()
        #expect(app.service.downloadCalls.isEmpty)
        app.model.network = .metered
        #expect(await app.waitForDownload(of: photo.id))
    }

    @Test("A failed download the viewer started leaves no failure, waits on paging, and tries again on a new network")
    func automaticFailure() async {
        let app = ViewerHarness(items: [photo, other], downloadPolicy: .standard, network: .metered)
        let viewer = app.model
        viewer.start()
        #expect(await app.waitForDownload(of: photo.id))
        app.service.failDownload(photo.id, with: TestError.offline)
        #expect(await app.waitForState(.failed, of: photo.id))
        #expect(viewer.failure == nil)

        viewer.showNext()
        #expect(await app.waitForDownload(of: other.id))
        viewer.showPrevious()
        await settle()
        #expect(app.service.downloadCalls == [photo.id, other.id])

        viewer.network = .metered
        await settle()
        #expect(app.service.downloadCalls == [photo.id, other.id])

        viewer.network = .unmetered
        #expect(await app.waitForDownload(of: photo.id))
        #expect(app.service.downloadCalls == [photo.id, other.id, photo.id])
    }

    @Test("A failed download the person asked for isn't tried again by itself")
    func askedFailureStays() async {
        let app = ViewerHarness(items: [photo], downloadPolicy: .standard, network: .metered)
        app.model.download()
        #expect(await app.waitForDownload(of: photo.id))
        app.service.failDownload(photo.id, with: TestError.offline)
        #expect(await app.waitForState(.failed, of: photo.id))
        app.model.start()
        app.model.network = .unmetered
        await settle()
        #expect(app.service.downloadCalls == [photo.id])
    }

    @Test("A concealed item, and one on the device, never download by themselves")
    func neverByThemselves() async {
        let hidden = makeItem("hidden", isConcealed: true)
        let here = makeItem("here", isOnDevice: true)
        let app = ViewerHarness(items: [hidden, here], downloadPolicy: .standard)
        app.model.start()
        app.model.showNext()
        await settle()
        #expect(app.service.downloadCalls.isEmpty)
    }

    @Test("With downloads turned off, nothing downloads by itself either")
    func turnedOff() async {
        let app = ViewerHarness(items: [photo], downloadPolicy: .standard, actions: [.save, .share])
        app.model.start()
        await settle()
        #expect(app.service.downloadCalls.isEmpty)
    }

    // MARK: Stopping

    @Test("Stopping cancels the downloads under way, which show as not started; finished ones stay")
    func stop() async {
        let done = makeItem("done")
        let app = ViewerHarness(items: [done, photo])
        let viewer = app.model
        viewer.download()
        #expect(await app.waitForDownload(of: done.id))
        app.service.finishDownload(done.id)
        #expect(await app.waitForState(.complete, of: done.id))
        viewer.showNext()
        viewer.download()
        #expect(await app.waitForDownload(of: photo.id))

        viewer.stop()
        #expect(viewer.transferState(of: photo.id) == .notStarted(byteCount: 2_000))
        #expect(viewer.transferState(of: done.id) == .complete)
        #expect(await eventually { app.service.cancelledDownloads.contains(photo.id) })
        await settle()
        #expect(viewer.transferState(of: photo.id) == .notStarted(byteCount: 2_000))
    }

    @Test("A viewer started again after stopping downloads the page by itself again")
    func restart() async {
        let app = ViewerHarness(items: [photo], downloadPolicy: .standard)
        app.model.start()
        #expect(await app.waitForDownload(of: photo.id))
        app.model.stop()
        #expect(await eventually { app.service.isDownloading(photo.id) == false })
        app.model.start()
        #expect(await app.waitForDownload(of: photo.id))
        #expect(app.service.downloadCalls == [photo.id, photo.id])
    }
}
