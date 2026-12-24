import Foundation
import NamusKitUI

/// Which actions a message allows, for its menu and for the ``ConversationModel``, which refuses the rest.
///
/// - **Anyone's message**: reply and react, unless it failed to send; copy, when it has words; forward, when it has
///   words or files; and remove from this device, always.
/// - **The person's own**:
///   - edit, once it has left the device (sent, delivered or read) and while the ``editWindow`` since it was sent
///     lasts, when it has words and no part or offer step: the composer edits words alone, which could leave them
///     saying something other than the part, and an offer's step is answered or withdrawn, never changed;
///   - info;
///   - resend, once it failed, unless it's an offer's step in a direct conversation. There a failed step reached
///     nobody and counts for nothing, so a counter's or an answer's offer card reopens and the person answers again
///     from it, and a failed make made no offer, so the person makes it again; a resend beside that could send a
///     second answer after the first, and the two sides would see the offer stand differently. In a group a failed
///     step may have reached some members, so it counts, and resending it goes only to those it missed, repeating the
///     same step;
///   - delete for everyone, while the ``deletionWindow`` lasts, unless it's an offer's step, which would rewrite the
///     offer on both sides: withdrawing ends an offer instead.
/// - **A deleted message**: remove from this device, and nothing else.
/// - **In a request**, a conversation someone the person doesn't know started: copy, forward and remove only, and no
///   sending, unless ``allowsAnsweringRequests``. Replying, reacting or sending would tell the stranger this identity
///   is in use before the person accepts them.
///
/// ```swift
/// let policy = MessageActionPolicy(editWindow: .seconds(15 * 60), deletionWindow: .seconds(48 * 60 * 60))
/// let actions = policy.actions(for: message, in: conversation, at: .now)   // [.reply, .react, .copy, …]
/// ```
public struct MessageActionPolicy: Sendable, Hashable {
    /// How long after sending a message the person may edit it, or nil for no limit; 15 minutes by default.
    public var editWindow: Duration?
    /// How long after sending a message the person may delete it for everyone, or nil, the default, for no limit.
    public var deletionWindow: Duration?
    /// Whether the person may answer a request before accepting it, by sending, replying or reacting, as in an app
    /// where anyone may write to anyone; false by default.
    public var allowsAnsweringRequests: Bool

    /// Creates a policy.
    ///
    /// - Parameters:
    ///   - editWindow: How long after sending a message the person may edit it, or nil for no limit; 15 minutes by
    ///     default.
    ///   - deletionWindow: How long after sending a message the person may delete it for everyone, or nil, the
    ///     default, for no limit.
    ///   - allowsAnsweringRequests: Whether the person may answer a request before accepting it; false by default.
    public init(
        editWindow: Duration? = .seconds(15 * 60),
        deletionWindow: Duration? = nil,
        allowsAnsweringRequests: Bool = false
    ) {
        self.editWindow = editWindow
        self.deletionWindow = deletionWindow
        self.allowsAnsweringRequests = allowsAnsweringRequests
    }

    /// Whether the person may send messages in `conversation`: in any conversation but a request they haven't
    /// accepted, unless the policy ``allowsAnsweringRequests``.
    public func allowsSending(in conversation: ConversationRecord) -> Bool {
        !conversation.isRequest || allowsAnsweringRequests
    }

    /// The actions `message` allows at `date`, in the order a menu lists them.
    ///
    /// - Parameters:
    ///   - message: The message.
    ///   - conversation: The conversation it's in.
    ///   - date: The time now, for the edit and deletion windows. A message dated ahead of it, by a clock that runs
    ///     ahead, is within both.
    public func actions(
        for message: MessageRecord,
        in conversation: ConversationRecord,
        at date: Date
    ) -> [MessageAction] {
        MessageAction.allCases.filter { allows($0, for: message, in: conversation, at: date) }
    }

    /// Whether `message` allows `action` at `date`.
    ///
    /// - Parameters:
    ///   - action: The action.
    ///   - message: The message.
    ///   - conversation: The conversation it's in.
    ///   - date: The time now, for the edit and deletion windows.
    public func allows(
        _ action: MessageAction,
        for message: MessageRecord,
        in conversation: ConversationRecord,
        at date: Date
    ) -> Bool {
        if action == .remove { return true }
        guard !message.isDeleted else { return false }
        if !allowsSending(in: conversation) {
            return (action == .copy || action == .forward) && Self.allowsAnyone(action, for: message)
        }
        if message.direction == .outgoing, let own = ownAction(action, for: message, in: conversation, at: date) {
            return own
        }
        return Self.allowsAnyone(action, for: message)
    }

    /// Whether anyone's message allows `action`: replying and reacting unless it failed, copying its words, and
    /// forwarding what it holds. The person's own actions aren't allowed on anyone's.
    private static func allowsAnyone(_ action: MessageAction, for message: MessageRecord) -> Bool {
        switch action {
        case .reply, .react: message.status != .failed
        case .copy: !message.body.text.allSatisfy(\.isWhitespace)
        case .forward: !message.body.isEmpty
        case .remove: true
        case .edit, .info, .resend, .delete: false
        }
    }

    /// Whether the person's own `message` in `conversation` allows `action` at `date`, for the actions only their own
    /// messages allow; nil for the others, which anyone's message decides.
    private func ownAction(
        _ action: MessageAction,
        for message: MessageRecord,
        in conversation: ConversationRecord,
        at date: Date
    ) -> Bool? {
        let status = message.status
        switch action {
        case .edit:
            let hasLeft = status == .sent || status == .delivered || status == .read
            return hasLeft
                && !message.body.text.allSatisfy(\.isWhitespace)
                && message.body.part == nil
                && message.body.offer == nil
                && Self.isWithin(editWindow, of: message, at: date)
        case .info:
            return true
        case .resend:
            return status == .failed && !(message.body.offer != nil && message.reachedNobody(in: conversation.kind))
        case .delete:
            return message.body.offer == nil && Self.isWithin(deletionWindow, of: message, at: date)
        case .reply, .react, .copy, .forward, .remove:
            return nil
        }
    }

    /// Whether `date` is within `window` of when `message` was sent; always, for no window.
    private static func isWithin(_ window: Duration?, of message: MessageRecord, at date: Date) -> Bool {
        guard let window else { return true }
        return Duration.seconds(date.timeIntervalSince(message.sentDate)) <= window
    }
}
