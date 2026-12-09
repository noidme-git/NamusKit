@testable import NamusKitTor
import Testing

/// A client and its sessions wired to an address setting.
@Suite(.timeLimit(.minutes(1)))
struct PrivateNetworkTests {
    @Test func startingWithTheAddressShownLeavesTorOff() async throws {
        let client = InMemoryTorClient()
        let network = PrivateNetwork(client: client, isAddressHidden: false)
        await network.start()
        #expect(client.startCount == 0)
        #expect(client.state == .off)
        #expect(try await network.session().path == .direct)
    }

    @Test func startingWithTheAddressHiddenStartsTor() async throws {
        let client = InMemoryTorClient()
        let network = PrivateNetwork(client: client, isAddressHidden: true)
        await network.start()
        #expect(client.startCount == 1)
        #expect(try await network.session().path == .tor)
    }

    @Test func theSettingStartsAndStopsTor() async throws {
        let client = InMemoryTorClient()
        let network = PrivateNetwork(client: client, isAddressHidden: false)
        await network.start()

        await network.setAddressHidden(true)
        #expect(network.isAddressHidden)
        #expect(client.state.isReady)
        #expect(try await network.session().path == .tor)

        await network.setAddressHidden(false)
        #expect(!network.isAddressHidden)
        #expect(client.state == .off)
        #expect(try await network.session().path == .direct)
    }

    @Test func anUnchangedSettingChangesNothing() async {
        let client = InMemoryTorClient()
        let network = PrivateNetwork(client: client, isAddressHidden: true)
        await network.start()
        await network.setAddressHidden(true)
        #expect(client.startCount == 1)
        #expect(client.stopCount == 0)
    }

    @Test func anAlwaysPolicyRunsTorWhateverTheSetting() async throws {
        let client = InMemoryTorClient()
        let network = PrivateNetwork(client: client, policy: RoutingPolicy(usage: .always), isAddressHidden: false)
        await network.start()
        #expect(client.state.isReady)
        await network.setAddressHidden(true)
        await network.setAddressHidden(false)
        #expect(client.state.isReady)
        #expect(try await network.session().path == .tor)
    }

    @Test func aHiddenAddressIsNeverSentDirectlyWhileTorFails() async {
        let client = InMemoryTorClient(stateAfterStart: .failed(.bootstrapTimedOut))
        let network = PrivateNetwork(client: client, isAddressHidden: true)
        await network.start()
        await #expect(throws: TorError.bootstrapTimedOut) { try await network.session() }
    }

    @Test func aStopStopsTor() async {
        let client = InMemoryTorClient()
        let network = PrivateNetwork(client: client, isAddressHidden: true)
        await network.start()
        await network.stop()
        #expect(client.state == .off)
    }
}
