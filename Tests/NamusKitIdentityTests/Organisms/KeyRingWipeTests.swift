import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitIdentity
import Testing

/// A ring's wipe step removes every key in it, after the steps that may still need them, and can run again.
@Suite(.timeLimit(.minutes(1)))
struct KeyRingWipeTests {
    /// Lists every key it holds, so a test can check a wipe leaves nothing of the ring behind.
    let secrets = TestSecretStore()

    @Test("Its wipe step is named after the namespace and runs in the finish phase")
    func stepIsNamedAfterTheNamespace() {
        let identities = KeyRing<Identity>(secrets: secrets, namespace: "identities")
        let installKeys = KeyRing<SigningKey>(secrets: secrets, namespace: "install-keys")
        let steps = [identities.wipeStep(), installKeys.wipeStep()]
        #expect(steps.map(\.id) == ["keys:identities", "keys:install-keys"])
        #expect(steps.map(\.phase) == [.finish, .finish])
    }

    @Test("A wipe removes every key in the ring and leaves other rings alone, and running it again does no harm")
    func wipeRemovesEveryKeyTwice() async throws {
        let ring = KeyRing<SigningKey>(secrets: secrets, namespace: "install-keys")
        let others = KeyRing<Identity>(secrets: secrets, namespace: "identities")
        for name in ["work", "main"] {
            _ = try await ring.create(named: name)
        }
        let kept = try await others.create(named: "main")
        let wipe = DataWipe(steps: [ring.wipeStep()], journal: InMemoryKeyValueStore())

        let first = await wipe.run()
        #expect(first.succeeded == ["keys:install-keys"])
        #expect(try await ring.names().isEmpty)
        #expect(secrets.storedKeys == ["identities", "identities/main"])
        let second = await wipe.run()
        #expect(second.isComplete)
        expectSameKeys(try #require(try await others.load(named: "main")), kept)
    }

    @Test("A wipe over a list of names it can't read reports the failure, then finishes when run again")
    func wipeFinishesOverADamagedList() async throws {
        try secrets.save(Data("not a list".utf8), to: "keys")
        let ring = KeyRing<SigningKey>(secrets: secrets, namespace: "keys")
        let wipe = DataWipe(steps: [ring.wipeStep()], journal: InMemoryKeyValueStore())

        let first = await wipe.run()
        #expect(first.failures.map(\.stepID) == ["keys:keys"])
        #expect(first.failures.first?.error as? IdentityError == .malformedStoredData)
        #expect(wipe.isPending)

        let second = await wipe.run()
        #expect(second.isComplete)
        #expect(wipe.isPending == false)
        #expect(secrets.storedKeys.isEmpty)
    }

    @Test("A wipe while the secret store is locked stays pending and removes the keys once it's unlocked")
    func wipeWhileLockedFinishesOnResume() async throws {
        let locking = FaultInjectingSecretStore(secrets)
        let ring = KeyRing<SigningKey>(secrets: locking, namespace: "keys")
        _ = try await ring.create(named: "main")
        let wipe = DataWipe(steps: [ring.wipeStep()], journal: InMemoryKeyValueStore())

        locking.fail(with: CoreError.deviceLocked)
        let locked = await wipe.run()
        #expect(locked.failures.first?.error as? CoreError == .deviceLocked)
        #expect(wipe.isPending)

        locking.stopFailing()
        let resumed = await wipe.resume()
        #expect(resumed.isComplete)
        #expect(secrets.storedKeys.isEmpty)
    }
}
