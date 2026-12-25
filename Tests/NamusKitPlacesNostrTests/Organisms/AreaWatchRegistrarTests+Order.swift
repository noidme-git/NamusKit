import Foundation
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// A watch's requests in order: each reaches the matcher once the one asked before it is answered, even when the task
/// that asked for that one is cancelled, and other watches' requests don't wait.
///
/// The registrars here have no timeout, so the one sleep on the clock is the delayed answer's, which each test waits
/// to start before it moves the clock: a sleep that started after the move would be measured from the new time.
extension AreaWatchRegistrarTests {
    // MARK: Order

    @Test("A watch's requests reach the matcher in the order they were asked, each once the one before is answered")
    func aWatchsRequestsKeepTheirOrder() async throws {
        let clock = ManualClock()
        let server = StubServer(responses: [.status(204).delayed(by: .seconds(5)), .status(204)], clock: clock)
        let registrar = Self.registrar(server, clock: clock)

        let registering = Task { try await Self.registerSavedSearch(with: registrar) }
        await server.waitForRequests(count: 1)
        let unregistering = Task { try await registrar.unregister("saved-1") }
        await settle()
        #expect(server.requests.count == 1)

        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        try await registering.value
        try await unregistering.value
        #expect(server.requests.map(\.method.rawValue) == ["PUT", "DELETE"])
    }

    @Test("A request runs to its answer when the task that asked for it is cancelled, and the next one waits for it")
    func aCancelledCallersRequestRunsToItsAnswer() async throws {
        let clock = ManualClock()
        let server = StubServer(responses: [.status(204).delayed(by: .seconds(5)), .status(204)], clock: clock)
        let registrar = Self.registrar(server, clock: clock)

        let registering = Task { try await Self.registerSavedSearch(with: registrar) }
        await server.waitForRequests(count: 1)
        await clock.waitForSleepers(count: 1)
        registering.cancel()
        let unregistering = Task { try await registrar.unregister("saved-1") }
        await settle()
        #expect(server.requests.count == 1)

        clock.advance(by: .seconds(5))
        // The matcher's answer reaches the registration, which is done, and only then is the removal sent.
        try await registering.value
        try await unregistering.value
        #expect(server.requests.map(\.method.rawValue) == ["PUT", "DELETE"])
    }

    @Test("Another watch's request doesn't wait for this one's answer")
    func anotherWatchsRequestsDontWait() async throws {
        let clock = ManualClock()
        let server = StubServer(responses: [.status(204).delayed(by: .seconds(5)), .status(204)], clock: clock)
        let registrar = Self.registrar(server, clock: clock)

        let registering = Task { try await Self.registerSavedSearch(with: registrar) }
        await server.waitForRequests(count: 1)
        try await registrar.unregister("saved-2")
        #expect(server.requests.map(\.url.lastPathComponent) == ["saved-1", "saved-2"])

        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        try await registering.value
    }
}
