import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitTesting
import Testing
@testable import NamusKitContactsUI

extension LogCoverageTests {
    // MARK: Requests that expire

    @Test("The list logs waiting for a request to expire, and reading the store when it has")
    func listExpiry() async throws {
        let world = World(limits: ContactStore.Limits(requestLifetime: .seconds(60)))
        try await world.receiveRequest(from: Cast.cleo, name: "Zebra")
        let list = world.list()
        await list.start()
        // The list also reads the store in the background once it follows the block list. A read that came after the
        // clock moved would end the request, and the wait with it, so the wait's own read is the only one left.
        list.blockFeed.stop()
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(61))

        let read = await world.sink.waitForEntry { $0.message.hasPrefix("A request's time is up") }
        #expect(read?.level == .debug)
        #expect(read?.category == "contacts-ui.list")
        #expect(await eventually { list.receivedRequests.isEmpty })
        let entries = world.sink.entries.filter { $0.category == "contacts-ui.list" }
        #expect(entries.contains { $0.level == .debug && $0.message.hasPrefix("Waiting 61.0 seconds") })
    }

    @Test("A request that another read of the store ends first ends the wait for it, which logs no read of its own")
    func listExpiryOvertaken() async throws {
        let world = World(limits: ContactStore.Limits(requestLifetime: .seconds(60)))
        try await world.receiveRequest(from: Cast.cleo, name: "Zebra")
        let list = world.list()
        await list.start()
        let wait = try #require(list.expiry.task)
        await world.clock.waitForSleepers(count: 1)
        // The request has expired, and the wait, which allows the store a margin, still sleeps.
        world.clock.advance(by: .seconds(60))
        await list.refresh()
        await wait.value

        #expect(list.receivedRequests.isEmpty)
        #expect(list.expiry.awaitedDate == nil)
        #expect(world.sink.entries.contains { $0.message.hasPrefix("A request's time is up") } == false)
    }

    @Test("The list warns when a request outlives its expiration date, as when the store's clock runs behind")
    func listRequestOutlivesExpiry() async throws {
        let world = World(limits: ContactStore.Limits(requestLifetime: .seconds(60)), storeLag: .seconds(2))
        try await world.receiveRequest(from: Cast.cleo, name: "Zebra")
        let list = world.list()
        await list.start()
        await world.clock.waitForSleepers(count: 1)
        // Up to the moment the list reads the store again: the store's clock is still short of the expiry then.
        let expiry = try #require(try await world.store.snapshot().nextExpirationDate)
        world.clock.advance(by: Duration.time(until: expiry, from: world.clock.date) + RequestExpiryWait.margin)
        await list.expiry.task?.value

        #expect(list.receivedRequests.map(\.id) == [Cast.cleo.id])
        let warning = world.sink.entries.first { $0.message.hasPrefix("A request outlived") }
        #expect(warning?.category == "contacts-ui.list")
    }
}
