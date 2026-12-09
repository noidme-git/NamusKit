import NamusKitUI

extension ImagePlaceholder.Reason {
    /// Why an item's picture isn't showing: hidden while the item is concealed, failed once its download failed, and
    /// empty otherwise, as while it downloads or loads.
    ///
    /// - Parameters:
    ///   - item: The item.
    ///   - transferState: Where its file is, such as ``MediaViewerModel/transferState(of:)`` tells.
    public init(_ item: MediaItem, transferState: TransferState) {
        if item.isConcealed {
            self = .concealed
        } else if transferState == .failed {
            self = .failed
        } else {
            self = .empty
        }
    }
}
