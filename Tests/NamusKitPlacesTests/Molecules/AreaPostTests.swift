import Foundation
import NamusKitCore
import Testing
@testable import NamusKitPlaces

/// A post filed in an area: identifiers in the one shape every kit's identifiers take, with the limits of those that
/// travel on a wire, a page's cursor with its own, and the date a post expires at.
@Suite("Area posts: their identifiers, a page's cursor and their expiry")
struct AreaPostTests {
    /// A feed of text posts.
    typealias Post = AreaPost<String>

    /// Text, whether an identifier that travels on a wire may hold it, and how a test's name shows it.
    struct Sample: Sendable, CustomTestStringConvertible {
        let text: String
        let isAdmitted: Bool
        let testDescription: String
    }

    /// Text at and past the limits: 1 to 128 bytes of UTF-8, counted in bytes, not characters.
    static let samples = [
        Sample(text: "a", isAdmitted: true, testDescription: "1 byte"),
        Sample(text: String(repeating: "a", count: 128), isAdmitted: true, testDescription: "128 bytes"),
        Sample(text: String(repeating: "अ", count: 42), isAdmitted: true, testDescription: "42 characters, 126 bytes"),
        Sample(text: "", isAdmitted: false, testDescription: "empty"),
        Sample(text: String(repeating: "a", count: 129), isAdmitted: false, testDescription: "129 bytes"),
        Sample(text: String(repeating: "अ", count: 43), isAdmitted: false, testDescription: "43 characters, 129 bytes")
    ]

    /// Expects `Identifier` to hold the sample's text exactly when it's admitted, to decode it through the same check,
    /// and to encode as the bare text.
    func expectLimits<Identifier: RawRepresentable<String> & Codable & Equatable>(
        _: Identifier.Type,
        _ sample: Sample,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let made = Identifier(rawValue: sample.text)
        #expect(made?.rawValue == (sample.isAdmitted ? sample.text : nil), "\(Identifier.self)",
                sourceLocation: sourceLocation)
        let json = try JSONEncoder().encode(sample.text)
        #expect((try? JSONDecoder().decode(Identifier.self, from: json)) == made, "\(Identifier.self)",
                sourceLocation: sourceLocation)
        if let made {
            #expect(try JSONEncoder().encode(made) == json, "\(Identifier.self)", sourceLocation: sourceLocation)
        }
    }

    /// A post that expires at `expirationDate`, or lasts when it's nil.
    static func post(expirationDate: Date?) throws -> Post {
        Post(
            id: try #require(Post.ID(rawValue: "1")),
            author: try #require(PersonID(rawValue: "author")),
            scope: AreaScope(Places.jutland, lengths: 3...6),
            creationDate: testStartDate,
            expirationDate: expirationDate,
            body: "Found: a blue umbrella"
        )
    }

    // MARK: Identifiers

    @Test("A post's ID, address, key and write key hold 1 to 128 bytes of UTF-8, and decode through that check",
          arguments: samples)
    func idLimitsFollowRuling7(sample: Sample) throws {
        try expectLimits(Post.ID.self, sample)
        try expectLimits(Post.Address.self, sample)
        try expectLimits(Post.Key.self, sample)
        try expectLimits(Post.WriteKey.self, sample)
    }

    @Test("A write key made on the device is admitted, and new each time")
    func writeKeyIsNewEachTime() {
        let first = Post.WriteKey()
        #expect(Post.WriteKey(rawValue: first.rawValue) == first)
        #expect(Post.WriteKey() != first)
    }

    @Test("Two feeds' identifiers are different types, so one feed's ID can't stand for another's")
    func feedsKeepTheirIdentifiersApart() {
        #expect(ObjectIdentifier(AreaPost<String>.ID.self) != ObjectIdentifier(AreaPost<Int>.ID.self))
    }

    // MARK: A page's cursor

    @Test("A page's cursor holds 1 byte to 4 KiB of UTF-8, as the backend wrote it",
          arguments: [(1, true), (4096, true), (0, false), (4097, false)])
    func cursorHoldsUpTo4KiB(byteCount: Int, isAdmitted: Bool) {
        let text = String(repeating: "c", count: byteCount)
        #expect(Post.Page.Cursor(rawValue: text)?.rawValue == (isAdmitted ? text : nil))
    }

    // MARK: Expiry

    @Test("A post is expired from its expiration date on, and one with none never is")
    func isExpiredAtItsDate() throws {
        let expiration = testStartDate.addingTimeInterval(60 * 60)
        let post = try Self.post(expirationDate: expiration)
        #expect(post.isExpired(at: expiration.addingTimeInterval(-1)) == false)
        #expect(post.isExpired(at: expiration))
        #expect(post.isExpired(at: expiration.addingTimeInterval(1)))
        #expect(try Self.post(expirationDate: nil).isExpired(at: .distantFuture) == false)
    }
}
