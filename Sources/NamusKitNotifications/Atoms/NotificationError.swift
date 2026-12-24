import Foundation
import NamusKitCore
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
    /// There's no device token a push pass can carry: none handed in yet, or none in the form a pass takes.
    case noPushToken
    /// The install key that push passes carry couldn't be read or made now, as before the device's first unlock.
    case installKeyUnavailable
    /// The audience's passes were revoked: make a new audience for whoever is given a pass now.
    case audienceRevoked
    /// A push pass couldn't be sealed, which isn't expected.
    case sealingFailed
    /// The push relay hasn't taken everything leaving it asks: it couldn't be reached, asked for a wait, or refused
    /// it. Try again later, as a pending data wipe's resume does.
    case withdrawalUnfinished
    /// The pass book has begun leaving the push relay in a data wipe, in this launch or in one before whose wipe hasn't
    /// finished, so it makes no pass again: a pass made now would count on the relay, and nothing could revoke it once
    /// the wipe erases the install key. After the wipe, the app's next book makes passes again.
    case withdrawn
    /// The system failed in a way this kit doesn't recognise. The domain and code say how, as an `NSError` would.
    case unexpected(domain: String, code: Int)
}

extension NotificationError: LoggableError {
    /// The case, and for an error the kit doesn't recognise, the system's domain and code.
    public var logDescription: String {
        switch self {
        case .notAllowed: "NotificationError.notAllowed"
        case .invalidTrigger: "NotificationError.invalidTrigger"
        case .emptyContent: "NotificationError.emptyContent"
        case .noPushToken: "NotificationError.noPushToken"
        case .installKeyUnavailable: "NotificationError.installKeyUnavailable"
        case .audienceRevoked: "NotificationError.audienceRevoked"
        case .sealingFailed: "NotificationError.sealingFailed"
        case .withdrawalUnfinished: "NotificationError.withdrawalUnfinished"
        case .withdrawn: "NotificationError.withdrawn"
        case .unexpected(let domain, let code): "NotificationError.unexpected \(domain) \(code)"
        }
    }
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
