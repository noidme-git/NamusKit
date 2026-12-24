import Foundation
import NamusKitAPI
import NamusKitNostr
import NamusKitTesting
import Synchronization
import Testing

/// A Blossom client against a fake host: what each call sends, the kind-24242 authorization a fake signer signs for it
/// (BUD-01), and the answers it refuses. "hello" hashes to 2cf24dba… (SHA-256, as `shasum -a 256` gives it).
@Suite(.timeLimit(.minutes(1)))
struct BlossomClientTests {
    static let bytes = Data("hello".utf8)
    static let hash = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"
    /// The SHA-256 of "other".
    static let otherHash = "d9298a10d1b0735837dc4bd85dac641b0f3cef27a47e5d53a54f2f3f5b2fcffa"

    let server: StubServer
    let client: BlossomClient
    let signer = FakeSigner(alice)

    init() {
        server = StubServer { request in
            switch (request.method, request.url.path) {
            case (.head, "/upload"): .status(200)
            case (.put, "/upload"): Self.descriptor(hash: Self.hash, size: 5)
            default: .status(404)
            }
        }
        client = Self.client(for: server)
    }

    static func client(for server: StubServer, now: @escaping @Sendable () -> Date = { fixedNow }) -> BlossomClient {
        BlossomClient(
            servers: [server.baseURL], route: server.makeRoute(), timeout: nil, clock: ImmediateClock(), now: now
        )
    }

    static func descriptor(hash: String, size: Int) -> StubResponse {
        .text(
            #"{"url":"https://cdn.example.com/\#(hash).jpg","sha256":"\#(hash)","size":\#(size),"#
                + #""type":"image/jpeg","uploaded":1700000000}"#,
            headers: ["Content-Type": "application/json"]
        )
    }

    /// The authorization event a request carried, read back from its `Nostr <base64>` header.
    static func authorization(of request: RecordedRequest) throws -> Event {
        let header = try #require(request.value(forHTTPHeaderField: "Authorization"))
        #expect(header.hasPrefix("Nostr "))
        let json = try #require(Data(base64Encoded: String(header.dropFirst("Nostr ".count))))
        return try Event(parsing: json)
    }

    // MARK: Uploading

