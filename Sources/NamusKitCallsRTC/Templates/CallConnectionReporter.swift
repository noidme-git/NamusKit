import NamusKitCalls
import NamusKitCore
import NamusKitRTC

/// Tells a `CallCenter` when each call's media connects and drops, from a ``PeerCallMedia``'s events: the wiring
/// between the two that every app needs.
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
    ///   - media: The media whose events it reads, in a stream of its own.
    ///   - center: The center it reports to.
    ///   - log: Where it writes, under "calls-rtc.reporter".
    public init(media: PeerCallMedia, center: CallCenter, log: Log = .disabled) {
        self.media = media
        self.center = center
        var log = log
        log.category = "calls-rtc.reporter"
        self.log = log
    }

    /// Reports each connection change until the task is cancelled or the media is gone. Each run reads a stream of its
    /// own, so a reporter whose task was cancelled reports again once it runs again.
    public func run() async {
        for await event in await media.events() {
            report(event)
        }
    }

    /// Reports one event, if it's a change of a call's connection.
    func report(_ event: PeerCallMedia.Event) {
        guard case .connectionStateChanged(let state, let callID) = event else { return }
        switch state {
        case .connected:
            log.debug("Reporting call \(redacted: callID) connected")
            center.reportConnected(callID)
        case .disconnected, .failed:
            log.debug("Reporting call \(redacted: callID) lost its connection")
            center.reportConnectionLost(callID)
        case .new, .connecting, .closed:
            break
        }
    }
}
