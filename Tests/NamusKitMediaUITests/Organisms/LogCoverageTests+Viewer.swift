import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitMediaUI

extension LogCoverageTests {
    @Test("Progress writes at debug once as it starts arriving and once at each quarter, not at every step")
    func viewerProgressQuarters() async {
        let photo = makeItem("photo")
        let app = ViewerHarness(items: [photo], log: log)
        app.model.download()
        #expect(await app.waitForDownload(of: photo.id))
        for tenth in 1...10 {
            let fraction = Double(tenth) / 10
            app.service.reportProgress(fraction, for: photo.id)
            #expect(await app.waitForState(.transferring(progress: fraction), of: photo.id))
        }

        let progress = sink.entries.filter { $0.message.contains("% downloaded") }
        #expect(progress.map(\.message) == [25, 50, 75, 100].map { "Item \(token(photo)) is \($0)% downloaded" })
        #expect(progress.allSatisfy { $0.level == .debug && $0.category == viewer })
        #expect(sink.entries.filter { $0.message.hasSuffix("is arriving") }.count == 1)
        expectNothingPersonal()
    }

    @Test("Updates that conceal, remove or move an item write what they stop at debug")
    func viewerUpdates() async {
        let first = makeItem("a", isOnDevice: true)
        let second = makeItem("b")
        let third = makeItem("c")
        var hidden = first
        hidden.isConcealed = true

        let sharing = ViewerHarness(items: [first, second], log: log)
        await sharing.model.share()
        sharing.model.update([second])
        sharing.model.update([first, second])
        sharing.model.showPrevious()
        sharing.service.hold(.share)
        let getting = Task { await sharing.model.share() }
        #expect(await eventually { sharing.service.isWaiting(.share) })
        sharing.model.update([hidden, second])
        sharing.service.release(.share)
        await getting.value

        let downloading = ViewerHarness(items: [second, third], log: log)
        downloading.model.download()
        #expect(await downloading.waitForDownload(of: second.id))
        var hiddenSecond = second
        hiddenSecond.isConcealed = true
        downloading.model.update([hiddenSecond, third])

        let paging = ViewerHarness(items: [second, first, third], downloadPolicy: .standard, log: log)
        paging.model.start()
        #expect(await paging.waitForDownload(of: second.id))
        paging.model.currentID = third.id

        let firstToken = token(first)
        expectEntry(.debug, viewer, "Stopped sharing item \(firstToken): it's no longer among the pages")
        expectEntry(.debug, viewer, "Didn't share item \(firstToken) once its file was ready: it's concealed now")
        expectEntry(.debug, viewer, "Stopped the download of item \(token(second)): it's concealed now")
        expectEntry(.debug, viewer, "Stopped the automatic download of item \(token(second)): its page is 2 pages away")
        expectNothingPersonal()
    }
}
