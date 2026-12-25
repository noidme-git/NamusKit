import Foundation
import NamusKitAPI
import NamusKitCore

extension RelayPool {
    /// Publishes `event` as `plan` says, and returns each relay's answer with the plan's verdict on them.
    ///
    /// The event goes to the plan's ``PublishPlan/relays``, and to the relays its ``PublishPlan/acceptance`` names,
    /// all at once, one the pool has none for through a relay made for this publish when the pool was given a way to
    /// make one; each answers within its own ``Relay/Configuration/publishTimeout`` once the event has its write
    /// there. A relay's answer means what
    /// ``RelayReason/meaning(held:)`` says, with the plan's ``PublishPlan/heldAnswer``: an acceptance or `duplicate:`
    /// is accepted, a held answer held, `rate-limited:`, `error:`, no answer or a failed socket a retry, after the wait
    /// the relay asked for if it gave one, an event too old for the relay's dates a remake, and any other refusal,
    /// `auth-required:` among them, refused. A `pow:` answer is a remake for more work when the plan's
    /// ``PublishPlan/proofOfWork`` reaches the work the relay publishes it asks for, ``RelayLimits/minPowDifficulty``,
    /// and the event has less, or, from a relay that publishes none, when the event has less than the plan's whole
    /// ``ProofOfWork/targetBits``; otherwise it's refused.
    ///
    /// No relay is sent an event it would refuse, as the pool knows its published limits (``information(for:)``), or
    /// the ``RelayLimits/conservative`` ones before it does, judged on the relay's clock:
    /// - an event whose expiry (NIP-40) has passed: ``PublishVerdict/LocalRefusal/expired``;
    /// - one whose message is larger than the relay's ``RelayLimits/maxMessageLength``, or than
    ///   ``Configuration/assumedMessageLength`` when it publishes none: ``PublishVerdict/LocalRefusal/tooLarge``;
    /// - one dated within an hour, or a quarter of the relay's window when that's shorter, of the oldest date the
    ///   relay accepts, ``RelayLimits/oldestAccepted``, or ``Configuration/assumedOldestAccepted`` when it publishes
    ///   none: ``PublishVerdict/RemakeReason/tooOld``, so it's made again before the relay refuses it. With neither,
    ///   an event of any age is sent.
    ///
    /// When the plan can't be met even if every relay it may go to accepted it, it goes to none.
    ///
    /// Each relay takes a write for the event at the plan's ``PublishPlan/priority`` before it sends it, as the relay's
    /// ``Relay/Pacing`` says.
    ///
    /// The pool's ``RelayHealth`` defers the event at a relay whose writes are paused, and at a resting relay the plan
    /// doesn't need while another relay can take it: the event isn't sent there, the result's
    /// ``PublishResult/deferred`` names that relay with why and the wait until it takes writes again, and the verdict
    /// counts it as a retry with no wait, since the relay didn't ask for one. Every answer a relay gives counts toward
    /// its health.
    ///
    /// With ``PublishPlan/Acceptance/anyOne`` the verdict is the most hopeful of the relays' answers: accepted, then
    /// a retry, a remake, held, refused, and refused locally. With ``PublishPlan/Acceptance/all`` and
    /// ``PublishPlan/Acceptance/these(_:)`` it's the least hopeful of the answers of the relays the plan needs:
    /// refused locally, then refused, a remake, a retry, held, and accepted only when they all accepted. A relay the
    /// plan needs that the pool doesn't have and can't make counts as one that didn't answer, and so does a plan with
    /// no relay. Waits combine as the verdict does: the shortest for any one, `nil` when one relay gave none; the
    /// longest for every one. So does the work a remake for more work asks for: the least for any one, the most for
    /// every one.
    ///
    /// A retry's ``PublishResult/rateLimit`` says whether the relays take no more for now: it's set when no relay the
    /// verdict counts failed and at least one answered `rate-limited:` or has its writes paused, and their waits
    /// combine as the verdict's do, a paused relay's the time left on its pause. A relay that failed, didn't answer or
    /// answered `error:`, and one the plan needs that the pool doesn't have, leave it `nil`; one that took the event,
    /// refused it, held it or rests counts for neither.
    ///
    /// - Parameters:
    ///   - event: The event to publish.
    ///   - plan: Which relays to send it to, which of them must accept it, how urgent it is, and which answer means
    ///     held.
    /// - Returns: Each answer, by the URL of the relay it was sent to, the relays the event is deferred at, the plan's
    ///   verdict, and whether that's a rate limit.
    public func publish(_ event: Event, plan: PublishPlan) async -> PublishResult {
        let needed = plan.acceptance.relays
        let made = madeRelays(for: (plan.relays ?? []).union(needed))
        let chosen = members.filter { (plan.relays?.contains($0.url) ?? true) || needed.contains($0.url) } + made
        let eventID = event.id.hexEncodedString()
        guard !chosen.isEmpty else {
            log.warning("Didn't publish \(redacted: eventID): its plan names no relay of the pool")
            return PublishResult(eventID: event.id, outcomes: [:], verdict: .retry(after: nil))
        }
        let urls = chosen.map(\.url)
        let length = ClientMessage.event(event).encoded().utf8.count
        let date = now()
        var verdicts: [URL: PublishVerdict] = [:]
        for relay in chosen {
            verdicts[relay.url] = localVerdict(on: event, length: length, at: relay.url, now: date)
        }
        let unrefused = urls.filter { verdicts[$0] == nil }
        let deferred = await deferrals(of: eventID, on: unrefused, acceptance: plan.acceptance)
        for url in deferred.keys {
            verdicts[url] = .retry(after: nil)
        }
        let sendable = chosen.filter { verdicts[$0.url] == nil }
        var allSendableAccepting = verdicts
        for relay in sendable {
            allSendableAccepting[relay.url] = .accepted
        }
        let bestCase = Self.verdict(on: allSendableAccepting, of: urls, acceptance: plan.acceptance)
        guard bestCase == .accepted else {
            log.write("""
                Didn't send \(redacted: eventID) to any of its \(urls.count) relay(s): \(public: bestCase)
                """, at: Self.level(of: bestCase))
            let result = PublishResult(eventID: event.id, outcomes: [:], deferred: deferred, verdict: bestCase)
            return Self.withRateLimit(result, under: plan, on: urls)
        }
        let reached = made.filter { relay in sendable.contains { $0 === relay } }
        for relay in reached {
            await relay.start()
        }
        let outcomes = await send(event, to: sendable, at: plan.priority)
        for relay in reached {
            await relay.stop()
        }
        let credit = ProofOfWork.credit(of: event)
        for (url, outcome) in outcomes {
            let asked = publishedLimits(of: url).limits.minPowDifficulty
            let moreWork = plan.bitsToMine(asked: asked, credit: credit)
            let relayVerdict = PublishVerdict(outcome, held: plan.heldAnswer, moreWork: moreWork)
            verdicts[url] = relayVerdict
            if let health, let answer = RelayHealth.Answer(outcome, meaning: relayVerdict) {
                await health.record(answer, from: url)
            }
        }
        let verdict = Self.verdict(on: verdicts, of: urls, acceptance: plan.acceptance)
        let accepted = outcomes.values.filter(\.isAccepted).count
        log.write("""
            Published \(redacted: eventID) under its plan to \(outcomes.count) relay(s), \(accepted) accepting: \
            \(public: verdict)
            """, at: Self.level(of: verdict))
        let result = PublishResult(eventID: event.id, outcomes: outcomes, deferred: deferred, verdict: verdict)
        return Self.withRateLimit(result, under: plan, on: urls)
    }

