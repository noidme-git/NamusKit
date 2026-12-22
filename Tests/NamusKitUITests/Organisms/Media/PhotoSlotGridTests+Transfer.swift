import SwiftUI
import Testing
@testable import NamusKitUI

/// A photo's upload as it ends: announced where a person tried it again, written either way.
extension PhotoSlotGridTests {
    /// The grid dropped the upload's control in the same update the photo finished sending, so the control never
    /// heard the upload complete: no "Sending complete" for the person who tried it again, and nothing written.
    @Test("An upload a person tries again is announced and written as it completes, though the control then draws none")
    func uploadCompletes() async throws {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        var photos = Self.photos
        photos[2].upload = .failed
        let album = Album(photos: photos)
        let drawn = DrawnAccessibility(
            AlbumView(album: album)
                .frame(width: 360)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Locale(identifier: "en"))
                .log(log.log)
        )
        try drawn.activate { $0.activation?.value(as: TransferOverlayLook.Action.self) == .retry }
        #expect(album.photos[2].upload == .waiting, "Try Again ran the app's retry")
        func written() -> [Written] {
            log.sink.entries.filter { $0.category == TransferOverlayEvents.category }.map(Written.init)
        }
        await PageChecks.settle(drawn) { written().count == 2 }
        album.photos[2].upload = .transferring(progress: 0.9)
        await PageChecks.settle(drawn) { written().count == 3 }
        album.photos[2].upload = .complete
        await PageChecks.settle(drawn) { written().count == 4 }
        #expect(heard.words == ["Sending complete"])
        #expect(written() == [
            Written(.info, "retryTapped"),
            Written(.debug, "stateChanged state=waiting"),
            Written(.debug, "stateChanged state=transferring quarter=3"),
            Written(.debug, "stateChanged state=complete")
        ])
    }
}

/// A profile's photos as an app's model holds them, with their uploads.
@MainActor
@Observable
private final class Album {
    /// The photos, in their order.
    var photos: [PhotoSlotGrid.Photo]

    /// An album of `photos`.
    init(photos: [PhotoSlotGrid.Photo]) {
        self.photos = photos
    }
}

/// The album drawn: its photos' grid, whose Try Again starts a failed upload again, as an app's does.
private struct AlbumView: View {
    @Bindable var album: Album

    var body: some View {
        PhotoSlotGrid($album.photos, maximum: 6, onAdd: {}, onRetry: { id in
            if let index = album.photos.firstIndex(where: { $0.id == id }) {
                album.photos[index].upload = .waiting
            }
        })
    }
}
