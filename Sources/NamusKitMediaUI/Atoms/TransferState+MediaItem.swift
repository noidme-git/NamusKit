import NamusKitUI

extension TransferState {
    /// Where an item's file is when no download of it is under way: complete once it's on the device, and not started,
    /// with its size when it's known, until then.
    ///
    /// A ``MediaViewerModel`` tells the state of the downloads it runs with ``MediaViewerModel/transferState(of:)``.
    ///
    /// - Parameter item: The item.
    public init(_ item: MediaItem) {
        self.init(item, download: nil)
    }

    /// Where an item's file is, given the viewer's download of it, if there's one: complete once it's on the device,
    /// whatever the download says, and the download's own state otherwise.
    init(_ item: MediaItem, download: DownloadRecord?) {
        guard !item.isOnDevice else {
            self = .complete
            return
        }
        switch download?.phase {
        case nil:
            self = .notStarted(byteCount: item.byteCount)
        case .waiting?:
            self = .waiting
        case .transferring(let progress)?:
            self = .transferring(progress: progress)
        case .failed?:
            self = .failed
        case .cancelled?:
            self = .cancelled
        case .complete?:
            self = .complete
        }
    }
}
