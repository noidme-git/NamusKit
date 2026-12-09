import Testing
@testable import NamusKitMediaUI

@MainActor
@Suite("A viewer's downloads", .timeLimit(.minutes(1)))
struct ViewerDownloadTests {
    let photo = makeItem("photo", byteCount: 2_000)
    let video = makeItem("video", kind: .video, byteCount: 9_000)
    let other = makeItem("other")

    // MARK: Asked for

    @Test("A download the person asks for waits, arrives, and leaves the file on the device")
    func asked() async {
        let app = ViewerHarness(items: [photo, other])
        let viewer = app.model
        #expect(viewer.allows(.download))
        #expect(viewer.allows(.save) == false)

        viewer.download()
        #expect(viewer.transferState(of: photo.id) == .waiting)
        #expect(viewer.isRunning(.download))
        #expect(viewer.allows(.download) == false)
        #expect(await app.waitForDownload(of: photo.id))

        app.service.reportProgress(0.4, for: photo.id)
        #expect(await app.waitForState(.transferring(progress: 0.4), of: photo.id))

        app.service.finishDownload(photo.id)
        #expect(await app.waitForState(.complete, of: photo.id))
        #expect(viewer.currentItem?.isOnDevice == true)
        #expect(viewer.isRunning(.download) == false)
        #expect(viewer.allows(.download) == false)
        #expect(viewer.allows(.save))
        #expect(viewer.allows(.share))
        #expect(viewer.failure == nil)
        #expect(app.service.downloadCalls == [photo.id])
    }

    @Test("Progress shows only in steps of a percent, kept inside 0 to 1, and never as anything but a number")
    func progress() async {
        let app = ViewerHarness(items: [photo])
        app.model.download()
        #expect(await app.waitForDownload(of: photo.id))

        app.service.reportProgress(0.5, for: photo.id)
        #expect(await app.waitForState(.transferring(progress: 0.5), of: photo.id))
        app.service.reportProgress(0.505, for: photo.id)
        await settle()
        #expect(app.model.transferState(of: photo.id) == .transferring(progress: 0.5))
        app.service.reportProgress(.nan, for: photo.id)
        app.service.reportProgress(.infinity, for: photo.id)
        await settle()
        #expect(app.model.transferState(of: photo.id) == .transferring(progress: 0.5))
        app.service.reportProgress(3, for: photo.id)
        #expect(await app.waitForState(.transferring(progress: 1), of: photo.id))
        app.service.reportProgress(-2, for: photo.id)
        #expect(await app.waitForState(.transferring(progress: 0), of: photo.id))
    }

    @Test("A failed download the person asked for leaves a failure, and can be tried again")
    func askedFailure() async {
        let app = ViewerHarness(items: [photo])
        let viewer = app.model
        viewer.download()
        #expect(await app.waitForDownload(of: photo.id))

        app.service.failDownload(photo.id, with: TestError.offline)
        #expect(await app.waitForState(.failed, of: photo.id))
        #expect(viewer.failure?.action == .download)
        #expect(viewer.failure?.itemID == photo.id)
        #expect(viewer.failure?.error as? TestError == .offline)
        #expect(viewer.allows(.download))

        viewer.dismissFailure()
        #expect(viewer.failure == nil)
        viewer.download()
        #expect(viewer.transferState(of: photo.id) == .waiting)
        #expect(await app.waitForDownload(of: photo.id))
        app.service.finishDownload(photo.id)
        #expect(await app.waitForState(.complete, of: photo.id))
        #expect(app.service.downloadCalls == [photo.id, photo.id])
    }

    @Test("A download the service ends as cancelled shows as cancelled, with no failure")
    func cancelledByService() async {
        let app = ViewerHarness(items: [photo])
        app.model.download()
        #expect(await app.waitForDownload(of: photo.id))
        app.service.failDownload(photo.id, with: CancellationError())
        #expect(await app.waitForState(.cancelled, of: photo.id))
        #expect(app.model.failure == nil)
    }

