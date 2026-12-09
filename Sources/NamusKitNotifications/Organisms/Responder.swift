import NamusKitCore
import Synchronization

/// The notifier's side of the scheduler: it decides how notifications arriving in the foreground are shown, and
/// passes the person's responses to the notifier's events, waiting until the app has handled each.
final class Responder: NotificationSchedulerDelegate {
    private let channel: EventChannel
    private let mutes: MuteList?
    private let policy: Mutex<PresentationPolicy>
    private let handlers = Mutex<[String: NotificationHandler]>([:])
    private let timeLimit: Duration
    /// The notifier's clock: the time limit is waited for on it.
    private let stopwatch: Stopwatch
    private let log: Log

    init(
        channel: EventChannel,
        mutes: MuteList?,
        policy: PresentationPolicy,
        timeLimit: Duration,
        stopwatch: Stopwatch,
        log: Log
    ) {
        self.channel = channel
        self.mutes = mutes
        self.policy = Mutex(policy)
        self.timeLimit = timeLimit
        self.stopwatch = stopwatch
        self.log = log
    }

    func setPolicy(_ policy: PresentationPolicy) {
        self.policy.withLock { $0 = policy }
    }

    func setHandlers(_ handlers: [NotificationHandler]) {
        let byCategory = Dictionary(handlers.map { ($0.id, $0) }) { _, last in last }
        self.handlers.withLock { $0 = byCategory }
    }

    /// Ends the events: a loop over them finishes once it has had those already waiting.
    func finish() {
        channel.finish()
    }

    func presentation(for notification: DeliveredNotification) async -> ForegroundPresentation {
        let effect = mutes?.effect(on: notification.content) ?? .deliver
        if effect == .holdBack {
            log.debug("Showed nothing for \(redacted: notification.id): its thread is muted")
            return []
        }
        let policy = self.policy.withLock { $0 }
        let presentation = await policy.presentation(for: notification)
        guard effect == .quiet else {
            log.debug("Showed \(redacted: notification.id) in the foreground as the policy decided")
            return presentation
        }
        // Quiet: in the notification list, counted in the badge, but without a banner or a sound.
        log.debug("Showed \(redacted: notification.id) quietly: its thread is muted")
        return presentation.intersection([.list, .badge])
    }

    func handle(_ event: NotificationEvent) async {
        let handling = EventHandling()
        if let handler = handler(for: event) {
            log.info("Received an event: \(public: event.kind), for its category's handler")
            Task {
                await handler.handle(event)
                handling.finish()
            }
        } else if channel.send(EventDelivery(event: event, handling: handling)) {
            log.info("Received an event: \(public: event.kind)")
        } else {
            // What the person did is lost, a failure as in the system scheduler when nothing handles it: an app keeps
            // its notifier for as long as it runs.
            log.error("Dropped an event: \(public: event.kind), as the notifier is gone")
            return
        }
        let timer = Task { [stopwatch, timeLimit, log] in
            do {
                try await stopwatch.sleep(for: timeLimit)
            } catch {
                return
            }
            // Noted as the timer takes the finish, so it's in the log before the wait below returns.
            handling.finish {
                log.warning("Told the system an event was handled: the time limit ran out before the app was done")
            }
        }
        await handling.wait()
        timer.cancel()
    }

    /// The handler for the category of the notification `event` is about, if it has one.
    private func handler(for event: NotificationEvent) -> NotificationHandler? {
        guard let category = event.notification?.content.categoryIdentifier else { return nil }
        return handlers.withLock { $0[category] }
    }
}
