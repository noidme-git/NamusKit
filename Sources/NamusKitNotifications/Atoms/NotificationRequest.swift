import Foundation

/// A notification as it's scheduled: its identifier, what it shows, and when.
public struct NotificationRequest: Sendable, Hashable, Identifiable {
    /// Identifies the notification: scheduling another with the same identifier replaces it, and removing by it takes
    /// it down.
    public var id: String
    /// What it shows.
    public var content: NotificationContent
    /// When it's delivered.
    public var trigger: NotificationTrigger

    /// Creates a request.
    ///
    /// - Parameters:
    ///   - id: Identifies the notification, so it can be replaced or removed later.
    ///   - content: What it shows.
    ///   - trigger: When it's delivered; at once by default.
    public init(id: String, content: NotificationContent, trigger: NotificationTrigger = .immediately) {
        self.id = id
        self.content = content
        self.trigger = trigger
    }
}

/// A notification the system has delivered: shown as a banner, on the lock screen or in Notification Center.
public struct DeliveredNotification: Sendable, Hashable, Identifiable {
    /// The identifier it was scheduled or pushed with.
    public var id: String
    /// What it shows.
    ///
    /// The system doesn't say which sound a notification has, so content read back from it has
    /// ``NotificationSound/default`` for any sound. User info holds its values as JSON, as
    /// ``NotificationContent/userInfo`` describes: text, numbers and Booleans as themselves, and arrays and objects
    /// with what's in them. Values JSON has no form of, such as dates or data, and a push's `aps` dictionary are left
    /// out.
    public var content: NotificationContent
    /// When it was delivered.
    public var date: Date
    /// Whether it came as a push from a server rather than being scheduled by the app.
    ///
    /// A push's identifier and user info are whatever its sender wrote. Don't trust them as the app's own: check
    /// anything a push asks for against what the app knows before acting on it.
    public var isRemote: Bool

    /// Creates a delivered notification, as a test or a scheduler of your own reports one.
    ///
    /// - Parameters:
    ///   - id: The identifier it was scheduled or pushed with.
    ///   - content: What it shows.
    ///   - date: When it was delivered.
    ///   - isRemote: Whether it came as a push.
    public init(id: String, content: NotificationContent, date: Date, isRemote: Bool = false) {
        self.id = id
        self.content = content
        self.date = date
        self.isRemote = isRemote
    }
}
