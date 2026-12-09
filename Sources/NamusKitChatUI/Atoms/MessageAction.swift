/// Something a person can do with a message, as its menu offers it: ``MessageActionPolicy`` decides which a message
/// allows, and the ``ConversationModel`` carries out those that go through the messaging kit.
///
/// The cases are in the order a menu lists them.
public enum MessageAction: Sendable, Hashable, CaseIterable {
    /// Reply to it, quoting it: ``ConversationModel/reply(to:)``.
    case reply
    /// React to it with an emoji: ``ConversationModel/react(to:with:)``.
    case react
    /// Copy its words: the app copies ``MessageItem/text``.
    case copy
    /// Send it on to another conversation: the app chooses where.
    case forward
    /// Change its words, for everyone: ``ConversationModel/startEditing(_:)``.
    case edit
    /// Show who it reached, and when: the app shows it.
    case info
    /// Send it again to those it failed to reach: ``ConversationModel/retry(_:)``.
    case retry
    /// Delete it for everyone: ``ConversationModel/delete(_:)``.
    case delete
    /// Remove it from this device alone: ``ConversationModel/removeMessage(_:)``.
    case remove
}
