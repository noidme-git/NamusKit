import Foundation
import NamusKitCore
import NamusKitMedia

// Takedowns: a copy nothing shows any more comes off the photo host, one file at a time, never while an upload
// publishes it.
extension AreaListingService {
    /// Takes the copies of the photos `ids` uploaded here off the host at once, unless one of the owner's listings
    /// kept here still shows them, and with them every copy waiting to be taken down whose next try is due. A copy the
    /// host doesn't take down waits in the journal for its next try; a file another copy kept here shares stays on the
    /// host. A copy of `ids` whose file another call is publishing or taking down waits for that call first; any other
    /// copy whose file a call holds waits for the next takedown.
    ///
    /// - Returns: What the host answered for each photo whose copy it didn't take down.
    @discardableResult
    func takeDown(_ ids: Set<Listing.Photo.ID> = []) async -> [Listing.Photo.ID: MediaError] {
        guard let photos else { return [:] }
        var copies = keptPhotos()
        while let busy = copies.first(where: { ids.contains($0.photo) && fileClaims.isHeld($0.hosted.contentHash) }) {
            let file = busy.hosted.contentHash
            await waitForFile(file, of: busy.photo) { claims in claims.isHeld(file) }
            copies = keptPhotos()
        }
        let shown = shownPhotos()
        for index in copies.indices {
            var copy = copies[index]
            guard ids.contains(copy.photo), !shown.contains(copy.photo) else { continue }
            copy.takedown = copy.takedown ?? Takedown()
            copy.takedown?.nextTry = nil
            guard copy != copies[index] else { continue }
            save(copy)
            copies[index] = copy
        }
        return await removeDueCopies(of: copies, from: photos)
    }

    /// Takes the copies among `copies` whose takedown is due off `host`, and forgets each whose file the host took
    /// down, or a copy kept here shares, which stays on the host. `copies` is the journal as read once: each file of a
    /// due copy is held from that read until it's done, so the read stays true for it, and goes once; a file another
    /// call holds is left for the next takedown. Only the copies about to go are read again, since another call may
    /// have changed or forgotten them meanwhile.
    ///
    /// - Returns: What the host answered for each photo whose copy it didn't take down.
    private func removeDueCopies(
        of copies: [PhotoEntry],
        from host: any PhotoHost
    ) async -> [Listing.Photo.ID: MediaError] {
        let date = now()
        let keptFiles = Set(copies.lazy.filter { $0.takedown == nil }.map(\.hosted.contentHash))
        var files: [ContentHash] = []
        var due: [ContentHash: [PhotoEntry]] = [:]
        for copy in copies where copy.takedown?.isDue(at: date) == true {
            let file = copy.hosted.contentHash
            if due[file] == nil {
                guard fileClaims.holdForTakedown(file) else { continue }
                files.append(file)
            }
            due[file, default: []].append(copy)
        }
        var failures: [Listing.Photo.ID: MediaError] = [:]
        var removedCount = 0
        var waitingCount = 0
        for file in files {
            defer { letGo(file) }
            let current = (due[file] ?? []).filter { copy in keptPhoto(copy.photo, uploadedBy: copy.write) == copy }
            guard let first = current.first else { continue }
            if !keptFiles.contains(file) {
                do {
                    try await host.remove(first.hosted)
                } catch {
                    for copy in current {
                        failures[copy.photo] = error
                        waitingCount += record(error, against: copy) ? 1 : 0
                    }
                    continue
                }
            }
            for copy in current {
                forgetPhoto(copy)
            }
            removedCount += current.count
        }
        if removedCount > 0 || !failures.isEmpty {
            log.debug("Took down \(removedCount) photos; \(waitingCount) wait in the journal")
        }
        return failures
    }

    /// Records that the host failed `copy`'s takedown with `error`: the copy waits for its next try or, refused too
    /// often, is given up and forgotten, its file left on the host. Nothing changes once the journal no longer holds
    /// `copy` as it was.
    ///
    /// - Returns: Whether the copy waits for its next try.
    private func record(_ error: MediaError, against copy: PhotoEntry) -> Bool {
        guard let next = copy.takedown?.failed(with: error, at: now()) else {
            let limit = Takedown.refusalLimit
            log.error("Gave up taking down the photo \(redacted: copy.photo), which the host refused \(limit) times")
            forgetPhoto(copy)
            return false
        }
        log.warning("Couldn't take down the photo \(redacted: copy.photo), which waits: \(error)")
        var waiting = copy
        waiting.takedown = next
        replace(copy, with: waiting)
        return true
    }

    // MARK: Holding files

    /// Holds `file`, which the upload of the photo `id` publishes, until ``letGoAfterPublishing(_:)``, so no takedown
    /// takes it off the host meanwhile. It waits first for a takedown that holds it, which could otherwise take the
    /// file down after the host has it again.
    func holdForPublishing(_ file: ContentHash, of id: Listing.Photo.ID) async {
        await waitForFile(file, of: id) { claims in claims.isTakingDown(file) }
        fileClaims.holdForPublishing(file)
    }

