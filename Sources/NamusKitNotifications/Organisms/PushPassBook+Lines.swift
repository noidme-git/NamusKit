import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitWire

// The book's lines on the relay: sending those that wait or lapse soon, in requests spaced on its clock, and what the
// relay answered.

extension PushPassBook {
    // MARK: Lines

    /// Sends the lines that wait or that the relay would soon drop, until none do or the relay doesn't take a
    /// request. A send under way takes the lines added meanwhile.
    func sendLines() async {
        guard !isSendingLines else { return }
        isSendingLines = true
        defer { isSendingLines = false }
        while true {
            let time = Self.seconds(now())
            let waiting = currentState().lines
                .filter { needsSending($0.value, at: time) }
                .map(\.key)
                .sorted { $0.bytes.lexicographicallyPrecedes($1.bytes) }
            guard !waiting.isEmpty else { return }
            guard let key = await existingInstallKey() else {
                log.debug("No pass was made under this install, so its lines wait")
                return
            }
            if nextRequestReading > stopwatch.elapsed {
                do {
                    try await stopwatch.sleep(until: nextRequestReading)
                } catch {
                    log.debug("Stopped sending lines: cancelled")
                    return
                }
            }
            let batch = Array(waiting.prefix(policy.linesPerRequest))
            let outcome = await send(batch, signedWith: key)
            nextRequestReading = max(nextRequestReading, stopwatch.elapsed + policy.requestSpacing)
            guard record(outcome, of: batch) else { return }
        }
    }

    /// Whether `line` goes to the relay at `time`: it waits, or the relay drops it within the policy's
    /// ``PassPolicy/resendBeforeLapse`` or sooner.
    private func needsSending(_ line: Line, at time: Int64) -> Bool {
        if line.isPending { return true }
        guard let until = line.until else { return false }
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

    /// Notes what came of a request of `batch`, and whether the next request may go now.
    private func record(_ outcome: PushRelayClient.Outcome, of batch: [PassAudience]) -> Bool {
        guard case .answered(let json) = outcome else {
            log.warning("\(batch.count) lines wait for the push relay")
            return false
        }
        let answer = LineAnswer(json)
        var state = currentState()
        if let generation = answer.generation, generation != state.generation {
            if state.generation != nil {
                for audience in state.lines.keys {
                    state.lines[audience]?.isPending = true
                }
                log.notice("The push relay started afresh: its \(state.lines.count) lines go again")
            }
            state.generation = generation
        }
        let mayGoOn: Bool
        switch answer.result {
        case .taken:
            let until = Self.seconds(now()) + policy.lineLife.components.seconds
            for audience in batch where state.lines[audience] != nil {
                state.lines[audience] = Line(until: until, isPending: false)
            }
            log.info("The push relay took \(batch.count) lines")
            mayGoOn = true
        case .refused:
            for audience in batch {
                state.lines[audience]?.isPending = false
            }
            log.error("The push relay refused \(batch.count) lines: they go again when it starts afresh")
            mayGoOn = true
        case .wait(let seconds):
            nextRequestReading = max(nextRequestReading, stopwatch.elapsed + .seconds(seconds))
            log.warning("The push relay asked for a wait of \(seconds) s before more lines")
            mayGoOn = false
        case .other:
            log.warning("The push relay didn't take \(batch.count) lines; they wait")
            mayGoOn = false
        }
        save(state)
        return mayGoOn
    }
}

/// What the relay answered a request of lines.
private struct LineAnswer {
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