    /// Publishes `event` to the chosen relays at once, and returns each one's answer.
    ///
    /// It publishes under a plan of the chosen relays, any one of them enough, as ``publish(_:plan:)`` does, and
    /// keeps only each relay's answer: so a relay that would refuse the event, as its published limits say, isn't sent
    /// it, and has no answer here, nor has one the pool's health defers it at.
    ///
    /// - Parameters:
    ///   - event: The event to publish.
    ///   - urls: The relays to publish to; every relay of the pool by default. URLs the pool has no relay for, and
    ///     makes none for, are left out of the result.
    /// - Returns: Each outcome, by the URL of the relay it was sent to.
    @available(*, deprecated, message: "Use publish(_:plan:), whose result holds each relay's answer and the verdict")
    public func publish(_ event: Event, to urls: Set<URL>? = nil) async -> [URL: PublishOutcome] {
        await publish(event, plan: PublishPlan(relays: urls)).outcomes
    }

    /// Those of `relays` the pool's health defers the event with `eventID` at, under `acceptance`, each with why and
    /// the wait until it takes writes again: none when the pool keeps no health. Every relay is needed for every one
    /// to accept it.
    private func deferrals(
        of eventID: String,
        on relays: [URL],
        acceptance: PublishPlan.Acceptance
    ) async -> [URL: PublishResult.Deferral] {
        guard let health else { return [:] }
        let needed = acceptance == .all ? Set(relays) : acceptance.relays
        let deferred = await health.deferrals(ofWritesTo: relays, needed: needed)
        if !deferred.isEmpty {
            log.debug("Deferred \(redacted: eventID) at \(deferred.count) relay(s) for their health")
        }
        return deferred
    }