    @Test func anUploadAsksFirstThenSendsTheBytesSignedForThem() async throws {
        let url = try await client.upload(Self.bytes, contentType: "image/jpeg", to: server.baseURL, signedBy: signer)

        #expect(url == server.baseURL.appending(path: Self.hash))
        let requests = server.requests
        #expect(requests.map(\.method) == [.head, .put])
        #expect(requests.map(\.url.path) == ["/upload", "/upload"])
        let preflight = requests[0]
        #expect(preflight.value(forHTTPHeaderField: "X-SHA-256") == Self.hash)
        #expect(preflight.value(forHTTPHeaderField: "X-Content-Length") == "5")
        #expect(preflight.value(forHTTPHeaderField: "X-Content-Type") == "image/jpeg")
        let upload = requests[1]
        #expect(upload.body == Self.bytes)
        #expect(upload.value(forHTTPHeaderField: "Content-Type") == "image/jpeg")
        #expect(upload.value(forHTTPHeaderField: "X-SHA-256") == Self.hash)
        for request in requests {
            let authorization = try Self.authorization(of: request)
            #expect(authorization.kind.rawValue == 24242)
            #expect(authorization.author == alice.publicKey)
            #expect(authorization.createdAt == fixedNow)
            #expect(authorization.tags.map(\.fields) == [
                ["t", "upload"],
                ["x", Self.hash],
                ["expiration", "1700000600"],
                ["server", server.host]
            ])
        }
    }

    @Test func aRefusedPreflightSendsNoBytes() async throws {
        let server = StubServer(responses: [.status(413, headers: ["X-Reason": "too large"])])
        let client = Self.client(for: server)

        let error = await #expect(throws: APIError.self) {
            try await client.upload(Self.bytes, contentType: "image/jpeg", to: server.baseURL, signedBy: signer)
        }
        #expect(error?.statusCode == 413)
        #expect(server.requests.map(\.method) == [.head])
    }

    @Test(arguments: [404, 405, 501])
    func aHostWithoutAPreflightStillTakesTheUpload(status: Int) async throws {
        let server = StubServer(responses: [.status(status), Self.descriptor(hash: Self.hash, size: 5)])
        let client = Self.client(for: server)

        let url = try await client.upload(Self.bytes, contentType: "image/jpeg", to: server.baseURL, signedBy: signer)

        #expect(url == server.baseURL.appending(path: Self.hash))
        #expect(server.requests.map(\.method) == [.head, .put])
    }

    @Test(arguments: [(otherHash, 5), (hash, 6)])
    func anAnswerThatDescribesOtherBytesFailsTheUpload(hash: String, size: Int) async throws {
        let server = StubServer(responses: [.status(200), Self.descriptor(hash: hash, size: size)])
        let client = Self.client(for: server)

        let error = await #expect(throws: APIError.self) {
            try await client.upload(Self.bytes, contentType: "image/jpeg", to: server.baseURL, signedBy: signer)
        }
        guard case .decodingFailed = error else {
            Issue.record("Expected a decoding failure, got \(String(describing: error))")
            return
        }
    }

    @Test func eachAttemptCarriesAnAuthorizationOfItsOwn() async throws {
        let server = StubServer(responses: [.status(200), .status(503), Self.descriptor(hash: Self.hash, size: 5)])
        let seconds = Atomic(0)
        let client = Self.client(for: server) {
            fixedNow.addingTimeInterval(TimeInterval(seconds.add(1, ordering: .relaxed).newValue))
        }

        _ = try await client.upload(Self.bytes, contentType: "image/jpeg", to: server.baseURL, signedBy: signer)

        let uploads = server.requests.filter { $0.method == .put }
        #expect(uploads.count == 2)
        let dates = try uploads.map { try Self.authorization(of: $0).createdAt }
        #expect(dates[0] < dates[1])
        #expect(signer.requests.count == 3)
    }

    @Test func anUploadToAHostOffTheListIsNeverSent() async throws {
        let elsewhere = StubServer()
        await #expect(throws: APIError.self) {
            try await client.upload(Self.bytes, contentType: "image/jpeg", to: elsewhere.baseURL, signedBy: signer)
        }
        #expect(server.requests.isEmpty)
        #expect(elsewhere.requests.isEmpty)
    }

    @Test func aSignerThatSignsSomethingElseStopsTheRequest() async throws {
        let signer = FakeSigner(alice, fallback: .wrongSignature)
        let error = await #expect(throws: APIError.self) {
            try await client.upload(Self.bytes, contentType: "image/jpeg", to: server.baseURL, signedBy: signer)
        }
        guard case .signingFailed(let cause) = error else {
            Issue.record("Expected a signing failure, got \(String(describing: error))")
            return
        }
        #expect(cause as? SignerError == .invalidAnswer)
        #expect(server.requests.isEmpty)
    }

    @Test func aSignerThatRefusesStopsTheRequest() async throws {
        let signer = FakeSigner(alice, fallback: .refusal)
        let error = await #expect(throws: APIError.self) {
            try await client.delete(server.baseURL.appending(path: Self.hash), signedBy: signer)
        }
        guard case .signingFailed(let cause) = error else {
            Issue.record("Expected a signing failure, got \(String(describing: error))")
            return
        }
        #expect(cause as? SignerError == .refused)
        #expect(server.requests.isEmpty)
    }

    /// The person's signer is still deciding when the upload is cancelled: the upload ends as a cancelled request does.
    @Test func anUploadCancelledWhileItsSignerWaitsEndsAsCancelled() async throws {
        let clock = ManualClock()
        let signer = FakeSigner(alice, delay: .seconds(30), clock: clock)
        let uploading = Task { [client, server] in
            try await client.upload(Self.bytes, contentType: "image/jpeg", to: server.baseURL, signedBy: signer)
        }
        await clock.waitForSleepers(count: 1)
        uploading.cancel()

        let error = await #expect(throws: APIError.self) { try await uploading.value }
        guard case .cancelled = error else {
            Issue.record("Expected a cancelled request, got \(String(describing: error))")
            return
        }
        #expect(server.requests.isEmpty)
    }

    // MARK: Fetching

    @Test func aFetchedBlobIsTheBytesItsAddressNames() async throws {
        let server = StubServer(responses: [.status(200, body: Self.bytes)])
        let client = Self.client(for: server)

        let url = server.baseURL.appending(path: "\(Self.hash).jpg")
        #expect(try await client.blob(at: url) == Self.bytes)
        #expect(server.requests.map(\.url.path) == ["/\(Self.hash).jpg"])
        #expect(server.requests[0].value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func aBlobWhoseBytesHashToAnotherAddressIsRefused() async throws {
        let server = StubServer(responses: [.status(200, body: Data("other".utf8))])
        let client = Self.client(for: server)

        let error = await #expect(throws: APIError.self) {
            try await client.blob(at: server.baseURL.appending(path: Self.hash))
        }
        guard case .decodingFailed = error else {
            Issue.record("Expected a decoding failure, got \(String(describing: error))")
            return
        }
    }

    @Test func aURLThatIsntABlobOnTheClientsServersIsNeverRequested() async throws {
        let elsewhere = StubServer(responses: [.status(200, body: Self.bytes)])
        let urls = [
            elsewhere.baseURL.appending(path: Self.hash),
            server.baseURL.appending(path: "photo.jpg"),
            server.baseURL.appending(path: Self.hash.uppercased()),
            server.baseURL.appending(path: "folder").appending(path: Self.hash),
            URL(string: "http://\(server.host)/\(Self.hash)")!
        ]
        for url in urls {
            await #expect(throws: APIError.self) { try await client.blob(at: url) }
        }
        #expect(server.requests.isEmpty)
        #expect(elsewhere.requests.isEmpty)
    }

    // MARK: Addresses

    @Test func aBlobsCanonicalURLIsItsServerAndHashWhateverItsExtension() {
        let canonical = server.baseURL.appending(path: Self.hash)
        let elsewhere = StubServer(responses: [])

        #expect(client.canonicalURL(of: server.baseURL.appending(path: "\(Self.hash).jpg")) == canonical)
        #expect(client.canonicalURL(of: canonical) == canonical)
        #expect(client.canonicalURL(of: server.baseURL.appending(path: "photo.jpg")) == nil)
        #expect(client.canonicalURL(of: elsewhere.baseURL.appending(path: Self.hash)) == nil)
    }

    // MARK: Deleting

    @Test func aDeleteIsSignedForThatBlob() async throws {
        let server = StubServer(responses: [.status(200)])
        let client = Self.client(for: server)

        try await client.delete(server.baseURL.appending(path: "\(Self.hash).jpg"), signedBy: signer)

        let request = try #require(server.requests.first)
        #expect(request.method == .delete)
        #expect(request.url.path == "/\(Self.hash)")
        #expect(try Self.authorization(of: request).tags.map(\.fields) == [
            ["t", "delete"],
            ["x", Self.hash],
            ["expiration", "1700000600"],
            ["server", server.host]
        ])
    }

    @Test func deletingABlobThatsGoneSucceeds() async throws {
        let server = StubServer(responses: [.status(404)])
        try await Self.client(for: server).delete(server.baseURL.appending(path: Self.hash), signedBy: signer)
        #expect(server.requests.count == 1)
    }

    @Test func aRefusedDeleteFails() async throws {
        let server = StubServer(responses: [.status(403)])
        let error = await #expect(throws: APIError.self) {
            try await Self.client(for: server).delete(server.baseURL.appending(path: Self.hash), signedBy: signer)
        }
        #expect(error?.statusCode == 403)
    }
}

