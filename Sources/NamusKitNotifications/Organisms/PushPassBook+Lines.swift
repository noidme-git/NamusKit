import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitWire
import Synchronization

// The book's lines on the relay: sending those that wait or lapse soon, and its withdrawal, in requests spaced on its
// clock, what the relay answered, and asking it whether it has started afresh.

extension PushPassBook {
    // MARK: Lines

    /// Sends the withdrawal and the lines that wait or that the relay would soon drop, until none do or the relay
    /// doesn't take a request. A call while a send is under way waits for that send, which takes its lines too.
    ///
    /// The withdrawal goes first, in a request of its own. After the relay refuses a request of several lines, the
    /// next carries half as many, until it takes one or refuses a line alone, which then waits for the relay to start
    /// afresh. So a relay that takes fewer lines to a request than the policy's, or one line it won't take, never
    /// holds up the rest, and a send always ends.
    func sendLines() async {
        if lineSending.state {
            for await isSending in lineSending.makeStream() where !isSending {
                return
            }
            return
        }
        lineSending.publish(true)
        defer { lineSending.publish(false) }
        var limit = policy.linesPerRequest
        while true {
            guard let request = nextBatch(of: limit) else { return }
            guard let key = await existingInstallKey() else { return }
            if nextRequestReading > stopwatch.elapsed {
                do {
                    try await stopwatch.sleep(until: nextRequestReading)
                } catch {
                    log.debug("Stopped sending lines: cancelled")
                    return
                }
            }
            let (outcome, stamp) = await send(request, signedWith: key)
            nextRequestReading = max(nextRequestReading, stopwatch.elapsed + policy.requestSpacing)
            switch record(outcome, of: request, stampedAt: stamp) {
            case .full: limit = policy.linesPerRequest
            case .narrowed(let count): limit = count
            case .later: return
            }
        }
    }

    /// What the next request carries, with at most `limit` lines: the withdrawal while it waits, then the lines that
    /// go to the relay now; nil when nothing does.
    ///
    /// No line is released while the relay hasn't taken a withdrawal under way, as one released by it would let
    /// passes the withdrawal ends count again.
    private func nextBatch(of limit: Int) -> LineBatch? {
        let time = relayNow
        let state = currentState()
        if state.withdrawal == .pending {
            return .withdrawal
        }
        let holdsReleases = state.withdrawal == .refused
        let waiting = state.lines
            .filter { needsSending($0.value, at: time) && ($0.value.denies || !holdsReleases) }
            .map { PushLineRequest.Entry(audience: $0.key, denies: $0.value.denies) }
            .sorted { $0.audience.bytes.lexicographicallyPrecedes($1.audience.bytes) }
        return waiting.isEmpty ? nil : .lines(Array(waiting.prefix(limit)))
    }

