import Foundation
import NamusKitCore
import NamusKitIdentity

// The book in a data wipe: leaving the push relay, as no pass the install made before now counts and its lines are
// released, then erasing what the book saved.

extension PushPassBook {
    /// Adds the book's two steps to a data wipe: one that withdraws the install from the push relay, in the wipe's
    /// ``DataWipe/Phase/withdraw`` phase, while the install key and the network still work, and one that erases what
    /// the book saved, in its ``DataWipe/Phase/erase`` phase.
    ///
    /// The withdraw step asks the relay to take no pass the install made before it, whoever holds one, and once the
    /// relay has taken that, to release every line the book keeps there, so the relay forgets the install's blocks and
    /// revokes. A pass dated at or after the time the relay took, as one made while the device's clock was fast, still
    /// counts, so the line of its audience goes on denying instead, whenever the step resumes.
    ///
    /// The withdraw step fails with ``NotificationError/withdrawalUnfinished`` while the relay hasn't taken all of it:
    /// it couldn't be reached, asked for a wait, or refused the withdrawal. Under
    /// ``DataWipe/WithdrawRule/mustSucceed`` the wipe then erases nothing and stays pending, and ``DataWipe/resume()``
    /// runs the step again, which goes on from where it stopped; under ``DataWipe/WithdrawRule/skipFailed`` the wipe
    /// goes on without it, and the passes lapse as they would. It fails with
    /// ``NotificationError/installKeyUnavailable`` while the install key can't be read, and succeeds at once when no
    /// pass was ever made.
    ///
    /// Once the withdraw step begins, the book makes no pass and keeps no token, as ``pass(for:classes:boundTo:)``
    /// fails with ``NotificationError/withdrawn``, and so does the book of a later launch until the wipe has erased
    /// what the book saved. The erase step removes it, the device's tokens, the passes and the lines, however the
    /// withdrawal ended, and the book saves and sends nothing from then on; the app's next book starts afresh. The
    /// install key's ring erases the key later, in the finish phase:
    ///
    /// ```swift
    /// passes.register(into: &registry)
    /// registry.add(installKeys.wipeStep())
    /// ```
    ///
    /// Once a wipe has erased the book, this book saves, makes and sends nothing more and its withdraw step returns at
    /// once, but its erase step still removes what is saved under its store key. An app that goes on after a wipe in
    /// the same process builds its next book and registers it into a new `Registry` and `DataWipe`, or relaunches:
    /// run again, the old book's erase step would remove what the new one saved, and the ring's step its key.
    ///
    /// - Parameters:
    ///   - registry: The registry to add the steps to.
    ///   - timeLimit: How long the wipe waits for the withdraw step before leaving it behind, as failed.
    public nonisolated func register(into registry: inout Registry, timeLimit: Duration = .seconds(30)) {
        registry.add(DataWipe.Step("push-passes:\(storeKey)", phase: .withdraw, timeLimit: timeLimit) { [self] in
            try await withdraw()
        })
        registry.add(DataWipe.Step("push-passes.erase:\(storeKey)") { [self] in
            await erase()
        })
    }

    /// Withdraws the install from the relay: the withdrawal first, then the lines released.
    private func withdraw() async throws(NotificationError) {
        guard !isErased else {
            log.debug("The book was erased: nothing to withdraw")
            return
        }
        // Saved before anything waits, so no pass is made from here on, in this launch or a later one: the withdrawal
        // couldn't reach one made after it.
        var state = currentState()
        let isAsking = state.notBefore == nil
        if isAsking {
            state.withdrawal = .pending
            save(state)
        }
        guard try await installKeyToWithdraw() != nil else {
            log.debug("No pass was made under this install: nothing to withdraw")
            return
        }
        if isAsking {
            log.info("Withdrawing from the push relay")
        }
        await sendLines()
        guard !Task.isCancelled, let notBefore = currentState().notBefore else {
            throw withdrawalNotTaken()
        }
        state = currentState()
        let (released, denied) = planReleases(in: &state, notBefore: notBefore, at: relayNow)
        if released + denied > 0 {
            save(state)
            log.info("Releasing \(released) lines, and \(denied) deny the passes dated from the withdrawal on")
        }
        await sendLines()
        // A relay that started afresh as it took the releases holds the withdrawal only once it has taken it again.
        guard !Task.isCancelled, currentState().notBefore != nil else {
            throw withdrawalNotTaken()
        }
        let time = relayNow
        guard !currentState().lines.values.contains(where: { needsSending($0, at: time) }) else {
            log.warning("The push relay hasn't taken every line released: the wipe waits for them")
            throw .withdrawalUnfinished
        }
        log.info("Withdrew from the push relay")
    }

    /// Notes that the relay doesn't hold the withdrawal, and gives the error the withdraw step fails with.
    private func withdrawalNotTaken() -> NotificationError {
        log.warning("The withdrawal from the push relay hasn't been taken: the wipe waits for it")
        return .withdrawalUnfinished
    }

    /// Erases what the book saved, and keeps it from saving or sending anything again: a request still under way,
    /// such as one of a withdraw step the wipe left behind, can't bring any of it back.
    private func erase() {
        isErased = true
        saved = State()
        installKey = nil
        store.remove(storeKey)
        log.info("Erased the push tokens, passes and lines the book kept")
    }

    /// Releases in `state` every line the relay may hold at `time`, as no pass dated before `notBefore`, the time the
    /// relay took the withdrawal at, counts, and keeps denying, or starts denying, the passes of every audience given
    /// one dated at or after it, the last pass or one made before it.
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
            var latest = state.given[audience]?.latestDate ?? .min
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