    /// Sends `event` to `relays` at once, each taking its write at `priority`, paced no faster than the write buckets
    /// it publishes, and returns each one's answer, by URL.
    private func send(
        _ event: Event,
        to relays: [Relay],
        at priority: WriteBudget.Priority
    ) async -> [URL: PublishOutcome] {
        await withTaskGroup(of: (URL, PublishOutcome).self) { group in
            for relay in relays {
                group.addTask {
                    (relay.url, await relay.publish(event, priority: priority))
                }
            }
            var outcomes: [URL: PublishOutcome] = [:]
            for await (url, outcome) in group {
                outcomes[url] = outcome
            }
            return outcomes
        }
    }

    /// A relay made for each of `urls` the pool has none for, not started; none when the pool has no way to make one.
    private func madeRelays(for urls: Set<URL>) -> [Relay] {
        guard let makeRelay else { return [] }
        let missing = urls.subtracting(members.map(\.url)).sorted { $0.absoluteString < $1.absoluteString }
        guard !missing.isEmpty else { return [] }
        log.notice("Making \(missing.count) relay(s) the pool has none for, for one publish")
        return missing.map(makeRelay)
    }

    /// The verdict on `event`, whose message is `length` bytes, at the relay with `url` before it's sent, judged on
    /// the relay's clock from the device's time `now`: why the relay would refuse it, or `nil` when it wouldn't.
    private func localVerdict(on event: Event, length: Int, at url: URL, now: Date) -> PublishVerdict? {
        let (limits, clockOffset) = publishedLimits(of: url)
        let relayNow = now.addingTimeInterval(clockOffset.timeInterval)
        if event.isExpired(at: relayNow) {
            return .refusedLocally(.expired)
        }
        if length > limits.maxMessageLength ?? configuration.assumedMessageLength {
            return .refusedLocally(.tooLarge)
        }
        guard let window = limits.oldestAccepted ?? configuration.assumedOldestAccepted else { return nil }
        let margin = min(Self.mostAgeMargin, window / 4)
        let age = Duration.seconds(relayNow.timeIntervalSince(event.createdAt))
        return age >= window - margin ? .remake(.tooOld) : nil
    }

    /// How long before an event falls out of a relay's window it's made again, at most: the window's quarter when
    /// that's less.
    private static let mostAgeMargin = Duration.seconds(60 * 60)

    /// The plan's verdict on the relays' own, by URL: the most hopeful of those of `relays` for any one, the least
    /// hopeful of those it needs for every one, a relay without one counting as one that didn't answer.
    private static func verdict(
        on verdicts: [URL: PublishVerdict],
        of relays: [URL],
        acceptance: PublishPlan.Acceptance
    ) -> PublishVerdict {
        combined(
            counted(verdicts, of: relays, acceptance: acceptance, missing: .retry(after: nil)),
            everyOneNeeded: acceptance != .anyOne
        )
    }

    /// `result`, of a publish under `plan` to the relays at `relays`, with its ``PublishResult/rateLimit``: each
    /// relay's signal is read from its answer, a refusal with the plan's held answer, or else from its deferral; a
    /// relay with neither, such as one the event wasn't sent to as it would refuse it, signals neither, and one the
    /// plan needs that the pool doesn't have, a failure.
    private static func withRateLimit(
        _ result: PublishResult,
        under plan: PublishPlan,
        on relays: [URL]
    ) -> PublishResult {
        typealias Signal = PublishResult.RateLimit.Signal
        var signals: [URL: Signal] = [:]
        for url in relays {
            if let outcome = result.outcomes[url] {
                signals[url] = Signal(outcome, held: plan.heldAnswer)
            } else {
                signals[url] = result.deferred[url].map(Signal.init) ?? .neither
            }
        }
        let rateLimit = PublishResult.RateLimit(
            verdict: result.verdict,
            signals: counted(signals, of: relays, acceptance: plan.acceptance, missing: .failure),
            everyOneNeeded: plan.acceptance != .anyOne
        )
        return PublishResult(
            eventID: result.eventID, outcomes: result.outcomes, deferred: result.deferred, verdict: result.verdict,
            rateLimit: rateLimit
        )
    }

