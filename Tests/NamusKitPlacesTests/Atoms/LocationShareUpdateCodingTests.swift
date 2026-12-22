import Foundation
import Testing
@testable import NamusKitPlaces

@Suite("A share's updates, as the receiving side reads them")
struct LocationShareUpdateCodingTests {
    let located = LocationShare.Update(
        sequence: 3,
        content: .location(Location(coordinate: coordinate(51.5, -0.125), accuracy: .meters(25), date: testStartDate)),
        endDate: testStartDate.addingTimeInterval(3_600),
        date: testStartDate.addingTimeInterval(10)
    )
    let ended = LocationShare.Update(
        sequence: 4,
        content: .ended(.authorizationRevoked),
        endDate: testStartDate.addingTimeInterval(3_600),
        date: testStartDate.addingTimeInterval(20)
    )

    @Test("An update written in the documented form decodes, from any platform")
    func goldenForm() throws {
        let location = """
            {"version": 1, "sequence": 3, "date": 1767225610, "endDate": 1767229200, "kind": "location",
             "location": {"latitude": 51.5, "longitude": -0.125, "accuracy": 25, "date": 1767225600}}
            """
        let end = """
            {"version": 1, "sequence": 4, "date": 1767225620, "endDate": 1767229200, "kind": "ended",
             "reason": "authorizationRevoked"}
            """
        #expect(try JSONDecoder().decode(LocationShare.Update.self, from: Data(location.utf8)) == located)
        #expect(try JSONDecoder().decode(LocationShare.Update.self, from: Data(end.utf8)) == ended)
    }

    @Test("An update encodes to the flat form, dates as seconds since 1970 whatever the encoder's strategy")
    func encodedFields() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let object = try #require(
            try JSONSerialization.jsonObject(with: encoder.encode(located)) as? [String: Any]
        )
        #expect(Set(object.keys) == ["version", "sequence", "date", "endDate", "kind", "location"])
        #expect(object["version"] as? Int == 1)
        #expect(object["kind"] as? String == "location")
        #expect(object["date"] as? Double == 1_767_225_610)
        #expect(object["endDate"] as? Double == 1_767_229_200)
        let fields = try #require(object["location"] as? [String: Any])
        #expect(fields["latitude"] as? Double == 51.5)
        #expect(fields["longitude"] as? Double == -0.125)
        #expect(fields["accuracy"] as? Double == 25)
        #expect(fields["date"] as? Double == 1_767_225_600)

        let end = try #require(try JSONSerialization.jsonObject(with: encoder.encode(ended)) as? [String: Any])
        #expect(Set(end.keys) == ["version", "sequence", "date", "endDate", "kind", "reason"])
        #expect(end["kind"] as? String == "ended")
        #expect(end["reason"] as? String == "authorizationRevoked")
    }

    @Test("Every update decodes what it encodes, whatever the coders' date strategies")
    func roundTrip() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        for reason in LocationShare.EndReason.allCases {
            let update = LocationShare.Update(
                sequence: 9,
                content: .ended(reason),
                endDate: testStartDate,
                date: testStartDate
            )
            #expect(try decoder.decode(LocationShare.Update.self, from: encoder.encode(update)) == update)
        }
        #expect(try decoder.decode(LocationShare.Update.self, from: encoder.encode(located)) == located)
    }

    @Test("Another version, an unknown kind or reason, and a location out of range don't decode", arguments: [
        #"{"version": 2, "sequence": 1, "date": 0, "endDate": 0, "kind": "ended", "reason": "stopped"}"#,
        #"{"version": 1, "sequence": 1, "date": 0, "endDate": 0, "kind": "paused"}"#,
        #"{"version": 1, "sequence": 1, "date": 0, "endDate": 0, "kind": "ended", "reason": "bored"}"#,
        #"{"sequence": 1, "date": 0, "endDate": 0, "kind": "ended", "reason": "stopped"}"#,
        #"{"version": 1, "sequence": 1, "date": 0, "endDate": 0, "kind": "location", "location": {"#
            + #""latitude": 91, "longitude": 0, "accuracy": 5, "date": 0}}"#,
        #"{"version": 1, "sequence": 1, "date": 0, "endDate": 0, "kind": "location", "location": {"#
            + #""latitude": 1, "longitude": 0, "accuracy": -5, "date": 0}}"#,
        // Wider than the Earth: past half its circumference, and the largest finite number.
        #"{"version": 1, "sequence": 1, "date": 0, "endDate": 0, "kind": "location", "location": {"#
            + #""latitude": 1, "longitude": 0, "accuracy": 20016000, "date": 0}}"#,
        #"{"version": 1, "sequence": 1, "date": 0, "endDate": 0, "kind": "location", "location": {"#
            + #""latitude": 1, "longitude": 0, "accuracy": 1.7976931348623157e308, "date": 0}}"#
    ])
    func rejected(json: String) {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(LocationShare.Update.self, from: Data(json.utf8))
        }
    }

    @Test("A location whose accuracy covers the whole Earth decodes; a wider one doesn't, as a location or an update")
    func accuracyAtMostTheEarth() throws {
        let widest = #"{"coordinate": {"latitude": 1, "longitude": 0}, "accuracy": 20015000, "date": 0}"#
        let wider = #"{"coordinate": {"latitude": 1, "longitude": 0}, "accuracy": 1e308, "date": 0}"#
        #expect(try JSONDecoder().decode(Location.self, from: Data(widest.utf8)).accuracy == .kilometers(20_015))
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(Location.self, from: Data(wider.utf8))
        }
    }
}
