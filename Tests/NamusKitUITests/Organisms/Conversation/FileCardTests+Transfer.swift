import SwiftUI
import Testing
@testable import NamusKitUI

/// A file's transfer as it ends: announced where a person started it, written either way.
extension FileCardTests {
    /// The card dropped the transfer's control in the same update the file arrived, so the control never heard the
    /// transfer complete: no "Download complete" for the person who started it, and nothing written.
    @Test("A download a person starts is announced and written as it completes, though the control then draws nothing")
    func transferCompletes() async throws {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        let message = FileMessage(transfer: .notStarted(byteCount: 2_400_000))
        let drawn = DrawnAccessibility(
            FileMessageView(message: message)
                .frame(width: 320)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Locale(identifier: "en"))
                .log(log.log)
        )
        try drawn.activate { $0.activation?.value(as: TransferOverlayLook.Action.self) == .start }
        #expect(message.transfer == .waiting, "Download ran the app's start")
        func written() -> [Written] {
            log.sink.entries.filter { $0.category == TransferOverlayEvents.category }.map(Written.init)
        }
        await PageChecks.settle(drawn) { written().count == 2 }
        message.transfer = .transferring(progress: 0.9)
        await PageChecks.settle(drawn) { written().count == 3 }
        message.transfer = .complete
        await PageChecks.settle(drawn) { written().count == 4 }
        #expect(heard.words == ["Download complete"])
        #expect(written() == [
            Written(.info, "downloadTapped"),
            Written(.debug, "stateChanged state=waiting"),
            Written(.debug, "stateChanged state=transferring quarter=3"),
            Written(.debug, "stateChanged state=complete")
        ])
    }
}

/// A file message as an app's model holds it: the transfer of its file, which the card's Download starts.
@MainActor
@Observable
private final class FileMessage {
    /// How far the file's download has got.
    var transfer: TransferState

    /// A message whose file's transfer is at `transfer`.
    init(transfer: TransferState) {
        self.transfer = transfer
    }
}

/// The message drawn: its file's card, whose Download starts the transfer, as an app's does.
private struct FileMessageView: View {
    let message: FileMessage

    var body: some View {
        FileCard(FileCardTests.name, detail: FileCardTests.detail, transfer: message.transfer) {} onStartTransfer: {
            message.transfer = .waiting
        }
    }
}
