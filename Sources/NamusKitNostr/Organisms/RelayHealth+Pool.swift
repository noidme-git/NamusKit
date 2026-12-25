import Foundation
import NamusKitRealtime

// MARK: What a pool asks

extension RelayHealth {
    /// Those of `relays`, which `needed` must accept, a write is deferred at, each with why and the wait until it
    /// takes writes again: a relay whose writes are paused, until the pause ends; and a resting relay the write
    /// doesn't need, until its rest ends, while another of `relays` can take the write.
    func deferrals(ofWritesTo relays: [URL], needed: Set<URL>) -> [URL: PublishResult.Deferral] {
        let reading = stopwatch.elapsed
        var deferred: [URL: PublishResult.Deferral] = [:]
        var rests: [URL: PublishResult.Deferral] = [:]
        for relay in relays {
            guard let record = records[relay] else { continue }
            if let end = record.pauseEnds, end > reading {
                deferred[relay] = .writesPaused(wait: end - reading)
            } else if !needed.contains(relay), let end = record.restEnds, end > reading {
                rests[relay] = .resting(wait: end - reading)
            }
        }
        if relays.count > deferred.count + rests.count {
            deferred.merge(rests) { pause, _ in pause }
        }
        return deferred
    }

    /// Those of `relays` a read waits for the stored events of: those not resting, or every one when they all rest.
    func awaitedByReads(_ relays: [URL]) -> Set<URL> {
        let reading = stopwatch.elapsed
        let awake = relays.filter { records[$0]?.isResting(at: reading) != true }
        return Set(awake.isEmpty ? relays : awake)
    }

    /// Those of `relays` that take writes now: neither resting nor with their writes paused.
    func takingWrites(_ relays: some Sequence<URL>) -> Set<URL> {
        let reading = stopwatch.elapsed
        return Set(relays.filter { relay in
            guard let record = records[relay] else { return true }
            return !record.isResting(at: reading) && !record.isPaused(at: reading)
        })
    }

    /// Follows the states of `relay`'s connection until they end, or the task is cancelled, and records what came of
    /// each attempt to open it, timed on the health's clock. A socket that drops once open isn't a failed attempt.
    nonisolated func follow(
        _ states: AsyncStream<WebSocketConnection.State>,
        of relay: URL
    ) -> Task<Void, Never> {
        Task { [stopwatch] in
            var attemptStarted: Duration?
            for await state in states {
                switch state {
                case .connecting:
                    attemptStarted = attemptStarted ?? stopwatch.elapsed
                case .open:
                    if let started = attemptStarted {
                        await recordConnection(.opened(latency: stopwatch.elapsed - started), at: relay)
                    }
                    attemptStarted = nil
                case .waitingToRetry(_, let error), .closed(let error):
                    if attemptStarted != nil, let result = ConnectionResult(failure: error) {
                        await recordConnection(result, at: relay)
                    }
                    attemptStarted = nil
                case .waitingForNetwork:
                    attemptStarted = nil
                }
            }
        }
    }
}

extension RelayHealth.Answer {
    /// What a relay's `outcome` says of it, which the plan's verdict on it, `verdict`, reads: `nil` when it says
    /// nothing of the relay, as when the write was stopped or cancelled on the device.
    init?(_ outcome: PublishOutcome, meaning verdict: PublishVerdict) {
        switch verdict {
        case .accepted, .held:
            self = .success
        case .remake:
            self = .answered
        case .refused(let reason):
            self = reason.code.map(Self.refusal) ?? .answered
        case .refusedLocally:
            return nil
        case .retry:
            switch outcome {
            case .refused(let reason) where reason.code == .rateLimited:
                self = .refusal(.rateLimited)
            case .refused, .timedOut:
                // shortcut: `.timedOut` also stands for an event that got no write from the device's own write budget
                // in time and was never sent (Relay+Publishing.swift, `giveUpWaiting`), which says nothing of the
                // relay, yet counts here as its failure. The fix is a `PublishOutcome` of its own for "never sent",
                // owned by the write budget's work, that records nothing.
                self = .failure
            case .failed(let error):
                guard RelayHealth.ConnectionResult(failure: error) != nil else { return nil }
                self = .failure
            case .accepted:
                self = .success
            }
        }
    }
}

extension RelayHealth.ConnectionResult {
    /// What a connection that ended with `error` says of its relay: a broken answer when the server refused the
    /// handshake with a status that asks for no retry; `nil` when the device, not the relay, ended it, as when it was
    /// stopped or cancelled, or the network route wasn't ready; and a failure otherwise.
    init?(failure error: RealtimeError) {
        switch error {
        case .stopped, .cancelled, .routeUnavailable, .queueFull:
            return nil
        case .handshakeRejected(let statusCode, nil) where Self.brokenStatusCodes.contains(statusCode):
            self = .brokenAnswer
        default:
            self = .failed
        }
    }

    /// The handshake statuses of a server that isn't a relay, or not one for this client: client errors but for a
    /// timeout (408) and too many requests (429).
    private static let brokenStatusCodes = Set(400..<500).subtracting([408, 429])
}
