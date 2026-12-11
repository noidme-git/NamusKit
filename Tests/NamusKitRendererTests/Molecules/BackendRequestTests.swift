import Foundation
import NamusKitAPI
import NamusKitLanguage
import Testing
@testable import NamusKitRenderer

// Fixtures and expectations stay on one line each, so a case reads as the file or value it stands for.
// swiftlint:disable line_length

/// A request composed from an endpoint: its path and query hold each argument as plain text in its own segment or
/// value, and its body is canonical JSON of the declared keys, each value in the form a backend reads.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct BackendRequestTests {
    static let project = MiniProject.home(
        manifest: #""backends": { "api": { "baseURL": "https://api.example.com/v1/", "route": "direct" } }"#,
        body: #"{ "type": "Spacer" }"#
    )
    .with("data/items.namus.json", #"{ "namus": "0.1", "kind": "data", "id": "items", "endpoints": { "save": { "backend": "api", "method": "POST", "path": ["items", { "param": "id" }], "query": { "q": { "param": "term" } }, "params": { "id": "id", "term": "string?", "at": "date", "wait": "duration", "price": "money", "note": "string?" }, "body": { "at": { "param": "at" }, "wait": { "param": "wait" }, "price": { "param": "price" }, "note": { "param": "note" } }, "response": "string" } } }"#)

    func app() async throws -> ValidatedApp {
        try await TestLoader.load(Self.project.contents, adapters: try TestRegistrations.adapters())
    }

    /// The arguments, with `wait` as the length of time under test.
    func arguments(wait: Duration) -> [Identifier: Value] {
        ["id": .string("a/b%2F"), "term": .string("x+y&z"), "at": .date(TestRun.startDate), "wait": .duration(wait), "price": .money(amount: Decimal(string: "499.00") ?? 0, currencyCode: "INR"), "note": .null]
    }

    @Test func eachArgumentStaysTextInItsOwnSegmentOrValue() async throws {
        let request = try #require(BackendRequest(endpoint: "items.save", arguments: arguments(wait: .seconds(90)), in: try await app()))
        #expect(request.backend == "api" && request.method == .post)
        let id = "a/b%2F"
        #expect(request.path == "items/\(id)")
        #expect(request.path.description == "items/a%2Fb%252F")
        #expect(request.query == [URLQueryItem(name: "q", value: "x+y&z")])
        #expect(request.isWrite && !request.isIdempotent)
    }

    @Test func anOptionalQueryValueWithNoValueIsLeftOut() async throws {
        var given = arguments(wait: .seconds(90))
        given["term"] = .null
        let request = try #require(BackendRequest(endpoint: "items.save", arguments: given, in: try await app()))
        #expect(request.query.isEmpty)
    }

    /// Dates in RFC 3339, lengths of time as ISO 8601 text in whole days or whole seconds (and none past 999,999
    /// seconds that isn't whole days), money as its amount's text and its currency, and a null optional as null.
    @Test(arguments: [
        (Duration.seconds(2 * 86_400), #"{"at":"2026-01-01T00:00:00Z","note":null,"price":{"amount":"499","currency":"INR"},"wait":"P2D"}"#),
        (Duration.seconds(90), #"{"at":"2026-01-01T00:00:00Z","note":null,"price":{"amount":"499","currency":"INR"},"wait":"PT90S"}"#),
        (Duration.seconds(999_999), #"{"at":"2026-01-01T00:00:00Z","note":null,"price":{"amount":"499","currency":"INR"},"wait":"PT999999S"}"#),
        (Duration.seconds(1_000_001), nil),
        (Duration.milliseconds(1_500), nil)
    ])
    func theBodyIsCanonicalJSONInTheFormsABackendReads(_ wait: Duration, _ expected: String?) async throws {
        let request = BackendRequest(endpoint: "items.save", arguments: arguments(wait: wait), in: try await app())
        #expect(request?.body.map { String(decoding: $0, as: UTF8.self) } == expected)
    }
}
