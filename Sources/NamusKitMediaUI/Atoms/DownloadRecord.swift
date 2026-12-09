/// A download a ``MediaViewerModel`` started, and where it is.
struct DownloadRecord: Sendable, Equatable {
    /// Where a download is.
    enum Phase: Sendable, Equatable {
        /// Started, with nothing arrived yet.
        case waiting
        /// Arriving: `progress` from 0 to 1.
        case transferring(progress: Double)
        /// It failed; the person can try again.
        case failed
        /// The person cancelled it.
        case cancelled
        /// The file is on the device.
        case complete
    }

    /// Where it is.
    var phase: Phase
    /// Which download this is, counted across the viewer's downloads: the end of an earlier one is ignored.
    let run: Int
    /// Whether the viewer started it by itself, as its download policy allowed, rather than at the person's tap.
    let isAutomatic: Bool

    /// Whether it's under way.
    var isRunning: Bool {
        switch phase {
        case .waiting, .transferring: true
        case .failed, .cancelled, .complete: false
        }
    }

    /// The phase's name, for logs.
    var logName: String {
        switch phase {
        case .waiting: "waiting"
        case .transferring: "transferring"
        case .failed: "failed"
        case .cancelled: "cancelled"
        case .complete: "complete"
        }
    }
}