    /// The values, by URL, of those of `relays` a plan's verdict counts under `acceptance`, in order: every one's for
    /// any one, leaving out one without a value, and for every one; the ones it names for these, those the pool
    /// doesn't have last. `missing` stands for the value of a relay without one where every one is needed.
    private static func counted<Value>(
        _ values: [URL: Value],
        of relays: [URL],
        acceptance: PublishPlan.Acceptance,
        missing: Value
    ) -> [Value] {
        switch acceptance {
        case .anyOne:
            return relays.compactMap { values[$0] }
        case .all:
            return relays.map { values[$0] ?? missing }
        case .these(let needed):
            let absent = needed.subtracting(relays).sorted { $0.absoluteString < $1.absoluteString }
            return (relays.filter(needed.contains) + absent).map { values[$0] ?? missing }
        }
    }

    /// The verdict on several relays' own, in order: the most hopeful when any one is enough, the least hopeful when
    /// every one is needed; the first of those of equal rank, a retry with its waits combined and a remake for more
    /// work with the work asked for combined; a retry with no wait for none.
    private static func combined(_ verdicts: [PublishVerdict], everyOneNeeded: Bool) -> PublishVerdict {
        let pick = everyOneNeeded
            ? verdicts.max { leastHopefulRank($0) < leastHopefulRank($1) }
            : verdicts.min { mostHopefulRank($0) < mostHopefulRank($1) }
        switch pick {
        case nil:
            return .retry(after: nil)
        case .retry?:
            return .retry(after: combinedWait(of: verdicts, everyOneNeeded: everyOneNeeded))
        case .remake(.moreWork(let bits))?:
            let asked = verdicts.compactMap { verdict -> Int? in
                guard case .remake(.moreWork(let askedBits)) = verdict else { return nil }
                return askedBits
            }
            return .remake(.moreWork(bits: (everyOneNeeded ? asked.max() : asked.min()) ?? bits))
        case let pick?:
            return pick
        }
    }

    /// How long the retries among `verdicts` wait, as ``PublishVerdict/combinedWait(of:everyOneNeeded:)`` combines
    /// their waits.
    private static func combinedWait(of verdicts: [PublishVerdict], everyOneNeeded: Bool) -> Duration? {
        var waits: [Duration?] = []
        for case .retry(let after) in verdicts {
            waits.append(after)
        }
        return PublishVerdict.combinedWait(of: waits, everyOneNeeded: everyOneNeeded)
    }

    /// Where `verdict` stands when any one relay is enough: the lower, the nearer to published.
    private static func mostHopefulRank(_ verdict: PublishVerdict) -> Int {
        switch verdict {
        case .accepted: 0
        case .retry: 1
        case .remake: 2
        case .held: 3
        case .refused: 4
        case .refusedLocally: 5
        }
    }

    /// Where `verdict` stands when every one is needed: the higher, the further from published. Held counts only when
    /// nothing is left to send again, since a relay that holds an event answers it the same way again.
    private static func leastHopefulRank(_ verdict: PublishVerdict) -> Int {
        switch verdict {
        case .accepted: 0
        case .held: 1
        case .retry: 2
        case .remake: 3
        case .refused: 4
        case .refusedLocally: 5
        }
    }

    /// The level a publish's verdict is logged at: an acceptance as info, a held event as a notice, what can be made
    /// good as a warning, and a refusal as an error.
    private static func level(of verdict: PublishVerdict) -> LogLevel {
        switch verdict {
        case .accepted: .info
        case .held: .notice
        case .retry, .remake, .refusedLocally: .warning
        case .refused: .error
        }
    }
}

extension PublishPlan.Acceptance {
    /// The relays this acceptance names, which an event goes to whatever its plan's relays are: none for any one or
    /// every one.
    var relays: Set<URL> {
        if case .these(let relays) = self { relays } else { [] }
    }
}
