import Foundation
import NamusKitCore
import NamusKitPlaces

// Giving a share more time. A NamusKitPlaces share runs to a fixed end date, so an extension stops the share on and
// starts one that carries it on: the same identifier, its updates numbered on from the last, and the later end date.
// The relay holds back the stopped share's end, so the recipient never sees the share end; if the new share doesn't
// start, the end goes after all, saying why.
//
// Follow-up: this belongs in NamusKitPlaces, as a `LocationShare.extend(until:)` that moves the end date and sends an
// update carrying it, with no restart. Until it lands, the new share needs a fresh first location within the share
// policy's first-location timeout, and its edge hysteresis starts over. Once it does, this file shrinks to a call to
// it, and the relay's held end and the runs' generations go.
extension LiveLocationModel {
    /// Gives share `id` more time: `duration` past its end date, and no further than the durations' maximum from now.
    /// Returns once the share carries on until the later date, its first update with that date gone.
    ///
    /// The recipient keeps seeing one share, with a later end date. If the share can't carry on, such as when no
    /// location comes in time, it ends, and the recipient is told why.
    ///
    /// - Parameters:
    ///   - id: The share.
    ///   - duration: How much time to add: one of the durations the sheet offers, such as those in
    ///     ``SharingDurations/extensionChoices(forShareEndingAt:now:)``.
    /// - Throws: ``PlacesUIError/notSharing`` when the share isn't on, or an extension of it is under way;
    ///   ``PlacesUIError/durationNotOffered`` when the sheet doesn't offer `duration` or the share can't run any
    ///   longer; ``PlacesUIError/cancelled`` when the person stopped the share meanwhile; and, when the share couldn't
    ///   carry on and ended, why: ``PlacesUIError/notAuthorized(_:)``, ``PlacesUIError/locationUnavailable`` or
    ///   ``PlacesUIError/sendFailed``.
    public func extendSharing(_ id: LiveShare.ID, by duration: Duration) async throws(PlacesUIError) {
        guard let run = runs[id], !run.isExtending,
              let shown = shares.first(where: { $0.id == id }), shown.phase == .sharing else {
            sharingError = .notSharing
            log.warning("Didn't extend share \(redacted: id): \(PlacesUIError.notSharing)")
            throw .notSharing
        }
        guard let endDate = durations.extendedEnd(of: shown.endDate, by: duration, now: now()) else {
            sharingError = .durationNotOffered
            log.warning("Didn't extend share \(redacted: id) by \(duration): \(PlacesUIError.durationNotOffered)")
            throw .durationNotOffered
        }
        run.isExtending = true
        defer { run.isExtending = false }
        log.info("Extending share \(redacted: id) by \(duration)")
        try await replaceShare(of: run, until: endDate, shown: shown)
        run.endDate = endDate
        if let index = shares.firstIndex(where: { $0.id == id }) {
            shares[index].endDate = endDate
        }
        log.info("Extended share \(redacted: id): \(Duration.seconds(endDate.timeIntervalSince(shown.endDate))) more")
        sharingError = nil
        shareChanged(id, generation: run.generation, to: run.share.state)
    }

    /// Stops the share `run` has on, holding back its end, and starts one that carries it on until `endDate`.
    private func replaceShare(of run: ShareRun, until endDate: Date, shown: LiveShare) async throws(PlacesUIError) {
        run.relay.holdEnd()
        // The stopped share's states are no longer the share's.
        run.generation += 1
        tasks.cancel(.follow(run.id))
        await run.share.stop()
        guard run.relay.stopHoldingEnd() else {
            // It had ended by itself, and its end went: there's nothing left to extend.
            let reason: LiveShare.EndReason = if case .ended(let reason) = run.share.state {
                LiveShare.EndReason(reason)
            } else {
                .stopped
            }
            log.notice("Share \(redacted: run.id) ended before it could be extended")
            end(run, as: run.localEnd ?? reason)
            sharingError = .notSharing
            throw .notSharing
        }
        guard !run.isStopRequested else {
            await giveUp(run, failure: .cancelled)
            throw .cancelled
        }
        let spec = SavedShare(
            id: run.id,
            recipient: run.recipient,
            precision: shown.precision,
            startDate: shown.startDate,
            endDate: endDate,
            nextSequence: run.relay.nextSequence
        )
        journal.save(spec)
        run.share = makeShare(run.relay, spec)
        follow(run)
        do {
            try await run.share.start()
        } catch {
            let failure: PlacesUIError = run.isStopRequested ? .cancelled : PlacesUIError(error)
            await giveUp(run, failure: failure)
            throw failure
        }
        run.relay.discardHeldEnd()
    }

    /// Ends `run` after an extension that didn't carry it on: the held end goes, saying why, so the recipient learns
    /// it's over, unless the longer share sent an end of its own.
    private func giveUp(_ run: ShareRun, failure: PlacesUIError) async {
        if failure.isRefusal {
            log.warning("Share \(redacted: run.id) wasn't extended: \(failure)")
        } else {
            log.error("Couldn't extend share \(redacted: run.id): \(failure)")
        }
        let reason = run.localEnd ?? LiveShare.EndReason(failure: failure)
        // A longer share that ended once its first update was on its way, such as when the person stopped it then,
        // sends an end of its own after that update: the relay can tell whether it went only once it has.
        if case .ended = run.share.state {
            await run.share.stop()
        }
        await run.relay.sendHeldEnd(as: reason.sharedReason)
        end(run, as: reason)
        sharingError = failure
    }
}
