import NamusKitCore

// Erasing what the desk holds, as for a data wipe.
extension ReportDesk {
    /// Adds the desk's step to a data wipe, under the ID "report-desk:" and its directory: in the wipe's
    /// ``DataWipe/Phase/stop`` phase, since it stops the reports on their way as it erases them.
    ///
    /// The step takes every report on its way out of the desk's outbox, so none is sent, and deletes the tickets, in
    /// memory and in their file, a file in a newer version too. A report the operator was being handed as the wipe
    /// came may still reach it, but what it answers is dropped, as is what the operator says later of a ticket the
    /// wipe erased. The desk stays started or not, as it was, and keeps the tickets filed after the wipe; readers of
    /// ``updates()`` hear nothing of the tickets that went. The step is safe to run again: when the store can't remove
    /// the files now, as before the device's first unlock, it throws, with the tickets gone from memory and the files
    /// not read again in this run, and the wipe's next resume removes them.
    ///
    /// - Parameter registry: The registry the app builds its data wipe from.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("report-desk:\(files.directory)", phase: .stop) { try await self.removeAll() })
        log.debug("Added the step that removes every ticket and report on its way to the registry")
    }

    /// Takes every report on its way out of the outbox and deletes the tickets, in memory and in their file.
    ///
    /// - Throws: The store's error when a file can't be removed; what the desk held is gone from memory either way.
    func removeAll() async throws {
        wipeCount += 1
        isWiping = true
        defer { isWiping = false }
        let count = records.count
        records = [:]
        earlyUpdates = []
        ignoredUpdateCount = 0
        isLoaded = true
        isHeldBack = false
        var failure: (any Error)?
        do {
            try await outbox.removeAll()
        } catch {
            failure = error
        }
        do {
            try files.remove()
        } catch {
            log.error("Couldn't remove the tickets: \(error)")
            failure = failure ?? error
        }
        if let failure {
            throw failure
        }
        log.notice("Removed \(count) tickets and the reports on their way")
    }
}
