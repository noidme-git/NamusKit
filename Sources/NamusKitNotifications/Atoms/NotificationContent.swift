import Foundation
import NamusKitCore
import NamusKitWire

/// What a notification shows and how it behaves: its text, sound and badge, the thread it's grouped in and who it's
/// about, the category whose actions it offers, and the values the app reads back when the person responds.
///
/// ```swift
/// var content = NotificationContent(title: "Sam", body: "Lunch?")
/// content.threadIdentifier = "chat-7"
/// content.person = sam
/// content.categoryIdentifier = "message"
/// content.userInfo = ["chat": "7", "unread": 3, "mentions": ["ada", "sam"]]
/// ```
///
/// The system keeps every field with the notification and shows the text on the lock screen, so never put secrets in
/// it, and keep personal data out of the identifiers and the user info.
public struct NotificationContent: Sendable, Hashable {
    /// How strongly a notification asks for the person's attention.
    public enum InterruptionLevel: Sendable, Hashable, CaseIterable {
        /// Added to the notification list quietly: it doesn't light the screen or play a sound.
        case passive
        /// Lights the screen and plays its sound. The usual level.
        case active
        /// Like ``active``, and it breaks through Focus and the scheduled summary. The app needs the Time Sensitive
        /// Notifications capability.
        case timeSensitive
        /// Breaks through Focus and the mute switch, for emergencies only. The app needs Apple's critical alerts
        /// entitlement, and the person's permission (``NotificationAuthorization/Options/criticalAlert``).
        case critical
    }

    /// The first line, in bold: who or what it's from, such as a person's name.
    public var title: String
    /// A line under the title, such as a group's name. Empty for none.
    public var subtitle: String
    /// The message itself.
    public var body: String
    /// The sound it plays when it's delivered, or nil for none.
    public var sound: NotificationSound?
    /// The number the app's icon shows once it's delivered: 0 removes the badge, and nil leaves the badge as it is.
    public var badge: Int?
    /// Groups notifications into one stack, such as one stack per conversation. Nil groups it with the app's other
    /// notifications that have none.
    ///
    /// A ``MuteList`` mutes notifications by this identifier.
    public var threadIdentifier: String?
    /// Who the notification is about, by the app's identifier for them, whatever its thread: such as the other person
    /// in a one-to-one conversation, in every thread of it. Nil for no one.
    ///
    /// A ``MuteList`` mutes notifications by who they're about as well as by their thread, so a mute on someone covers
    /// every notification about them. The system keeps it in the user info under the key `"notifications.person"`,
    /// where a push's payload can name someone too, beside `aps`. That key is this property's: ``userInfo`` never
    /// holds it.
    public var person: PersonID?
    /// The ``NotificationCategory`` whose actions the notification offers, by its identifier, or nil for none.
    public var categoryIdentifier: String?
    /// Values the app reads back when the person responds, such as the identifier of the conversation to open: any
    /// JSON values, as a push's payload carries.
    ///
    /// The system keeps them as a property list, which has no null: a `null` value, in an array or an object too, is
    /// left out. A push's `aps` dictionary, which belongs to the system, isn't read into it.
    public var userInfo: [String: JSONValue]
    /// How strongly it asks for attention.
    public var interruptionLevel: InterruptionLevel
    /// How the system ranks it in a notification summary, from 0 (least relevant) to 1 (most).
    public var relevanceScore: Double

    /// Creates content.
    ///
    /// - Parameters:
    ///   - title: The first line, in bold.
    ///   - subtitle: A line under the title; empty for none.
    ///   - body: The message itself.
    ///   - sound: The sound it plays; the system's default sound unless you say otherwise, and nil for none.
    ///   - badge: The number the app's icon shows once it's delivered; nil leaves the badge as it is.
    ///   - threadIdentifier: The stack it's grouped in, or nil for the app's own.
    ///   - person: Who it's about, whatever its thread, or nil for no one.
    ///   - categoryIdentifier: The category whose actions it offers, or nil for none.
    ///   - userInfo: Values the app reads back when the person responds.
    ///   - interruptionLevel: How strongly it asks for attention; ``InterruptionLevel/active`` by default.
    ///   - relevanceScore: Its rank in a notification summary, from 0 to 1.
    public init(
        title: String = "",
        subtitle: String = "",
        body: String = "",
        sound: NotificationSound? = .default,
        badge: Int? = nil,
        threadIdentifier: String? = nil,
        person: PersonID? = nil,
        categoryIdentifier: String? = nil,
        userInfo: [String: JSONValue] = [:],
        interruptionLevel: InterruptionLevel = .active,
        relevanceScore: Double = 0
    ) {
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.sound = sound
        self.badge = badge
        self.threadIdentifier = threadIdentifier
        self.person = person
        self.categoryIdentifier = categoryIdentifier
        self.userInfo = userInfo
        self.interruptionLevel = interruptionLevel
        self.relevanceScore = relevanceScore
    }
}

extension NotificationContent {
    /// Whether there's text to show: the system refuses a notification without a title, subtitle or body.
    var hasText: Bool {
        !title.isEmpty || !subtitle.isEmpty || !body.isEmpty
    }

    /// Checks that the system will accept the content.
    ///
    /// - Throws: ``NotificationError/emptyContent`` when it has no title, subtitle or body.
    func validate() throws(NotificationError) {
        guard hasText else { throw .emptyContent }
    }
}

/// The sound a notification plays when it's delivered.
public enum NotificationSound: Sendable, Hashable {
    /// The system's notification sound.
    case `default`
    /// A sound file of the app's: in its bundle, or in `Library/Sounds` in its container or its app group's. It must
    /// be an aiff, wav or caf file, 30 seconds long at most, or the system plays the default sound instead.
    case named(String)
    /// The system's critical alert sound, which plays even when the device is muted or in a Focus, at `volume` from 0
    /// to 1. The app needs Apple's critical alerts entitlement and the person's permission; use it with
    /// ``NotificationContent/InterruptionLevel/critical``.
    case critical(volume: Float = 1)
}
