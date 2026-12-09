import Foundation
import NamusKitCalls
import Testing
@testable import NamusKitCallsUI

@Suite("The history's file")
struct CallHistoryArchiveTests {
    @Test("Records come back from the file as they went in")
    func roundTrip() throws {
        let records = [
            makeRecord(.remoteHungUp, direction: .outgoing, hasVideo: true, startAt: 10, connectedAt: 15, endedAt: 75),
            makeRecord(.unanswered, handle: CallHandle("+44 20 7946 0000", kind: .phoneNumber), startAt: 5),
            makeRecord(
                .declined,
                handle: CallHandle("zebra@example.com", kind: .emailAddress),
                startAt: 1,
                displayName: "Zebra"
            )
        ]
        let decoded = try CallHistoryArchive.decode(CallHistoryArchive.encode(records))
        #expect(decoded == records)
    }

    @Test("Every end reason survives the file", arguments: CallEndReason.allCases)
    func everyReason(reason: CallEndReason) throws {
        let record = makeRecord(reason, startAt: 0)
        #expect(try CallHistoryArchive.decode(CallHistoryArchive.encode([record])) == [record])
    }

    @Test("An empty history is a file too")
    func empty() throws {
        #expect(try CallHistoryArchive.decode(CallHistoryArchive.encode([])).isEmpty)
    }

    @Test("A file of another version is refused, not read in part")
    func otherVersion() {
        let data = Data(#"{"version":2,"records":[],"more":true}"#.utf8)
        #expect(throws: CallHistoryError.unsupportedVersion) { try CallHistoryArchive.decode(data) }
    }

    @Test("A file that isn't a history is refused", arguments: [
        "not json",
        #"{"records":[]}"#,
        #"{"version":1}"#,
        #"[1, 2, 3]"#
    ])
    func malformed(text: String) {
        #expect(throws: CallHistoryError.malformedFile) { try CallHistoryArchive.decode(Data(text.utf8)) }
    }

    @Test("A record with a word the kit doesn't write is refused with its file", arguments: [
        ("endReason", "\"vanished\""),
        ("handleKind", "\"pager\""),
        ("direction", "\"sideways\"")
    ])
    func unknownWords(field: String, value: String) throws {
        let data = try CallHistoryArchive.encode([makeRecord(.hungUp, startAt: 0)])
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var entries = try #require(object["records"] as? [[String: Any]])
        entries[0][field] = try JSONSerialization.jsonObject(with: Data(value.utf8), options: .fragmentsAllowed)
        object["records"] = entries
        let changed = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: CallHistoryError.malformedFile) { try CallHistoryArchive.decode(changed) }
    }

    @Test("The file says its version")
    func writesVersion() throws {
        let data = try CallHistoryArchive.encode([])
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["version"] as? Int == CallHistoryArchive.version)
    }
}
