import Foundation
import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting

/// A relay a scripted server plays for a pool: it answers each event it's sent with the next answer queued for it, OK
/// when none is, keeping each it takes, and each read with what it keeps that matches, then the end of stored events.
actor PlayedRelay {
    nonisolated let url: URL
    nonisolated let relay: Relay
    private let server: ScriptedServer
    private var answers: [String] = []
    private var stored: [Event] = []
    /// The events the relay was sent, in order.
    private(set) var received: [Event] = []

    init(url: URL, clock: ManualClock) {
        let server = ScriptedServer()
        self.url = url
        self.server = server
        relay = Relay(
            url: url, connector: server, networkMonitor: nil,
            configuration: Relay.Configuration(connection: WebSocketConnection.Configuration(pingInterval: nil)),
            clock: clock, now: { Samples.now }
        )
    }

    /// Queues the relay's answer to the next event it's sent: a reason, empty for a plain OK.
    func answer(_ reason: String) {
        answers.append(reason)
    }

    /// Keeps `event`, as if it was published here earlier, so the reads that match it are sent it.
    func keep(_ event: Event) {
        stored.append(event)
    }

    /// Returns once the pool's relay has opened its socket.
    func waitUntilOpen() async {
        for await state in relay.stateUpdates() where state == .open {
            return
        }
    }

    /// Accepts the relay's socket and answers what it sends until it closes.
    func serve() async throws {
        let socket = try await server.nextSocket()
        socket.accept()
        while true {
            guard case .text(let text) = try await socket.nextSentMessage() else { continue }
            switch try ClientMessage(parsing: text) {
            case .event(let event):
                received.append(event)
                let reason = answers.isEmpty ? "" : answers.removeFirst()
                let isAccepted = reason.isEmpty || reason.hasPrefix("duplicate:")
                if isAccepted {
                    stored.append(event)
                }
                let answer = RelayReason(reason)
                deliver(.eventResult(eventID: event.id, isAccepted: isAccepted, reason: answer), on: socket)
            case .request(let id, let filters):
                for event in stored where filters.contains(where: { $0.matches(event) }) {
                    deliver(.event(subscriptionID: id, event), on: socket)
                }
                deliver(.endOfStoredEvents(subscriptionID: id), on: socket)
            default:
                continue
            }
        }
    }

    private func deliver(_ message: RelayMessage, on socket: ScriptedSocket) {
        socket.deliver(.text(message.encoded()))
    }
}
