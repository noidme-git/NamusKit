/// Which receipts this device sends for the messages it receives, and how it treats the read receipts others send.
///
/// Delivery receipts go for whatever a sender the messenger accepts sends: the sender's outbox needs them to stop
/// sending a message again. Senders held as requests or refused get none (see ``SenderDecision``). Read receipts follow
/// the person's setting, which the app passes in and can change at any time with
/// ``Messenger/setReceiptPolicy(_:)``.
public struct ReceiptPolicy: Sendable, Hashable {
    /// Whether to tell authors when their messages are read here.
    public var sendsReadReceipts: Bool

    /// Whether others' read receipts count only while this device sends its own. When true and
    /// ``sendsReadReceipts`` is off, a read receipt counts as a delivery receipt: no one sees reads without showing
    /// theirs.
    public var isReciprocal: Bool

    /// Creates a policy.
    ///
    /// - Parameters:
    ///   - sendsReadReceipts: Whether to send read receipts; true by default.
    ///   - isReciprocal: Whether others' read receipts count only while this device sends its own; true by default.
    public init(sendsReadReceipts: Bool = true, isReciprocal: Bool = true) {
        self.sendsReadReceipts = sendsReadReceipts
        self.isReciprocal = isReciprocal
    }

    /// Whether a read receipt from someone else counts as read, or only as delivered.
    var countsReadReceipts: Bool {
        sendsReadReceipts || !isReciprocal
    }
}
