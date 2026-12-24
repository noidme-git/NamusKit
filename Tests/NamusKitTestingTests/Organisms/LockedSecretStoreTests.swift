import NamusKitCore
import NamusKitIdentity
import NamusKitTesting
import Testing

/// The kit's doubles with a kit that keeps its data in a secret store, as the DocC page shows them.
@Suite(.timeLimit(.minutes(1))) struct LockedSecretStoreTests {
    @Test func aKeyRingSeesALockedKeychainAndNeverReplacesTheIdentity() async throws {
        let secrets = FaultInjectingSecretStore()
        let identities = KeyRing<Identity>(secrets: secrets, namespace: "identities")
        let original = try await identities.loadOrCreate(named: "main")

        secrets.fail([.load, .save], with: CoreError.deviceLocked)
        await #expect(throws: CoreError.deviceLocked) { try await identities.loadOrCreate(named: "main") }

        secrets.stopFailing()
        let reloaded = try await identities.loadOrCreate(named: "main")
        #expect(reloaded.publicIdentity == original.publicIdentity)
    }
}
