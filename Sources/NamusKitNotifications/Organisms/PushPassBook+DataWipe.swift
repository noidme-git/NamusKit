import Foundation
import NamusKitCore
import NamusKitIdentity

// Leaving the push relay in a data wipe: no pass the install made before now counts, then its lines are released.

extension PushPassBook {
    /// The data wipe's step that withdraws the install from the push relay, in the wipe's
    /// ``DataWipe/Phase/withdraw`` phase, while the install key and the network still work.
    ///
    /// The step asks the relay to take no pass the install made before it, whoever holds one, and once the relay has
    /// taken that, to release every line the book keeps there, so the relay forgets the install's blocks and revokes.
    /// A pass dated at or after the time the relay took, as one made while the device's clock was fast, still counts,
    /// so the line of its audience goes on denying instead, whenever the step resumes. Then the book starts afresh,
    /// with no pass, line or token.
    ///
    /// The step fails with ``NotificationError/withdrawalUnfinished`` while the relay hasn't taken all of it: it
    /// couldn't be reached, asked for a wait, or refused the withdrawal. Under ``DataWipe/WithdrawRule/mustSucceed``
    /// the wipe then erases nothing and stays pending, and ``DataWipe/resume()`` runs the step again, which goes on
    /// from where it stopped; under ``DataWipe/WithdrawRule/skipFailed`` the wipe goes on without it, and the passes
    /// lapse as they would. It fails with ``NotificationError/installKeyUnavailable`` while the install key can't be
    /// read, and succeeds at once when no pass was ever made. Once the step begins, the book makes no pass and keeps
    /// no token, as ``pass(for:classes:)`` fails with ``NotificationError/withdrawn``, and so does the book of a later
    /// launch while the wipe is pending; after the wipe, the app's next book makes them again. The install key's ring
    /// erases the key later, in the finish phase:
    ///
    /// ```swift
    /// registry.add(passes.withdrawStep())
    /// registry.add(installKeys.wipeStep())
    /// ```
    ///
    /// - Parameter timeLimit: How long the wipe waits for the step before leaving it behind, as failed.
    /// - Returns: The step, named "push-passes:" and the book's store key.
    public nonisolated func withdrawStep(timeLimit: Duration = .seconds(30)) -> DataWipe.Step {
        DataWipe.Step("push-passes:\(storeKey)", phase: .withdraw, timeLimit: timeLimit) { [self] in
            try await withdraw()
        }
    }

    /// Withdraws the install from the relay: the withdrawal first, then the lines released.
    private func withdraw() async throws(NotificationError) {
        // Before anything waits, so no pass is made from here on: the withdrawal couldn't reach one made after it.
        hasBegunWithdrawing = true
        guard try await installKeyToWithdraw() != nil else {
            log.debug("No pass was made under this install: nothing to withdraw")
            return
        }
        var state = currentState()
        if state.notBefore == nil {
            state.withdrawal = .pending
            save(state)
            log.info("Withdrawing from the push relay")
        }
        await sendLines()
        guard !Task.isCancelled, let notBefore = currentState().notBefore else {
            log.warning("The withdrawal from the push relay hasn't been taken: the wipe waits for it")
            throw .withdrawalUnfinished
        }
        state = currentState()
        let (released, denied) = planReleases(in: &state, notBefore: notBefore, at: relayNow)
        if released + denied > 0 {
            save(state)
            log.info("Releasing \(released) lines, and \(denied) deny the passes dated from the withdrawal on")
        }
        await sendLines()
        let time = relayNow
        guard !Task.isCancelled, !currentState().lines.values.contains(where: { needsSending($0, at: time) }) else {
            log.warning("The push relay hasn't taken every line released: the wipe waits for them")
            throw .withdrawalUnfinished
        }
        save(State())
        installKey = nil
        log.info("Withdrew from the push relay")
    }

    /// Releases in `state` every line the relay may hold at `time`, as no pass dated before `notBefore`, the time the
    /// relay took the withdrawal at, counts, and keeps denying, or starts denying, the passes of every audience given
    /// one dated at or after it.
    ///
    /// - Returns: How many lines are released, and how many more deny.
    private func planReleases(
        in state: inout State,
        notBefore: Int64,
        at time: Int64
    ) -> (released: Int, denied: Int) {
        var released = 0
        var denied = 0
        for audience in Set(state.lines.keys).union(state.given.keys) {
            let line = state.lines[audience]
            var latest = state.given[audience]?.madeAt ?? .min
            if case .revoked(let since)? = line?.kind {
                latest = max(latest, since)
            }
            if latest >= notBefore {
                guard line?.isRevoked != true else { continue }
                state.lines[audience] = Line(kind: .revoked(since: latest), until: line?.until, isPending: true)
                denied += 1
            } else if let line, line.denies, line.isPending || (line.until ?? .min) > time {
                state.lines[audience] = Line(kind: .released, until: line.until, isPending: true)
                released += 1
            }
        }
        return (released, denied)
    }

    /// The install key, or nil when it was never made, so no pass was.
    private func installKeyToWithdraw() async throws(NotificationError) -> SigningKey? {
        if let installKey { return installKey }
        do {
            return try await installKeys.load(named: Self.installKeyName)
        } catch {
            log.error("Couldn't read the install key, so the withdrawal waits: \(error)")
            throw .installKeyUnavailable
        }
    }
}
