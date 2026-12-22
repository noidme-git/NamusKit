import Foundation
@testable import NamusKitNostr
import NamusKitWire
import Testing

@Suite(.timeLimit(.minutes(1)))
struct FilterTests {
    @Test func encodesAsNIP01Describes() throws {
        let event = try makeEvent()
        let filter = Filter(
            ids: [event.id],
            authors: [alice.publicKey],
            kinds: [.textNote, .metadata],
            tags: ["p": ["b", "a"]],
            since: Date(timeIntervalSince1970: 10),
            until: Date(timeIntervalSince1970: 20.7),
            limit: 5
        )

        let expected = ##"{"#p":["a","b"],"authors":[""## + alice.publicKey.hexEncodedString() + #""],"#
            + #""ids":[""# + event.id.hexEncodedString() + #""],"kinds":[0,1],"limit":5,"since":10,"until":20}"#
        #expect(JSONValue.canonicalText(filter.json) == expected)
    }

    @Test func anEmptyFilterIsAnEmptyObject() {
        #expect(JSONValue.canonicalText(Filter().json) == "{}")
    }

    @Test func roundTripsThroughJSON() throws {
        let filter = Filter(
            authors: [alice.publicKey, bob.publicKey],
            kinds: [.giftWrap],
            tags: ["p": [bob.publicKey.hexEncodedString()], "t": ["swift"]],
            since: Date(timeIntervalSince1970: 1_000),
            limit: 0
        )
        #expect(try Filter(json: filter.json) == filter)
        #expect(try JSONDecoder().decode(Filter.self, from: JSONEncoder().encode(filter)) == filter)
    }

    @Test(arguments: ["1", "é", "#", " ", "ж"] as [Character])
    func aTagNameIsOnlyALetterFromAToZ(character: Character) {
        #expect(Filter.TagName(character) == nil)
    }

    @Test(arguments: ["e", "L"] as [Character])
    func aLetterOfEitherCaseIsATagName(letter: Character) {
        #expect(Filter.TagName(letter)?.letter == letter)
    }

    @Test func whatARequestCarriesMatchesWhatTheFilterMatches() throws {
        let labelled = try makeEvent(tags: [Event.Tag("L", ["a-label"])])
        let other = try makeEvent()
        let filter = Filter(kinds: [.textNote], tags: ["L": ["a-label"]])

        let carried = try Filter(json: filter.json)
        #expect(carried == filter)
        #expect(filter.matches(labelled) && carried.matches(labelled))
        #expect(!filter.matches(other) && !carried.matches(other))
    }

    #if os(macOS)
    // Exit tests run only where a test can start another process.
    @Test func aTagNameARequestCantCarryIsRefused() async {
        // A REQ can't carry it, so a relay would send events the filter then refuses.
        await #expect(processExitsWith: .failure) {
            _ = Filter(kinds: [.textNote], tags: ["é": ["x"]])
        }
    }
    #endif

    @Test func fieldsItDoesntKnowAreIgnored() throws {
        let json = try JSONValue(parsing: Data(##"{"kinds":[1],"search":"swift","#pp":["x"]}"##.utf8))
        #expect(try Filter(json: json) == Filter(kinds: [.textNote]))
    }

    @Test(arguments: [
        #"[]"#,
        #"{"ids":["abc"]}"#,
        #"{"authors":["7e7e"]}"#,
        #"{"kinds":["1"]}"#,
        #"{"kinds":[1.5]}"#,
        #"{"limit":-1}"#,
        #"{"since":"yesterday"}"#,
        ##"{"#p":[1]}"##
    ])
    func refusesJSONThatIsntAFilter(json: String) throws {
        let value = try JSONValue(parsing: Data(json.utf8))
        #expect(throws: NostrError.malformedFilter) {
            try Filter(json: value)
        }
    }

    @Test func matchesEachCondition() throws {
        let event = try makeEvent(
            by: alice,
            kind: .textNote,
            tags: [.publicKey(bob.publicKey), Event.Tag("t", ["swift"])]
        )

        #expect(Filter().matches(event))
        #expect(Filter(ids: [event.id]).matches(event))
        #expect(!Filter(ids: [try makeEvent("other").id]).matches(event))
        #expect(Filter(authors: [alice.publicKey]).matches(event))
        #expect(!Filter(authors: [bob.publicKey]).matches(event))
        #expect(Filter(kinds: [.textNote, .reaction]).matches(event))
        #expect(!Filter(kinds: [.reaction]).matches(event))
        #expect(Filter(tags: ["p": [bob.publicKey.hexEncodedString()]]).matches(event))
        #expect(!Filter(tags: ["p": [alice.publicKey.hexEncodedString()]]).matches(event))
        #expect(Filter(tags: ["p": [bob.publicKey.hexEncodedString()], "t": ["swift", "rust"]]).matches(event))
        #expect(!Filter(tags: ["e": ["anything"]]).matches(event))
        #expect(Filter(since: fixedNow, until: fixedNow).matches(event))
        #expect(!Filter(since: fixedNow.addingTimeInterval(1)).matches(event))
        #expect(!Filter(until: fixedNow.addingTimeInterval(-1)).matches(event))
        #expect(Filter(limit: 0).matches(event))
    }

    @Test func nilMatchesAnythingAndAnEmptySetMatchesNothing() throws {
        let event = try makeEvent(tags: [.publicKey(bob.publicKey)])

        #expect(Filter(ids: nil, authors: nil, kinds: nil).matches(event))
        #expect(!Filter(ids: []).matches(event))
        #expect(!Filter(authors: []).matches(event))
        #expect(!Filter(kinds: []).matches(event))
        #expect(!Filter(tags: ["p": []]).matches(event))
        // An empty set is sent as an empty list, which relays read the same way.
        #expect(JSONValue.canonicalText(Filter(authors: []).json) == #"{"authors":[]}"#)
    }
}
