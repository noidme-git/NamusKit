import Foundation

/// Whether someone is around, in the kit's words: online, active recently, last seen at a time, or composing
/// something; or nothing at all, when they don't share it.
///
/// One value for every place that says it, so a profile card, a conversation's title and a row of a list say
/// "online" and "active today" the same way. The app decides what the person viewing may see, from the other
/// person's privacy settings, and how coarse it is: ``recentlyActive`` says less than ``lastSeen(_:)``.
///
/// ```swift
/// let presence: Presence = isTyping ? .composing(.text) : sharesLastSeen ? .lastSeen(lastActive) : .hidden
/// ```
public enum Presence: Sendable, Hashable {
    /// Nothing to show: the person doesn't share it, or the app doesn't know.
    case hidden
    /// Using the app now.
    case online
    /// Active a short while ago, as the app judges it, without a time: "Active today".
    case recentlyActive
    /// Last active at a time: "last seen today at 14:05".
    case lastSeen(Date)
    /// Composing something for the person viewing now, which also means they're online.
    case composing(Composing)

    /// What someone is composing.
    public enum Composing: Sendable, Hashable, CaseIterable {
        /// Typing words.
        case text
        /// Recording a voice clip.
        case audio
        /// Choosing or preparing a photo, a video or a file.
        case media
    }

    /// Whether the person is using the app now: online, or composing something.
    var isOnline: Bool {
        switch self {
        case .online, .composing: true
        case .hidden, .recentlyActive, .lastSeen: false
        }
    }
}