// MARK: - Asking for a blob, and copies

extension BlossomClientTests {
    // MARK: Asking for a blob

    @Test func aBlobTheServerKeepsExistsAskedForByItsHashAlone() async throws {
        let server = StubServer(responses: [.status(200)])
        let client = Self.client(for: server)

        #expect(try await client.exists(server.baseURL.appending(path: "\(Self.hash).jpg")))

        let request = try #require(server.requests.first)
        #expect(server.requests.count == 1)
        #expect(request.method == .head)
        #expect(request.url.path == "/\(Self.hash)")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func aBlobTheServerDoesntKeepDoesntExist() async throws {
        let server = StubServer(responses: [.status(404)])
        #expect(try await Self.client(for: server).exists(server.baseURL.appending(path: Self.hash)) == false)
        #expect(server.requests.map(\.method) == [.head])
    }

    @Test func aRefusedQuestionFails() async throws {
        let server = StubServer(responses: [.status(403)])
        let error = await #expect(throws: APIError.self) {
            try await Self.client(for: server).exists(server.baseURL.appending(path: Self.hash))
        }
        #expect(error?.statusCode == 403)
    }

    @Test func aBlobOffTheListIsNeverAskedFor() async throws {
        let elsewhere = StubServer(responses: [.status(200)])
        await #expect(throws: APIError.self) { try await client.exists(elsewhere.baseURL.appending(path: Self.hash)) }
        #expect(elsewhere.requests.isEmpty)
    }

    // MARK: Mirroring

    /// A client that may reach `source` and `target`, both on the stub route.
    static func client(for source: StubServer, and target: StubServer) -> BlossomClient {
        BlossomClient(
            servers: [source.baseURL, target.baseURL],
            route: source.makeRoute(),
            timeout: nil,
            clock: ImmediateClock(),
            now: { fixedNow }
        )
    }

    @Test func aMirrorAsksTheOtherServerToCopyTheBlobSignedForItsHash() async throws {
        let source = StubServer()
        let target = StubServer(responses: [Self.descriptor(hash: Self.hash, size: 5)])
        let client = Self.client(for: source, and: target)
        let url = source.baseURL.appending(path: Self.hash)

        let copy = try await client.mirror(url, to: target.baseURL, signedBy: signer)

        #expect(copy == target.baseURL.appending(path: Self.hash))
        #expect(source.requests.isEmpty)
        let request = try #require(target.requests.first)
        #expect(target.requests.count == 1)
        #expect(request.method == .put)
        #expect(request.url.path == "/mirror")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try JSONDecoder().decode([String: String].self, from: request.body)
        #expect(body == ["url": url.absoluteString])
        let authorization = try Self.authorization(of: request)
        #expect(authorization.kind.rawValue == 24242)
        #expect(authorization.author == alice.publicKey)
        #expect(authorization.tags.map(\.fields) == [
            ["t", "upload"],
            ["x", Self.hash],
            ["expiration", "1700000600"],
            ["server", target.host]
        ])
    }

    @Test func aMirrorWhoseAnswerDescribesOtherBytesFails() async throws {
        let source = StubServer()
        let target = StubServer(responses: [Self.descriptor(hash: Self.otherHash, size: 5)])

        let error = await #expect(throws: APIError.self) {
            try await Self.client(for: source, and: target)
                .mirror(source.baseURL.appending(path: Self.hash), to: target.baseURL, signedBy: signer)
        }
        guard case .decodingFailed = error else {
            Issue.record("Expected a decoding failure, got \(String(describing: error))")
            return
        }
    }

    @Test func aMirrorOffTheListIsNeverSent() async throws {
        let elsewhere = StubServer()
        await #expect(throws: APIError.self) {
            try await client.mirror(elsewhere.baseURL.appending(path: Self.hash), to: server.baseURL, signedBy: signer)
        }
        await #expect(throws: APIError.self) {
            try await client.mirror(server.baseURL.appending(path: Self.hash), to: elsewhere.baseURL, signedBy: signer)
        }
        #expect(server.requests.isEmpty)
        #expect(elsewhere.requests.isEmpty)
        #expect(signer.requests.isEmpty)
    }
}
