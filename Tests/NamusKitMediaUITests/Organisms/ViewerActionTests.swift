import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitMediaUI

@MainActor
@Suite("A viewer's actions", .timeLimit(.minutes(1)))
struct ViewerActionTests {
    let first = makeItem("a", isOnDevice: true)
    let second = makeItem("b", isOnDevice: true)
    let third = makeItem("c", isOnDevice: true)

    // MARK: Saving

    @Test("Saving hands the item showing to the service, and says when it's saved")
    func save() async {
        let app = ViewerHarness(items: [first, second], showing: second.id)
        #expect(app.model.allows(.save))
        #expect(await app.model.save())
        #expect(app.service.calls(of: .save) == [second.id])
        #expect(app.model.failure == nil)
    }

    @Test("An item that doesn't allow export, a concealed one and one off the device aren't saved or shared")
    func refusedSaveAndShare() async {
        let keptInApp = makeItem("kept", isOnDevice: true, allowsExport: false)
        let hidden = makeItem("hidden", isOnDevice: true, isConcealed: true)
        let there = makeItem("there")
        let app = ViewerHarness(items: [keptInApp, hidden, there])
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
        let app = ViewerHarness(items: [first])
        app.service.setError(TestError.notAllowed, for: .save)
        #expect(await app.model.save() == false)
        let failure = app.model.failure
        #expect(failure?.operation == .save)
        #expect(failure?.itemID == first.id)
        #expect(failure?.error as? TestError == .notAllowed)
        app.model.dismissFailure()
        #expect(app.model.failure == nil)
        app.model.dismissFailure()
        #expect(app.model.failure == nil)
    }

    @Test("A save whose task was cancelled leaves no failure")
    func saveCancelled() async {
        let app = ViewerHarness(items: [first])
        app.service.setError(CancellationError(), for: .save)
        #expect(await app.model.save() == false)
        #expect(app.model.failure == nil)
    }

    @Test("A save under way shows as running, and isn't asked for twice")
    func saveRunning() async {
        let app = ViewerHarness(items: [first])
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
        #expect(app.service.calls(of: .save) == [first.id])
    }

    // MARK: Sharing

    @Test("Sharing makes the item's file ready for the share sheet, until sharing ends")
    func share() async throws {
        let app = ViewerHarness(items: [first])
        await app.model.share()
        let file = try #require(app.model.sharingFile)
        #expect(file.item == first)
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
        let app = ViewerHarness(items: [first])
        app.service.setError(TestError.offline, for: .share)
        await app.model.share()
        #expect(app.model.sharingFile == nil)
        #expect(app.model.failure?.operation == .share)
    }

    @Test("A file ready after the viewer closed isn't handed to the share sheet")
    func shareAfterStop() async {
        let app = ViewerHarness(items: [first])
        app.service.hold(.share)
        let sharing = Task { await app.model.share() }
        #expect(await eventually { app.service.isWaiting(.share) })
        app.model.stop()
        app.service.release(.share)
        await sharing.value
        #expect(app.model.sharingFile == nil)
    }

    // MARK: Removing

    @Test("Removing the item showing shows the next")
    func removeShowsNext() async {
        let app = ViewerHarness(items: [first, second, third], showing: second.id)
        #expect(await app.model.remove())
        #expect(app.service.calls(of: .remove) == [second.id])
        #expect(app.model.items == [first, third])
        #expect(app.model.currentID == third.id)
    }

    @Test("Removing the last item shows the one before, and removing the only one leaves no page")
    func removeLast() async {
        let app = ViewerHarness(items: [first, second], showing: second.id)
        #expect(await app.model.remove())
        #expect(app.model.currentID == first.id)
        #expect(await app.model.remove())
        #expect(app.model.items.isEmpty)
        #expect(app.model.currentID == nil)
        #expect(await app.model.remove() == false)
        #expect(app.service.calls(of: .remove) == [second.id, first.id])
    }

    @Test("A concealed item can be removed, and one off the device too")
    func removeConcealed() async {
        let hidden = makeItem("hidden", isConcealed: true)
        let app = ViewerHarness(items: [hidden, makeItem("there")])
        #expect(app.model.allows(.remove))
        #expect(await app.model.remove())
        #expect(app.model.allows(.remove))
        #expect(await app.model.remove())
        #expect(app.model.items.isEmpty)
    }

    @Test("A failed remove keeps the item, and leaves a failure")
    func removeFailure() async {
        let app = ViewerHarness(items: [first, second])
        app.service.setError(TestError.offline, for: .remove)
        #expect(await app.model.remove() == false)
        #expect(app.model.items == [first, second])
        #expect(app.model.currentID == first.id)
        #expect(app.model.failure?.operation == .remove)
    }

    @Test("Removing an item stops its download")
    func removeStopsDownload() async {
        let there = makeItem("there")
        let app = ViewerHarness(items: [there, first])
        app.model.download()
        #expect(await app.waitForDownload(of: there.id))
        #expect(await app.model.remove())
        #expect(await eventually { app.service.cancelledDownloads == [there.id] })
        #expect(app.model.currentID == first.id)
        #expect(app.model.transferState(of: there.id) == .notStarted(byteCount: nil))
    }

    @Test("While an item is being removed, it takes nothing more")
    func removeRunning() async {
        let app = ViewerHarness(items: [first, second])
        app.service.hold(.remove)
        let removing = Task { await app.model.remove() }
        #expect(await eventually { app.service.isWaiting(.remove) })
        #expect(app.model.isRunning(.remove))
        for action in MediaAction.allCases {
            #expect(app.model.allows(action) == false)
        }
        #expect(await app.model.save() == false)
        app.service.release(.remove)
        #expect(await removing.value)
        #expect(app.model.currentID == second.id)
        #expect(app.model.allows(.remove))
    }

    @Test("A page the person swiped to while the one before was being removed stays showing")
    func removeWhileSwiping() async {
        let app = ViewerHarness(items: [first, second, third])
        app.service.hold(.remove)
        let removing = Task { await app.model.remove() }
        #expect(await eventually { app.service.isWaiting(.remove) })
        app.model.showNext()
        app.model.showNext()
        #expect(app.model.currentID == third.id)
        app.service.release(.remove)
        #expect(await removing.value)
        #expect(app.model.items == [second, third])
        #expect(app.model.currentID == third.id)
        #expect(app.service.calls(of: .remove) == [first.id])
    }

    @Test("An item the app turned an action off for doesn't offer it")
    func turnedOff() async {
        let app = ViewerHarness(items: [first], actions: [.save])
        #expect(app.model.allows(.save))
        #expect(app.model.allows(.share) == false)
        #expect(app.model.allows(.remove) == false)
        #expect(await app.model.remove() == false)
        await app.model.share()
        #expect(app.service.calls.isEmpty)
    }
}