    /// Asks the relay whether it has started afresh, and so forgotten the lines, when it hasn't answered the book for
    /// the policy's ``PassPolicy/freshStartCheckInterval`` while the book holds passes or lines that matter; if it has,
    /// they go again. Its answer gives the relay's clock too, which the passes are dated by.
    func checkForFreshStart() async {
        let time = relayNow
        let state = currentState()
        guard !state.given.isEmpty || state.lines.values.contains(where: { matters($0, at: time) }) else { return }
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

    /// Whether `line` matters at `time`: it's a block, a block being lifted, or a revoke of passes that may still
    /// wake the device.
    private func matters(_ line: Line, at time: Int64) -> Bool {
        switch line.kind {
        case .revoked(let since): time - since <= policy.passLife.components.seconds
        case .blocked, .released: true
        }
    }

    /// Whether `line` goes to the relay at `time`: it matters, and it waits, or it denies and the relay drops it within
    /// the policy's ``PassPolicy/resendBeforeLapse`` or sooner, while it still matters then.
    func needsSending(_ line: Line, at time: Int64) -> Bool {
        guard matters(line, at: time) else { return false }
        if line.isPending { return true }
        guard let until = line.until else { return false }
        switch line.kind {
        case .revoked(let since):
            guard until - since < policy.passLife.components.seconds else { return false }
        case .blocked:
            break
        case .released:
            return false
        }
        return until - time <= policy.resendBeforeLapse.components.seconds
    }

    /// Sends one request of `batch`, signed with `key`: the withdrawal, stamped as the relay's clock has it when the
    /// request is sealed, or lines.
    ///
    /// - Returns: What came of it, and the time the request it came of was stamped with: a withdrawal's not_before.
    private func send(
        _ batch: LineBatch,
        signedWith key: SigningKey
    ) async -> (PushRelayClient.Outcome, stamp: Int64) {
        let lineRequest = lineRequest
        let lineLife = policy.lineLife.components.seconds
        switch batch {
        case .withdrawal:
            log.debug("Asking the push relay to take no pass made before now")
        case .lines(let entries):
            log.debug("Sending \(entries.count) lines")
        }
        // Set each time the request is sealed, as the client stamps it again when it asks once more, so the relay's
        // answer is to the last. It stays at the earliest time only while nothing was sealed, when no answer comes.
        let stamp = Mutex(Int64.min)
        let outcome = await client.send(operation: Self.linesOperation) { request in
            stamp.withLock { $0 = request.timestamp }
            switch batch {
            case .withdrawal:
                return try lineRequest.fields(
                    [],
                    notBefore: request.timestamp,
                    lineLife: lineLife,
                    requestID: request.id,
                    timestamp: request.timestamp,
                    signedWith: key
                )
            case .lines(let entries):
                return try lineRequest.fields(
                    entries,
                    lineLife: lineLife,
                    requestID: request.id,
                    timestamp: request.timestamp,
                    signedWith: key
                )
            }
        }
        return (outcome, stamp.withLock { $0 })
    }

    /// Notes what came of a request of `batch`, stamped with `stamp`, and gives the request that may go next.
    private func record(
        _ outcome: PushRelayClient.Outcome,
        of batch: LineBatch,
        stampedAt stamp: Int64
    ) -> NextRequest {
        guard case .answered(let json) = outcome else {
            switch batch {
            case .withdrawal: log.warning("The withdrawal waits for the push relay")
            case .lines(let entries): log.warning("\(entries.count) lines wait for the push relay")
            }
            return .later
        }
        let answer = RelayAnswer(json)
        var state = currentState()
        learn(answer.generation, in: &state, at: relayNow)
        let next: NextRequest
        switch (answer.result, batch) {
        case (.taken, .withdrawal):
            // The relay takes the request's time as the not_before it carries.
            state.withdrawal = .taken(notBefore: stamp)
            log.info("The push relay took the withdrawal: no pass made before it counts")
            next = .full
        case (.refused, .withdrawal):
            state.withdrawal = .refused
            log.error("The push relay refused the withdrawal")
            next = .full
        case (.taken, .lines(let entries)), (.refused, .lines(let entries)):
            next = record(entries, taken: answer.result == .taken, in: &state)
        case (.wait(let seconds), _):
            nextRequestReading = max(nextRequestReading, stopwatch.elapsed + .seconds(seconds))
            log.warning("The push relay asked for a wait of \(seconds) s before more lines")
            next = .later
        case (.other, .withdrawal):
            log.warning("The push relay didn't take the withdrawal; it waits")
            next = .later
        case (.other, .lines(let entries)):
            log.warning("The push relay didn't take \(entries.count) lines; they wait")
            next = .later
        }
        save(state)
        return next
    }

    /// Notes in `state` that the relay took `entries`, or refused them, and gives the request that may go next. A line
    /// that changed while the request went is left for the next.
    private func record(_ entries: [PushLineRequest.Entry], taken: Bool, in state: inout State) -> NextRequest {
        if !taken, entries.count > 1 {
            let half = entries.count / 2
            log.warning("The push relay refused \(entries.count) lines: they go again \(half) to a request")
            return .narrowed(half)
        }
        // Refused alone, a line that denies is neither sent again nor refreshed until the relay starts afresh; one that
        // takes a line away is forgotten, as the relay keeps that line only until it lapses.
        let until = taken ? relayNow + policy.lineLife.components.seconds : nil
        for entry in entries where state.lines[entry.audience]?.denies == entry.denies {
            if entry.denies {
                state.lines[entry.audience]?.until = until
                state.lines[entry.audience]?.isPending = false
            } else {
                state.lines[entry.audience] = nil
            }
        }
        if taken {
            log.info("The push relay took \(entries.count) lines")
        } else {
            log.error("The push relay refused \(entries.count) lines: they go again when it starts afresh")
        }
        return .full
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
            if state.notBefore != nil {
                state.withdrawal = .pending
            }
            log.notice("The push relay started afresh: its \(mattering.count) lines go again")
        }
        state.generation = generation
    }
}

/// What one request of lines carries.
private enum LineBatch {
    /// That no pass made before the request counts.
    case withdrawal
    /// These lines.
    case lines([PushLineRequest.Entry])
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
