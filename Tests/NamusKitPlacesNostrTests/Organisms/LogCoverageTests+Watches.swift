import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// What an area watch registrar logs under "places-nostr.watches", and the client that sends its requests under "api"
/// and "api.signing": what came of each request, with the watch's ID redacted. Never a watch's cells, topics, labels
/// or pass, the matcher's host or path, or the owner's key: each of them names "alice", or is a cell or host the tests
/// watch, and no message may show them.
extension LogCoverageTests {
    /// The category the registrar writes under.
    static let watches = "places-nostr.watches"
    /// The watches' owner: a test key, which protects nothing.
    static let watchOwner = PrivateKey(testSeed: "alice-watches")
    /// The cells alice watches.
    static let watchedCells = ["tdr1v", "tdr1y"]
    /// Alice's pass, which names her.
    static let alicesPass = Data("alice's pass".utf8)

    /// A registrar for alice's watches on `server`, signing with `signer`, alice's key by default.
    func registrar(
        on server: StubServer,
        signer: some NostrSigner = FakeSigner(LogCoverageTests.watchOwner)
    ) -> AreaWatchRegistrar {
        AreaWatchRegistrar(
            endpoint: server.baseURL.appending(path: "watch/v1/"),
            signer: signer,
            route: server.makeRoute(),
            timeout: nil,
            clock: ImmediateClock(),
            now: { Date(timeIntervalSince1970: 1_800_000_000) },
            log: log
        )
    }

    /// Registers alice's watch `id` with `registrar`, for a lifetime of `days`.
    static func registerAlicesWatch(_ id: String, with registrar: AreaWatchRegistrar, days: Int = 30) async throws {
        try await registrar.register(
            id,
            cover: AreaCover(cells: watchedCells.compactMap(Geohash.init(rawValue:))),
            query: AreaPostQuery(topics: ["alice-bikes"], labels: ["alice-free"]),
            kinds: [30402],
            quietPeriod: .seconds(900),
            pushPass: alicesPass,
            lifetime: .seconds(days * 86_400)
        )
    }

    /// What no entry may show: alice's name, her key and npub, her pass, the cells, and the server's host and path.
    func personal(of server: StubServer) -> [String] {
        let key = Self.watchOwner.publicKey
        let pass = Self.alicesPass.base64EncodedString()
        return ["alice", key.hexEncodedString(), key.npub, pass, server.host, ".test", "watch/v1"] + Self.watchedCells
    }

    @Test func aRegistrarLogsWhatComesOfEachRequest() async throws {
        let server = StubServer(responses: [.status(204), .status(204), .status(404), .status(401), .status(403)])
        let registrar = registrar(on: server)

        try await Self.registerAlicesWatch("alice-bikes", with: registrar)
        try await registrar.unregister("alice-bikes")
        try await registrar.unregister("alice-gone")
        await #expect(throws: AreaPostError.unauthorized) {
            try await Self.registerAlicesWatch("alice-unknown", with: registrar)
        }
        await #expect(throws: AreaPostError.refused) { try await registrar.unregister("alice-kept") }

        expectEntry(.info, Self.watches, "Registered watch \(token("alice-bikes"))")
        expectEntry(.info, Self.watches, "Unregistered watch \(token("alice-bikes"))")
        expectEntry(.info, Self.watches, "Unregistered watch \(token("alice-gone")), which the matcher no longer had")
        let unknown = token("alice-unknown")
        expectEntry(
            .warning,
            Self.watches,
            "Couldn't register watch \(unknown): APIError.unacceptableStatus 401, AreaPostError.unauthorized"
        )
        let kept = token("alice-kept")
        expectEntry(
            .warning,
            Self.watches,
            "Couldn't unregister watch \(kept): APIError.unacceptableStatus 403, AreaPostError.refused"
        )
        expectNothingPersonal(hiding: personal(of: server))
    }

    @Test func aRegistrarLogsWhatStopsARequestBeforeItsSent() async throws {
        let server = StubServer(responses: [.status(204)])
        let refusing = registrar(on: server, signer: FakeSigner(Self.watchOwner, answers: [.refusal]))
        let registrar = registrar(on: server)

        await #expect(throws: AreaPostError.unauthorized) {
            try await Self.registerAlicesWatch("alice-refused", with: refusing)
        }
        await #expect(throws: AreaPostError.invalid(field: "lifetime")) {
            try await Self.registerAlicesWatch("alice-forever", with: registrar, days: 31)
        }
        await #expect(throws: AreaPostError.invalid(field: "id")) { try await registrar.unregister("") }

        expectEntry(.error, "api.signing", "Couldn't sign the request: SignerError.refused")
        expectEntry(
            .warning,
            Self.watches,
            "Couldn't register watch \(token("alice-refused")): APIError.signingFailed, AreaPostError.unauthorized"
        )
        expectEntry(.warning, Self.watches, "Didn't register watch \(token("alice-forever")): AreaPostError.invalid")
        expectEntry(.warning, Self.watches, "Didn't unregister watch \(token("")): AreaPostError.invalid")
        #expect(server.requests.isEmpty)
        expectNothingPersonal(hiding: personal(of: server))
    }
}
