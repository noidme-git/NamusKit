import Foundation
import NamusKitCore
import NamusKitPlaces

/// One share on: its relay, the NamusKitPlaces share running now, and what the model knows about it that the share
/// doesn't.
@MainActor
final class ShareRun {
    let id: UUID
    let recipient: String
    let relay: ShareRelay
    /// The share running now: a new one after each extension.
    var share: LocationShare
    /// When it ends by itself; later after each extension.
    var endDate: Date
    /// Counts the shares that ran, so the state of one an extension replaced is ignored.
    var generation = 0
    /// Why the model stopped it, when that's more than the share can say, such as Low Power Mode.
    var localEnd: LiveShare.EndReason?
    /// Whether an extension is under way.
    var isExtending = false
    /// Whether the person stopped it while an extension was under way.
    var isStopRequested = false
    /// The stops waiting for it to end, as one asked for during an extension does.
    var endWaiters: [CheckedContinuation<Void, Never>] = []

    init(id: UUID, recipient: String, relay: ShareRelay, share: LocationShare, endDate: Date) {
        self.id = id
        self.recipient = recipient
        self.relay = relay
        self.share = share
        self.endDate = endDate
    }
}

extension LiveLocationModel {
    // MARK: Starting

    /// Starts a share with each chosen recipient, for the chosen duration and precision, and returns once each has
    /// started or failed. The shares that start stay on whatever happens to the others, and the choice of recipients
    /// is cleared.
    ///
    /// A share starts once its first location has gone: it asks for permission first when the app hasn't asked yet,
    /// so call it from the person's tap.
    ///
    /// - Throws: ``PlacesUIError/noRecipients`` or ``PlacesUIError/tooManyRecipients(limit:)`` when the choice breaks
    ///   the recipient policy, or ``PlacesUIError/lowPowerMode`` when Low Power Mode is on and the stop policy stops
    ///   shares then, and nothing starts; otherwise, after the others have started, the error of the first recipient
    ///   whose share didn't: ``PlacesUIError/alreadySharing`` when the stop policy doesn't replace a share on,
    ///   ``PlacesUIError/notAuthorized(_:)``, ``PlacesUIError/locationUnavailable``, ``PlacesUIError/sendFailed`` or
    ///   ``PlacesUIError/cancelled``.
    public func startSharing() async throws(PlacesUIError) {
        let chosen = selectedRecipients
        if let refusal = refusalToStart(with: chosen) {
            sharingError = refusal
            log.warning("Didn't start sharing: \(refusal)")
            throw refusal
        }
        selectedRecipients = []
        var errors: [PlacesUIError] = []
        var starting: [ShareRun] = []
        let startDate = now()
        let endDate = startDate.adding(selectedDuration)
        for recipient in chosen.sorted() {
            if let active = runs.values.first(where: { $0.recipient == recipient }) {
                guard stopPolicy.replacesActiveShare else {
                    log.warning("Didn't start a share with \(redacted: recipient): \(PlacesUIError.alreadySharing)")
                    errors.append(.alreadySharing)
                    continue
                }
                log.notice("Replacing share \(redacted: active.id) with \(redacted: recipient), as the policy says")
                await stopSharing(active.id)
            }
            starting.append(makeRun(SavedShare(
                id: UUID(),
                recipient: recipient,
                precision: selectedPrecision,
                startDate: startDate,
                endDate: endDate,
                nextSequence: 0
            )))
        }
        if !starting.isEmpty {
            let precision = selectedPrecision.rawValue
            log.info("Starting \(starting.count) shares for \(selectedDuration) at \(public: precision) precision")
        }
        let failures = await startAll(starting)
        for run in starting {
            if let error = failures[run.id] {
                errors.append(startFailed(run, error))
            }
        }
        if let first = errors.first {
            sharingError = first
            throw first
        }
        sharingError = nil
    }

