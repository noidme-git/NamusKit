import NamusKitNotifications
import NamusKitUI

/// The notification permission, read and asked for through NamusKitNotifications' `Notifier`.
///
/// ```swift
/// let notifier = Notifier(scheduler: SystemNotificationScheduler(log: log), log: log)
/// let notifications = NotificationPermissionSource(notifier: notifier)
/// ```
///
/// Quiet, provisional notifications read as ``PermissionStatus/limited``, and the system can still ask for them in
/// full. The notifier writes the ask and the answer to its own log, under "notifications".
public struct NotificationPermissionSource: PermissionSource {
    /// ``Permission/notifications``.
    public var permission: Permission { .notifications }

    private let notifier: Notifier
    private let options: NotificationAuthorization.Options

    /// Creates the source.
    ///
    /// - Parameters:
    ///   - notifier: The app's notifier.
    ///   - options: What to ask for: alerts, sounds and badges by default. Asking for
    ///     `NotificationAuthorization.Options.provisional` shows no prompt, and the notifications arrive quietly.
    public init(notifier: Notifier, options: NotificationAuthorization.Options = .standard) {
        self.notifier = notifier
        self.options = options
    }

    /// Whether the person lets the app show notifications now.
    public var status: PermissionStatus {
        get async {
            PermissionStatus(await notifier.authorization)
        }
    }

    /// Asks the person to let the app show notifications, unless they've decided already.
    ///
    /// - Throws: `NotificationError.notAllowed` when the app can't ask here.
    public func request() async throws -> PermissionStatus {
        PermissionStatus(try await notifier.requestAuthorization(options))
    }
}
