import NamusKitCalls
import NamusKitCore
import NamusKitRTC

/// Tells a `CallCenter` when each call's media connects and drops, from a ``PeerCallMedia``'s connection changes: the
/// wiring between the two that every app needs.
///
/// ```swift
/// let reporter = CallConnectionReporter(media: media, center: center, log: log)
/// Task { await reporter.run() }
/// ```
///
/// A call's media that connects is reported connected; one that's disconnected or failed is reported lost, and the
/// center gives it its reconnect time. It logs under "calls-rtc.reporter".
@MainActor
public struct CallConnectionReporter {
    private let media: PeerCallMedia
    private let center: CallCenter
    private let log: Log

    /// Creates a reporter.
    ///
    /// - Parameters:
    ///   - media: The media whose connection changes it reads. It reads them alone.
    ///   - center: The center it reports to.
    ///   - log: Where it writes, under "calls-rtc.reporter".
    public init(media: PeerCallMedia, center: CallCenter, log: Log = .disabled) {
        self.media = media
        self.center = center
        var log = log
        log.category = "calls-rtc.reporter"
        self.log = log
    }

    /// Reports each change until the task is cancelled or the media is gone.
    public func run() async {
        for await change in media.connectionChanges {
            report(change)
        }
    }

    /// Reports one change.
    func report(_ change: PeerCallMedia.ConnectionChange) {
        switch change.state {
        case .connected:
            log.debug("Reporting call \(redacted: change.callID) connected")
            center.reportConnected(change.callID)
        case .disconnected, .failed:
            log.debug("Reporting call \(redacted: change.callID) lost its connection")
            center.reportConnectionLost(change.callID)
        case .new, .connecting, .closed:
            break
        }
    }
}
