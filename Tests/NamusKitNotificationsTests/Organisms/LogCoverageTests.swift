import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Synchronization
import Testing
import UserNotifications
@testable import NamusKitNotifications

/// Every operation in this kit that schedules, changes state, decides or fails writes to the log it's given: at the
/// level docs/KITS.md sets, under its type's category, and never with a notification's text, an identifier the app
/// chose, a thread, a category or a device token.
///
/// Each test uses identifiers, threads and text that the messages must not show, and checks that they don't. The
/// tests drive the notifier, the mute list, the push registration and the push rewriter, so they sit with the
/// organisms. ``SystemNotificationScheduler`` needs the app's notification center, which a test process doesn't have,
/// so its few lines are left to the app.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let date = TestDate()

    /// The log every type is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    /// Text the messages must never show: the notifications' words, the identifiers, threads and people the tests use,
    /// the category's identifier and the device token.
    let personal = [
        "Sam", "Lunch", "Secret", "Muted plans", "message", "chat-", "person-", "push-", "0001abcdef7f80ff", "reply"
    ]

    /// The token a redacted identifier is written as.
    func token(_ identifier: String) -> String {
        redactor.redact(identifier)
    }

    func makeScheduler() -> InMemoryNotificationScheduler {
        InMemoryNotificationScheduler(authorization: .authorized, now: date.clock)
    }

    // MARK: The notifier

    @Test func aNotifierLogsPermissionCategoriesHandlersAndPolicy() async throws {
        let scheduler = makeScheduler()
        let notifier = Notifier(scheduler: scheduler, now: date.clock, log: log)
        _ = try await notifier.requestAuthorization()
        scheduler.failure = .unexpected(domain: "UNErrorDomain", code: 99)
        await #expect(throws: NotificationError.self) { try await notifier.requestAuthorization() }
        await notifier.setCategories([.message])
        await notifier.setCategories([.message])
        notifier.setHandlers([NotificationHandler(category: "message") { _ in }])
        notifier.setPresentationPolicy(.standard)

        #expect(sink.entries.map(Written.init) == [
            Written(.info, "notifications", "Asking to show notifications"),
            Written(.notice, "notifications", "Notification permission after asking: authorized"),
            Written(.info, "notifications", "Asking to show notifications"),
            Written(
                .error,
                "notifications",
                "Couldn't ask to show notifications: NotificationError.unexpected UNErrorDomain 99"
            ),
            Written(.info, "notifications", "Set 1 notification categories"),
            Written(.debug, "notifications", "Kept the 1 notification categories: they haven't changed"),
            Written(.info, "notifications", "Set the handlers of 1 categories"),
            Written(.notice, "notifications", "Changed how notifications arriving in the foreground are shown")
        ])
        expectNothingPersonal()
    }

    @Test func aNotifierLogsWhatItSchedulesHoldsBackAndRefuses() async throws {
        let scheduler = makeScheduler()
        let mutes = MuteList(store: InMemoryFileStore(), now: date.clock)
        let notifier = Notifier(scheduler: scheduler, mutes: mutes, now: date.clock, log: log)
        try mutes.mute("chat-9")

        try await notifier.schedule(.message("Secret plans"), id: "message-4242")
        try await notifier.schedule(.message("Muted plans", thread: "chat-9"), id: "message-4343")
        await #expect(throws: NotificationError.emptyContent) {
            try await notifier.schedule(NotificationContent(threadIdentifier: "chat-7"), id: "message-1")
        }
        scheduler.failure = .notAllowed
        await #expect(throws: NotificationError.notAllowed) {
            try await notifier.schedule(.message(), id: "message-2")
        }

        let category = "notifications"
        #expect(sink.entries.map(Written.init) == [
            Written(.info, category, "Scheduled \(token("message-4242")): scheduled"),
            Written(.debug, category, "Held back \(token("message-4343")): a mute covers it when it arrives"),
            Written(.warning, category, "Didn't schedule \(token("message-1")): NotificationError.emptyContent"),
            Written(.error, category, "Couldn't schedule \(token("message-2")): NotificationError.notAllowed")
        ])
        expectNothingPersonal()
    }

    @Test func aNotifierLogsWhatItSchedulesQuietly() async throws {
        let mutes = MuteList(store: InMemoryFileStore(), policy: MutePolicy { _ in .quiet }, now: date.clock)
        let notifier = Notifier(scheduler: makeScheduler(), mutes: mutes, now: date.clock, log: log)
        try mutes.mute("chat-9")

        #expect(try await notifier.schedule(.message(thread: "chat-9"), id: "message-1") == .scheduledQuietly)

        let id = token("message-1")
        #expect(sink.entries.map(Written.init) == [
            Written(.debug, "notifications", "Scheduling \(id) quietly: a mute covers it when it arrives"),
            Written(.info, "notifications", "Scheduled \(id): scheduledQuietly")
        ])
        expectNothingPersonal()
    }

    @Test func aNotifierLogsWhatWaitsForAnEarlierOneAndWhatItTakesDown() async throws {
        let scheduler = TestScheduler(isHolding: true)
        let notifier = Notifier(scheduler: scheduler, log: log)
        let first = Task { try await notifier.schedule(.message("One"), id: "message-1") }
        await scheduler.waitForHeldAdditions(1)
        let second = Task { try await notifier.schedule(.message("Two"), id: "message-1") }
        #expect(await sink.waitForQueuedAdditions(1))
        await notifier.remove(["message-1"])
        scheduler.letAdditionsThrough()
        _ = try await first.value
        _ = try await second.value

        let id = token("message-1")
        expectEntry(.debug, "notifications", "Waiting for an earlier \(id) to reach the system first")
        expectEntry(.info, "notifications", "Removed 1 notification(s)")
        expectEntry(.notice, "notifications", "Took down \(id): it was removed while it was being scheduled")
        expectNothingPersonal()
    }

    @Test func aNotifierLogsWhatItRemovesReadsAndBadges() async throws {
        let scheduler = makeScheduler()
        let notifier = Notifier(scheduler: scheduler, now: date.clock)
        try await notifier.schedule(.message(), id: "message-1")
        try await notifier.schedule(.message(), id: "message-2")
        try await notifier.schedule(.message(), id: "message-3", trigger: .after(.seconds(60)))
        let logged = Notifier(scheduler: scheduler, now: date.clock, log: log)

        await logged.remove([])
        await logged.remove(["message-1"])
        _ = await logged.pendingRequests()
        _ = await logged.deliveredNotifications()
        await logged.removeDelivered(inThread: "chat-7")
        try await logged.setBadgeCount(3)
        scheduler.failure = .notAllowed
        await #expect(throws: NotificationError.notAllowed) { try await logged.setBadgeCount(-2) }
        await logged.removeAll()

        let category = "notifications"
        #expect(sink.entries.map(Written.init) == [
            Written(.info, category, "Removed 1 notification(s)"),
            Written(.debug, category, "Read 1 pending notification(s)"),
            Written(.debug, category, "Read 1 delivered notification(s)"),
            Written(.info, category, "Removed 1 delivered notification(s) from \(token("chat-7"))"),
            Written(.debug, category, "Set the badge to 3"),
            Written(.error, category, "Couldn't set the badge to 0: NotificationError.notAllowed"),
            Written(.info, category, "Removed every notification")
        ])
        expectNothingPersonal()
    }

    @Test func aNotifierLogsBothStepsOfADataWipe() async throws {
        let notifier = Notifier(scheduler: makeScheduler(), now: date.clock, log: log)
        var registry = Registry()
        notifier.register(into: &registry)
        // Between the notifier's two steps, as while the rest of the app's data is erased.
        registry.add(DataWipe.Step("schedule", phase: .erase) {
            try await notifier.schedule(.message(), id: "message-1")
        })

        let report = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
            .run()
        #expect(report.isComplete)

        let category = "notifications"
        #expect(sink.entries.map(Written.init) == [
            Written(.info, category, "Removed every notification"),
            Written(.debug, category, "Set the badge to 0"),
            Written(.info, category, "Holding back new notifications until the data wipe finishes"),
            Written(.debug, category, "Held back \(token("message-1")): the app's data is being wiped"),
            Written(.info, category, "Removed every notification"),
            Written(.debug, category, "Set the badge to 0"),
            Written(.info, category, "Showing new notifications again: the data wipe finished")
        ])
        expectNothingPersonal()
    }

    @Test func aDataWipeNotesABadgeItCantRemoveWithoutAnError() async throws {
        let scheduler = makeScheduler()
        let notifier = Notifier(scheduler: scheduler, now: date.clock, log: log)
        var registry = Registry()
        notifier.register(into: &registry)
        // As in an app the person hasn't let show badges.
        scheduler.failure = .notAllowed

        let report = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
            .run()
        #expect(report.isComplete)

        let category = "notifications"
        let leftAlone = "Left the badge as it was for the data wipe: NotificationError.notAllowed"
        #expect(sink.entries.map(Written.init) == [
            Written(.info, category, "Removed every notification"),
            Written(.notice, category, leftAlone),
            Written(.info, category, "Holding back new notifications until the data wipe finishes"),
            Written(.info, category, "Removed every notification"),
            Written(.notice, category, leftAlone),
            Written(.info, category, "Showing new notifications again: the data wipe finished")
        ])
        expectNothingPersonal()
    }

    // MARK: Events and the foreground

    @Test func aNotifierLogsHowItShowsWhatArrivesInTheForeground() async throws {
        let scheduler = makeScheduler()
        let holding = MuteList(store: InMemoryFileStore(), now: date.clock)
        let quieting = MuteList(store: InMemoryFileStore(), policy: MutePolicy { _ in .quiet }, now: date.clock)
        try holding.mute("chat-9")
        try quieting.mute("chat-9")
        let shown = DeliveredNotification(id: "message-1", content: .message(), date: date.now)
        let muted = DeliveredNotification(id: "message-2", content: .message(thread: "chat-9"), date: date.now)

        let notifier = Notifier(scheduler: scheduler, mutes: holding, log: log)
        #expect(await scheduler.present(shown) == .standard)
        #expect(await scheduler.present(muted) == [])
        let quiet = Notifier(scheduler: scheduler, mutes: quieting, log: log)
        #expect(await scheduler.present(muted) == [.list, .badge])

        let category = "notifications"
        #expect(sink.entries.map(Written.init) == [
            Written(.debug, category, "Showed \(token("message-1")) in the foreground as the policy decided"),
            Written(.debug, category, "Showed nothing for \(token("message-2")): a mute covers it"),
            Written(.debug, category, "Showed \(token("message-2")) quietly: a mute covers it")
        ])
        expectNothingPersonal()
        withExtendedLifetime((notifier, quiet)) {}
    }

    @Test func aNotifierLogsEachEventThePersonCauses() async throws {
        let clock = ManualClock()
        let scheduler = makeScheduler()
        let notifier = Notifier(scheduler: scheduler, clock: clock, now: date.clock, log: log)
        try await notifier.schedule(.message(), id: "message-1")
        try await notifier.schedule(.message(), id: "message-2")
        let recorder = EventRecorder.recording(notifier)
        #expect(await scheduler.open("message-1"))
        recorder.stop()

        let (never, keepWaiting) = AsyncStream<Void>.makeStream()
        notifier.setHandlers([
            NotificationHandler(category: "message") { _ in
                for await _ in never {}
                _ = keepWaiting
            }
        ])
        let response = Task { await scheduler.chooseAction("reply", on: "message-2", text: "Lunch at one?") }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(25))
        #expect(await response.value)

        let category = "notifications"
        expectEntry(.info, category, "Received an event: opened")
        expectEntry(.info, category, "Received an event: text action, for its category's handler")
        expectEntry(
            .warning,
            category,
            "Told the system an event was handled: the time limit ran out before the app was done"
        )
        expectNothingPersonal()
        withExtendedLifetime(notifier) {}
    }

    @Test func anEventArrivingAfterTheNotifierFinishedIsDropped() async {
        var log = self.log
        log.category = "notifications"
        let responder = Responder(
            channel: EventChannel(),
            mutes: nil,
            policy: .standard,
            timeLimit: .seconds(25),
            stopwatch: Stopwatch(ManualClock()),
            log: log
        )
        responder.finish()
        await responder.handle(.dismissed(DeliveredNotification(id: "message-1", content: .message(), date: date.now)))

        #expect(sink.entries.map(Written.init) == [
            Written(.error, "notifications", "Dropped an event: dismissed, as the notifier is gone")
        ])
        expectNothingPersonal()
    }

    // MARK: What doesn't log

    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitNotifications")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /notifications(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under. A notifier's responder writes under the
    /// notifier's category. ``SystemNotificationScheduler`` needs the app's notification center, so it isn't driven
    /// here.
    static let categories: [String: String] = [
        "Notifier": "notifications",
        "MuteList": "notifications.mutes",
        "PushRegistration": "notifications.push-registration",
        "PushContentRewriter": "notifications.push-content",
        "PushPassBook": "notifications.push-passes",
        "PushRelayClient": "notifications.push-relay",
        "PushSender": "notifications.push-sender",
        "SystemNotificationScheduler": "notifications.system"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "DeliveredNotification": "A value: the notifier logs it by its redacted identifier.",
        "ForegroundPresentation": "A value: the notifier's responder logs how it showed a notification.",
        "InMemoryNotificationScheduler": "A stand-in for tests and previews: like NamusKitTesting's fakes, it doesn't "
            + "log, and the notifier using it logs every call.",
        "MuteLength": "A value: how long a mute lasts, which the mute list logs as it mutes.",
        "MutePolicy": "A policy: pure decisions, which the mute list logs as it applies them.",
        "NotificationAction": "A value: part of a category, which the notifier counts when it sets them.",
        "NotificationAuthorization": "A value: the notifier logs the person's answer.",
        "NotificationCategory": "A value: the notifier counts the categories it sets.",
        "NotificationContent": "A value whose text is personal: never logged.",
        "NotificationError": "A value: the error this kit throws, which its callers log by its case and safe details.",
        "NotificationEvent": "A value: the notifier's responder logs each event by its kind.",
        "NotificationEvents": "A sequence: the notifier's responder logs each event it puts into it.",
        "NotificationHandler": "A value: the notifier logs the handlers it sets and the events it hands them.",
        "NotificationRequest": "A value: the notifier logs it by its redacted identifier.",
        "NotificationScheduler": "A protocol: the notifier logs every call it makes, and the system scheduler what "
            + "only it sees.",
        "NotificationSchedulerDelegate": "A protocol: the notifier's responder, which implements it, logs.",
        "NotificationSound": "A value: part of a notification's content.",
        "NotificationTrigger": "A value: the notifier logs a trigger it refuses as the error it throws.",
        "PassAudience": "A value whose bytes stand for a person: never logged.",
        "PassPolicy": "A policy: the pass book logs what it makes and sends by it.",
        "PresentationPolicy": "A policy: the notifier logs it being replaced, and its responder what it decided.",
        "PushClasses": "A value: the classes a pass allows, which the pass book doesn't log.",
        "PushPass": "A value that carries the device's sealed tokens: never logged; the pass book counts them.",
        "PushRelayConfiguration": "A value: the push relay client logs what comes of the requests it sends by it.",
        "PushServerKey": "A value: a public key, which the push relay client logs only as moving to the next one.",
        "PushTemplate": "A value the app names: the push sender logs its classes, never its name.",
        "SchedulingOutcome": "A value: the notifier logs it with each notification it schedules."
    ]
}
