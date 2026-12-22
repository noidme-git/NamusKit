import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitAPI

/// What a switchable route logs as it signals changes: its switch's, and those its direct and private routes signal
/// of their own.
extension LogCoverageTests {
    @Test func aSwitchableRouteLogsTheChangesItSignals() async throws {
        let server = StubServer()
        let isPrivate = Flag(false)
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let request = URLRequest(url: server.baseURL.appending(path: "people/alice"))
        let route = SwitchableRoute(
            direct: server.route(),
            private: FakePrivateRoute(session),
            isPrivate: { isPrivate.value },
            log: log
        )
        _ = try await route.session(for: request)
        isPrivate.set(true)
        await route.apply()
        _ = try await route.session(for: request)
        isPrivate.set(false)
        await route.apply()

        let category = "api.route"
        #expect(sink.entries.map(Written.init) == [
            Written(.notice, category, "Requests take the direct route"),
            Written(.notice, category, "The switch changed: sockets leave the direct route"),
            Written(.notice, category, "Requests take the private route"),
            Written(.notice, category, "The switch changed: sockets leave the private route")
        ])
        expectNothingPersonal(server)
    }

    /// A change of a route no session took since the last change is only logged; one of a route a session took is
    /// passed on, so the stream of changes holds that one alone.
    @Test func aSwitchableRouteLogsTheChangesOfItsRoutes() async throws {
        let server = StubServer()
        let isPrivate = Flag(false)
        let hidden = SignallingRoute()
        let request = URLRequest(url: server.baseURL.appending(path: "people/alice"))
        let category = "api.route"
        let unused = Written(.debug, category, "The private route changed with no session on it since the last change")
        let used = Written(.notice, category, "The private route changed: sockets leave it")
        var changes: AsyncStream<Void>.Iterator
        do {
            let route = SwitchableRoute(
                direct: server.route(),
                private: hidden,
                isPrivate: { isPrivate.value },
                log: log
            )
            changes = route.changes().makeAsyncIterator()
            _ = try await route.session(for: request)
            hidden.signalChange()
            #expect(await eventually { sink.entries.map(Written.init).contains(unused) })
            isPrivate.set(true)
            _ = try await route.session(for: request)
            hidden.signalChange()
            #expect(await changes.next() != nil)
            #expect(await eventually { sink.entries.map(Written.init).contains(used) })
        }
        #expect(await changes.next() == nil)

        #expect(sink.entries.map(Written.init) == [
            Written(.notice, category, "Requests take the direct route"),
            unused,
            Written(.notice, category, "Requests take the private route"),
            used
        ])
        expectNothingPersonal(server)
    }
}
