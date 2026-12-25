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
/// its passes and lines by the client's. The relay's clock is the book's, moved by `relayClockAhead`.
struct PushPassBookFixture {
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
    /// Makes a book over the fixture's stores and clock with a client, as each launch of the app does.
    private let makeBook: @Sendable (PushRelayClient) -> PushPassBook
    /// Makes a client of the fixture's relay over its store and clock, its configuration naming an app ID or none.
    private let makeClient: @Sendable (String?) -> PushRelayClient

    /// - Parameters:
    ///   - labels: The labels the relay, and so the client and the book, are bound to.
    ///   - relayClockAhead: How far the relay's clock is ahead of the device's, in seconds; negative while the
    ///     device's is fast.
    ///   - log: The log the book and its client write to.
    init(
        keyIDs: [UInt8] = [1],
        labels: PushRelayConfiguration.Labels = .example,
        replies: [ScriptedPushRelay.Reply] = [],
        relayClockAhead: Int64 = 0,
        policy: PassPolicy = PassPolicy(),
        secrets: any SecretStore = InMemorySecretStore(),
        log: Log = .disabled
    ) {
        let clock = ManualClock()
        let relay = ScriptedPushRelay(keyIDs: keyIDs, labels: labels, replies: replies, time: {
            Int64(clock.date.timeIntervalSince1970) + relayClockAhead
        })
        let store = InMemoryKeyValueStore()
        let makeClient: @Sendable (String?) -> PushRelayClient = { appID in
            PushRelayClient(
                configuration: relay.configuration(appID: appID),
                route: relay.stub.makeRoute(),
                store: store,
                clock: ManualClock(),
                now: { clock.date },
                log: log
            )
        }
        let client = makeClient(ScriptedPushRelay.appID)
        self.relay = relay
        self.clock = clock
        self.store = store
        self.secrets = secrets
        self.client = client
        let makeBook: @Sendable (PushRelayClient) -> PushPassBook = { client in
            PushPassBook(
                client: client,
                installKeys: KeyRing(secrets: secrets, namespace: "push-install"),
                store: store,
                policy: policy,
                clock: clock,
                log: log
            )
        }
        self.makeBook = makeBook
        self.makeClient = makeClient
        book = makeBook(client)
    }

    /// Another book over the same stores, client and clock: the app's next launch.
    func nextLaunch() -> PushPassBook {
        makeBook(client)
    }

    /// Another book over the same stores and clock, whose client's configuration names `appID`: the app's next launch
    /// after an update that renamed the app on its relay, or stopped naming it.
    func nextLaunch(appID: String?) -> PushPassBook {
        makeBook(makeClient(appID))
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

    /// `value`'s eight bytes, big-endian.
    static func bigEndian(_ value: Int64) -> Data {
        withUnsafeBytes(of: UInt64(bitPattern: value).bigEndian) { Data($0) }
    }

    /// Whether `request`'s signature is `installKey`'s over what relays check under `label`: the label, the ID, the
    /// time, no not-before, the count and each denying entry.
    static func isSigned(
        _ request: ScriptedPushRelay.Received,
        by installKey: VerifyingKey,
        under label: Data
    ) throws -> Bool {
        let entries = PushPassBookFixture.entries(of: request)
        var signed = label + (try #require(request.id))
        signed += bigEndian(try #require(request.timestamp)) + bigEndian(0) + [UInt8(entries.count)]
        for entry in entries {
            guard case .string(let key)? = entry["k"], case .number(let until)? = entry["until"] else { return false }
            signed += try Base64URL.decode(key) + [1] + bigEndian(0) + bigEndian(try #require(Int64(exactly: until)))
        }
        guard case .string(let text)? = request.fields["sig"] else { return false }
        return installKey.isValidSignature(try Signature(base64URLEncoded: text), for: signed)
    }

    /// An audience whose eight bytes, big-endian, are `value`: its renewal jitter is `value` seconds modulo the
    /// policy's jitter and a second. The value 0 is ``PassAudience/everyone``'s, never a person's.
    static func audience(_ value: UInt64) -> PassAudience {
        precondition(value != 0, "The audience whose bytes are all zero is everyone's.")
        // swiftlint:disable:next force_unwrapping
        return PassAudience(bytes: withUnsafeBytes(of: value.bigEndian) { Data($0) })!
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
