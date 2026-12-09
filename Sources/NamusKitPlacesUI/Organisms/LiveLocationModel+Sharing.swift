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
    /// Counts the shares that ran, so the state of one an extension replaced is ignored.
    var generation = 0
    /// Why the model stopped it, when that's more than the share can say, such as Low Power Mode.
    var localEnd: LiveShare.EndReason?
    /// Whether an extension is under way.
    var isExtending = false
    /// Whether the person stopped it while an extension was under way.
    var isStopRequested = false

    init(id: UUID, recipient: String, relay: ShareRelay, share: LocationShare) {
        self.id = id
        self.recipient = recipient
        self.relay = relay
        self.share = share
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
    ///   the recipient policy, and nothing starts; otherwise, after the others have started, the error of the first
    ///   recipient whose share didn't: ``PlacesUIError/alreadySharing`` when the stop policy doesn't replace a share
    ///   on, ``PlacesUIError/notAuthorized(_:)``, ``PlacesUIError/locationUnavailable``,
    ///   ``PlacesUIError/sendFailed`` or ``PlacesUIError/cancelled``.
    public func start() async throws(PlacesUIError) {
        let chosen = selectedRecipients
        if let refusal = recipientPolicy.refusal(forSharingWith: chosen, whileSharingWith: activeRecipients) {
            lastError = refusal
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
                await stop(active.id)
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
        errors += await startAll(starting)
        if let first = errors.first {
            lastError = first
            throw first
        }
        lastError = nil
    }

    /// Carries on the shares saved before the app relaunched, each until its end date and numbered on from its last
    /// update. A share whose end date has passed sends only its end. Calling it again does nothing.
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
        let errors = await startAll(saved.map(makeRun))
        if let first = errors.first {
            lastError = first
        }
    }

    /// Makes the run of a share as `spec` says, lists it, and saves it.
    func makeRun(_ spec: SavedShare) -> ShareRun {
        let relay = ShareRelay(
            shareID: spec.id,
            recipient: spec.recipient,
            nextSequence: spec.nextSequence,
            delivery: delivery,
            journal: journal,
            log: log
        )
        let run = ShareRun(id: spec.id, recipient: spec.recipient, relay: relay, share: makeShare(relay, spec))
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

    /// Starts every share in `starting` at once, and returns the errors of those that didn't start, in order.
    func startAll(_ starting: [ShareRun]) async -> [PlacesUIError] {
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
        var errors: [PlacesUIError] = []
        for run in starting {
            if let error = outcomes[run.id] {
                errors.append(startFailed(run, error))
            } else {
                log.info("Share \(redacted: run.id) with \(redacted: run.recipient) started")
                shareChanged(run.id, generation: run.generation, to: run.share.state)
            }
        }
        return errors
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
        return failure
    }

    // MARK: Following

    /// Follows the state of the share `run` has now.
    func follow(_ run: ShareRun) {
        let id = run.id
        let generation = run.generation
        let updates = run.share.stateUpdates()
        tasks.run(.follow(id), Task { [weak self] in
            for await state in updates {
                guard let self else { return }
                self.shareChanged(id, generation: generation, to: state)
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

    // MARK: Stopping

    /// Stops share `id`, and returns once its end has been handed to the delivery. Stopping one that isn't on does
    /// nothing, but log it.
    public func stop(_ id: LiveShare.ID) async {
        guard let run = runs[id] else {
            log.debug("Didn't stop share \(redacted: id): it isn't on")
            return
        }
        log.info("Stopping share \(redacted: id) with \(redacted: run.recipient)")
        if run.isExtending {
            // The extension sees the request, and ends the share once the share it's on has stopped.
            run.isStopRequested = true
            await run.share.stop()
            return
        }
        await run.share.stop()
        shareChanged(id, generation: run.generation, to: run.share.state)
    }

    /// Stops every share on, and returns once each end has been handed to the delivery.
    public func stopAll() async {
        let active = runs.values.map(\.id)
        guard !active.isEmpty else {
            log.debug("No shares to stop")
            return
        }
        log.info("Stopping all \(active.count) shares")
        for id in active {
            await stop(id)
        }
    }

    /// Tells the model whether Low Power Mode is on, as the app reads it from the system. When it comes on and the
    /// stop policy says so, every share stops, and says why.
    public func setLowPowerMode(_ isOn: Bool) async {
        guard isOn != isLowPowerModeOn else { return }
        isLowPowerModeOn = isOn
        log.notice("Low Power Mode is \(public: isOn ? "on" : "off")")
        let active = Array(runs.values)
        guard stopPolicy.stopsShares(lowPowerModeOn: isOn), !active.isEmpty else { return }
        log.notice("Stopping \(active.count) shares for Low Power Mode, as the policy says")
        for run in active {
            run.localEnd = .lowPowerMode
            await stop(run.id)
        }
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
