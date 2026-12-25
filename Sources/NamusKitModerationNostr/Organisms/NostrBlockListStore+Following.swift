import Foundation
import NamusKitCore
import NamusKitModeration
import NamusKitNostr

extension NostrBlockListStore {
    /// The newest version of the list opened, which the store builds on.
    var currentVersion: ListVersion? {
        versions.version(for: signer.publicKey)
    }

    /// The newest version of the list seen, when it isn't the one the store builds on: it's being opened, or the
    /// signer couldn't open it now, as when it timed out.
    var unopenedVersion: ListVersion? {
        guard let newest = seen.version(for: signer.publicKey), newest.event.id != currentVersion?.event.id else {
            return nil
        }
        return newest
    }

    /// The relays to send the list to: those asked for it that sent their copy and haven't closed the request.
    var answeredRelays: Set<URL> {
        isCaughtUp ? askedRelays.subtracting(closedRelays) : []
    }

    /// Follows the list on the relays, unless the store follows it already: every relay of the pool is asked, and the
    /// end of their copies waits for each, however long. What a following the store stopped, for a wipe, still sends
    /// is ignored.
    func startFollowing() {
        guard following == nil else { return }
        let pool = pool
        let filter = Filter(authors: [signer.publicKey], kinds: [.muteList], limit: 1)
        log.debug("Following the list on the relays")
        following = Task { [weak self] in
            let relays = Set(await pool.relays.map(\.url))
            await self?.asking(relays)
            let subscription = try? await pool.subscribe(to: [filter], on: relays, storedEventsTimeout: nil)
            guard let subscription else {
                await self?.stoppedFollowing()
                return
            }
            for await update in subscription {
                guard let store = self else { return }
                await store.take(update)
            }
            await self?.stoppedFollowing()
        }
    }

    /// Notes that `relays` are asked for the list, and none has answered yet.
    private func asking(_ relays: Set<URL>) {
        guard !Task.isCancelled else { return }
        askedRelays = relays
        closedRelays = []
        isCaughtUp = false
    }

    /// Takes what the relays sent about the list.
    private func take(_ update: SubscriptionUpdate) async {
        guard !Task.isCancelled else { return }
        switch update {
        case .event(let event, _):
            await take(event)
        case .endOfStoredEvents:
            isCaughtUp = true
            log.debug("Every relay answered for the list: \(answeredRelays.count) of \(askedRelays.count) sent a copy")
            await publishPending()
        case .closed(let reason, let relay):
            closedRelays.insert(relay)
            log.notice("A relay closed the list's subscription: \(public: reason); it isn't sent the list")
        }
    }

    /// Takes a version of the list, as seen, and opens the newest version seen.
    private func take(_ event: Event) async {
        guard event.author == signer.publicKey, event.kind == .muteList, event.id != inFlight else { return }
        _ = seen.apply(.version(ListVersion(event: event, list: nil)), at: now())
        await openNewestSeen()
    }

    /// Opens the newest version of the list seen, and any newer one that comes meanwhile, unless the store builds on it
    /// already; a call while a version is opened waits for that.
    func openNewestSeen() async {
        guard !isOpening else {
            await withCheckedContinuation { waitingForOpen.append($0) }
            return
        }
        isOpening = true
        var tried: Set<Event.ID> = []
        while let newest = unopenedVersion, !tried.contains(newest.event.id) {
            tried.insert(newest.event.id)
            await open(newest.event)
        }
        isOpening = false
        let waiting = waitingForOpen
        waitingForOpen = []
        for waiter in waiting {
            waiter.resume()
        }
    }

    /// Opens `event`, a version of the list seen: one newer than the version the store builds on comes in as a change,
    /// handed out as it becomes the newest, so no list is sent built on that version without its change.
    ///
    /// One the signer can't open now stays seen and not opened, for the next save or update to open again. One that
    /// doesn't open, as its sealed part was changed, holds items the kit can't read, as one another app sealed with
    /// NIP-04 does: it's never written over unnoticed.
    private func open(_ event: Event) async {
        let wiped = wipes
        let list: ListEvent?
        do throws(SignerError) {
            list = try await ListEvent(opening: event, with: signer)
        } catch .malformed(let error) {
            log.warning("A version of the list doesn't open: \(error); it's never written over unnoticed")
            list = nil
        } catch {
            log.warning("Couldn't open a version of the list now: \(error); it's opened again with the next save")
            return
        }
        let base = await readBase()
        let version = ListVersion(event: event, list: list)
        guard wipes == wiped, isNewest(version) else { return }
        guard let list, version.isReadable else {
            let change = muteList.change(of: version.listOrTags.publicItems, at: event.createdAt, since: nil)
            log.warning("The newest list holds items the kit can't open: \(change.items.count) others come in")
            handOut(change)
            return
        }
        let change = muteList.change(of: list.publicItems + list.privateItems, at: event.createdAt, since: base)
        log.info("A newer version of the list came in: \(change.items.count) items, \(change.removals.count) removed")
        handOut(change)
        await keepBase(BlockList.Snapshot(items: change.items, updatedDate: event.createdAt))
    }

    /// The store stopped following the list: the relays closed its subscription.
    private func stoppedFollowing() {
        guard !Task.isCancelled else { return }
        following = nil
        isCaughtUp = false
        log.notice("Stopped following the list: the relays closed its subscription; saves stay on the device")
    }

    /// Applies `version`, opened, to the versions the store knows, and gives whether it's the newest now.
    func isNewest(_ version: ListVersion) -> Bool {
        _ = seen.apply(.version(version), at: now())
        _ = versions.apply(.version(version), at: now())
        return currentVersion?.event.id == version.event.id
    }
}
