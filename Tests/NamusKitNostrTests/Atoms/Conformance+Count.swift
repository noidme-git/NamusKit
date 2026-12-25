import Foundation

// The count's fixture (NIP-45); the other fixtures are in Conformance.swift.

/// `count-messages.json`: a count (NIP-45) both ways: the `COUNT` a client sends a relay, and, from this kit only, what
/// a relay answers, exact and estimated, for nostr-tools' client to read.
struct CountMessagesFixture: Codable {
    /// A relay's answer to the count, and what it says.
    struct Answer: Codable {
        var name: String
        var text: String
        var count: Int
        var approximate: Bool
    }

    var implementation: String
    var keys: [String: KeyFixture]
    var subscriptionID: String
    var filters: [String]
    /// The client's `COUNT`, as the text that goes over the socket.
    var request: String
    /// What a relay answers; nostr-tools, a client, writes none.
    var answers: [Answer]
}
