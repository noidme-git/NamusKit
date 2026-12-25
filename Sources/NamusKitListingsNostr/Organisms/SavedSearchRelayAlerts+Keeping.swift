import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitPlaces
import NamusKitPlacesNostr

// Keeping the registrations across launches, and withdrawing them for a data wipe.
extension SavedSearchRelayAlerts {
    /// Adds the alerts' step to a data wipe: in the withdraw phase, while the network and the watches' key still
    /// work, it unregisters every watch the matcher keeps and forgets each, so nothing alerts once the app's data is
    /// gone. From the step's start these alerts are done: ``sync(_:)`` registers nothing again and nothing renews,
    /// though the app's loop goes on calling it until the wipe stops the app's work.
    ///
    /// A watch the matcher doesn't unregister fails the step, so the wipe stays pending and erases nothing, as
    /// `DataWipe.WithdrawRule.mustSucceed` says, and its next `resume()` tries again, after a relaunch too; the alerts
    /// keep the watch meanwhile. When the person erases the device anyway (`DataWipe.WithdrawRule.skipFailed`), the
    /// matcher keeps such a watch until its lifetime ends. A step past its time limit stops at its next request, and
    /// writes nothing more to the store, which the wipe may have erased by then.
    ///
    /// - Parameters:
    ///   - registry: The registry the app builds its data wipe from.
    ///   - timeLimit: The longest the wipe waits for the step: 30 seconds by default.
    public nonisolated func register(into registry: inout Registry, timeLimit: Duration = .seconds(30)) {
        let step = DataWipe.Step("saved-search-alerts:\(storeKey)", phase: .withdraw, timeLimit: timeLimit) { [self] in
            try await withdraw()
        }
        registry.add(step)
    }

    /// Unregisters every watch the matcher keeps, and forgets each, once the pass under way has ended; from now on no
    /// pass runs, and none renews.
    ///
    /// The registrar runs each request to its answer even when cancelled, so a cancelled withdrawal stops between
    /// requests: before the next, and after an answer, before keeping what it changed.
    ///
    /// - Throws: `CancellationError` when it's cancelled before it's done, as past the step's time limit; or what the
    ///   matcher's answer meant, when it didn't unregister a watch, which stays kept.
    private func withdraw() async throws {
        log.debug("Withdrawing the watches")
        isWithdrawn = true
        wanted = []
        retries = [:]
        timer?.cancel()
        timer = nil
        await lastPass?.value
        readIfNeeded()
        let count = registrations.count
        var failures: [AreaPostError] = []
        for id in registrations.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            try stopIfCancelled(withdrawing: count)
            do throws(AreaPostError) {
                try await registrar.unregister(id.rawValue)
                registrations[id] = nil
            } catch {
                failures.append(error)
                continue
            }
            try stopIfCancelled(withdrawing: count)
            save()
        }
        if let failure = failures.first {
            log.error("Couldn't withdraw \(failures.count) of \(count) watch(es): \(failure)")
            throw failure
        }
        log.info("Withdrew \(count) watch(es)")
    }

    /// Stops a withdrawal of `count` watches once it's cancelled, as when its step runs past its time limit and the
    /// wipe goes on without it, which may erase the store meanwhile: it says how many are left, and throws.
    private func stopIfCancelled(withdrawing count: Int) throws(CancellationError) {
        guard Task.isCancelled else { return }
        log.warning("Stopped withdrawing the watches when cancelled, with \(registrations.count) of \(count) left")
        throw CancellationError()
    }

    /// Reads the registrations the store keeps, the first time it's called: none when it keeps none, or keeps them in
    /// a form these alerts can't read, so each wanted search is registered afresh.
    func readIfNeeded() {
        guard !hasRead else { return }
        hasRead = true
        guard let data = store.load(storeKey) else { return }
        do {
            registrations = try JSONDecoder().decode([SavedSearch.ID: Registration].self, from: data)
        } catch {
            log.warning("The kept registrations can't be read, so each watch is registered afresh: \(error)")
        }
    }

    /// Keeps the registrations in the store, or removes them from it when there are none.
    func save() {
        guard !registrations.isEmpty else {
            store.remove(storeKey)
            return
        }
        do {
            store.save(try JSONEncoder().encode(registrations), to: storeKey)
        } catch {
            log.error("Couldn't keep the registrations: \(error)")
        }
    }
}
