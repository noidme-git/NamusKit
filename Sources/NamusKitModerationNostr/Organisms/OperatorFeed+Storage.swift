import Foundation
import NamusKitCore

extension OperatorFeed {
    /// What the feed's file at `path` in `store` holds, read once as the feed is made, and whether the feed may write
    /// the file: not when it couldn't be read, so a list it couldn't read isn't lost, nor when a newer version wrote
    /// it. A damaged file is written over.
    static func read(
        from store: any FileStore,
        at path: String,
        log: Log
    ) -> (contents: OperatorFeedArchive.Contents, mayKeep: Bool) {
        let data: Data?
        do {
            data = try store.load(path)
        } catch {
            log.warning("Couldn't read the deny list: starting with none, and leaving its file as it is: \(error)")
            return (OperatorFeedArchive.Contents(), false)
        }
        guard let data else {
            log.debug("No deny list kept yet")
            return (OperatorFeedArchive.Contents(), true)
        }
        do throws(OperatorFeedArchive.Failure) {
            let contents = try OperatorFeedArchive.decode(data)
            if contents.skippedCount > 0 {
                log.warning("Left out \(contents.skippedCount) entries of the kept deny list this version refuses")
            }
            let count = contents.denyList.subjects.count + contents.denyList.people.count
            log.debug("Read the kept deny list: \(count) entries, \(public: contents.since == nil ? "no" : "a") date")
            return (contents, true)
        } catch {
            switch error {
            case .unsupportedVersion:
                log.notice("A newer version kept the deny list: starting with none, and leaving its file as it is")
                return (OperatorFeedArchive.Contents(), false)
            case .malformed:
                log.warning("The deny list's file is damaged: starting with none")
                return (OperatorFeedArchive.Contents(), true)
            }
        }
    }

    /// Keeps the deny list and the date removals were read up to in the feed's file, unless it may not write it.
    private func keep() {
        guard mayKeep else {
            log.debug("Not keeping the deny list: its file isn't this version's to write")
            return
        }
        do {
            try store.save(try OperatorFeedArchive.encode(kept), to: path)
            log.debug("Kept the deny list: \(kept.denyList.subjects.count + kept.denyList.people.count) entries")
        } catch {
            log.warning("Couldn't keep the deny list: \(error)")
        }
    }

    /// Notes a removal dated `date`: it moves the date removals were read up to at once when the feed has caught up,
    /// and what changed is kept at once once the relays have sent what they stored, and at their end until then.
    func noteRemoval(at date: Date) {
        if let date = pages.took(removalAt: date) {
            advanceCursor(to: date)
        }
        if !pages.isReadingStored {
            keepChanges()
        }
    }

    /// The relays sent the stored events of the feed's request, ending as `end`: once every removal since the date
    /// removals were read up to is read, the newest moves that date; either way, what changed is kept.
    func storedEventsEnded(_ end: RemovalPages.End) {
        switch end {
        case .cutShort:
            log.debug("Cut short by a relay's closing: removals stay read up to the same date")
        case .fullPage:
            log.debug("Read a full page of removals: asking for the page before it")
        case .caughtUp(let newest, _):
            if let newest {
                advanceCursor(to: newest)
            }
            log.debug("Caught up: \(takenCount) label events taken, \(ignoredCount) labels ignored")
        }
        keepChanges()
    }

    /// Moves the date removals were read up to, to `date`, never past now nor back.
    private func advanceCursor(to date: Date) {
        let date = min(date, now())
        guard date > (kept.since ?? .distantPast) else { return }
        kept.since = date
        hasUnkeptCursor = true
    }

    /// Keeps what changed, and announces a change of the deny list once it's kept.
    private func keepChanges() {
        guard hasUnkeptCursor || hasUnkeptDenial else { return }
        keep()
        hasUnkeptCursor = false
        if hasUnkeptDenial {
            hasUnkeptDenial = false
            announce(.denyList)
        }
    }
}
