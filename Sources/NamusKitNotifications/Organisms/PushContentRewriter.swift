import Foundation
import NamusKitCore
import Synchronization
import UserNotifications

/// Lets a notification service extension rewrite a push before it's shown, and hands the system the result exactly
/// once.
///
/// ```swift
/// final class NotificationService: UNNotificationServiceExtension {
///     private let rewriter = PushContentRewriter(mutes: MuteList(store: sharedFiles)) { push in
///         guard case .string(let sealed)? = push.content.userInfo["sealed"] else { return nil }
///         var content = push.content
///         content.body = try await inbox.openMessage(sealedAs: sealed)
///         return content
///     }
///
///     override func didReceive(
///         _ request: UNNotificationRequest,
///         withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
///     ) {
///         rewriter.rewrite(request, contentHandler: contentHandler)
///     }
///
///     override func serviceExtensionTimeWillExpire() {
///         rewriter.deliverUnchanged()
///     }
/// }
/// ```
///
/// Only what your code changes is changed: what it leaves alone, including what this kit can't read, such as the
/// push's own sound or its `aps` dictionary, stays as the push had it. When your code returns nil or
/// throws, the push shows as it came. When the system's time runs out first, about 30 seconds after the push arrived,
/// the push shows as it came, and what your code returns later is ignored.
///
/// Given a ``MuteList``, a push in a muted thread is delivered as the list's ``MutePolicy`` decides: as usual, or
/// quietly, without a sound, to the notification list only. A push the policy holds back arrives quietly too: an
/// extension can't stop a push from being shown without an entitlement from Apple. The policy never silences a
/// critical push, and by default lets a time-sensitive one through. Give the extension's list the same store and
/// policy as the app's.
public final class PushContentRewriter: Sendable {
    private let rewriting: @Sendable (NotificationRequest) async throws -> NotificationContent?
    private let mutes: MuteList?
    private let log: Log
    private let state = Mutex(State())

    private struct State {
        var sessions: [Int: Session] = [:]
        var nextSession = 0
    }

    /// Creates a rewriter.
    ///
    /// - Parameters:
    ///   - mutes: The threads the person has muted, and what a mute does to their pushes; nil for none.
    ///   - log: Where the rewriter notes failures and timeouts, never any text from a push.
    ///   - rewrite: Your change to a push: given the push as it came, it returns the content to show instead, or nil
    ///     to show it as it came.
    public init(
        mutes: MuteList? = nil,
        log: Log = .disabled,
        rewrite: @escaping @Sendable (_ push: NotificationRequest) async throws -> NotificationContent?
    ) {
        var log = log
        log.category = "push-content"
        self.rewriting = rewrite
        self.mutes = mutes
        self.log = log
    }

    /// Rewrites a push and gives the result to `contentHandler`, once. Call it from the extension's
    /// `didReceive(_:withContentHandler:)`.
    public func rewrite(_ request: UNNotificationRequest, contentHandler: @escaping (UNNotificationContent) -> Void) {
        begin(request, contentHandler: contentHandler)
    }

    /// Delivers every push still being rewritten as it came, quietly when its thread is muted. Call it from the
    /// extension's `serviceExtensionTimeWillExpire()`.
    public func deliverUnchanged() {
        let expiring = state.withLock { state in
            defer { state.sessions = [:] }
            return Array(state.sessions.values)
        }
        for session in expiring {
            session.expire()
        }
        if !expiring.isEmpty {
            log.notice("Showed \(expiring.count) pushes as they came: the time to change them ran out")
        }
    }

    /// Starts rewriting a push, and returns the task doing it.
    @discardableResult
    func begin(
        _ request: UNNotificationRequest,
        contentHandler: @escaping (UNNotificationContent) -> Void
    ) -> Task<Void, Never> {
        let push = NotificationRequest(id: request.identifier, content: NotificationContent(request.content))
        let session = Session(
            original: SystemObject(request.content),
            snapshot: push.content,
            handler: SystemCallback(contentHandler),
            mutes: mutes
        )
        let number = state.withLock { state in
            defer { state.nextSession += 1 }
            state.sessions[state.nextSession] = session
            return state.nextSession
        }
        let task = Task { [rewriting, log] in
            let changed: NotificationContent?
            do {
                changed = try await rewriting(push)
            } catch {
                log.warning("Showed a push as it came: changing it failed with \(error)")
                changed = nil
            }
            session.finish(with: changed)
            self.state.withLock { _ = $0.sessions.removeValue(forKey: number) }
        }
        session.setTask(task)
        return task
    }
}

/// One push being changed: it hands the system the result once, whichever comes first of the change and the time
/// running out.
private final class Session: Sendable {
    private let original: SystemObject<UNNotificationContent>
    private let snapshot: NotificationContent
    private let handler: Mutex<SystemCallback<UNNotificationContent>?>
    private let task = Mutex<Task<Void, Never>?>(nil)
    private let mutes: MuteList?

    init(
        original: SystemObject<UNNotificationContent>,
        snapshot: NotificationContent,
        handler: SystemCallback<UNNotificationContent>,
        mutes: MuteList?
    ) {
        self.original = original
        self.snapshot = snapshot
        self.handler = Mutex(handler)
        self.mutes = mutes
    }

    func setTask(_ task: Task<Void, Never>) {
        self.task.withLock { $0 = task }
    }

    /// Shows the push as it came, and stops the change.
    func expire() {
        task.withLock { $0 }?.cancel()
        finish(with: nil)
    }

    /// Hands the system `changed`, or the push as it came for nil, unless it was handed something already.
    func finish(with changed: NotificationContent?) {
        let handler = handler.withLock { handler in
            defer { handler = nil }
            return handler
        }
        handler?.call(content(showing: changed ?? snapshot))
    }

    /// The push's content showing `shown`: quietly when a mute on its thread doesn't let it through as usual, and as
    /// it came when nothing changed.
    private func content(showing shown: NotificationContent) -> UNNotificationContent {
        var shown = shown
        if let mutes, mutes.effect(on: shown) != .deliver {
            // Quiet, or held back: an extension can't hold a push back, so it arrives quietly.
            shown = shown.quieted
        }
        guard shown != snapshot,
              let content = original.object.mutableCopy() as? UNMutableNotificationContent else {
            return original.object
        }
        content.apply(shown, changedFrom: snapshot)
        return content
    }
}
