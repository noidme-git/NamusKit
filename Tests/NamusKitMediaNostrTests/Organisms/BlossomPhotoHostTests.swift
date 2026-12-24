import Foundation
import NamusKitAPI
import NamusKitMedia
import NamusKitMediaNostr
import NamusKitNostr
import NamusKitTesting
import Testing

/// A Blossom photo host against Blossom servers in memory: what it sends to publish a photo and its thumbnail, and to
/// take them down, the authorizations a fake signer signs for each, and how the servers' answers become a
/// `MediaError`. "photo" hashes to 55c64d0f… and "thumbnail" to 80f61f96… (SHA-256, as `shasum -a 256` gives them).
@Suite(.timeLimit(.minutes(1)))
struct BlossomPhotoHostTests {
    static let image = Data("photo".utf8)
    static let imageHash = "55c64d0fcd6f9d5f7c828093857e3fdfda68478bb4e9bd24d481ef391c7804e8"
    static let thumbnail = Data("thumbnail".utf8)
    static let thumbnailHash = "80f61f96184524ba54db767ed49487392430ad26bf5cf2ef689905f3400325d7"
    /// The SHA-256 of "other".
    static let otherHash = "d9298a10d1b0735837dc4bd85dac641b0f3cef27a47e5d53a54f2f3f5b2fcffa"
    static let now = Date(timeIntervalSince1970: 1_700_000_000)

    let signer = FakeSigner(PrivateKey(testSeed: "seller"))

    /// A prepared photo of "photo", 1200×800, with its thumbnail of "thumbnail" unless `thumbnail` is false.
    static func photo(metadata: MetadataPolicy = .removeAll, thumbnail: Bool = true) -> PreparedPhoto {
        PreparedPhoto(
            image: EncodedImage(data: image, format: .jpeg, pixelSize: PixelSize(width: 1200, height: 800)),
            thumbnail: thumbnail
                ? EncodedImage(data: Self.thumbnail, format: .jpeg, pixelSize: PixelSize(width: 320, height: 213))
                : nil,
            metadata: metadata
        )
    }

    /// A host that publishes to `servers` in order, keeping `copies`, through a client that may reach them all and
    /// sends each request once.
    func host(_ servers: [FakeBlossomServer], copies: Int = 1) -> BlossomPhotoHost {
        let client = BlossomClient(
            servers: servers.map(\.baseURL),
            route: servers[0].stub.makeRoute(),
            retryPolicy: .never,
            timeout: nil,
            clock: ImmediateClock(),
            now: { Self.now }
        )
        return BlossomPhotoHost(client: client, servers: servers.map(\.baseURL), signer: signer, copies: copies)
    }

    /// The authorization event a request carried, read back from its `Nostr <base64>` header.
    static func authorization(of request: RecordedRequest) throws -> Event {
        let header = try #require(request.value(forHTTPHeaderField: "Authorization"))
        let json = try #require(Data(base64Encoded: String(header.dropFirst("Nostr ".count))))
        return try Event(parsing: json)
    }

    /// Each request as its method and path, such as "HEAD /upload".
    static func lines(_ server: FakeBlossomServer) -> [String] {
        server.requests.map { "\($0.method.rawValue) \($0.url.path)" }
    }

    // MARK: Publishing

