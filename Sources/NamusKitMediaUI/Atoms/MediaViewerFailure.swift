import Foundation

/// Something a ``MediaViewerModel`` couldn't do that the person asked for, for the screen to tell them.
///
/// The model keeps its latest failure in ``MediaViewerModel/failure`` until the screen dismisses it with
/// ``MediaViewerModel/dismissFailure()``. The error is what the app's ``MediaService`` threw: its description may hold
/// details that aren't for the person to read, so word the message from the operation and the error's case. A download
/// the viewer started by itself leaves no failure when it fails: the item shows its failed state, with the download to
/// try again.
public struct MediaViewerFailure: Sendable, Identifiable, Equatable {
    /// The failure's identifier, new for each failure, so the same failure twice shows twice.
    public let id: UUID
    /// What didn't happen.
    public let operation: MediaAction
    /// The item it didn't happen to.
    public let itemID: MediaItem.ID
    /// Why.
    public let error: any Error

    /// Creates a failure with a new identifier, as the model does, or for a preview of the screen that tells it.
    ///
    /// ```swift
    /// MediaViewerFailure(operation: .save, itemID: "photo-1", error: CocoaError(.fileWriteNoPermission))
    /// ```
    ///
    /// - Parameters:
    ///   - operation: What didn't happen.
    ///   - itemID: The item it didn't happen to.
    ///   - error: Why.
    public init(operation: MediaAction, itemID: MediaItem.ID, error: any Error) {
        id = UUID()
        self.operation = operation
        self.itemID = itemID
        self.error = error
    }

    /// Whether two values are the same failure.
    public static func == (lhs: MediaViewerFailure, rhs: MediaViewerFailure) -> Bool {
        lhs.id == rhs.id && lhs.operation == rhs.operation && lhs.itemID == rhs.itemID
    }
}
