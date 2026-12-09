/// How a notification that arrives while the app is in the foreground is shown.
public struct ForegroundPresentation: OptionSet, Sendable, Hashable {
    /// The options as bits.
    public let rawValue: Int

    /// Creates options from their bits.
    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// Shows a banner.
    public static let banner = ForegroundPresentation(rawValue: 1 << 0)
    /// Adds it to Notification Center.
    public static let list = ForegroundPresentation(rawValue: 1 << 1)
    /// Plays its sound.
    public static let sound = ForegroundPresentation(rawValue: 1 << 2)
    /// Sets the app's badge to its number.
    public static let badge = ForegroundPresentation(rawValue: 1 << 3)

    /// A banner, a place in Notification Center, its sound and its badge: as if the app were in the background.
    public static let standard: ForegroundPresentation = [.banner, .list, .sound, .badge]
}

/// Decides how a notification that arrives while the app is in the foreground is shown.
///
/// A ``Notifier`` asks its policy for every such notification, except one in a muted thread, which shows nothing. A
/// common rule shows nothing for the conversation already on screen:
///
/// ```swift
/// let policy = PresentationPolicy { notification in
///     let onScreen = await MainActor.run { chatScreen.threadIdentifier }
///     return notification.content.threadIdentifier == onScreen ? [] : .standard
/// }
/// notifier.setPresentationPolicy(policy)
/// ```
///
/// Decide quickly: the system shows nothing for a notification it gets no answer about in time.
public struct PresentationPolicy: Sendable {
    private let decide: @Sendable (DeliveredNotification) async -> ForegroundPresentation

    /// Creates a policy that decides with `decide`.
    ///
    /// - Parameter decide: How to show a notification that arrives while the app is in the foreground.
    public init(_ decide: @escaping @Sendable (DeliveredNotification) async -> ForegroundPresentation) {
        self.decide = decide
    }

    /// How to show `notification`.
    public func presentation(for notification: DeliveredNotification) async -> ForegroundPresentation {
        await decide(notification)
    }

    /// Shows every notification as if the app were in the background.
    public static let standard = PresentationPolicy { _ in .standard }
}
