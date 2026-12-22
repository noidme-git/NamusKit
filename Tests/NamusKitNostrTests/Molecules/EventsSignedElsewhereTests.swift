import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import NamusKitWire
import Testing

/// Events signed outside this kit, as an outside check of its ID and signature rules: a script of their own hashed each
/// from NIP-01's serialization and signed it with BIP-340's reference algorithm and no auxiliary randomness, once it
/// had reproduced BIP-340's signing vectors. Their keys are the ones NamusKitTesting works out from the seeds "alice"
/// and "bob", worked out there too.
struct EventsSignedElsewhereTests {
    /// A text note with letters beyond ASCII and a line break.
    static let textNote =
        ##"{"kind":1,"id":"f38eba7c0ff9ad7e543c95578bcede63fd6b3d2d1d3e02069bd190e687fda6bd","pubkey":"8920"##
        + ##"4eba7be17b1415d13b3a7b6718a2b356d0fea7fd139d1acd46e888f69601","created_at":1700000000,"tags":[],"##
        + ##""content":"Hello, Grüße\nfrom a key made for tests","sig":"e72a54a2d391a48238309084abe6ee7fc3342"##
        + ##"3f998359d9cc4914cb4857363153d3d7fc4ff61fb4c075e60ea5868f1947dfae987d2a189f8b6fc0d9a701d4839"}"##

    /// A follow list, whose content is JSON, so its serialization escapes quotes.
    static let followList =
        ##"{"kind":3,"id":"6a7874a96d5a6f7b51b98d4290334c1719b3970864222ebecc8ba646e0472bfb","pubkey":"4ee9"##
        + ##"c011624836f0264a6af3048ceb0eee2d63f6b4f6ee61bc107612d56bf8cf","created_at":1700000600,"tags":[[""##
        + ##"p","89204eba7be17b1415d13b3a7b6718a2b356d0fea7fd139d1acd46e888f69601"],["p","e8f70edd9abfe56795e"##
        + ##"7e8086579a8bbc9124c491c51d994a673112d26c24534"]],"content":"{\"wss://relay.example.com\":{\"read"##
        + ##"\":true,\"write\":true},\"wss://relay.example.org\":{\"read\":false,\"write\":true}}","sig":"1e5"##
        + ##"244a9fb165dcc21c0173c27f5a8f9f556bed636db9435dea3c061d600e87b73ab1aa4ff4a2f0fb19e3a9b4fcd8f0e088"##
        + ##"b39505535ce680e44da2b7048da6b"}"##

    @Test(arguments: [textNote, followList])
    func readsAnEventSignedElsewhere(json: String) throws {
        let event = try Event(parsing: Data(json.utf8))
        let fields = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])

        #expect(event.id.hexEncodedString() == fields["id"] as? String)
        #expect(event.author.hexEncodedString() == fields["pubkey"] as? String)
        #expect(event.signature.hexEncodedString() == fields["sig"] as? String)
        #expect(event.kind.rawValue == fields["kind"] as? Int)
        #expect(try Event(parsing: Data(event.jsonText.utf8)) == event)
    }

    @Test func theAuthorsAreTheKeysTheSeedsMake() throws {
        #expect(try Event(parsing: Data(Self.textNote.utf8)).author == PrivateKey(testSeed: "alice").publicKey)
        #expect(try Event(parsing: Data(Self.followList.utf8)).author == PrivateKey(testSeed: "bob").publicKey)
    }

    @Test func theTextNoteKeepsItsLettersAndLineBreak() throws {
        let event = try Event(parsing: Data(Self.textNote.utf8))
        #expect(event.content == "Hello, Grüße\nfrom a key made for tests")
    }

    @Test func theFollowListKeepsItsTagsAndContent() throws {
        let event = try Event(parsing: Data(Self.followList.utf8))
        #expect(event.kind == .followList)
        #expect(event.tags(named: "p").count == 2)
        #expect(event.content.hasPrefix(#"{"wss://"#))
    }

    @Test(arguments: [
        ("id", NostrError.invalidEventID),
        ("pubkey", NostrError.invalidKey),
        ("sig", NostrError.invalidSignature)
    ])
    func refusesUppercaseHex(field: String, error: NostrError) throws {
        var fields = try #require(JSONSerialization.jsonObject(with: Data(Self.textNote.utf8)) as? [String: Any])
        fields[field] = (fields[field] as? String)?.uppercased()
        let json = try JSONSerialization.data(withJSONObject: fields)

        #expect(throws: error) {
            try Event(parsing: json)
        }
    }

    @Test func refusesUppercaseHexInKeysIDsAndSignatures() throws {
        let event = try Event(parsing: Data(Self.textNote.utf8))
        #expect(throws: NostrError.invalidKey) {
            try PublicKey(hexEncoded: event.author.hexEncodedString().uppercased())
        }
        #expect(throws: NostrError.invalidEventID) {
            try Event.ID(hexEncoded: event.id.hexEncodedString().uppercased())
        }
        #expect(throws: NostrError.invalidSignature) {
            try SchnorrSignature(hexEncoded: event.signature.hexEncodedString().uppercased())
        }
        let filter = ##"{"authors":["\##(event.author.hexEncodedString().uppercased())"]}"##
        #expect(throws: NostrError.malformedFilter) {
            try Filter(json: JSONValue(parsing: Data(filter.utf8)))
        }
    }
}
