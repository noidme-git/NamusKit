import Foundation
@testable import NamusKitNostr
import NamusKitWire
import Testing

/// Events signed by other clients and published on the network, as go-nostr's own tests read them
/// (github.com/nbd-wtf/go-nostr, `event_test.go`, MIT licence): an outside check of the ID and signature rules.
struct PublishedEventTests {
    /// A text note.
    static let textNote =
        ##"{"kind":1,"id":"dc90c95f09947507c1044e8f48bcf6350aa6bff1507dd4acfc755b9239b5c962","pubkey":"3bf0"##
        + ##"c63fcb93463407af97a5e5ee64fa883d107ef9e558472c4eb9aaaefa459d","created_at":1644271588,"tags":[],"##
        + ##""content":"now that https://blueskyweb.org/blog/2-7-2022-overview was announced we can stop work"##
        + ##"ing on nostr?","sig":"230e9d8f0ddaf7eb70b5f7741ccfa37e87a455c9a469282e3464e2052d3192cd63a167e196"##
        + ##"e381ef9d7e69e9ea43af2443b839974dc85d8aaab9efe1d9296524"}"##

    /// A follow list, whose content is JSON, so its serialization escapes quotes.
    static let followList =
        ##"{"kind":3,"id":"9e662bdd7d8abc40b5b15ee1ff5e9320efc87e9274d8d440c58e6eed2dddfbe2","pubkey":"373e"##
        + ##"be3d45ec91977296a178d9f19f326c70631d2a1b0bbba5c5ecc2eb53b9e7","created_at":1644844224,"tags":[[""##
        + ##"p","3bf0c63fcb93463407af97a5e5ee64fa883d107ef9e558472c4eb9aaaefa459d"],["p","75fc5ac2487363293bd"##
        + ##"27fb0d14fb966477d0f1dbc6361d37806a6a740eda91e"],["p","46d0dfd3a724a302ca9175163bdf788f3606b3fd1b"##
        + ##"b12d5fe055d1e418cb60ea"]],"content":"{\"wss://nostr-pub.wellorder.net\":{\"read\":true,\"write\""##
        + ##":true},\"wss://nostr.bitcoiner.social\":{\"read\":false,\"write\":true},\"wss://expensive-relay."##
        + ##"fiatjaf.com\":{\"read\":true,\"write\":true},\"wss://relayer.fiatjaf.com\":{\"read\":true,\"writ"##
        + ##"e\":true},\"wss://relay.bitid.nz\":{\"read\":true,\"write\":true},\"wss://nostr.rocks\":{\"read\"##
        + ##"":true,\"write\":true}}","sig":"811355d3484d375df47581cb5d66bed05002c2978894098304f20b595e571b7e"##
        + ##"01b2efd906c5650080ffe49cf1c62b36715698e9d88b9e8be43029a2f3fa66be"}"##

    @Test(arguments: [textNote, followList])
    func readsAnEventAnotherClientSigned(json: String) throws {
        let event = try Event(parsing: Data(json.utf8))
        let fields = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])

        #expect(event.id.hexEncodedString() == fields["id"] as? String)
        #expect(event.author.hexEncodedString() == fields["pubkey"] as? String)
        #expect(event.signature.hexEncodedString() == fields["sig"] as? String)
        #expect(event.kind.rawValue == fields["kind"] as? Int)
        #expect(try Event(parsing: Data(event.jsonText.utf8)) == event)
    }

    @Test func theFollowListKeepsItsTagsAndContent() throws {
        let event = try Event(parsing: Data(Self.followList.utf8))
        #expect(event.kind == .followList)
        #expect(event.tags(named: "p").count == 3)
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
