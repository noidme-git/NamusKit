import CryptoKit
import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitIdentity
import NamusKitWire
import Testing
@testable import NamusKitNotifications

/// A pass book over a scripted push relay, in-memory stores and a hand-moved clock, with what the tests read back: the
/// passes the relay's side opens and the requests of lines it received.
///
/// The book's clock spaces its requests. The client has a clock of its own, so a request's time limit never ends in a
/// test, and dates its requests by the book's clock, moved by what the relay's answers say of its own; the book dates
/// its passes and lines by the client's.
struct PushPassBookFixture {
    /// The tests' labels: no relay uses them.
    static let labels = PushPassBook.Labels(pass: TestPushServer.passLabel, lines: Data("example-push/v1/set".utf8))
    /// A device's tokens, in hex as a push registration gives them.
    static let alertToken = String(repeating: "a0", count: 32)
    static let voipToken = String(repeating: "b0", count: 32)
    static let day: Int64 = 86_400

    let relay: ScriptedPushRelay
    let clock: ManualClock
    let store: InMemoryKeyValueStore
    let secrets: any SecretStore
    let client: PushRelayClient
    let book: PushPassBook
    /// Makes a book over the fixture's stores, client and clock, as each launch of the app does.
    private let makeBook: @Sendable () -> PushPassBook

    /// - Parameter log: The log the book and its client write to.
    init(
        keyIDs: [UInt8] = [1],
        replies: [ScriptedPushRelay.Reply] = [],
        policy: PassPolicy = PassPolicy(),
        secrets: any SecretStore = InMemorySecretStore(),
        log: Log = .disabled
    ) {
        let relay = ScriptedPushRelay(keyIDs: keyIDs, replies: replies)
        let clock = ManualClock()
        let store = InMemoryKeyValueStore()
        let client = PushRelayClient(
            configuration: relay.configuration(),
            route: relay.stub.makeRoute(),
            store: store,
            clock: ManualClock(),
            now: { clock.date },
            log: log
        )
        self.relay = relay
        self.clock = clock
        self.store = store
        self.secrets = secrets
        self.client = client
        let makeBook: @Sendable () -> PushPassBook = {
            PushPassBook(
                client: client,
                installKeys: KeyRing(secrets: secrets, namespace: "push-install"),
                store: store,
                labels: Self.labels,
                policy: policy,
                clock: clock,
                log: log
            )
        }
        self.makeBook = makeBook
        book = makeBook()
    }

    /// Another book over the same stores, client and clock: the app's next launch.
    func nextLaunch() -> PushPassBook {
        makeBook()
    }

    /// Hands the book the device's two tokens.
    @discardableResult
    func giveTokens() async -> [PassAudience: PushPass] {
        await book.tokensChanged(alert: Self.alertToken, voip: Self.voipToken)
    }

    /// The pass as the relay's side opens it.
    func open(_ pass: PushPass) throws -> TestPushServer.OpenedPass {
        try relay.server.openPass(pass.sealed)
    }

    /// The install key's public half, as the book keeps it.
    func installKey() async throws -> VerifyingKey {
        let ring = KeyRing<SigningKey>(secrets: secrets, namespace: "push-install")
        let key = try await ring.load(named: "install")
        return try #require(key).verifyingKey
    }

    /// The requests of lines the relay received, in order.
    var lineRequests: [ScriptedPushRelay.Received] {
        relay.received.filter { $0.fields["op"] == .string("set") }
    }

    /// The entries of a request of lines.
    static func entries(of request: ScriptedPushRelay.Received) -> [[String: JSONValue]] {
        guard case .array(let entries)? = request.fields["entries"] else { return [] }
        return entries.compactMap { entry in
            guard case .object(let fields) = entry else { return nil }
            return fields
        }
    }

    /// The entry key of `audience`'s line, worked out from the relay's format: the first 16 bytes of
    /// SHA-256(install key | audience).
    static func entryKey(installKey: VerifyingKey, audience: PassAudience) -> String {
        Base64URL.encode(Data(SHA256.hash(data: installKey.rawRepresentation + audience.bytes)).prefix(16))
    }

    /// An audience whose eight bytes, big-endian, are `value`: its renewal jitter is that many seconds, up to the
    /// policy's.
    static func audience(_ value: UInt64) -> PassAudience {
        // swiftlint:disable:next force_unwrapping
        PassAudience(bytes: withUnsafeBytes(of: value.bigEndian) { Data($0) })!
    }

    /// The time on the book's clock, in whole seconds since 1970.
    var time: Int64 {
        Int64(clock.date.timeIntervalSince1970)
    }

    /// Moves the book's clock on by `days`.
    func advance(days: Int64) {
        clock.advance(by: .seconds(days * Self.day))
    }
}
