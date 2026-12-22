import Foundation
import Testing
@testable import NamusKitCalls

@Suite("A VoIP push's payload")
struct PushPayloadTests {
    @Test("A payload of JSON values is handed on as that JSON")
    func json() throws {
        let data = try #require(PushPayload.encode(["call": ["id": "abc", "video": true, "tries": 2]]))
        let decoded = try #require(try JSONSerialization.jsonObject(with: data) as? [String: [String: Any]])
        #expect(decoded["call"]?["id"] as? String == "abc")
        #expect(decoded["call"]?["video"] as? Bool == true)
        #expect(decoded["call"]?["tries"] as? Int == 2)
    }

    @Test("A payload JSON can't hold gives nothing to hand on, rather than raising")
    func notJSON() {
        #expect(PushPayload.encode(["sent": Date(timeIntervalSince1970: 0)]) == nil)
        #expect(PushPayload.encode([1: "a key that isn't a string"]) == nil)
        #expect(PushPayload.encode(["tries": Double.nan]) == nil)
    }
}
