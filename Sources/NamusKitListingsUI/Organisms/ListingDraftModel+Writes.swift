import Foundation
import NamusKitListings

// The model's writes to the centre: one at a time, in the order the person made them.
extension ListingDraftModel {
    /// Queues `write` after the model's writes to the centre before it, at once, so the centre takes the draft's saves
    /// and photos one at a time, in the order the person made them: a save never goes while a photo is being added,
    /// which would drop the photo the save's draft doesn't have yet.
    ///
    /// - Returns: The write's task, whose value is what `write` returns.
    @discardableResult
    func queueWrite<Value: Sendable>(_ write: @escaping @MainActor @Sendable () async -> Value) -> Task<Value, Never> {
        let previous = lastWrite
        let turn = Task { @MainActor in
            await previous?()
            return await write()
        }
        lastWrite = { _ = await turn.value }
        return turn
    }

    /// Queues keeping the draft with the centre, as ``queueWrite(_:)`` does, as ``keepDraft()`` does in its turn.
    ///
    /// - Returns: The task that keeps it.
    @discardableResult
    func queueSave() -> Task<Void, Never> {
        queueWrite { [weak self] in
            await self?.keepDraft()
        }
    }

    /// Keeps the draft with the centre now, if it has changes the centre hasn't kept: with the photos removed whose
    /// removal hasn't been let go back where they were, so the centre keeps them, their uploads and their bytes until
    /// then. Call it only in a write's turn, from a write ``queueWrite(_:)`` queued.
    func keepDraft() async {
        guard hasUnsavedChanges else { return }
        hasUnsavedChanges = false
        var kept = draft
        kept.content.photos = Self.puttingBack(removedPhotos, into: kept.content.photos)
        do {
            try await center.saveDraft(kept)
            log.debug("Kept the draft \(redacted: kept.id)")
        } catch {
            hasUnsavedChanges = true
            log.error("Couldn't keep the draft \(redacted: kept.id): \(error)")
        }
    }

    /// Keeps the draft with the centre in its turn, if it has changes the centre hasn't kept.
    func save() async {
        await queueSave().value
    }
}
