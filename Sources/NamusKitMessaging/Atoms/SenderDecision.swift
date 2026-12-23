/// What a ``Messenger`` does with what a sender sends, as the app's sender policy decides.
///
/// Only the messenger learns who sent sealed data, once it opens it, so the app decides through the policy it gives
/// the messenger: accept the people it knows, hold strangers as requests, refuse those the person blocked.
///
/// ```swift
/// let messenger = Messenger(identity: identity, store: store, outbox: outbox) { sender in
///     if await blocked.contains(sender.fingerprint) { return .refuse }
///     return await contacts.contains(sender.fingerprint) ? .accept : .holdAsRequest
/// }
/// ```
public enum SenderDecision: Sendable, Hashable {
    /// Take in what they send, and answer it with receipts.
    case accept

    /// Take in what they send to this device alone, in a conversation marked as a request, and send them no receipt
    /// until the person accepts it with ``Messenger/acceptRequest(_:)``, so a stranger doesn't learn this identity is
    /// in use. Once a conversation with them is accepted, or one this device started, this counts as ``accept``, as it
    /// does in a group, whose membership the app accepted already.
    case holdAsRequest

    /// Drop everything they send, receipts included: no conversation is started, and nothing answers them.
    case refuse
}
