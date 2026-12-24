import NamusKitTesting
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
        #expect(viewer.failure?.operation == .download)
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

    // MARK: Releasing

    @Test("Releasing the viewer cancels its downloads, so none outlives it")
    func releasingCancels() async {
        let service: ScriptedMediaService
        do {
            let app = ViewerHarness(items: [photo])
            service = app.service
            app.model.download()
            #expect(await app.waitForDownload(of: photo.id))
        }
        #expect(await eventually { service.cancelledDownloads == [photo.id] })
    }
}
