import Foundation
import NamusKitCore
import NamusKitModeration
import NamusKitNostr

/// A block list kept on the device and in the person's mute list (NIP-51, kind 10000) on their relays, so their other
/// devices, and other Nostr apps, block what they block: a `BlockListStore` for a `BlockList`.
///
/// ```swift
/// let store = NostrBlockListStore(pool: pool, signer: signer, keys: keys, store: files, log: log)
/// let blocks = BlockList(store: store, log: log)
/// try await blocks.start()
/// ```
///
/// What goes to the relays is what a mute list names: people by their keys, through the app's ``PersonKeys``, words as
/// `word` tags, topics as `t` tags and notes by their event IDs as `e` tags. Everything else stays on the device: a
/// person the app knows no key for, and a subject that isn't an event, such as a listing. The device keeps the whole
/// list in a file of the store given, `list.json` in the directory, so an app extension reads it with
/// `BlockList.reader(from: FileBlockListStore(store: files, path: "blocks/list.json"))`.
///
/// Items go to the relays sealed to the person's own key, so only they read them (``Privacy/private``, the default),
/// or in the event's tags for any app to read (``Privacy/public``). The list is the person's, shared with every Nostr
/// app they use, so the store changes only the items it names: an item another app put there stays where it is, as do
/// tags it doesn't know, and a new item goes where the privacy says. A list whose private items another app sealed in a
/// form the kit can't open, such as NIP-04, is never written over unnoticed: the store holds the device's changes back,
/// ``holdsUnreadableItems`` says so, and ``discardUnreadableItems()`` writes the list once the person agrees those
/// items go.
///
/// The store follows the list on the relays, and the newest version wins, as Core's rule for the latest version says.
/// A newer version another device or app wrote comes to ``remoteChanges()`` with what it added and what it removed
/// since the relays' copy the store last saw, which it keeps beside the list, so the `BlockList` merges an unblock made
/// elsewhere too. Each item it names is dated as the store first saw it, or as its version when that's new. A save
/// keeps the list on the device first, then sends it once the relays have sent their copy, dated after that copy; when
/// the relays don't take it, it goes again with the next save, and after a relaunch the relays' copy last seen comes
/// in as a change, so the list saves what the relays missed.
///
/// Its log, under "moderation-nostr.blocks", holds counts, the relays' verdicts and error cases, never an item, a key
/// or a word. Removing it for a wipe removes the device's copies and leaves the person's list on their relays: it's
/// theirs, shared with their other devices and apps, and a wipe of this device isn't theirs to make.
public actor NostrBlockListStore: BlockListStore {
    /// Where the list's items go on the relays.
    public enum Privacy: Sendable, Hashable {
        /// Sealed to the person's own key, so only they read them (NIP-44). The default.
        case `private`

        /// In the event's tags, for any app to read: everyone sees who and what the person blocks.
        case `public`
    }

    let pool: RelayPool
    let signer: any NostrSigner
    /// How the block list and the mute list name the same things.
    let muteList: MuteListItems
    /// The device's copy of the whole list.
    private let device: FileBlockListStore
    /// The relays' copy as the store last saw it: the items it names, and its date.
    private let relayCopy: FileBlockListStore
    let now: @Sendable () -> Date
    let log: Log
    /// The streams of ``remoteChanges()``.
    private nonisolated let listeners = BlockListChanges()

    /// The newest version of the list the relays sent or took.
    private var versions = LatestVersions<ListVersion>()
    /// The relays' copy as the store last saw it, read once from ``relayCopy``.
    private var base: BlockList.Snapshot?
    private var hasReadBase = false
    /// Follows the list on the relays, once the store has loaded.
    private var following: Task<Void, Never>?
    /// Whether the relays have sent their stored copy since the store started following.
    var isCaughtUp = false
    /// The saves waiting for the relays' stored copy.
    private var waitingForCopy: [CheckedContinuation<Void, Never>] = []
    /// The list saved and not sent yet.
    var pending: BlockList.Snapshot?
    /// Whether a list is being sent.
    var isPublishing = false
    /// The saves, and the wipe, waiting for the list being sent.
    var waitingForPublish: [CheckedContinuation<Void, Never>] = []
    /// The ID of the list being sent, so the relays' echo of it isn't taken for another device's version.
    var inFlight: Event.ID?
    /// The version whose unreadable items the person agreed to discard.
    var discardable: Event.ID?
    /// Counts the wipes, so work that ends after one keeps nothing.
    var wipes = 0

    /// Creates a store of the person's block list.
    ///
    /// - Parameters:
    ///   - pool: The person's relays, where their list is kept.
    ///   - signer: The person's signer, which signs the list and seals and opens its private items.
    ///   - keys: The keys of the app's people, by which the list names them.
    ///   - store: Where the device's copies are kept, such as a `DiskFileStore` in the app group's container.
    ///   - directory: The directory in `store` the copies are kept in, which nothing else may use: the list in
    ///     `list.json`, the relays' copy last seen in `relays.json`; "blocks" by default.
    ///   - privacy: Where new items go on the relays; sealed to the person by default.
    ///   - now: The date, which a version of the list is dated from.
    ///   - log: Where the store logs, under "moderation-nostr.blocks".
    public init(
        pool: RelayPool,
        signer: any NostrSigner,
        keys: PersonKeys,
        store: any FileStore,
        directory: String = "blocks",
        privacy: Privacy = .private,
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.pool = pool
        self.signer = signer
        muteList = MuteListItems(keys: keys, privacy: privacy)
        device = FileBlockListStore(store: store, path: "\(directory)/list.json", log: log)
        relayCopy = FileBlockListStore(store: store, path: "\(directory)/relays.json", log: log)
        self.now = now
        var log = log
        log.category = "moderation-nostr.blocks"
        self.log = log
    }

    // MARK: BlockListStore

    /// The device's copy of the list, or nil when there's none; and from now on, the list's versions on the relays.
    ///
    /// When the device's copy holds what the relays' copy last seen doesn't, as after a save the relays didn't take,
    /// that copy comes to ``remoteChanges()``, so the list merges it and saves what the relays missed.
    ///
    /// - Throws: `ModerationError.storeFailed` when the device's copy can't be read, such as while the device is
    ///   locked.
    public func load() async throws(ModerationError) -> BlockList.Snapshot? {
        let saved = try await device.load()
        let onRelays = saved?.items.keys.filter { muteList.listItem(for: $0) != nil } ?? []
        if let base = await readBase(), Set(base.items.keys) != Set(onRelays) {
            log.notice("The device's copy differs from the relays' copy last seen: that copy comes in to merge")
            listeners.yield(BlockList.Snapshot(items: base.items, updatedDate: base.updatedDate))
        }
        startFollowing()
        log.debug("Loaded the device's copy: \(saved?.items.count ?? 0) items")
        return saved
    }

    /// Keeps `snapshot` on the device, then sends the items the relays hold once they've sent their copy, unless they
    /// hold them already. A list the relays don't take now goes again with the next save.
    ///
    /// - Throws: `ModerationError.storeFailed` when the device's copy can't be saved; nothing is sent then.
    public func save(_ snapshot: BlockList.Snapshot) async throws(ModerationError) {
        try await device.save(snapshot)
        pending = snapshot
        guard following != nil else {
            log.debug("Saved on the device: the relays get the list once the store loads")
            return
        }
        if !isCaughtUp {
            await withCheckedContinuation { waitingForCopy.append($0) }
        }
        await publishPending()
    }

    /// Removes the device's copies, for a wipe, once any list being sent is sent, and stops following the list; the
    /// person's list on their relays stays.
    ///
    /// - Throws: `ModerationError.storeFailed` when a copy can't be removed.
    public func remove() async throws(ModerationError) {
        if isPublishing {
            await withCheckedContinuation { waitingForPublish.append($0) }
        }
        wipes += 1
        following?.cancel()
        following = nil
        isCaughtUp = false
        resumeWaitingSaves()
        pending = nil
        versions = LatestVersions()
        base = nil
        hasReadBase = false
        discardable = nil
        do throws(ModerationError) {
            try await device.remove()
            try await relayCopy.remove()
        } catch {
            log.error("Couldn't remove the device's copies of the list, for a wipe: \(error)")
            throw error
        }
        log.info("Removed the device's copies of the list, for a wipe")
    }

    /// The versions of the list other devices and apps write, each as it comes in, from the moment this is called:
    /// one stream for each call.
    public nonisolated func remoteChanges() -> AsyncStream<BlockList.Snapshot> {
        listeners.makeStream()
    }

    // MARK: Unreadable items

    /// Whether the newest list on the relays holds private items another app sealed in a form the kit can't open, so
    /// the store holds the device's changes back until ``discardUnreadableItems()``.
    public var holdsUnreadableItems: Bool {
        currentVersion.map { !$0.isReadable } ?? false
    }

    /// Writes the list over the private items the kit can't open, which go: call it only once the person agrees.
    /// Does nothing when the newest list holds none.
    public func discardUnreadableItems() async {
        guard let current = currentVersion, !current.isReadable else {
            log.debug("Asked to discard unreadable items, and the list holds none")
            return
        }
        discardable = current.event.id
        log.info("The person agreed to replace the items the kit can't open")
        if pending == nil {
            do {
                pending = try await device.load() ?? BlockList.Snapshot(updatedDate: .distantPast)
            } catch {
                log.error("Couldn't read the device's copy to write over the unreadable items: \(error)")
                return
            }
        }
        await publishPending()
    }

    // MARK: Following

    /// The newest version of the list.
    var currentVersion: ListVersion? {
        versions.version(for: signer.publicKey)
    }

    /// Follows the list on the relays, unless the store follows it already.
    private func startFollowing() {
        guard following == nil else { return }
        let pool = pool
        let filter = Filter(authors: [signer.publicKey], kinds: [.muteList], limit: 1)
        log.debug("Following the list on the relays")
        following = Task { [weak self] in
            guard let subscription = try? await pool.subscribe(to: [filter]) else {
                await self?.stoppedFollowing()
                return
            }
            for await update in subscription {
                guard let store = self else { return }
                await store.take(update)
            }
            if !Task.isCancelled {
                await self?.stoppedFollowing()
            }
        }
    }

    /// Takes what the relays sent about the list.
    private func take(_ update: SubscriptionUpdate) async {
        switch update {
        case .event(let event, _):
            await take(event)
        case .endOfStoredEvents:
            isCaughtUp = true
            log.debug("The relays sent their copy of the list")
            if waitingForCopy.isEmpty {
                await publishPending()
            } else {
                // The saves waiting send what's pending, once each.
                resumeWaitingSaves()
            }
        case .closed(let reason, _):
            log.notice("A relay closed the list's subscription: \(public: reason)")
        }
    }

    /// Takes a version of the list: a newer one than the store has, from another device or app, comes in as a change.
    private func take(_ event: Event) async {
        guard event.author == signer.publicKey, event.kind == .muteList, event.id != inFlight else { return }
        let wiped = wipes
        let list: ListEvent?
        do {
            list = try await ListEvent(opening: event, with: signer)
        } catch {
            log.warning("Couldn't open a version of the list, which is never written over unnoticed: \(error)")
            list = nil
        }
        let base = await readBase()
        let version = ListVersion(event: event, list: list)
        guard wipes == wiped, isNewest(version) else { return }
        pending = nil
        guard let list, version.isReadable else {
            let change = muteList.change(of: version.listOrTags.publicItems, at: event.createdAt, since: nil)
            log.warning("The newest list holds items the kit can't open: \(change.items.count) others come in")
            listeners.yield(change)
            return
        }
        let change = muteList.change(of: list.publicItems + list.privateItems, at: event.createdAt, since: base)
        await keepBase(BlockList.Snapshot(items: change.items, updatedDate: event.createdAt))
        log.info("A newer version of the list came in: \(change.items.count) items, \(change.removals.count) removed")
        listeners.yield(change)
    }

    /// The store stopped following the list: the relays closed its subscription.
    private func stoppedFollowing() {
        following = nil
        isCaughtUp = false
        resumeWaitingSaves()
        log.notice("Stopped following the list: the relays closed its subscription")
    }

    /// Lets the saves waiting for the relays' copy go on.
    private func resumeWaitingSaves() {
        let waiting = waitingForCopy
        waitingForCopy = []
        for save in waiting {
            save.resume()
        }
    }

    /// Applies `version` to the versions the store knows, and gives whether it's the newest now.
    func isNewest(_ version: ListVersion) -> Bool {
        _ = versions.apply(.version(version), at: now())
        return currentVersion?.event.id == version.event.id
    }

    // MARK: The relays' copy last seen

    /// The relays' copy as the store last saw it, read from the device once.
    private func readBase() async -> BlockList.Snapshot? {
        guard !hasReadBase else { return base }
        do {
            base = try await relayCopy.load()
        } catch {
            log.warning("Couldn't read the relays' copy last seen: \(error); taking none")
        }
        hasReadBase = true
        return base
    }

    /// Keeps `snapshot` as the relays' copy last seen, unless a wipe came meanwhile.
    func keepBase(_ snapshot: BlockList.Snapshot) async {
        base = snapshot
        hasReadBase = true
        do {
            try await relayCopy.save(snapshot)
        } catch {
            log.warning("Couldn't keep the relays' copy last seen: \(error)")
        }
    }
}

extension NostrBlockListStore {
    /// A version of the person's list: the signed event, and the list it opens to; nil when it doesn't open.
    struct ListVersion: Versioned {
        let event: Event
        let list: ListEvent?

        /// Whether the kit reads every item of it.
        var isReadable: Bool {
            list.map { $0.unreadablePrivateContent == nil } ?? false
        }

        /// The list it opens to, or, when it doesn't open, the public items in its tags.
        var listOrTags: ListEvent {
            list ?? ListEvent(kind: .muteList, publicItems: MuteListItems.items(inTagsOf: event))
        }

        var versionKey: PublicKey { event.author }
        var versionID: String { event.id.hexEncodedString() }
        var versionAuthor: PublicKey { event.author }
        var versionDate: Date { event.createdAt }
        var versionExpirationDate: Date? { nil }
    }
}
