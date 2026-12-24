import Foundation
import NamusKitCoreTesting
@testable import NamusKitRealtime
import Testing

@Suite(.timeLimit(.minutes(1)))
struct HandshakeTimeoutTests {
    @Test func anOpeningThatTakesTooLongTimesOutAndIsRetried() async throws {
        let harness = Harness()
        await harness.connection.start()
        let slow = try await harness.server.nextSocket()
        await harness.clock.waitForSleepers(count: 1)
        #expect(harness.clock.pendingWaits == [.seconds(15)])

        harness.clock.advance(by: .seconds(15))
        await harness.connection.waitUntil { $0.retryReason == .timedOut }
        #expect(await eventually { slow.isClosed })
    }

    @Test func eachFailedAttemptInARowDoublesTheOpeningTimeoutUpToFourTimes() async throws {
        let harness = Harness()
        await harness.connection.start()
        var timeouts: [Duration] = []
        for _ in 1...4 {
            let socket = try await harness.server.nextSocket()
            await harness.clock.waitForSleepers(count: 1)
            timeouts.append(contentsOf: harness.clock.pendingWaits)
            await harness.fail(socket)
            harness.clock.advance(by: harness.clock.pendingWaits[0])
        }
        #expect(timeouts == [.seconds(15), .seconds(30), .seconds(60), .seconds(60)])
    }

    @Test func aSocketOpenedAfterItsTimeoutIsClosed() async throws {
        let harness = Harness()
        await harness.connection.start()
        let late = try await harness.server.nextSocket()
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: .seconds(15))
        await harness.connection.waitUntil { $0.isWaitingToRetry }

        late.accept()
        #expect(await eventually { late.isClosed })
        #expect(harness.connection.state.isWaitingToRetry)
    }

    @Test func aSocketAConnectorReturnsAfterTheTimeoutIsClosed() async throws {
        let connector = StubbornConnector()
        let clock = ManualClock()
        let connection = WebSocketConnection(
            request: socketRequest,
            connector: connector,
            networkMonitor: nil,
            configuration: .testing,
            clock: clock
        )
        await connection.start()
        #expect(await eventually { connector.gate.waiterCount == 1 })
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(15))
        await connection.waitUntil { $0.retryReason == .timedOut }

        connector.gate.open()
        #expect(await eventually { connector.sockets.first?.isClosed == true })
        #expect(connection.state.isWaitingToRetry)
    }
}
