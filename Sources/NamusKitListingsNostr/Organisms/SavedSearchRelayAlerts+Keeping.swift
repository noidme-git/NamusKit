import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitPlaces
import NamusKitPlacesNostr

// Keeping the registrations across launches, and withdrawing them for a data wipe.
extension SavedSearchRelayAlerts {
    /// Adds the alerts' step to a data wipe: in the withdraw phase, while the network and the watches' key still
    /// work, it unregisters every watch the matcher keeps and forgets each, so nothing alerts once the app's data is
    /// gone.
    ///
    /// A watch the matcher doesn't unregister fails the step, so the wipe stays pending and erases nothing, as
    /// `DataWipe.WithdrawRule.mustSucceed` says, and its next `resume()` tries again, after a relaunch too; the alerts
    /// keep the watch meanwhile. When the person erases the device anyway (`DataWipe.WithdrawRule.skipFailed`), the
    /// matcher keeps such a watch until its lifetime ends.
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

    /// Unregisters every watch the matcher keeps, and forgets each, once the pass under way has ended; no pass runs
    /// meanwhile, and none renews.
    ///
    /// - Throws: What the matcher's answer meant, when it didn't unregister a watch, which stays kept.
    private func withdraw() async throws(AreaPostError) {
        isWithdrawing = true
        defer { isWithdrawing = false }
        wanted = []
        retries = [:]
        timer?.cancel()
        timer = nil
        await lastPass?.value
        readIfNeeded()
        var failure: AreaPostError?
        for id in registrations.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            do throws(AreaPostError) {
                try await registrar.unregister(id.rawValue)
                registrations[id] = nil
                save()
            } catch {
                failure = failure ?? error
            }
        }
        if let failure {
            throw failure
        }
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
            registrations = [:]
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
            // Dates and digests always encode; a store that kept the last good copy is left with it.
        }
    }
}
