import Foundation
@testable import NamusKitNostr
import NamusKitTesting

/// What this kit's relay vector suites make their events from: keys from fixed seeds, one date, and signatures with no
/// randomness, so each area's file holds the same events, byte for byte, on every run, and a relay can verify each one.
enum VectorEvents {
    /// The date every vector's event is made at: 14 November 2023, 22:13:20 UTC.
    static let date = Date(timeIntervalSince1970: 1_700_000_000)

    /// Someone who reports what others publish.
    static let reporter = PrivateKey(testSeed: "vector reporter")

    /// Someone who publishes notes, listings and photos, which others report and label.
    static let member = PrivateKey(testSeed: "vector member")

    /// Someone who labels what others publish, as a moderator does.
    static let moderator = PrivateKey(testSeed: "vector moderator")

    /// A note by ``member``.
    static let note = UnsignedEvent(
        author: member.publicKey, kind: .textNote, content: "Fresh bread every morning", createdAt: date
    ).id

    /// A listing of ``member``'s, by its address.
    static let listing = Event.Address(kind: .classifiedListing, author: member.publicKey, identifier: "bicycle")!

    /// A photo's SHA-256, in 64 lowercase hex digits.
    static let photo = String(repeating: "5e", count: 32)

    /// The server a photo is kept on.
    static let photoServer = URL(string: "https://blobs.example.com")!

    /// `unsigned` signed by `key`, its author's, with BIP-340's auxiliary randomness all zeros, so the signature is the
    /// same on every run.
    static func signed(_ unsigned: UnsignedEvent, by key: PrivateKey) throws -> Event {
        guard key.publicKey == unsigned.author else { throw NostrError.authorMismatch }
        let signature = key.signature(
            for: unsigned.id.rawRepresentation,
            auxiliaryRandomness: [UInt8](repeating: 0, count: 32)
        )
        return try Event(unsigned, signature: signature)
    }

    /// The word a vector's `expect` gives for a refusal: the error's case, in lowercase words joined by hyphens.
    static func refusal(_ error: NostrError) -> String {
        switch error {
        case .unexpectedKind: "unexpected-kind"
        case .malformedEvent: "malformed-event"
        case .invalidKey: "invalid-key"
        case .invalidEventID: "invalid-event-id"
        default: "\(error)"
        }
    }
}
