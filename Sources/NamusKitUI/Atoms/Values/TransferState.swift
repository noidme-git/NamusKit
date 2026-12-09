/// Where a file is on its way up or down: a photo being sent, a video waiting to download, a document that failed.
///
/// The app's transfer code reports it; the kit shows it over the file, with the action that fits, such as download,
/// cancel or try again. Progress is a fraction the app worked out, never a guess of the kit's.
///
/// ```swift
/// let state: TransferState = .transferring(progress: Double(received) / Double(total))
/// ```
public enum TransferState: Sendable, Hashable {
    /// Not started yet, such as a download the person hasn't asked for, with its size in bytes when the app knows it.
    case notStarted(byteCount: Int?)
    /// Asked for, and waiting its turn or for a connection.
    case waiting
    /// On its way, `progress` from 0 to 1 when the app knows how far, or nil while it doesn't.
    case transferring(progress: Double?)
    /// It stopped with an error; the person can try again.
    case failed
    /// Someone stopped it: the person viewing, or a sender who stopped sending.
    case cancelled
    /// Arrived, or sent in full.
    case complete

    /// The state the views show: the progress kept inside 0 to 1 (an unknown one for a progress that isn't a number),
    /// and an unknown size for a negative one; the state itself otherwise.
    var resolved: TransferState {
        switch self {
        case .transferring(let progress?):
            return .transferring(progress: progress.shownFraction)
        case .notStarted(let byteCount?) where byteCount < 0:
            return .notStarted(byteCount: nil)
        default:
            return self
        }
    }
}
