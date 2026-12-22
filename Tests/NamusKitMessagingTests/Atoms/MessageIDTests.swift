import Foundation
import Testing
@testable import NamusKitMessaging

/// A message's ID: text a wire carries, checked once, and coded as that text.
struct MessageIDTests {
    @Test("A message's ID is coded as its bare text")
    func codedAsBareText() throws {
        let id = Message.ID("m-42")
        let data = try JSONEncoder().encode(id)
        #expect(String(bytes: data, encoding: .utf8) == #""m-42""#)
        #expect(try JSONDecoder().decode(Message.ID.self, from: data) == id)
    }

    @Test(
        "Text a wire's identifier can't hold doesn't decode as a message's ID",
        arguments: ["", String(repeating: "a", count: 129)]
    )
    func refusedTextDoesNotDecode(text: String) throws {
        let data = try JSONEncoder().encode(text)
        let error = #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(Message.ID.self, from: data)
        }
        guard case .dataCorrupted? = error else {
            Issue.record("Expected corrupted data, got \(String(describing: error))")
            return
        }
    }

    @Test("Values kept by message are coded as an object keyed by each ID's text")
    func dictionaryIsAnObject() throws {
        let reactions = [Message.ID("m-42"): 3]
        let data = try JSONEncoder().encode(reactions)
        #expect(String(bytes: data, encoding: .utf8) == #"{"m-42":3}"#)
        #expect(try JSONDecoder().decode([Message.ID: Int].self, from: data) == reactions)
    }

    @Test("A new message's ID is a random UUID's text, in lowercase")
    func newIDIsARandomUUID() throws {
        let id = Message.ID()
        #expect(id.rawValue == id.rawValue.lowercased())
        #expect(UUID(uuidString: id.rawValue) != nil)
        #expect(Message.ID() != id)
        #expect(id.description == id.rawValue)
    }
}
