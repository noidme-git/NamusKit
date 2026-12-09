/// Someone the app chose to alert: an identifier its ``AlertSender`` knows how to reach.
///
/// The kit keeps no contacts, numbers or addresses. It hands the identifier back to the sender with each alert, and
/// writes it in logs only redacted.
///
/// ```swift
/// let family = chosenContacts.map { Recipient(id: $0.id) }
/// try sos.start(alerting: family)
/// ```
public struct Recipient: Sendable, Hashable, Codable, Identifiable {
    /// The app's identifier for the person, such as a contact's.
    public var id: String

    /// Creates a recipient.
    ///
    /// - Parameter id: The app's identifier for the person.
    public init(id: String) {
        self.id = id
    }
}

extension Array where Element == Recipient {
    /// The recipients without repeats, each in the place it first appears.
    var withoutRepeats: [Recipient] {
        var seen = Set<Recipient>()
        return filter { seen.insert($0).inserted }
    }
}
