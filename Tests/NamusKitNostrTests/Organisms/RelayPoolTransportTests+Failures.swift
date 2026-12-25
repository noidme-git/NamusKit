import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitSync
import NamusKitTesting
import Testing

/// What a relay transport tells the outbox when an item's event can't be made: a store that fails as the device is now
/// leaves the item for later, and one that fails as it always will, such as a build without the keychain entitlement,
/// refuses the try, so the outbox gives up on the item after its attempts instead of trying it until it expires.
extension RelayPoolTransportTests {
    @Test(arguments: [
        (CoreError.deviceLocked, Outbox.SendOutcome.unavailable),
        (.timedOut, .unavailable),
        (.outOfSpace, .unavailable),
        (.missingEntitlement, .refused),
        (.permissionDenied, .refused),
        (.invalidPath("signed-events/"), .refused),
        (.pathConflict("signed-events"), .refused),
        (.unexpected(domain: "NSOSStatusErrorDomain", code: -34_018), .refused)
    ])
    func eachCoreErrorTellsTheOutboxWhatToDo(error: CoreError, outcome: Outbox.SendOutcome) async {
        let transport = RelayPoolTransport(
            relays: relay,
            store: InMemoryFileStore(),
            now: { [clock] in clock.date },
            makeEvent: { _, _, _ in throw error }
        )

        #expect(await transport.send(Self.item) == outcome)
        #expect(await relay.receivedEvents.isEmpty)
    }
}
