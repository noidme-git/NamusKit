import Foundation
import NamusKitCore
import NamusKitRealtime

/// A new socket's login: the setup's answer to a challenge that comes as the socket opens (NIP-42).
extension RelaySocketSetup {
    /// What a new socket's login waits for next.
    enum LoginStep: Sendable {
        /// A credential's login, signed or not.
        case signed(RelayCredential.Login)
        /// A message from the relay.
        case message(SocketMessage)
        /// The socket failed.
        case failed(RealtimeError)
        /// The logins' time is up.
        case timeUp
    }

    /// Signs a login to `challenge` for each credential at once, and sends each on the socket as it's signed, while
    /// taking the relay's verdicts and passing on whatever else it sends; returns the phase they leave the socket in
    /// once every login has its verdict, or ``credentialTimeout`` after the challenge. Keys whose login isn't signed or
    /// has no verdict by then count as refused, so it's always settled.
    ///
    /// - Throws: `CancellationError` once the connection gives up on the setup, as when the device moves to another
    ///   network: its logins are ended, not refused, so none is reported. And the error the socket fails with.
    func logIn(
        to challenge: String,
        with credentials: [RelayCredential],
        on socket: PendingSocket
    ) async throws -> RelaySession.CredentialPhase {
        let deadline = stopwatch.elapsed + credentialTimeout
        let date = now()
        let (steps, continuation) = AsyncStream.makeStream(of: LoginStep.self)
        log.info("Presenting \(credentials.count) credentials to \(redacted: relayURL.absoluteString) on a new socket")
        var phase = try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { [relayURL, stopwatch] in
                await RelayCredential.logIn(credentials, to: relayURL, challenge: challenge, at: date, on: stopwatch) {
                    continuation.yield(.signed($0))
                }
            }
            group.addTask { [stopwatch] in
                // A timer cancelled, as the logins end or the connection gives up on the setup, says nothing.
                guard (try? await stopwatch.sleep(until: deadline)) != nil else { return }
                continuation.yield(.timeUp)
            }
            group.addTask {
                await Self.read(socket, into: continuation)
            }
            var steps = steps.makeAsyncIterator()
            let phase = try await answer(
                RelaySession.CredentialPhase(signing: credentials.map(\.publicKey)),
                taking: &steps,
                on: socket
            )
            group.cancelAll()
            try await group.waitForAll()
            // What the relay sent as the logins ended is passed on in order, never lost.
            continuation.finish()
            while let step = await steps.next() {
                if case .message(let message) = step {
                    socket.forward(message)
                }
            }
            return phase
        }
        reportUnfinished(phase)
        _ = phase.settle()
        return phase
    }

    /// Takes the login's steps until every login has its verdict or the time is up, and returns the phase they leave.
    ///
    /// - Throws: `CancellationError` once the connection gives up on the setup, before another step is taken, and the
    ///   error the socket failed with.
    private func answer(
        _ phase: RelaySession.CredentialPhase,
        taking steps: inout AsyncStream<LoginStep>.Iterator,
        on socket: PendingSocket
    ) async throws -> RelaySession.CredentialPhase {
        var phase = phase
        while case .answering = phase {
            let step = await steps.next()
            // What a setup given up on meets next, a cancelled login or the stream's end, reports nothing.
            try Task.checkCancellation()
            guard let step else { break }
            switch step {
            case .signed(let login):
                try await present(login, in: &phase, on: socket)
            case .message(let message):
                take(message, in: &phase, on: socket)
            case .failed(let error):
                throw error
            case .timeUp:
                return phase
            }
        }
        return phase
    }

    /// Hands each message from `socket` to `continuation`, until it fails or is cancelled.
    private static func read(_ socket: PendingSocket, into continuation: AsyncStream<LoginStep>.Continuation) async {
        do throws(RealtimeError) {
            while true {
                continuation.yield(.message(try await socket.receive()))
            }
        } catch {
            continuation.yield(.failed(error))
        }
    }

    /// Sends `login` on the socket when it's signed, having logged what came of it, and notes it in `phase`.
    private func present(
        _ login: RelayCredential.Login,
        in phase: inout RelaySession.CredentialPhase,
        on socket: PendingSocket
    ) async throws(RealtimeError) {
        let response = try? login.response.get()
        guard phase.takeLogin(of: login.publicKey, id: response?.id) else { return }
        Relay.report(login, to: relayURL, in: log)
        if let response {
            try await socket.send(.text(ClientMessage.challengeResponse(response).encoded()))
        }
    }

    /// Takes `message` as the relay's verdict on a login in `phase` when it's one, and passes it on otherwise.
    private func take(
        _ message: SocketMessage,
        in phase: inout RelaySession.CredentialPhase,
        on socket: PendingSocket
    ) {
        guard case .eventResult(let id, let isAccepted, let reason)? = try? RelayMessage(parsing: message.text ?? ""),
              let key = phase.takeVerdict(on: id, isAccepted: isAccepted) else {
            socket.forward(message)
            return
        }
        let relay = relayURL.absoluteString
        if isAccepted {
            log.info("\(redacted: relay) accepted \(redacted: key.hexEncodedString())")
        } else {
            log.error("\(redacted: relay) refused a credential: \(public: reason)")
        }
    }

    /// Logs the logins that hadn't finished when the time was up: those not signed, and those with no verdict.
    private func reportUnfinished(_ phase: RelaySession.CredentialPhase) {
        guard case .answering(let signing, let pending, _) = phase else { return }
        let relay = relayURL.absoluteString
        if !signing.isEmpty {
            log.warning("\(signing.count) credentials' logins to \(redacted: relay) weren't signed in time")
        }
        if !pending.isEmpty {
            log.warning("\(redacted: relay) gave no verdict on \(pending.count) credentials")
        }
    }
}