    @Test("Asking for a download that can't start changes nothing")
    func refused() async {
        let here = makeItem("here", isOnDevice: true)
        let hidden = makeItem("hidden", isConcealed: true)
        let app = ViewerHarness(items: [here, hidden])
        app.model.download()
        app.model.showNext()
        app.model.download()
        await settle()
        #expect(app.service.downloadCalls.isEmpty)
        #expect(app.model.transferState(of: here.id) == .complete)
        #expect(app.model.transferState(of: hidden.id) == .notStarted(byteCount: 1_000))
        #expect(app.model.allows(.download) == false)

        let offApp = ViewerHarness(items: [photo], actions: [.save])
        offApp.model.download()
        await settle()
        #expect(offApp.service.downloadCalls.isEmpty)
    }

    // MARK: Cancelling

    @Test("A cancelled download shows as cancelled at once, stops the service's, and starts again only when asked")
    func cancel() async {
        let app = ViewerHarness(items: [photo, other], downloadPolicy: .standard)
        let viewer = app.model
        viewer.start()
        #expect(await app.waitForDownload(of: photo.id))

        viewer.cancelDownload()
        #expect(viewer.transferState(of: photo.id) == .cancelled)
        #expect(await eventually { app.service.cancelledDownloads == [photo.id] })
        await settle()
        #expect(viewer.transferState(of: photo.id) == .cancelled)
        #expect(viewer.failure == nil)

        viewer.showNext()
        #expect(await app.waitForDownload(of: other.id))
        viewer.showPrevious()
        viewer.network = .metered
        viewer.network = .unmetered
        await settle()
        #expect(app.service.downloadCalls == [photo.id, other.id])
        #expect(viewer.transferState(of: photo.id) == .cancelled)

        viewer.download()
        #expect(await app.waitForDownload(of: photo.id))
        await settle()
        #expect(viewer.transferState(of: photo.id) == .waiting)
    }

    @Test("Cancelling when nothing downloads changes nothing")
    func cancelNothing() async {
        let app = ViewerHarness(items: [photo])
        app.model.cancelDownload()
        #expect(app.model.transferState(of: photo.id) == .notStarted(byteCount: 2_000))
        let none = ViewerHarness(items: [])
        none.model.cancelDownload()
        #expect(none.model.currentID == nil)
    }

    @Test("A download the service finishes after the person cancelled it still leaves the file on the device")
    func finishedAfterCancel() async {
        let app = ViewerHarness(items: [photo])
        app.service.ignoresCancellation = true
        app.model.download()
        #expect(await app.waitForDownload(of: photo.id))
        app.model.cancelDownload()
        #expect(app.model.transferState(of: photo.id) == .cancelled)
        #expect(await eventually { app.service.cancelledDownloads == [photo.id] })

        app.service.finishDownload(photo.id)
        #expect(await app.waitForState(.complete, of: photo.id))
        #expect(app.model.currentItem?.isOnDevice == true)
    }

    // MARK: By itself

    @Test("Nothing downloads by itself until the viewer starts")
    func notBeforeStart() async {
        let app = ViewerHarness(items: [photo], downloadPolicy: .standard)
        await settle()
        #expect(app.service.downloadCalls.isEmpty)
        app.model.start()
        #expect(await app.waitForDownload(of: photo.id))
    }

    @Test("The page that shows downloads by itself as the policy allows, and the one before goes on downloading")
    func automaticOnPaging() async {
        let app = ViewerHarness(items: [photo, video, other], downloadPolicy: .standard, network: .metered)
        let viewer = app.model
        viewer.start()
        #expect(await app.waitForDownload(of: photo.id))

        viewer.showNext()
        await settle()
        #expect(app.service.downloadCalls == [photo.id])
        #expect(viewer.transferState(of: video.id) == .notStarted(byteCount: 9_000))

        viewer.showNext()
        #expect(await app.waitForDownload(of: other.id))
        #expect(app.service.isDownloading(photo.id))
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

    @Test("The end of a download another has replaced changes nothing")
    func staleEnd() async {
        let app = ViewerHarness(items: [photo])
        app.model.download()
        #expect(await app.waitForDownload(of: photo.id))
        app.model.cancelDownload()
        #expect(await eventually { app.service.isDownloading(photo.id) == false })
        app.model.download()
        #expect(await app.waitForDownload(of: photo.id))
        await settle()
        #expect(app.model.transferState(of: photo.id) == .waiting)
        app.service.reportProgress(0.3, for: photo.id)
        #expect(await app.waitForState(.transferring(progress: 0.3), of: photo.id))
    }
}
