import Foundation
import NamusKitCalls
import NamusKitWire
import Testing
@testable import NamusKitCallsUI

@Suite("The history's file")
struct CallHistoryArchiveTests {
    /// The JSON inside a file's envelope, as an object to change.
    func document(_ data: Data) throws -> [String: Any] {
        guard case .known(.first, let json) = try CallHistoryArchive.envelope.decode(data) else {
            Issue.record("The file isn't the first version")
            return [:]
        }
        return try #require(JSONSerialization.jsonObject(with: json) as? [String: Any])
    }

    /// A file of the first version holding `object`.
    func file(_ object: Any) throws -> Data {
        let json = try JSONSerialization.data(withJSONObject: object)
        return try CallHistoryArchive.envelope.encode(json, version: .first)
    }

    @Test("Records come back from the file as they went in")
    func roundTrip() throws {
        let records = [
            makeRecord(.remoteHungUp, direction: .outgoing, hasVideo: true, startAt: 10, connectedAt: 15, endedAt: 75),
            makeRecord(.unanswered, handle: CallHandle("+44 20 7946 0000", kind: .phoneNumber), startAt: 5),
            makeRecord(
                .declined,
                handle: CallHandle("zebra@example.com", kind: .emailAddress),
                startAt: 1,
                claimedName: "Zebra"
            )
        ]
        let contents = try CallHistoryArchive.decode(CallHistoryArchive.encode(records))
        #expect(contents.records == records)
        #expect(contents.skippedCount == 0)
    }

    @Test("Every end reason survives the file", arguments: CallEndReason.allCases)
    func everyReason(reason: CallEndReason) throws {
        let record = makeRecord(reason, startAt: 0)
        #expect(try CallHistoryArchive.decode(CallHistoryArchive.encode([record])).records == [record])
    }

    @Test("An empty history is a file too")
    func empty() throws {
        #expect(try CallHistoryArchive.decode(CallHistoryArchive.encode([])).records.isEmpty)
    }

    @Test("The file is NamusKitWire's envelope of the first version around the JSON")
    func envelope() throws {
        let data = try CallHistoryArchive.encode([])
        #expect(data.first == 1)
        #expect(try document(data)["records"] is [Any])
    }

    @Test("A file a newer version wrote is refused, not read in part")
    func newerVersion() throws {
        let json = Data(#"{"records":[],"more":true}"#.utf8)
        let data = try EnvelopeFormat<UInt8Version>().encode(json, version: .second)
        #expect(throws: CallHistoryError.unsupportedVersion) { try CallHistoryArchive.decode(data) }
    }

    @Test("A file that isn't a history is refused", arguments: [
        Data(),
        Data([1]) + Data("not json".utf8),
        Data([1]) + Data(#"{"version":1}"#.utf8),
        Data([1]) + Data(#"[1, 2, 3]"#.utf8),
        Data([0xFF])
    ])
    func malformed(data: Data) {
        #expect(throws: CallHistoryError.malformedStoredData) { try CallHistoryArchive.decode(data) }
    }

    @Test("A record with a word this version doesn't know is left out, and the others are kept", arguments: [
        ("endReason", "\"vanished\""),
        ("handleKind", "\"pager\""),
        ("direction", "\"sideways\""),
        ("startDate", "\"yesterday\"")
    ])
    func unknownWords(field: String, value: String) throws {
        let kept = makeRecord(.unanswered, handle: lee, startAt: 10)
        var object = try document(CallHistoryArchive.encode([kept, makeRecord(.hungUp, startAt: 0)]))
        var entries = try #require(object["records"] as? [[String: Any]])
        entries[1][field] = try JSONSerialization.jsonObject(with: Data(value.utf8), options: .fragmentsAllowed)
        object["records"] = entries
        let contents = try CallHistoryArchive.decode(file(object))
        #expect(contents.records == [kept])
        #expect(contents.skippedCount == 1)
    }

    @Test("Keys a later version adds are skipped")
    func laterKeys() throws {
        let record = makeRecord(.hungUp, startAt: 0)
        var object = try document(CallHistoryArchive.encode([record]))
        var entries = try #require(object["records"] as? [[String: Any]])
        entries[0]["rating"] = 5
        object["records"] = entries
        object["folders"] = ["work"]
        #expect(try CallHistoryArchive.decode(file(object)).records == [record])
    }

    @Test("A claimed name read back is cleaned, as the file may come from anywhere")
    func claimedNameCleaned() throws {
        var object = try document(CallHistoryArchive.encode([makeRecord(.hungUp, startAt: 0)]))
        var entries = try #require(object["records"] as? [[String: Any]])
        entries[0]["claimedName"] = " Zebra \u{202E}Mallory "
        object["records"] = entries
        #expect(try CallHistoryArchive.decode(file(object)).records.first?.claimedName == "Zebra Mallory")
    }
}

/// Versions past the kit's own, for a file a newer kit wrote.
private enum UInt8Version: UInt8 {
    case first = 1
    case second = 2
}
