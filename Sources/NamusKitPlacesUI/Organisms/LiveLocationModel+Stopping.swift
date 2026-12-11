import Foundation
import NamusKitCore
import NamusKitPlaces

// Stopping shares: one, all, or every one as Low Power Mode comes on, when the stop policy says so.
extension LiveLocationModel {
    /// Stops share `id`, and returns once it has ended and its end has been handed to the app's sender. Stopping one
    /// that isn't on does nothing, but log it.
    ///
    /// During an extension, the extension sees the request and ends the share, telling the recipient; this returns
    /// once it has.
    public func stopSharing(_ id: LiveShare.ID) async {
        guard let run = runs[id] else {
            log.debug("Didn't stop share \(redacted: id): it isn't on")
            return
        }
        log.info("Stopping share \(redacted: id) with \(redacted: run.recipient)")
        guard run.isExtending else {
            await run.share.stop()
            shareChanged(id, generation: run.generation, to: run.share.state)
            return
        }
        run.isStopRequested = true
        await run.share.stop()
        guard runs[id] === run else { return }
        log.debug("Waiting for the extension of share \(redacted: id) to end it")
        await withCheckedContinuation { run.endWaiters.append($0) }
    }

    /// Stops every share on, and returns once each has ended and its end has been handed to the app's sender.
    public func stopSharingAll() async {
        let active = runs.values.map(\.id)
        guard !active.isEmpty else {
            log.debug("No shares to stop")
            return
        }
        log.info("Stopping all \(active.count) shares")
        for id in active {
            await stopSharing(id)
        }
    }

    /// Tells the model whether Low Power Mode is on, as the app reads it from the system. When it comes on and the
    /// stop policy says so, every share stops, and says why, and no new one starts until it goes off.
    public func setLowPowerMode(_ isOn: Bool) async {
        guard isOn != isLowPowerModeOn else { return }
        isLowPowerModeOn = isOn
        log.notice("Low Power Mode is \(public: isOn ? "on" : "off")")
        let active = Array(runs.values)
        guard stopPolicy.stopsShares(lowPowerModeOn: isOn), !active.isEmpty else { return }
        log.notice("Stopping \(active.count) shares for Low Power Mode, as the policy says")
        for run in active {
            run.localEnd = .lowPowerMode
            await stopSharing(run.id)
        }
    }
}
