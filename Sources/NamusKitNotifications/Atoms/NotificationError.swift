import Foundation
import UserNotifications

/// What went wrong with a notification.
public enum NotificationError: Error, Equatable, Sendable {
    /// The system doesn't let the app show notifications, or doesn't let it ask: the person hasn't allowed them, or the
    /// app can't post them here.
    case notAllowed
    /// The trigger can never fire: a repeating interval shorter than a minute, or date components that name no date.
    case invalidTrigger
    /// The notification has nothing to show: no title, subtitle or body.
    case emptyContent
    /// The system failed in a way this kit doesn't recognise. The domain and code say how, as an `NSError` would.
    case unexpected(domain: String, code: Int)
}

extension NotificationError {
    /// The error the system's notification center reported as `error`.
    init(systemError error: any Error) {
        guard let error = error as? UNError else {
            let nsError = error as NSError
            self = .unexpected(domain: nsError.domain, code: nsError.code)
            return
        }
        switch error.code {
        case .notificationsNotAllowed:
            self = .notAllowed
        case .notificationInvalidNoDate:
            self = .invalidTrigger
        case .notificationInvalidNoContent:
            self = .emptyContent
        default:
            self = .unexpected(domain: UNError.errorDomain, code: error.code.rawValue)
        }
    }
}
