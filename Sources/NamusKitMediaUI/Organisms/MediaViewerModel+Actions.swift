import Foundation
import NamusKitCore

extension MediaViewerModel {
    // MARK: Saving and sharing

    /// Saves a copy of the item showing where the person keeps their photos, if it allows ``MediaAction/save``: its
    /// file is on the device, it allows export, and it isn't concealed.
    ///
    /// - Returns: True once the copy is saved, for the screen to say so; false when the item doesn't allow it, or
    ///   saving failed, in which case ``failure`` says why.
    @discardableResult
    public func save() async -> Bool {
        guard let item = permittedItem(for: .save) else { return false }
        log.info("Saving a copy of item \(redacted: item.id)")
        begin(.save, on: item.id)
        defer { end(.save, on: item.id) }
        do {
            try await service.saveCopy(of: item)
            log.info("Saved a copy of item \(redacted: item.id)")
            return true
        } catch {
            fail(.save, on: item.id, with: error)
            return false
        }
    }

    /// Makes the file of the item showing ready for the share sheet, if it allows ``MediaAction/share``: its file is
    /// on the device, it allows export, and it isn't concealed.
    ///
    /// Once the file is ready, ``sharingFile`` holds it, for the screen to show the share sheet; when getting it
    /// fails, ``failure`` says why. A file ready after ``stop()``, or after its item went, was concealed or stopped
    /// allowing export, isn't handed over.
    public func share() async {
        guard let item = permittedItem(for: .share) else { return }
        log.info("Sharing item \(redacted: item.id)")
        begin(.share, on: item.id)
        defer { end(.share, on: item.id) }
        do {
            let url = try await service.fileURL(for: item)
            guard !isStopped else {
                log.debug("The viewer closed before the file of item \(redacted: item.id) was ready to share")
                return
            }
            if let reason = sharingRefusal(of: item.id) {
                log.debug("Didn't share item \(redacted: item.id) once its file was ready: \(public: reason)")
                return
            }
            sharingFile = ShareableFile(item: item, url: url)
            log.debug("The file of item \(redacted: item.id) is ready to share")
        } catch {
            fail(.share, on: item.id, with: error)
        }
    }

    /// Lets go of the file the share sheet showed, once the sheet has closed.
    public func endSharing() {
        guard let file = sharingFile else {
            log.debug("Nothing is being shared")
            return
        }
        sharingFile = nil
        log.debug("Sharing item \(redacted: file.item.id) ended")
    }

    // MARK: Removing

    /// Removes the item showing from this device alone, if it allows ``MediaAction/remove``; others keep their copies.
    /// Ask the person first: it can't be undone.
    ///
    /// Once it's removed, its page goes and its download stops: the page after it shows, or the one before when it was
    /// the last, and when none is left, ``items`` is empty. When the person swiped on while it was being removed, the
    /// page they swiped to stays.
    ///
    /// - Returns: True once it's removed; false when it isn't allowed, or removing failed, in which case ``failure``
    ///   says why and the item stays.
    @discardableResult
    public func remove() async -> Bool {
        guard let item = permittedItem(for: .remove) else { return false }
        log.info("Removing item \(redacted: item.id) from this device")
        begin(.remove, on: item.id)
        defer { end(.remove, on: item.id) }
        do {
            try await service.remove(item)
        } catch {
            fail(.remove, on: item.id, with: error)
            return false
        }
        replaceItems(with: items.filter { $0.id != item.id })
        log.info("Removed item \(redacted: item.id) from this device; pages left: \(items.count)")
        return true
    }

    // MARK: Failures

    /// Clears the latest ``failure``, once the screen has told the person.
    public func dismissFailure() {
        guard failure != nil else { return }
        failure = nil
        log.debug("The failure was dismissed")
    }

    // MARK: Helpers

    /// The item showing, if it allows `action` now; nil, with a warning, when there's none or it doesn't.
    func permittedItem(for action: MediaAction) -> MediaItem? {
        guard let item = currentItem else {
            log.warning("No page shows to \(public: action.logName)")
            return nil
        }
        if let refusal = refusal(of: action, for: item) {
            log.warning("Item \(redacted: item.id) doesn't allow \(public: action.logName): \(public: refusal.logName)")
            return nil
        }
        return item
    }

    /// Notes that `action` is under way on `id`.
    func begin(_ action: MediaAction, on id: MediaItem.ID) {
        running[id, default: []].insert(action)
    }

    /// Notes that `action` on `id` has ended.
    func end(_ action: MediaAction, on id: MediaItem.ID) {
        running[id]?.remove(action)
        if running[id]?.isEmpty == true {
            running[id] = nil
        }
    }

    /// Notes that `action` on `id` failed with `error`: a failure for the screen to tell, unless the task asking for it
    /// was cancelled, as when its view went.
    func fail(_ action: MediaAction, on id: MediaItem.ID, with error: any Error) {
        if error is CancellationError {
            log.info("Stopped the \(public: action.logName) of item \(redacted: id): its task was cancelled")
            return
        }
        log.error("Couldn't \(public: action.logName) item \(redacted: id): \(error)")
        failure = MediaViewerFailure(operation: action, itemID: id, error: error)
    }
}
