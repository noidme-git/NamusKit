/// Who a live location may be shared with at once: how many people or chats, counting the shares already on.
///
/// Every share follows the person's location and sends it, so each recipient costs battery and tells one more person
/// where they are. The policy keeps that to a number the app chooses. A ``LiveLocationModel`` refuses to choose a
/// recipient past it, and to start more shares than it allows.
public struct SharingRecipientPolicy: Sendable, Hashable {
    /// The most recipients the person may share with at once, counting the shares already on.
    public let maximumRecipients: Int

    /// Creates a policy.
    ///
    /// - Parameter maximumRecipients: The most recipients at once, counting the shares already on; 10 by default.
    /// - Precondition: `maximumRecipients` is at least 1.
    public init(maximumRecipients: Int = 10) {
        precondition(maximumRecipients >= 1, "A live location can be shared with at least one recipient.")
        self.maximumRecipients = maximumRecipients
    }

    /// The policy the kit's models use unless told otherwise: up to 10 recipients at once.
    public static let standard = SharingRecipientPolicy()

    /// Why sharing with `chosen`, while sharing with `active` already, isn't allowed; nil when it is.
    ///
    /// A recipient in both counts once: starting a share with someone already shared with is the stop policy's
    /// question, not this one's.
    public func refusal(forSharingWith chosen: Set<String>, whileSharingWith active: Set<String>) -> PlacesUIError? {
        guard !chosen.isEmpty else { return .noRecipients }
        guard chosen.union(active).count <= maximumRecipients else {
            return .tooManyRecipients(limit: maximumRecipients)
        }
        return nil
    }
}
