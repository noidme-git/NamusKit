import NamusKitCore

// Erasing what the centre holds, as for a data wipe.
extension ListingCenter {
    /// Erases everything the centre holds: the snapshot, which goes back to ``ListingsSnapshot/empty`` and is published
    /// so, and every file under its directory, the drafts' photos and the changes on their way among them, which are
    /// never sent. A change being sent may still reach the backend, but its answer is dropped, as is what a read begun
    /// before the wipe brings back.
    ///
    /// The centre stays started or stopped, and keeps what it's given after the wipe. Safe to call again.
    ///
    /// - Throws: The store's error when the files can't be removed, as before the device's first unlock. What the
    ///   centre held is gone from memory either way, and the files aren't read again in this run; call it again to
    ///   remove them.
    public func removeAll() async throws {
        wipeCount += 1
        tasks.cancel(.expiry)
        tasks.cancel(.allowances)
        current = .empty
        confirmedSavedListings = []
        alertRecords = [:]
        loadedOptions.removeAll()
        keptBack = []
        appliedWrites = []
        heldBack = HeldBack()
        isLoaded = true
        publish()
        var failure: (any Error)?
        do {
            try files.removeAll()
        } catch {
            log.error("Couldn't remove the files: \(error)")
            failure = error
        }
        do {
            try await outbox.removeAll()
        } catch {
            failure = failure ?? error
        }
        if let failure {
            throw failure
        }
        log.notice("Removed everything it held")
    }

    /// Adds the centre's step to a data wipe, under the ID "listings:" and its directory: in the wipe's
    /// ``DataWipe/Phase/stop`` phase, since it stops the changes on their way as it erases them, with its outbox.
    ///
    /// - Parameter registry: The registry the app builds its data wipe from.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("listings:\(files.directory)", phase: .stop) { try await self.removeAll() })
        log.debug("Added the step that removes everything to the registry")
    }
}
