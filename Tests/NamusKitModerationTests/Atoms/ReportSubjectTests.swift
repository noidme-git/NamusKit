import Foundation
import NamusKitCore
import NamusKitModeration
import Testing

/// What a report is about: its identifiers' limits, the four ways to name a subject, and the subject as written.
struct ReportSubjectTests {
    @Test(
        "A content identifier holds 1 to 128 bytes of UTF-8",
        arguments: ["a", String(repeating: "a", count: 128), String(repeating: "é", count: 64)]
    )
    func identifierWithinItsLimits(_ text: String) throws {
        #expect(try #require(ContentID(rawValue: text)).rawValue == text)
    }

    @Test(
        "A content identifier is refused empty or over 128 bytes",
        arguments: ["", String(repeating: "a", count: 129), String(repeating: "€", count: 43)]
    )
    func identifierPastItsLimits(_ text: String) {
        #expect(ContentID(rawValue: text) == nil)
    }

    @Test("A person is a subject they own themself, in no context")
    func person() throws {
        let person = try #require(PersonID(rawValue: "person-1"))
        let subject = try #require(ReportSubject.person(person))
        #expect(subject.kind == .person)
        #expect(subject.subjectID.rawValue == "person-1")
        #expect(subject.owner == person)
        #expect(subject.context == nil)
    }

    @Test("A person whose identifier is longer than a subject's can't be one")
    func personPastTheLimit() throws {
        let person = try #require(PersonID(rawValue: String(repeating: "p", count: 129)))
        #expect(ReportSubject.person(person) == nil)
    }

    @Test("An item has an owner when it's known")
    func item() throws {
        let owner = try #require(PersonID(rawValue: "seller"))
        let subject = ReportSubject.item(try Self.id("item-1"), owner: owner)
        #expect(subject.kind == .item)
        #expect(subject.subjectID == (try Self.id("item-1")))
        #expect(subject.owner == owner)
        #expect(subject.context == nil)
        #expect(ReportSubject.item(try Self.id("item-1"), owner: nil).owner == nil)
    }

    @Test("A message sits in its conversation and is owned by its author")
    func message() throws {
        let author = try #require(PersonID(rawValue: "author"))
        let subject = ReportSubject.message(try Self.id("message-1"), in: try Self.id("conversation-1"), author: author)
        #expect(subject.kind == .message)
        #expect(subject.subjectID == (try Self.id("message-1")))
        #expect(subject.owner == author)
        #expect(subject.context == (try Self.id("conversation-1")))
    }

    @Test("A photo or video may belong to an item and have an owner")
    func media() throws {
        let owner = try #require(PersonID(rawValue: "seller"))
        let subject = ReportSubject.media(try Self.id("hash-1"), in: try Self.id("item-1"), owner: owner)
        #expect(subject.kind == .media)
        #expect(subject.subjectID == (try Self.id("hash-1")))
        #expect(subject.owner == owner)
        #expect(subject.context == (try Self.id("item-1")))
        let alone = ReportSubject.media(try Self.id("hash-1"), in: nil, owner: nil)
        #expect(alone.context == nil)
        #expect(alone.owner == nil)
        #expect(alone.url == nil)
    }

    @Test("A photo or video may say where it's kept, and is written with that URL")
    func mediaWithItsURL() throws {
        let url = try #require(URL(string: "https://media.example.com/hash-1.jpg"))
        let subject = ReportSubject.media(try Self.id("hash-1"), in: nil, owner: nil, url: url)
        #expect(subject.url == url)
        #expect(subject.id == ReportSubject.media(try Self.id("hash-1"), in: nil, owner: nil).id)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let json = try #require(String(bytes: try encoder.encode(subject), encoding: .utf8))
        #expect(json == #"{"kind":"media","subjectID":"hash-1","url":"https://media.example.com/hash-1.jpg"}"#)
        #expect(try JSONDecoder().decode(ReportSubject.self, from: Data(json.utf8)) == subject)
    }

    @Test("A subject's identity is its kind and identifier, whoever owns it and wherever it sits")
    func identity() throws {
        let owner = try #require(PersonID(rawValue: "seller"))
        let item = ReportSubject.item(try Self.id("same"), owner: owner)
        #expect(item.id == ReportSubject.item(try Self.id("same"), owner: nil).id)
        #expect(item.id != ReportSubject.media(try Self.id("same"), in: nil, owner: nil).id)
        #expect(item.id != ReportSubject.item(try Self.id("other"), owner: owner).id)
    }

    @Test("A subject is written with its identifiers as bare text, and read back the same")
    func coding() throws {
        let author = try #require(PersonID(rawValue: "author"))
        let subject = ReportSubject.message(try Self.id("message-1"), in: try Self.id("conversation-1"), author: author)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = try #require(String(bytes: try encoder.encode(subject), encoding: .utf8))
        #expect(json == #"{"context":"conversation-1","kind":"message","owner":"author","subjectID":"message-1"}"#)
        #expect(try JSONDecoder().decode(ReportSubject.self, from: Data(json.utf8)) == subject)
    }

    @Test("A subject whose identifier is past its limits doesn't decode")
    func codingRefusesABadIdentifier() {
        let json = #"{"kind":"item","subjectID":""}"#
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(ReportSubject.self, from: Data(json.utf8)) }
    }

    static func id(_ text: String) throws -> ContentID {
        try #require(ContentID(rawValue: text))
    }
}
