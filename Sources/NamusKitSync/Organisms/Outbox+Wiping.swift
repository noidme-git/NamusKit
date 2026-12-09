import NamusKitCore

// Erasing what the outbox holds, as for a data wipe.
extension Outbox {
    /// Erases every item, saved or not, and the outcomes the outbox remembers, as for a data wipe. Sends under way
    /// are cancelled, and no update reports the items.
    ///
    /// - Throws: The store's error when the saved items can't be removed. The items are gone from memory either way,
    ///   and the saved ones aren't loaded in this run; call this again to remove them.
    public func removeAll() throws {
        for task in sendTasks.values {
            task.cancel()
        }
        entries = [:]
        recentKeys.removeAll()
        recentStates = [:]
        requestsBeforeLoading = RequestsBeforeLoading()
        isLoaded = true
        defer { step() }
        do {
            try files.removeAll()
        } catch {
            log.error("Couldn't remove the saved items: \(error)")
            throw error
        }
        log.notice("Removed every item")
    }

    /// Adds the outbox's step to a data wipe: in the wipe's ``DataWipe/Phase/stop`` phase, since it stops sends as it
    /// erases the items.
    ///
    /// - Parameter registry: The registry the app builds its data wipe from.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("outbox:\(directory)", phase: .stop) { try await self.removeAll() })
        log.debug("Added the step that removes every item to the registry")
    }
}