    /// Carries on the shares saved before the app relaunched, each until its end date and numbered on past its last
    /// update. A share whose end date has passed sends only its end. One that can't carry on, as when the person took
    /// the permission away while the app was closed, or Low Power Mode is on and the stop policy stops shares then,
    /// sends its end, saying why, and is listed as ended. Calling it again does nothing.
    ///
    /// Call it early at launch, before the person can start a share.
    public func restore() async {
        guard !hasRestored else {
            log.debug("Restored already")
            return
        }
        hasRestored = true
        let saved = journal.load().filter { runs[$0.id] == nil }
        guard !saved.isEmpty else {
            log.debug("No saved shares to carry on")
            return
        }
        log.notice("Carrying on \(saved.count) shares saved before the app relaunched")
        let runs = saved.map { spec in
            var spec = spec
            // The share may have sent updates since the number was noted: start past any of them.
            spec.nextSequence += SavedShares.sequenceReserve
            return makeRun(spec)
        }
        let isLowPower = stopPolicy.stopsInLowPowerMode && isLowPowerModeOn
        let date = now()
        var carrying: [ShareRun] = []
        for run in runs {
            if isLowPower, run.endDate > date {
                await endUnstarted(run, as: .lowPowerMode)
            } else {
                carrying.append(run)
            }
        }
        let failures = await startAll(carrying)
        var errors: [PlacesUIError] = []
        for run in carrying {
            if let error = failures[run.id] {
                let failure = PlacesUIError(error)
                errors.append(failure)
                log.warning("Share \(redacted: run.id) didn't carry on after the relaunch: \(failure)")
                await endUnstarted(run, as: LiveShare.EndReason(failure: failure))
            }
        }
        if let first = errors.first {
            sharingError = first
        }
    }

    /// Ends a share that's listed but didn't start, for `reason`: its recipient, who has its earlier updates, is told
    /// it's over, and the screen shows why.
    func endUnstarted(_ run: ShareRun, as reason: LiveShare.EndReason) async {
        guard runs[run.id] === run else { return }
        run.localEnd = reason
        tasks.cancel(.follow(run.id))
        await run.relay.sendEnd(reason.sharedReason, endDate: run.endDate, at: now())
        end(run, as: reason)
        // The share was made and never started: this ends it without sending anything.
        await run.share.stop()
    }

    /// Makes the run of a share as `spec` says, lists it, and saves it.
    func makeRun(_ spec: SavedShare) -> ShareRun {
        let relay = ShareRelay(
            shareID: spec.id,
            recipient: spec.recipient,
            nextSequence: spec.nextSequence,
            sender: sender,
            journal: journal,
            log: log
        )
        let run = ShareRun(
            id: spec.id,
            recipient: spec.recipient,
            relay: relay,
            share: makeShare(relay, spec),
            endDate: spec.endDate
        )
        runs[spec.id] = run
        journal.save(spec)
        for ended in shares where ended.recipient == spec.recipient && !ended.isActive {
            tasks.cancel(.removal(ended.id))
        }
        shares.removeAll { $0.recipient == spec.recipient && !$0.isActive }
        shares.insert(
            LiveShare(
                id: spec.id,
                recipient: spec.recipient,
                precision: spec.precision,
                startDate: spec.startDate,
                endDate: spec.endDate
            ),
            at: 0
        )
        return run
    }

    /// Starts every share in `starting` at once, and returns the errors of those that didn't start, by identifier.
    func startAll(_ starting: [ShareRun]) async -> [UUID: PlacesError] {
        for run in starting {
            follow(run)
        }
        let shares = starting.map { ($0.id, $0.share) }
        let outcomes = await withTaskGroup(of: (UUID, PlacesError?).self) { group in
            for (id, share) in shares {
                group.addTask {
                    do throws(PlacesError) {
                        try await share.start()
                        return (id, nil)
                    } catch {
                        return (id, error)
                    }
                }
            }
            var outcomes: [UUID: PlacesError] = [:]
            for await (id, error) in group {
                if let error {
                    outcomes[id] = error
                }
            }
            return outcomes
        }
        for run in starting where outcomes[run.id] == nil {
            log.info("Share \(redacted: run.id) with \(redacted: run.recipient) started")
            shareChanged(run.id, generation: run.generation, to: run.share.state)
        }
        return outcomes
    }

    /// Takes a share that didn't start off the list, and says why it didn't.
    func startFailed(_ run: ShareRun, _ error: PlacesError) -> PlacesUIError {
        let failure = PlacesUIError(error)
        if failure.isRefusal {
            log.warning("Share \(redacted: run.id) with \(redacted: run.recipient) didn't start: \(failure)")
        } else {
            log.error("Share \(redacted: run.id) with \(redacted: run.recipient) couldn't start: \(failure)")
        }
        if runs[run.id] === run {
            runs[run.id] = nil
        }
        tasks.cancel(.follow(run.id))
        tasks.cancel(.removal(run.id))
        journal.remove(run.id)
        shares.removeAll { $0.id == run.id }
        let waiters = run.endWaiters
        run.endWaiters = []
        for waiter in waiters {
            waiter.resume()
        }
        return failure
    }

