import NamusKitCore
import NamusKitModeration

// MARK: Data wipe

extension OperatorFeed {
    /// Adds the feed's step to a data wipe, under the ID "moderation-nostr.feed": in the wipe's first phase, since it
    /// stops what could write the feed's file again, it stops following, forgets the labels, the deny list, the date
    /// removals were read up to and what it followed, and removes its directory in the store, with everything in it.
    /// The catalogue's kept copy goes with it, as a ``CatalogueSource`` keeps it in that directory by default.
    ///
    /// A listener hears of each subject whose labels went, and of the deny list once it's empty. The feed stays
    /// stopped: started again, it reads the operator's removals from the first. When the store can't remove the
    /// directory, as before the device's first unlock, the step throws, so the wipe stays pending and runs it again;
    /// what the feed held is gone from memory either way.
    ///
    /// - Parameter registry: The registry the app builds its data wipe from.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("moderation-nostr.feed", phase: .stop) { try await self.removeAll() })
    }

    /// Stops following, forgets what the feed holds, and removes its directory.
    func removeAll() async throws {
        let subscription = halt()
        forgetAll()
        var failure: (any Error)?
        do {
            try store.remove(directory)
            mayKeep = true
            log.info("Removed what it kept and stopped following, for a data wipe")
        } catch {
            log.error("Couldn't remove what it kept, for a data wipe: \(error)")
            failure = error
        }
        if let subscription {
            await pool.unsubscribe(subscription)
        }
        if let failure {
            throw failure
        }
    }

    /// Forgets the labels, the deny list, the date removals were read up to and what the feed followed, and tells the
    /// listeners what went.
    private func forgetAll() {
        let labelled = labelsByID.filter { !$0.value.isEmpty }.keys.sorted { $0.rawValue < $1.rawValue }
        let denied = kept.denyList != DenyList()
        kept = OperatorFeedArchive.Contents()
        labelsByID = [:]
        targets = LabelTargets([], keys: keys)
        isCatchingUp = false
        newestRemoval = nil
        pages.reset()
        hasUnkeptCursor = false
        hasUnkeptDenial = false
        takenCount = 0
        ignoredCount = 0
        for identifier in labelled {
            announce(.labels(identifier))
        }
        if denied {
            announce(.denyList)
        }
    }
}
