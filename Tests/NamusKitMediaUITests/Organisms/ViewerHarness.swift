import Foundation
import NamusKitCore
import NamusKitTesting
import NamusKitUI
@testable import NamusKitMediaUI

/// A viewer over the tests' scripted service, on a clock the tests move by hand.
@MainActor
struct ViewerHarness {
    let service: ScriptedMediaService
    let clock: ManualClock
    let model: MediaViewerModel

    init(
        items: [MediaItem],
        showing id: MediaItem.ID? = nil,
        downloadPolicy: DownloadPolicy = .manual,
        actions: Set<MediaAction> = Set(MediaAction.allCases),
        network: NetworkCost? = .unmetered,
        log: Log = .disabled
    ) {
        let service = ScriptedMediaService()
        let clock = ManualClock()
        self.service = service
        self.clock = clock
        model = MediaViewerModel(
            items: items,
            showing: id,
            service: service,
            downloadPolicy: downloadPolicy,
            actions: actions,
            network: network,
            clock: clock,
            log: log
        )
    }

    /// Waits until the service has a download of `id` waiting.
    func waitForDownload(of id: MediaItem.ID) async -> Bool {
        await eventually { service.isDownloading(id) }
    }

    /// Waits until the viewer shows `state` for `id`.
    func waitForState(_ state: NamusKitUI.TransferState, of id: MediaItem.ID) async -> Bool {
        await eventually { model.transferState(of: id) == state }
    }
}
