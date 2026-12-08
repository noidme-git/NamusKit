import Foundation
import NamusKitCore
import NamusKitNotifications
import Testing
@testable import NamusKitCalls

@MainActor
@Suite("VoIP push tokens", .timeLimit(.minutes(1)))
struct PushTokenTests {
    let tokenA = Data([0xA1, 0xA2, 0xA3])
    let tokenB = Data([0xB1, 0xB2, 0xB3])
    let server = FakeTokenServer()
    let source = FakeVoIPPushSource()
    let registration: PushRegistration
    let receiver: VoIPPushReceiver

    init() {
        let server = server
        registration = PushRegistration(store: InMemoryKeyValueStore(), key: "voip-push-token") { token in
            try server.upload(token)
        }
        receiver = VoIPPushReceiver(
            center: Harness().center,
            source: source,
            registration: registration,
            decodePush: { _ in throw CallError.callNotFound }
        )
        receiver.start()
    }

    @Test("A token from the source goes to the registration, which uploads it as hex")
    func forwardsToken() async {
        source.receiver?.pushTokenDidChange(tokenA)
        await receiver.waitForTokenUpdates()

        #expect(server.uploads == ["a1a2a3"])
        #expect(await registration.deviceToken == "a1a2a3")
    }

    @Test("The same token handed in again isn't uploaded again")
    func sameTokenOnce() async {
        receiver.pushTokenDidChange(tokenA)
        receiver.pushTokenDidChange(tokenA)
        await receiver.waitForTokenUpdates()

        #expect(server.uploads == ["a1a2a3"])
    }

    @Test("Tokens reach the registration in the order the source handed them in")
    func tokensInOrder() async {
        receiver.pushTokenDidChange(tokenA)
        receiver.pushTokenDidChange(tokenB)
        await receiver.waitForTokenUpdates()

        #expect(server.uploads == ["a1a2a3", "b1b2b3"])
        #expect(await registration.deviceToken == "b1b2b3")
    }

    @Test("A token that stopped working uploads nothing and leaves the registration's token, until a new one comes")
    func invalidatedToken() async throws {
        receiver.pushTokenDidChange(tokenA)
        receiver.pushTokenDidChange(nil)
        await receiver.waitForTokenUpdates()
        try await registration.uploadIfNeeded()
        #expect(server.uploads == ["a1a2a3"])

        receiver.pushTokenDidChange(tokenB)
        await receiver.waitForTokenUpdates()
        #expect(server.uploads == ["a1a2a3", "b1b2b3"])
    }

    @Test("An upload that fails is tried again with the next hand-in of the token")
    func retriesAfterFailure() async {
        server.fail(next: 1)
        receiver.pushTokenDidChange(tokenA)
        await receiver.waitForTokenUpdates()
        #expect(server.uploads.isEmpty)

        receiver.pushTokenDidChange(tokenA)
        await receiver.waitForTokenUpdates()
        #expect(server.uploads == ["a1a2a3"])
    }
}
