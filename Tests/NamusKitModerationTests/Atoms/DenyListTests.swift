import Foundation
import NamusKitCore
import NamusKitModeration
import Testing

/// The operator's deny list, which denies a subject by its own identifier, by who made it, or by where it sits.
struct DenyListTests {
    @Test("A listed subject is denied by its own identifier")
    func deniesBySubject() throws {
        let list = DenyList(subjects: [try Self.id("item-1")])
        #expect(list.denies(.item(try Self.id("item-1"), owner: nil)))
        #expect(list.denies(.item(try Self.id("item-2"), owner: nil)) == false)
    }

    @Test("Everything a listed person made is denied by its owner, a person themself included")
    func deniesByOwner() throws {
        let banned = try #require(PersonID(rawValue: "person-1"))
        let other = try #require(PersonID(rawValue: "person-2"))
        let list = DenyList(people: [banned])
        #expect(list.denies(.item(try Self.id("item-1"), owner: banned)))
        #expect(list.denies(.message(try Self.id("message-1"), in: try Self.id("chat-1"), author: banned)))
        #expect(list.denies(try #require(ReportSubject.person(banned))))
        #expect(list.denies(.item(try Self.id("item-1"), owner: other)) == false)
        #expect(list.denies(.item(try Self.id("item-1"), owner: nil)) == false)
    }

    @Test("A subject sitting in a listed context is denied by its context")
    func deniesByContext() throws {
        let list = DenyList(subjects: [try Self.id("item-1")])
        #expect(list.denies(.media(try Self.id("photo-1"), in: try Self.id("item-1"), owner: nil)))
        #expect(list.denies(.media(try Self.id("photo-1"), in: try Self.id("item-2"), owner: nil)) == false)
        #expect(list.denies(.media(try Self.id("photo-1"), in: nil, owner: nil)) == false)
    }

    @Test("An empty list denies nothing")
    func emptyDeniesNothing() throws {
        let person = try #require(PersonID(rawValue: "person-1"))
        #expect(DenyList().denies(.message(try Self.id("m"), in: try Self.id("c"), author: person)) == false)
    }

    @Test("A list codes its identifiers as bare strings and round-trips")
    func codable() throws {
        let person = try #require(PersonID(rawValue: "person-1"))
        let list = DenyList(
            subjects: [try Self.id("item-1")],
            people: [person],
            updatedDate: Date(timeIntervalSinceReferenceDate: 1_000)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = try #require(String(bytes: try encoder.encode(list), encoding: .utf8))
        #expect(json == #"{"people":["person-1"],"subjects":["item-1"],"updatedDate":1000}"#)
        #expect(try JSONDecoder().decode(DenyList.self, from: Data(json.utf8)) == list)
    }

    private static func id(_ text: String) throws -> ContentID {
        try #require(ContentID(rawValue: text))
    }
}
