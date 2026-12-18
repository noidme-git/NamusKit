import SwiftUI
import Testing
@testable import NamusKitUI

/// A thumbnail's transfer as it ends: announced where a person started it, written either way.
extension MediaThumbnailTests {
    @Test("A download a person starts is announced and written as it completes, though the overlay then draws nothing")
    func transferCompletes() async throws {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        let message = PhotoMessage(transfer: .notStarted(byteCount: 2_400_000))
        let drawn = DrawnAccessibility(
            PhotoMessageView(message: message)
                .frame(width: 200, height: 200)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Locale(identifier: "en"))
                .log(log.log)
        )
        try drawn.activate { $0.activation?.value(as: TransferOverlayLook.Action.self) == .start }
        #expect(message.transfer == .waiting, "Download ran the app's start")
        func written() -> [LogCoverageTests.Written] {
            log.sink.entries.filter { $0.category == TransferOverlayEvents.category }.map(LogCoverageTests.Written.init)
        }
        await Self.settle(drawn) { written().count == 2 }
        message.transfer = .transferring(progress: 0.9)
        await Self.settle(drawn) { written().count == 3 }
        message.transfer = .complete
        await Self.settle(drawn) { written().count == 4 }
        #expect(heard.words == ["Download complete"])
        #expect(written() == [
            LogCoverageTests.Written(.info, "downloadTapped"),
            LogCoverageTests.Written(.debug, "stateChanged state=waiting"),
            LogCoverageTests.Written(.debug, "stateChanged state=transferring quarter=3"),
            LogCoverageTests.Written(.debug, "stateChanged state=complete")
        ])
    }

    /// The overlay announced every transfer that ended under it: a conversation's photos downloading as they arrived
    /// broke into what VoiceOver read, once each.
    @Test("A download the app runs on its own completes without a word, and is still written")
    func appsOwnTransferCompletes() {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        func thumbnail(_ transfer: TransferState) -> some View {
            MediaThumbnail(Self.photo, transfer: transfer) {}
                .frame(width: 200, height: 200)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Locale(identifier: "en"))
                .log(log.log)
        }
        let stage = Stage(thumbnail(.notStarted(byteCount: 2_400_000)))
        stage.show(thumbnail(.transferring(progress: 0.5)))
        stage.show(thumbnail(.complete))
        #expect(heard.words.isEmpty)
        let overlay = log.sink.entries.filter { $0.category == TransferOverlayEvents.category }
        #expect(overlay.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.debug, "stateChanged state=transferring quarter=2"),
            LogCoverageTests.Written(.debug, "stateChanged state=complete")
        ])
    }

    /// Draws `drawn` again until `isDone`, each time after letting the main actor run what the last change scheduled,
    /// as a screen's next updates would: at most 20 turns, so a change that never shows fails the test rather than
    /// holding it.
    private static func settle(_ drawn: DrawnAccessibility, until isDone: () -> Bool) async {
        for _ in 0..<20 where !isDone() {
            await Task.yield()
            drawn.redraw()
        }
    }
}

/// A photo message as an app's model holds it: the transfer of its photo, which the overlay's Download starts.
@MainActor
@Observable
private final class PhotoMessage {
    /// How far the photo's download has got.
    var transfer: TransferState

    /// A message whose photo's transfer is at `transfer`.
    init(transfer: TransferState) {
        self.transfer = transfer
    }
}

/// The message drawn: its photo's thumbnail, whose Download starts the transfer, as an app's does.
private struct PhotoMessageView: View {
    let message: PhotoMessage

    var body: some View {
        MediaThumbnail(MediaThumbnailTests.photo, transfer: message.transfer) {} onStartTransfer: {
            message.transfer = .waiting
        }
    }
}