    /// Lets go of `file` for an upload done with it, whether it kept its copy or failed.
    func letGoAfterPublishing(_ file: ContentHash) {
        for call in fileClaims.letGo(file, afterPublishing: true) {
            call.resume()
        }
    }

    /// Lets go of `file` for a takedown done with it.
    private func letGo(_ file: ContentHash) {
        for call in fileClaims.letGo(file, afterPublishing: false) {
            call.resume()
        }
    }

    /// Waits while `isBusy` says a call holds `file`, the file of the photo `id`, looking again each time no call
    /// holds it any more.
    private func waitForFile(_ file: ContentHash, of id: Listing.Photo.ID, while isBusy: (FileClaims) -> Bool) async {
        guard isBusy(fileClaims) else { return }
        log.debug("Waits for another call to be done with the file of the photo \(redacted: id)")
        repeat {
            await withCheckedContinuation { call in fileClaims.wait(for: file, call) }
        } while isBusy(fileClaims)
    }
}

// MARK: How takedowns go

extension AreaListingService {
    /// How the takedown of a copy goes, from when nothing shows it any more until the host takes it down: the copy is
    /// tried at once, and again after each failure once a wait is over, a minute after the first and twice as long
    /// after each one after, up to a day. The host refusing it ``refusalLimit`` times gives it up, and the copy is
    /// forgotten, left on the host; a host out of reach, asking for a wait or not taking the credential never does.
    struct Takedown: Codable, Sendable, Hashable {
        /// How long it waits after a failure, by how many failures came in a row.
        static let backoff = Backoff(initialDelay: .seconds(60), maximumDelay: .seconds(86_400), jitter: 0)
        /// How many times the host refuses it before it's given up.
        static let refusalLimit = 5

        /// How many tries in a row the host failed.
        var failures = 0
        /// How many of those tries the host refused it.
        var refusals = 0
        /// When it's tried next; nil to try it at once.
        var nextTry: Date?

        /// Whether it's tried at `date`.
        func isDue(at date: Date) -> Bool {
            nextTry.map { $0 <= date } ?? true
        }

        /// The takedown after the host failed it with `error` at `date`: tried again once its wait is over; nil once
        /// the host has refused it ``refusalLimit`` times, when it's given up.
        func failed(with error: MediaError, at date: Date) -> Takedown? {
            var next = self
            next.failures += 1
            if error == .hostRefused {
                next.refusals += 1
                guard next.refusals < Self.refusalLimit else { return nil }
            }
            let wait = Self.backoff.delay(afterFailures: next.failures, randomUnit: 0)
            next.nextTry = date.addingTimeInterval(wait.timeInterval)
            return next
        }
    }

    /// The photo host's files that calls under way publish or take down, each named by its content hash, so one call
    /// never undoes another: a takedown holds a file only while no other call does, and an upload holds one only
    /// while no takedown does, beside any other upload of the same bytes. The calls waiting for a file to be let go
    /// wait here.
    struct FileClaims {
        /// The files takedowns hold.
        private var takingDown: Set<ContentHash> = []
        /// How many uploads hold each file.
        private var publishing: [ContentHash: Int] = [:]
        /// The calls waiting for each file, to go on once no call holds it.
        private var waiting: [ContentHash: [CheckedContinuation<Void, Never>]] = [:]

        /// Whether a takedown holds `file`.
        func isTakingDown(_ file: ContentHash) -> Bool {
            takingDown.contains(file)
        }

        /// Whether any call holds `file`.
        func isHeld(_ file: ContentHash) -> Bool {
            takingDown.contains(file) || publishing[file] != nil
        }

        /// Holds `file` for a takedown, unless another call holds it.
        ///
        /// - Returns: Whether the takedown holds it now.
        mutating func holdForTakedown(_ file: ContentHash) -> Bool {
            guard !isHeld(file) else { return false }
            takingDown.insert(file)
            return true
        }

        /// Holds `file` for one more upload, which waited for any takedown holding it.
        mutating func holdForPublishing(_ file: ContentHash) {
            publishing[file, default: 0] += 1
        }

        /// Lets go of `file` for a takedown or, `afterPublishing`, for one upload.
        ///
        /// - Returns: The calls waiting for it, to go on, once no call holds it; none while one does.
        mutating func letGo(_ file: ContentHash, afterPublishing: Bool) -> [CheckedContinuation<Void, Never>] {
            if afterPublishing {
                let count = (publishing[file] ?? 1) - 1
                publishing[file] = count > 0 ? count : nil
            } else {
                takingDown.remove(file)
            }
            return isHeld(file) ? [] : waiting.removeValue(forKey: file) ?? []
        }

        /// Keeps `call` waiting until no call holds `file`.
        mutating func wait(for file: ContentHash, _ call: CheckedContinuation<Void, Never>) {
            waiting[file, default: []].append(call)
        }
    }
}
