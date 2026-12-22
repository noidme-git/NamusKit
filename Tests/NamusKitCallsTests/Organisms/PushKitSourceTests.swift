import Foundation
import NamusKitCore
import NamusKitNotifications
import Synchronization
import Testing
@testable import NamusKitCalls

/// A VoIP push registry a test drives: the token it has, and whether the app asks it for pushes.
@MainActor
final class FakePushRegistry: VoIPPushRegistry {
    var pushToken: Data?
    var wantsPushes = false
}

/// The tokens a registration uploaded, in order, as the lowercase hex it sends.
final class UploadedTokens: Sendable {
    private let tokens = Mutex<[String]>([])

    var all: [String] {
        tokens.withLock { $0 }
    }

    func append(_ token: String) {
        tokens.withLock { $0.append(token) }
    }
}

@MainActor
@Suite("VoIP pushes through PushKit", .timeLimit(.minutes(1)))
struct PushKitSourceTests {
    let harness = Harness()
    let registry = FakePushRegistry()
    let uploads = UploadedTokens()
    let source: PushKitSource
    let receiver: VoIPPushReceiver
    let completions = Completions()
    let token = Data(repeating: 0xAB, count: 32)
    /// The token as the registration uploads it.
    let tokenHex = String(repeating: "ab", count: 32)

    init() {
        let registry = registry
        source = PushKitSource(log: .disabled) { _ in registry }
        let uploads = uploads
        receiver = VoIPPushReceiver(
            center: harness.center,
            source: source,
            registration: PushRegistration(store: InMemoryKeyValueStore()) { token in uploads.append(token) },
            decodePush: { data in
                let id = try JSONDecoder().decode(UUID.self, from: data)
                return .ring(IncomingCall(id: id, handle: CallHandle("caller")))
            }
        )
    }

    @Test("Starting asks the system for pushes, and hands the receiver the token it has already")
    func startHandsTheToken() async {
        registry.pushToken = token
        receiver.start()
        #expect(registry.wantsPushes)
        #expect(source.receiver === receiver)
        await receiver.waitForTokenUpdates()
        #expect(uploads.all == [tokenHex])
    }

    @Test("A token the system gives later reaches the receiver")
    func laterToken() async {
        receiver.start()
        await receiver.waitForTokenUpdates()
        #expect(uploads.all.isEmpty)
        source.tokenDidChange(token)
        await receiver.waitForTokenUpdates()
        #expect(uploads.all == [tokenHex])
    }

    @Test("A push reaches the receiver as JSON: its call rings, and the push is done once the system has it")
    func pushRings() async throws {
        receiver.start()
        let id = UUID()
        source.pushDidArrive(try JSONEncoder().encode(id), completion: completions.next())
        #expect(harness.system.records == [.reportedIncoming(id)])
        #expect(harness.center.call(id)?.state == .incomingRinging)
        await harness.center.waitUntilIdle()
        #expect(completions.count == 1)
    }

    @Test("A payload that isn't JSON reaches the receiver empty: a call is reported and ended at once")
    func notJSON() async {
        receiver.start()
        source.pushDidArrive(nil, completion: completions.next())
        #expect(harness.system.records == [.reportedDiscarded])
        await harness.center.waitUntilIdle()
        #expect(completions.count == 1)
    }

    @Test("A push with no receiver reports nothing, and is done at once")
    func noReceiver() {
        source.pushDidArrive(Data("{}".utf8), completion: completions.next())
        #expect(harness.system.records.isEmpty)
        #expect(completions.count == 1)
    }

    @Test("Stopping with a token keeps the receiver until the system invalidates it")
    func stopWithAToken() {
        registry.pushToken = token
        receiver.start()
        receiver.stop()
        #expect(registry.wantsPushes == false)
        #expect(source.receiver === receiver)
        source.tokenDidInvalidate()
        #expect(source.receiver == nil)
    }

    @Test("Stopping with no token lets the receiver go at once; a token that stops working while on keeps it")
    func stopWithoutAToken() {
        receiver.start()
        source.tokenDidInvalidate()
        #expect(source.receiver === receiver)
        receiver.stop()
        #expect(source.receiver == nil)
    }

    @Test("Starting again makes no second registry, and asks for pushes again")
    func startAgain() {
        var made = 0
        let registry = registry
        let source = PushKitSource(log: .disabled) { _ in
            made += 1
            return registry
        }
        let receiver = VoIPPushReceiver(
            center: harness.center,
            source: source,
            registration: PushRegistration(store: InMemoryKeyValueStore()) { _ in },
            decodePush: { _ in throw CancellationError() }
        )
        source.stop()
        #expect(made == 0)
        receiver.start()
        receiver.stop()
        receiver.start()
        #expect(made == 1)
        #expect(registry.wantsPushes)
    }
}