    @Test func uploadsImageAndThumbnail() async throws {
        let server = FakeBlossomServer()

        let hosted = try await host([server]).publish(Self.photo())

        #expect(hosted == HostedPhoto(
            url: server.url(of: Self.imageHash),
            thumbnailURL: server.url(of: Self.thumbnailHash),
            contentHash: try ContentHash(hexEncoded: Self.imageHash),
            thumbnailHash: try ContentHash(hexEncoded: Self.thumbnailHash),
            pixelSize: PixelSize(width: 1200, height: 800),
            mimeType: "image/jpeg",
            byteCount: 5
        ))
        #expect(Self.lines(server) == [
            "HEAD /\(Self.imageHash)", "HEAD /upload", "PUT /upload",
            "HEAD /\(Self.thumbnailHash)", "HEAD /upload", "PUT /upload"
        ])
        #expect(server.requests.filter { $0.method == .put }.map(\.body) == [Self.image, Self.thumbnail])
        #expect(server.kept == [Self.imageHash, Self.thumbnailHash])
    }

    @Test func aPhotoWithoutAThumbnailIsPublishedAlone() async throws {
        let server = FakeBlossomServer()

        let hosted = try await host([server]).publish(Self.photo(thumbnail: false))

        #expect(hosted.thumbnailURL == nil)
        #expect(hosted.thumbnailHash == nil)
        #expect(Self.lines(server) == ["HEAD /\(Self.imageHash)", "HEAD /upload", "PUT /upload"])
    }

    @Test func existingNotSentAgain() async throws {
        let server = FakeBlossomServer(keeping: [Self.imageHash])

        let hosted = try await host([server]).publish(Self.photo())

        #expect(hosted.url == server.url(of: Self.imageHash))
        #expect(Self.lines(server) == [
            "HEAD /\(Self.imageHash)", "HEAD /\(Self.thumbnailHash)", "HEAD /upload", "PUT /upload"
        ])
        #expect(server.requests.filter { $0.method == .put }.map(\.body) == [Self.thumbnail])
    }

    @Test func authNamesHashAndExpires() async throws {
        let server = FakeBlossomServer()

        _ = try await host([server]).publish(Self.photo())

        let signed = try server.requests.filter { $0.method != .head || $0.url.path == "/upload" }
            .map(Self.authorization)
        #expect(signed.count == 4)
        let hashes = [Self.imageHash, Self.imageHash, Self.thumbnailHash, Self.thumbnailHash]
        for (authorization, hash) in zip(signed, hashes) {
            #expect(authorization.kind.rawValue == 24242)
            #expect(authorization.author == signer.publicKey)
            #expect(authorization.createdAt == Self.now)
            #expect(authorization.tags.map(\.fields) == [
                ["t", "upload"], ["x", hash], ["expiration", "1700000600"], ["server", server.host]
            ])
        }
        let asked = server.requests.filter { $0.method == .head && $0.url.path != "/upload" }
        #expect(asked.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == nil })
    }

    @Test func wrongHashRefused() async throws {
        let server = FakeBlossomServer(responses: [
            .status(404), .status(200), FakeBlossomServer.descriptor(hash: Self.otherHash, size: 5)
        ])

        await #expect(throws: MediaError.hostRefused) { try await host([server]).publish(Self.photo()) }
        #expect(Self.lines(server) == ["HEAD /\(Self.imageHash)", "HEAD /upload", "PUT /upload"])
    }

    @Test func preflightRefusalStops() async throws {
        let server = FakeBlossomServer(responses: [.status(404), .status(413)])

        await #expect(throws: MediaError.tooLarge) { try await host([server]).publish(Self.photo()) }
        #expect(Self.lines(server) == ["HEAD /\(Self.imageHash)", "HEAD /upload"])
        #expect(server.kept.isEmpty)
    }

    @Test(arguments: [MetadataPolicy.removeLocation, .keepAll])
    func aPhotoThatKeepsMetadataIsRefusedBeforeAnyRequest(metadata: MetadataPolicy) async throws {
        let server = FakeBlossomServer()

        await #expect(throws: MediaError.metadataNotRemoved) {
            try await host([server]).publish(Self.photo(metadata: metadata))
        }
        #expect(server.requests.isEmpty)
        #expect(signer.requests.isEmpty)
    }

    @Test func copiesAreMirroredFromTheFirstServer() async throws {
        let first = FakeBlossomServer()
        let second = FakeBlossomServer(keeping: [Self.thumbnailHash])
        let spare = FakeBlossomServer()

        let hosted = try await host([first, second, spare], copies: 2).publish(Self.photo())

        #expect(hosted.url == first.url(of: Self.imageHash))
        #expect(hosted.thumbnailURL == first.url(of: Self.thumbnailHash))
        #expect(Self.lines(second) == ["HEAD /\(Self.imageHash)", "PUT /mirror", "HEAD /\(Self.thumbnailHash)"])
        let mirror = try #require(second.requests.first { $0.method == .put })
        let body = try JSONDecoder().decode([String: String].self, from: mirror.body)
        #expect(body == ["url": first.url(of: Self.imageHash).absoluteString])
        #expect(try Self.authorization(of: mirror).tags.map(\.fields) == [
            ["t", "upload"], ["x", Self.imageHash], ["expiration", "1700000600"], ["server", second.host]
        ])
        #expect(second.kept == [Self.imageHash, Self.thumbnailHash])
        #expect(spare.requests.isEmpty)
    }

    // MARK: Taking down

    /// A host that keeps one copy now still takes down the copy the second server kept while it kept two.
    @Test func deleteSignsDeleteAuth() async throws {
        let first = FakeBlossomServer(keeping: [Self.imageHash, Self.thumbnailHash])
        let second = FakeBlossomServer(keeping: [Self.imageHash])
        let photoHost = host([first, second], copies: 1)
        let hosted = HostedPhoto(
            url: first.url(of: Self.imageHash),
            thumbnailURL: first.url(of: Self.thumbnailHash),
            contentHash: try ContentHash(hexEncoded: Self.imageHash),
            thumbnailHash: try ContentHash(hexEncoded: Self.thumbnailHash),
            pixelSize: PixelSize(width: 1200, height: 800),
            mimeType: "image/jpeg",
            byteCount: 5
        )

        try await photoHost.remove(hosted)

        for server in [first, second] {
            #expect(Self.lines(server) == ["DELETE /\(Self.imageHash)", "DELETE /\(Self.thumbnailHash)"])
            let tags = try server.requests.map { try Self.authorization(of: $0).tags.map(\.fields) }
            #expect(tags == [Self.imageHash, Self.thumbnailHash].map { hash in
                [["t", "delete"], ["x", hash], ["expiration", "1700000600"], ["server", server.host]]
            })
            #expect(server.kept.isEmpty)
        }
    }

    // MARK: The servers' answers

    @Test(arguments: [("30", Duration.seconds(30)), (nil, nil)] as [(String?, Duration?)])
    func rateLimitedMaps(retryAfter: String?, wait: Duration?) async throws {
        let headers = retryAfter.map { ["Retry-After": $0] } ?? [:]
        let server = FakeBlossomServer(responses: [.status(429, headers: headers)])
        let hosted = HostedPhoto(
            url: server.url(of: Self.imageHash),
            contentHash: try ContentHash(hexEncoded: Self.imageHash),
            pixelSize: PixelSize(width: 1200, height: 800),
            mimeType: "image/jpeg",
            byteCount: 5
        )

        await #expect(throws: MediaError.rateLimited(retryAfter: wait)) { try await host([server]).remove(hosted) }
    }

    @Test(arguments: [
        (.status(503), .hostUnavailable),
        (.status(500), .hostUnavailable),
        (.failure(.notConnectedToInternet), .hostUnavailable),
        (.status(401), .unauthorized),
        (.status(403), .unauthorized),
        (.status(413), .tooLarge),
        (.status(429), .rateLimited(retryAfter: nil)),
        (.status(400), .hostRefused),
        (.status(415), .hostRefused)
    ] as [(StubResponse, MediaError)])
    func eachRefusalBecomesAHostError(answer: StubResponse, error: MediaError) async throws {
        let server = FakeBlossomServer(responses: [.status(404), answer])

        await #expect(throws: error) { try await host([server]).publish(Self.photo()) }
    }

    @Test func aSignerThatRefusesLeavesTheRequestUnauthorized() async throws {
        let server = FakeBlossomServer()
        let client = BlossomClient(
            servers: [server.baseURL], route: server.stub.makeRoute(), retryPolicy: .never, timeout: nil,
            clock: ImmediateClock(), now: { Self.now }
        )
        let refusing = FakeSigner(PrivateKey(testSeed: "seller"), fallback: .refusal)
        let host = BlossomPhotoHost(client: client, servers: [server.baseURL], signer: refusing)

        await #expect(throws: MediaError.unauthorized) { try await host.publish(Self.photo()) }
        #expect(server.requests.filter { $0.method == .put }.isEmpty)
    }

    @Test func aPublishCancelledWhileItsSignerWaitsEndsAsCancelled() async throws {
        let server = FakeBlossomServer()
        let clock = ManualClock()
        let client = BlossomClient(
            servers: [server.baseURL], route: server.stub.makeRoute(), retryPolicy: .never, timeout: nil,
            clock: ImmediateClock(), now: { Self.now }
        )
        let waiting = FakeSigner(PrivateKey(testSeed: "seller"), delay: .seconds(30), clock: clock)
        let host = BlossomPhotoHost(client: client, servers: [server.baseURL], signer: waiting)
        let publishing = Task { try await host.publish(Self.photo()) }
        await clock.waitForSleepers(count: 1)
        publishing.cancel()

        await #expect(throws: MediaError.cancelled) { try await publishing.value }
    }
}
