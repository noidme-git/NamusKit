import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitWire

// The book's lines on the relay: sending those that wait or lapse soon, in requests spaced on its clock, what the
// relay answered, and asking it whether it has started afresh.

extension PushPassBook {
    // MARK: Lines

    /// Sends the lines that wait or that the relay would soon drop, until none do or the relay doesn't take a
    /// request. A send under way takes the lines added meanwhile.
    ///
    /// After the relay refuses a request of several lines, the next carries half as many, until it takes one or
    /// refuses a line alone, which then waits for the relay to start afresh. So a relay that takes fewer lines to a
    /// request than the policy's, or one line it won't take, never holds up the rest, and a send always ends.
    func sendLines() async {
        guard !isSendingLines else { return }
        isSendingLines = true
        defer { isSendingLines = false }
        var limit = policy.linesPerRequest
        while true {
            let time = relayNow
            let waiting = currentState().lines
                .filter { needsSending($0.value, at: time) }
                .map(\.key)
                .sorted { $0.bytes.lexicographicallyPrecedes($1.bytes) }
            guard !waiting.isEmpty else { return }
            guard let key = await existingInstallKey() else { return }
            if nextRequestReading > stopwatch.elapsed {
                do {
                    try await stopwatch.sleep(until: nextRequestReading)
                } catch {
                    log.debug("Stopped sending lines: cancelled")
                    return
                }
            }
            let batch = Array(waiting.prefix(limit))
            let outcome = await send(batch, signedWith: key)
            nextRequestReading = max(nextRequestReading, stopwatch.elapsed + policy.requestSpacing)
            switch record(outcome, of: batch) {
            case .full: limit = policy.linesPerRequest
            case .narrowed(let count): limit = count
            case .later: return
            }
        }
    }

    /// Asks the relay whether it has started afresh, and so forgotten the lines, when it hasn't answered the book for
    /// the policy's ``PassPolicy/freshStartCheckInterval`` and lines matter; if it has, they go again.
    func checkForFreshStart() async {
        let time = relayNow
        let state = currentState()
        guard state.lines.values.contains(where: { matters($0, at: time) }) else { return }
        if let heardAt = state.heardAt, time >= heardAt,
           time - heardAt < policy.freshStartCheckInterval.components.seconds {
            return
        }
        log.debug("Asking the push relay whether it started afresh")
        guard case .answered(let json) = await client.send(operation: Self.freshStartOperation) else {
            log.warning("The push relay didn't say whether it started afresh")
            return
        }
        // Read again: another call may have changed the book while the relay answered.
        var answered = currentState()
        learn(RelayAnswer(json).generation, in: &answered, at: relayNow)
        save(answered)
        await sendLines()
    }

    /// Whether `line` matters at `time`: a pass made before its audience was revoked may still wake the device.
    private func matters(_ line: Line, at time: Int64) -> Bool {
        time - line.revokedAt <= policy.passLife.components.seconds
    }

    /// Whether `line` goes to the relay at `time`: it matters, and it waits, or the relay drops it within the policy's
    /// ``PassPolicy/resendBeforeLapse`` or sooner, before it stops mattering.
    private func needsSending(_ line: Line, at time: Int64) -> Bool {
        guard matters(line, at: time) else { return false }
        if line.isPending { return true }
        guard let until = line.until, until - line.revokedAt < policy.passLife.components.seconds else { return false }
        return until - time <= policy.resendBeforeLapse.components.seconds
    }

    /// Sends one request of lines denying `audiences`, signed with `key`.
    private func send(_ audiences: [PassAudience], signedWith key: SigningKey) async -> PushRelayClient.Outcome {
        let lineRequest = lineRequest
        let lineLife = policy.lineLife.components.seconds
        log.debug("Sending \(audiences.count) lines")
        return await client.send(operation: Self.linesOperation) { request in
            try lineRequest.fields(
                denying: audiences,
                for: lineLife,
                requestID: request.id,
                timestamp: request.timestamp,
                signedWith: key
            )
        }
    }

    /// Notes what came of a request of `batch`, and gives the request that may go next.
    private func record(_ outcome: PushRelayClient.Outcome, of batch: [PassAudience]) -> NextRequest {
        guard case .answered(let json) = outcome else {
            log.warning("\(batch.count) lines wait for the push relay")
            return .later
        }
        let answer = RelayAnswer(json)
        var state = currentState()
        learn(answer.generation, in: &state, at: relayNow)
        let next: NextRequest
        switch answer.result {
        case .taken:
            let until = relayNow + policy.lineLife.components.seconds
            for audience in batch {
                state.lines[audience]?.until = until
                state.lines[audience]?.isPending = false
            }
            log.info("The push relay took \(batch.count) lines")
            next = .full
        case .refused where batch.count > 1:
            next = .narrowed(batch.count / 2)
            log.warning("The push relay refused \(batch.count) lines: they go again \(batch.count / 2) to a request")
        case .refused:
            // Refused alone, it's neither sent again nor refreshed until the relay starts afresh.
            for audience in batch {
                state.lines[audience]?.until = nil
                state.lines[audience]?.isPending = false
            }
            log.error("The push relay refused \(batch.count) lines: they go again when it starts afresh")
            next = .full
        case .wait(let seconds):
            nextRequestReading = max(nextRequestReading, stopwatch.elapsed + .seconds(seconds))
            log.warning("The push relay asked for a wait of \(seconds) s before more lines")
            next = .later
        case .other:
            log.warning("The push relay didn't take \(batch.count) lines; they wait")
            next = .later
        }
        save(state)
        return next
    }

    /// Notes that the relay answered at `time`, and the generation of its state the answer gave, if any: a new one,
    /// after another, means the relay has started afresh and forgotten its lines, so those that still matter go again.
    private func learn(_ generation: String?, in state: inout State, at time: Int64) {
        state.heardAt = time
        guard let generation, generation != state.generation else { return }
        if state.generation != nil {
            let mattering = state.lines.filter { matters($0.value, at: time) }.keys
            for audience in mattering {
                state.lines[audience]?.isPending = true
            }
            log.notice("The push relay started afresh: its \(mattering.count) lines go again")
        }
        state.generation = generation
    }
}

/// The request a send of lines makes next.
private enum NextRequest {
    /// The next request may go, with as many lines as the policy allows.
    case full
    /// The next request may go, with at most this many lines.
    case narrowed(Int)
    /// No request goes until the next send.
    case later
}

/// What the relay answered a request of lines, or asked whether it has started afresh.
private struct RelayAnswer {
    enum Result: Equatable {
        /// The relay took the lines.
        case taken
        /// The relay refused the request as malformed.
        case refused
        /// The relay asked for a wait of this many seconds.
        case wait(Int64)
        /// Anything else: the lines wait.
        case other
    }

    /// The longest wait the book takes from the relay.
    private static let longestWait: Int64 = 86_400

    let result: Result
    let generation: String?

    init(_ json: Data) {
        guard case .object(let object)? = try? JSONValue(parsing: json) else {
            result = .other
            generation = nil
            return
        }
        if case .string(let generation)? = object["gen"], !generation.isEmpty {
            self.generation = generation
        } else {
            generation = nil
        }
        switch object["result"] {
        case .string("ok")?:
            result = .taken
        case .string("bad")?:
            result = .refused
        case .string("wait")?:
            if case .number(let after)? = object["after"], let seconds = Int64(exactly: after),
               (1...Self.longestWait).contains(seconds) {
                result = .wait(seconds)
            } else {
                result = .other
            }
        default:
            result = .other
        }
    }
}
