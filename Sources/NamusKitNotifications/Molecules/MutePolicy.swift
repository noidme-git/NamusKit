/// Decides what a mute does to a notification it covers, in a muted thread or about a muted person: deliver it as
/// usual, deliver it quietly, or hold it back.
///
/// What muting means is the app's choice, so a ``MuteList`` takes a policy, and the ``Notifier`` and the
/// ``PushContentRewriter`` given the list both follow it. The ``standard`` policy holds the notifications a mute covers
/// back but lets time-sensitive ones through, such as a reminder that's due:
///
/// ```swift
/// let policy = MutePolicy { notification in
///     switch notification.categoryIdentifier {
///     case "mention": .quiet
///     case "check-in": .deliver
///     default: .holdBack
///     }
/// }
/// let mutes = MuteList(store: files, policy: policy)
/// ```
///
/// A mute never silences a critical notification, which is for emergencies: the policy isn't asked about one, and it's
/// always delivered as usual.
///
/// The app and its notification service extension each make their own list, so give both the same policy.
public struct MutePolicy: Sendable {
    /// What a mute does to a notification it covers.
    public enum Effect: Sendable, Hashable, CaseIterable {
        /// Delivered as usual, as if nothing were muted.
        case deliver
        /// Delivered quietly: added to the notification list without a sound, a banner or lighting the screen.
        case quiet
        /// Not delivered while the mute lasts. A push, which only Apple's entitlement can stop, arrives quietly
        /// instead.
        case holdBack
    }

    private let decide: @Sendable (NotificationContent) -> Effect

    /// Creates a policy that decides with `decide`.
    ///
    /// - Parameter decide: What a mute does to a notification with this content, which it covers. It isn't asked
    ///   about critical notifications, which are always delivered. Decide quickly and from the content alone: it runs
    ///   whenever a notification a mute covers is scheduled, arrives in the foreground or comes as a push.
    public init(_ decide: @escaping @Sendable (_ notification: NotificationContent) -> Effect) {
        self.decide = decide
    }

    /// What a mute does to a notification with `content`, which it covers: ``Effect/deliver`` for a critical one, and
    /// otherwise what the policy decides.
    public func effect(on content: NotificationContent) -> Effect {
        content.interruptionLevel == .critical ? .deliver : decide(content)
    }

    /// Delivers time-sensitive notifications as usual, and holds back the rest; critical ones always get through.
    public static let standard = MutePolicy { notification in
        notification.interruptionLevel == .timeSensitive ? .deliver : .holdBack
    }
}

extension NotificationContent {
    /// The content delivered quietly: passive, so it goes to the notification list only, and without a sound. Its
    /// badge still counts.
    var quieted: NotificationContent {
        var content = self
        content.sound = nil
        content.interruptionLevel = .passive
        return content
    }
}
