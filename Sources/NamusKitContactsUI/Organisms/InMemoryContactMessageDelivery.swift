import NamusKitContacts
import Synchronization

/// A delivery that keeps what it's handed, in memory, and sends nothing: for previews, and for tests that check what
/// the screens hand over.
///
/// ```swift
/// let delivery = InMemoryContactMessageDelivery()
/// let list = ContactListModel(contacts: store, blocks: blocks, delivery: delivery)
/// try await list.acceptRequest(from: id)
/// delivery.messages // [the acceptance]
/// ```
public final class InMemoryContactMessageDelivery: ContactMessageDelivery {
    private let kept = Mutex<[ContactMessage]>([])

    /// Creates a delivery that holds nothing yet.
    public init() {}

    /// What was handed over, in order.
    public var messages: [ContactMessage] {
        kept.withLock { $0 }
    }

    /// Keeps `message`.
    public func deliver(_ message: ContactMessage) async throws {
        kept.withLock { $0.append(message) }
    }
}
