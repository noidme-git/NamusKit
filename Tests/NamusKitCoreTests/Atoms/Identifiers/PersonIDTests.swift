import Foundation
import NamusKitCore
import Testing

/// A person, by the identifier the app knows them by: never empty, compared and handed back, and logged only redacted.
struct PersonIDTests {
    @Test(
        "A person's ID is any text the app gives but the empty one, longer than a wire's identifier too",
        arguments: ["peer-42", "acct:1001", String(repeating: "7f", count: 32), String(repeating: "a", count: 300)]
    )
    func admitsTheAppsText(text: String) throws {
        let person = try #require(PersonID(rawValue: text))
        #expect(person.rawValue == text)
    }

    @Test("A person's ID is never empty")
    func refusesEmptyText() {
        #expect(PersonID(rawValue: "") == nil)
    }

    @Test("Two IDs made from one text are one person")
    func sameTextIsOnePerson() throws {
        let first = try #require(PersonID(rawValue: "peer-42"))
        let second = try #require(PersonID(rawValue: "peer-42"))
        let other = try #require(PersonID(rawValue: "peer-43"))
        #expect(first == second)
        #expect(Set([first, second, other]).count == 2)
    }

    @Test("A person's ID is coded as its bare text")
    func codedAsBareText() throws {
        let person = try #require(PersonID(rawValue: "peer-42"))
        let data = try JSONEncoder().encode(person)
        #expect(String(bytes: data, encoding: .utf8) == #""peer-42""#)
        #expect(try JSONDecoder().decode(PersonID.self, from: data) == person)
    }

    @Test("Empty text doesn't decode as a person's ID")
    func emptyTextDoesNotDecode() {
        let error = #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(PersonID.self, from: Data(#""""#.utf8))
        }
        guard case .dataCorrupted? = error else {
            Issue.record("Expected corrupted data, got \(String(describing: error))")
            return
        }
    }

    @Test("Values kept by person are coded as an object keyed by each person's text")
    func dictionaryIsAnObject() throws {
        let unread = try [#require(PersonID(rawValue: "peer-42")): 3]
        let data = try JSONEncoder().encode(unread)
        #expect(String(bytes: data, encoding: .utf8) == #"{"peer-42":3}"#)
        #expect(try JSONDecoder().decode([PersonID: Int].self, from: data) == unread)
    }

    @Test("A log writes a person's ID as the token of its text, never the text")
    func loggedAsAToken() throws {
        let person = try #require(PersonID(rawValue: "peer-42"))
        let sink = InMemoryLogSink()
        let log = Log(category: "test", sink: sink, redactor: Redactor(salt: testSalt), now: { fixedDate })
        log.info("Opened the conversation with \(redacted: person)")
        // The token the text "peer-42" gets under the test salt (RedactorTests' golden).
        #expect(sink.entries.map(\.message) == ["Opened the conversation with <id:48ee1f>"])
    }
}
