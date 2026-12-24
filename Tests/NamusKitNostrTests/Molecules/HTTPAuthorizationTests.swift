import Foundation
import NamusKitAPI
@testable import NamusKitNostr
import NamusKitTesting
import Synchronization
import Testing

/// A credential for one HTTP request (NIP-98): an event of kind 27235 that names the request's URL, its method and its
/// body's SHA-256, signed through a ``NostrSigner`` and carried in the `Authorization` header as `Nostr` and the
/// event's JSON in base64, the standard alphabet with its padding, as a server reads it.
///
/// One test key signs through a ``FakeSigner``, which answers as the key does, or refuses as the test says.
@Suite(.timeLimit(.minutes(1)))
struct HTTPAuthorizationTests {
    /// The key the credentials are signed by: a test key, which protects nothing.
    let signer = FakeSigner(PrivateKey(testSeed: "http-author"))
    /// A request's URL, with a query.
    let url = URL(string: "https://api.example.com/v1/items/42?view=full&sort=new")!

    /// The fields of every tag of `authorization`'s event, in order.
    func tags(of authorization: HTTPAuthorization) -> [[String]] {
        authorization.event.tags.map(\.fields)
    }

    @Test func theEventNamesTheRequestsURLAndMethodByItsSigner() async throws {
        let authorization = try await HTTPAuthorization(url: url, method: .get, createdAt: fixedNow, signedBy: signer)

        #expect(authorization.event.kind.rawValue == 27235)
        #expect(authorization.event.author == signer.publicKey)
        #expect(authorization.event.createdAt == fixedNow)
        #expect(authorization.event.content.isEmpty)
        #expect(tags(of: authorization) == [
            ["u", "https://api.example.com/v1/items/42?view=full&sort=new"],
            ["method", "GET"]
        ])
    }

    @Test("A fragment never reaches the server, so the URL the credential names leaves it out")
    func theURLLeavesOutAFragment() async throws {
        let withFragment = URL(string: "https://api.example.com/v1/items/42?view=full#reviews")!
        let authorization = try await HTTPAuthorization(
            url: withFragment, method: .get, createdAt: fixedNow, signedBy: signer
        )
        #expect(tags(of: authorization).first == ["u", "https://api.example.com/v1/items/42?view=full"])
    }

    @Test("The header is the scheme Nostr, a space, and the event's JSON in standard base64 with its padding")
    func theHeaderCarriesTheEventInBase64() async throws {
        let authorization = try await HTTPAuthorization(
            url: url, method: .delete, createdAt: fixedNow, signedBy: signer
        )
        let header = authorization.headerValue

        #expect(header.hasPrefix("Nostr "))
        let credential = String(header.dropFirst("Nostr ".count))
        let alphabet = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=")
        #expect(credential.allSatisfy(alphabet.contains))
        #expect(credential.count.isMultiple(of: 4))
        // Read as a server reads it: strictly, its ID and signature checked.
        let json = try #require(Data(base64Encoded: credential))
        #expect(try Event(parsing: json) == authorization.event)
    }

    @Test func aSignerThatSaysNoMakesNoCredential() async throws {
        let refusing = FakeSigner(PrivateKey(testSeed: "http-author"), answers: [.refusal])
        await #expect(throws: SignerError.refused) {
            try await HTTPAuthorization(url: url, method: .get, createdAt: fixedNow, signedBy: refusing)
        }
    }

    // MARK: The body

    @Test("A body is named by its SHA-256 in lowercase hex, after the URL and the method")
    func aBodyIsNamedByItsHash() async throws {
        let authorization = try await HTTPAuthorization(
            url: url, method: .put, body: Data("hello".utf8), createdAt: fixedNow, signedBy: signer
        )
        // The SHA-256 of "hello", as `shasum -a 256` gives it.
        #expect(tags(of: authorization) == [
            ["u", "https://api.example.com/v1/items/42?view=full&sort=new"],
            ["method", "PUT"],
            ["payload", "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"]
        ])
    }

    @Test("A request with no body, or an empty one, names no body", arguments: [Data?.none, Data()])
    func noBodyIsNamedForNone(_ body: Data?) async throws {
        let authorization = try await HTTPAuthorization(
            url: url, method: .post, body: body, createdAt: fixedNow, signedBy: signer
        )
        #expect(tags(of: authorization).map(\.first) == ["u", "method"])
    }

    // MARK: Every attempt

    @Test("Every attempt a client sends carries a credential made for what it sends, dated as it goes")
    func everyAttemptIsSignedAfresh() async throws {
        let server = StubServer(responses: [.status(503), .status(204)])
        let dates = CredentialDates()
        let middleware = SigningMiddleware.httpAuthorization(signedBy: signer) { dates.next() }
        let client = APIClient(
            baseURL: server.baseURL.appending(path: "v1/"),
            route: server.makeRoute(),
            middleware: [middleware],
            timeout: nil,
            clock: ImmediateClock()
        )
        let body = Data(#"{"name":"lamp"}"#.utf8)

        try await client.send(Endpoint<Void>(method: .put, path: "items/42", body: .data(body)))

        let requests = server.requests
        #expect(requests.count == 2)
        for (attempt, request) in requests.enumerated() {
            let header = try #require(request.value(forHTTPHeaderField: "Authorization"))
            let event = try Event(parsing: try #require(Data(base64Encoded: String(header.dropFirst("Nostr ".count)))))
            #expect(event.createdAt == fixedNow.addingTimeInterval(TimeInterval(30 * attempt)))
            // The SHA-256 of the body, as `shasum -a 256` gives it.
            #expect(event.tags.map(\.fields) == [
                ["u", request.url.absoluteString],
                ["method", "PUT"],
                ["payload", "c9911142467923550b9b264f31d22f7820e4c4d41f885b01e256693f732d0696"]
            ])
        }
    }

    @Test func aSignerThatSaysNoStopsTheRequestBeforeItsSent() async throws {
        let server = StubServer(responses: [.status(204)])
        let refusing = FakeSigner(PrivateKey(testSeed: "http-author"), answers: [.refusal])
        let client = APIClient(
            baseURL: server.baseURL,
            route: server.makeRoute(),
            middleware: [SigningMiddleware.httpAuthorization(signedBy: refusing) { fixedNow }],
            timeout: nil,
            clock: ImmediateClock()
        )

        let failure = await #expect(throws: APIError.self) { try await client.send(Endpoint<Void>(path: "items")) }

        guard case .signingFailed(let error) = failure else {
            Issue.record("Expected a signing failure, got \(String(describing: failure))")
            return
        }
        #expect(error as? SignerError == .refused)
        #expect(server.requests.isEmpty)
    }
}

/// The dates of a client's credentials, each 30 seconds after the one before, from ``fixedNow``.
private final class CredentialDates: Sendable {
    private let count = Mutex(0)

    /// The next credential's date.
    func next() -> Date {
        count.withLock { count in
            defer { count += 1 }
            return fixedNow.addingTimeInterval(TimeInterval(30 * count))
        }
    }
}
