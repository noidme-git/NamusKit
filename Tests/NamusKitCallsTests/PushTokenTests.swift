import Foundation
import NamusKitCore
import Testing
@testable import NamusKitCalls

@MainActor
@Suite("VoIP push tokens", .timeLimit(.minutes(1)))
struct PushTokenTests {
    let tokenA = Data([0xA1, 0xA2, 0xA3])
    let tokenB = Data([0xB1, 0xB2, 0xB3])

    func makeReceiver(uploader: FakeTokenUploader, store: InMemoryKeyValueStore) -> VoIPPushReceiver {
        VoIPPushReceiver(
            center: Harness().center,
            registry: FakeVoIPPushRegistry(),
            uploader: uploader,
            store: store,
            decodeCall: { _ in throw CallError.callNotFound }
        )
    }

    @Test("A new token is sent to the server and saved as sent")
    func uploadsNewToken() async {
        let uploader = FakeTokenUploader()
        let store = InMemoryKeyValueStore()
        let receiver = makeReceiver(uploader: uploader, store: store)

        receiver.pushTokenDidChange(tokenA)
        await receiver.uploadTokenIfNeeded()

        #expect(await uploader.uploads == [.token(tokenA)])
        #expect(store.load(VoIPPushReceiver.uploadedTokenKey) == tokenA)
    }

    @Test("The token the server has already isn't sent again, after a relaunch too")
    func skipsKnownToken() async {
        let uploader = FakeTokenUploader()
        let store = InMemoryKeyValueStore([VoIPPushReceiver.uploadedTokenKey: tokenA])
        let receiver = makeReceiver(uploader: uploader, store: store)

        receiver.pushTokenDidChange(tokenA)
        await receiver.uploadTokenIfNeeded()
        await receiver.uploadTokenIfNeeded()

        #expect(await uploader.uploads.isEmpty)
    }

    @Test("A changed token replaces the one sent")
    func uploadsChangedToken() async {
        let uploader = FakeTokenUploader()
        let store = InMemoryKeyValueStore([VoIPPushReceiver.uploadedTokenKey: tokenA])
        let receiver = makeReceiver(uploader: uploader, store: store)

        receiver.pushTokenDidChange(tokenB)
        await receiver.uploadTokenIfNeeded()

        #expect(await uploader.uploads == [.token(tokenB)])
        #expect(store.load(VoIPPushReceiver.uploadedTokenKey) == tokenB)
    }

    @Test("A token that changes while one is being sent is sent next, once")
    func changeDuringUpload() async {
        let uploader = FakeTokenUploader()
        let store = InMemoryKeyValueStore()
        let receiver = makeReceiver(uploader: uploader, store: store)

        receiver.pushTokenDidChange(tokenA)
        receiver.pushTokenDidChange(tokenB)
        await receiver.uploadTokenIfNeeded()
        await receiver.uploadTokenIfNeeded()

        let uploads = await uploader.uploads
        #expect(uploads.last == .token(tokenB))
        #expect(uploads.filter { $0 == .token(tokenB) }.count == 1)
        #expect(store.load(VoIPPushReceiver.uploadedTokenKey) == tokenB)
    }

    @Test("A token that stopped working is withdrawn from the server")
    func withdrawsInvalidatedToken() async {
        let uploader = FakeTokenUploader()
        let store = InMemoryKeyValueStore([VoIPPushReceiver.uploadedTokenKey: tokenA])
        let receiver = makeReceiver(uploader: uploader, store: store)

        receiver.pushTokenDidChange(nil)
        await receiver.uploadTokenIfNeeded()

        #expect(await uploader.uploads == [.removal])
        #expect(store.load(VoIPPushReceiver.uploadedTokenKey) == nil)
    }

    @Test("A token that stopped working, when none was ever sent, needs nothing from the server")
    func invalidatedWithNoneSent() async {
        let uploader = FakeTokenUploader()
        let receiver = makeReceiver(uploader: uploader, store: InMemoryKeyValueStore())

        receiver.pushTokenDidChange(nil)
        await receiver.uploadTokenIfNeeded()

        #expect(await uploader.uploads.isEmpty)
    }

    @Test("Before the registry says anything, the server keeps what it was last sent")
    func unknownTokenSendsNothing() async {
        let uploader = FakeTokenUploader()
        let store = InMemoryKeyValueStore([VoIPPushReceiver.uploadedTokenKey: tokenA])
        let receiver = makeReceiver(uploader: uploader, store: store)

        await receiver.uploadTokenIfNeeded()

        #expect(await uploader.uploads.isEmpty)
        #expect(store.load(VoIPPushReceiver.uploadedTokenKey) == tokenA)
    }

    @Test("A send that fails isn't saved as sent, and the next call tries again")
    func retriesAfterFailure() async {
        let uploader = FakeTokenUploader()
        await uploader.fail(next: 1)
        let store = InMemoryKeyValueStore()
        let receiver = makeReceiver(uploader: uploader, store: store)

        receiver.pushTokenDidChange(tokenA)
        await receiver.uploadTokenIfNeeded()
        #expect(await uploader.uploads.isEmpty)
        #expect(store.load(VoIPPushReceiver.uploadedTokenKey) == nil)

        await receiver.uploadTokenIfNeeded()
        #expect(await uploader.uploads == [.token(tokenA)])
        #expect(store.load(VoIPPushReceiver.uploadedTokenKey) == tokenA)
    }

    @Test("A withdrawal that fails keeps the token saved as sent, so it's withdrawn on the next try")
    func retriesWithdrawal() async {
        let uploader = FakeTokenUploader()
        await uploader.fail(next: 1)
        let store = InMemoryKeyValueStore([VoIPPushReceiver.uploadedTokenKey: tokenA])
        let receiver = makeReceiver(uploader: uploader, store: store)

        receiver.pushTokenDidChange(nil)
        await receiver.uploadTokenIfNeeded()
        #expect(store.load(VoIPPushReceiver.uploadedTokenKey) == tokenA)

        await receiver.uploadTokenIfNeeded()
        #expect(await uploader.uploads == [.removal])
        #expect(store.load(VoIPPushReceiver.uploadedTokenKey) == nil)
    }
}