    // MARK: Following

    /// Follows the state of the share `run` has now.
    ///
    /// Each update is read as "the state changed", and the share's state is read as it is then: an update delivered
    /// late, such as its start after the start already returned, never takes the phase back.
    func follow(_ run: ShareRun) {
        let id = run.id
        let generation = run.generation
        let share = run.share
        let updates = share.stateUpdates()
        tasks.run(.follow(id), Task { [weak self] in
            for await _ in updates {
                guard let self else { return }
                self.shareChanged(id, generation: generation, to: share.state)
            }
        })
    }

    /// Shows the state of share `id`, unless it comes from a share an extension replaced.
    func shareChanged(_ id: UUID, generation: Int, to state: LocationShare.State) {
        guard let run = runs[id], run.generation == generation else { return }
        switch state {
        case .ready:
            // A start that failed: the start takes the share off.
            break
        case .starting:
            setPhase(.starting, of: id)
        case .sharing:
            setPhase(.sharing, of: id)
        case .ended(let reason):
            end(run, as: run.localEnd ?? LiveShare.EndReason(reason))
        }
    }

    /// Shows share `run` as ended for `reason`, forgets it, and takes it off the list after the policy's lifetime.
    func end(_ run: ShareRun, as reason: LiveShare.EndReason) {
        guard runs[run.id] === run else { return }
        runs[run.id] = nil
        tasks.cancel(.follow(run.id))
        journal.remove(run.id)
        log.info("Share \(redacted: run.id) with \(redacted: run.recipient) ended: \(public: reason.logName)")
        setPhase(.ended(reason), of: run.id)
        scheduleRemoval(of: run.id)
        let waiters = run.endWaiters
        run.endWaiters = []
        for waiter in waiters {
            waiter.resume()
        }
    }

    func setPhase(_ phase: LiveShare.Phase, of id: UUID) {
        guard let index = shares.firstIndex(where: { $0.id == id }), shares[index].phase != phase else { return }
        shares[index].phase = phase
        log.debug("Share \(redacted: id) is \(public: phase.logName)")
    }

    /// Takes ended share `id` off the list once the stop policy's lifetime has passed.
    func scheduleRemoval(of id: UUID) {
        let lifetime = stopPolicy.endedShareLifetime
        guard lifetime > .zero else {
            removeEnded(id)
            return
        }
        tasks.run(.removal(id), Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(for: lifetime)
            } catch {
                return
            }
            self?.removeEnded(id)
        })
    }

    func removeEnded(_ id: UUID) {
        guard let index = shares.firstIndex(where: { $0.id == id }), !shares[index].isActive else { return }
        shares.remove(at: index)
        tasks.cancel(.removal(id))
        log.debug("Took ended share \(redacted: id) off the list")
    }

    // MARK: Viewers

    /// Notes that `viewer` viewed share `id` at `date`, as the app learns it, such as from a read receipt. A view from
    /// before the share started, one older than the viewer's last, or one of a share the model doesn't list, is
    /// dropped, and logged.
    public func noteViewed(by viewer: String, in id: LiveShare.ID, at date: Date) {
        guard let index = shares.firstIndex(where: { $0.id == id }) else {
            log.warning("Dropped a view of share \(redacted: id): the model doesn't list it")
            return
        }
        guard date >= shares[index].startDate else {
            log.debug("Dropped a view of share \(redacted: id) from before it started")
            return
        }
        var viewers = shares[index].viewers
        if let existing = viewers.firstIndex(where: { $0.id == viewer }) {
            guard viewers[existing].lastViewed < date else {
                log.debug("Dropped a view of share \(redacted: id) older than \(redacted: viewer)'s last")
                return
            }
            viewers[existing].lastViewed = date
        } else {
            viewers.append(LiveShare.Viewer(id: viewer, lastViewed: date))
        }
        viewers.sort { $0.lastViewed > $1.lastViewed }
        shares[index].viewers = viewers
        log.debug("\(redacted: viewer) viewed share \(redacted: id); \(viewers.count) viewers")
    }
}
