import Foundation
import Testing
@testable import NamusKitMediaUI

@MainActor
@Suite("A viewer's actions", .timeLimit(.minutes(1)))
struct ViewerActionTests {
    let a = makeItem("a", isOnDevice: true)
    let b = makeItem("b", isOnDevice: true)
    let c = makeItem("c", isOnDevice: true)

    // MARK: Saving

    @Test("Saving hands the item showing to the service, and says when it's saved")
    func save() async {
        let app = ViewerHarness(items: [a, b], showing: b.id)
        #expect(app.model.allows(.save))
        #expect(await app.model.save())
        #expect(app.service.calls(of: .save) == [b.id])
        #expect(app.model.failure == nil)
    }

    @Test("A protected item, a concealed one and one off the device aren't saved or shared")
    func refusedSaveAndShare() async {
        let protected = makeItem("protected", isOnDevice: true, isProtected: true)
        let hidden = makeItem("hidden", isOnDevice: true, isConcealed: true)
        let there = makeItem("there")
        let app = ViewerHarness(items: [protected, hidden, there])
        for _ in 0..<3 {
            #expect(app.model.allows(.save) == false)
            #expect(app.model.allows(.share) == false)
            #expect(await app.model.save() == false)
            await app.model.share()
            app.model.showNext()
        }
        #expect(app.service.calls.isEmpty)
        #expect(app.model.sharingFile == nil)
        #expect(app.model.failure == nil)
    }

    @Test("A failed save leaves a failure until it's dismissed")
    func saveFailure() async {
        let app = ViewerHarness(items: [a])
        app.service.setError(TestError.notAllowed, for: .save)
        #expect(await app.model.save() == false)
        let failure = app.model.failure
        #expect(failure?.action == .save)
        #expect(failure?.itemID == a.id)
        #expect(failure?.error as? TestError == .notAllowed)
        app.model.dismissFailure()
        #expect(app.model.failure == nil)
        app.model.dismissFailure()
        #expect(app.model.failure == nil)
    }

    @Test("A save whose task was cancelled leaves no failure")
    func saveCancelled() async {
        let app = ViewerHarness(items: [a])
        app.service.setError(CancellationError(), for: .save)
        #expect(await app.model.save() == false)
        #expect(app.model.failure == nil)
    }

    @Test("A save under way shows as running, and isn't asked for twice")
    func saveRunning() async {
        let app = ViewerHarness(items: [a])
        app.service.hold(.save)
        let saving = Task { await app.model.save() }
        #expect(await eventually { app.service.isWaiting(.save) })
        #expect(app.model.isRunning(.save))
        #expect(app.model.allows(.save) == false)
        #expect(app.model.allows(.share))
        #expect(await app.model.save() == false)

        app.service.release(.save)
        #expect(await saving.value)
        #expect(app.model.isRunning(.save) == false)
        #expect(app.model.allows(.save))
        #expect(app.service.calls(of: .save) == [a.id])
    }

    // MARK: Sharing

    @Test("Sharing makes the item's file ready for the share sheet, until sharing ends")
    func share() async throws {
        let app = ViewerHarness(items: [a])
        await app.model.share()
        let file = try #require(app.model.sharingFile)
        #expect(file.item == a)
        #expect(file.url == app.service.fileURL)
        app.model.endSharing()
        #expect(app.model.sharingFile == nil)
        app.model.endSharing()
        #expect(app.model.sharingFile == nil)

        await app.model.share()
        let again = try #require(app.model.sharingFile)
        #expect(again.id != file.id)
    }

    @Test("A file that couldn't be had leaves a failure, and nothing to share")
    func shareFailure() async {
        let app = ViewerHarness(items: [a])
        app.service.setError(TestError.offline, for: .share)
        await app.model.share()
        #expect(app.model.sharingFile == nil)
        #expect(app.model.failure?.action == .share)
    }

    @Test("A file ready after the viewer closed isn't handed to the share sheet")
    func shareAfterStop() async {
        let app = ViewerHarness(items: [a])
        app.service.hold(.share)
        let sharing = Task { await app.model.share() }
        #expect(await eventually { app.service.isWaiting(.share) })
        app.model.stop()
        app.service.release(.share)
        await sharing.value
        #expect(app.model.sharingFile == nil)
    }

    // MARK: Deleting

    @Test("Deleting the item showing shows the next")
    func deleteShowsNext() async {
        let app = ViewerHarness(items: [a, b, c], showing: b.id)
        #expect(await app.model.delete())
        #expect(app.service.calls(of: .delete) == [b.id])
        #expect(app.model.items == [a, c])
        #expect(app.model.currentID == c.id)
    }

    @Test("Deleting the last item shows the one before, and deleting the only one leaves no page")
    func deleteLast() async {
        let app = ViewerHarness(items: [a, b], showing: b.id)
        #expect(await app.model.delete())
        #expect(app.model.currentID == a.id)
        #expect(await app.model.delete())
        #expect(app.model.items.isEmpty)
        #expect(app.model.currentID == nil)
        #expect(await app.model.delete() == false)
        #expect(app.service.calls(of: .delete) == [b.id, a.id])
    }

    @Test("A failed delete keeps the item, and leaves a failure")
    func deleteFailure() async {
        let app = ViewerHarness(items: [a, b])
        app.service.setError(TestError.offline, for: .delete)
        #expect(await app.model.delete() == false)
        #expect(app.model.items == [a, b])
        #expect(app.model.currentID == a.id)
        #expect(app.model.failure?.action == .delete)
    }

    @Test("Deleting an item stops its download")
    func deleteStopsDownload() async {
        let there = makeItem("there")
        let app = ViewerHarness(items: [there, a])
        app.model.download()
        #expect(await app.waitForDownload(of: there.id))
        #expect(await app.model.delete())
        #expect(await eventually { app.service.cancelledDownloads == [there.id] })
        #expect(app.model.currentID == a.id)
        #expect(app.model.transferState(of: there.id) == .notStarted(byteCount: nil))
    }

    @Test("While an item is being deleted, it takes nothing more")
    func deleteRunning() async {
        let app = ViewerHarness(items: [a, b])
        app.service.hold(.delete)
        let deleting = Task { await app.model.delete() }
        #expect(await eventually { app.service.isWaiting(.delete) })
        #expect(app.model.isRunning(.delete))
        for action in MediaAction.allCases {
            #expect(app.model.allows(action) == false)
        }
        #expect(await app.model.save() == false)
        app.service.release(.delete)
        #expect(await deleting.value)
        #expect(app.model.currentID == b.id)
        #expect(app.model.allows(.delete))
    }

    @Test("An item the app turned an action off for doesn't offer it")
    func turnedOff() async {
        let app = ViewerHarness(items: [a], actions: [.save])
        #expect(app.model.allows(.save))
        #expect(app.model.allows(.share) == false)
        #expect(app.model.allows(.delete) == false)
        #expect(await app.model.delete() == false)
        await app.model.share()
        #expect(app.service.calls.isEmpty)
    }
}
