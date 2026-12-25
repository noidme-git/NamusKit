import Foundation
import NamusKitCore

/// The people, words, topics and subjects a person blocks: the one list an app keeps of them, saved in its store and
/// merged with the copies of their other devices.
///
/// ```swift
/// let blocks = BlockList(store: FileBlockListStore(store: files), log: log)
/// try await blocks.start()
/// try await blocks.block(.person(sender))
/// blocks.isBlocked(sender)                    // true, at once
/// let visibility = policy.visibility(of: subject, text: text, labels: labels, blocks: blocks.snapshot, deny: deny)
/// ```
///
/// Its ``snapshot``, ``contains(_:)`` and ``isBlocked(_:)`` answer at once, from any thread, and its ``reader`` gives
/// the same answers as a value to hand to code that mustn't hold the list. A change saves once the save delay has
/// passed on the list's clock, with every change made meanwhile, so a run of changes makes one write.
///
/// ``start()`` reads the store and merges what it holds with any blocks made before, then follows the changes other
/// devices save: each merges as it comes, item by item, so a copy restored from elsewhere never brings back what the
/// person unblocked since (see ``Snapshot``). Until the list has read its store it never saves to it, so a store it
/// couldn't read, such as while the device is locked or a wipe empties it, isn't saved over: ``start()`` throws then,
/// so call it again once the store can be read.
///
/// ``register(into:)`` adds the wipe step that clears the list and removes what its store keeps.
public actor BlockList {
    private let store: any BlockListStore
    private let limits: Limits
    /// How long a change waits before it's saved, with the changes made meanwhile.
    private let saveDelay: Duration
    private let stopwatch: Stopwatch
    private let now: @Sendable () -> Date
    private let log: Log
    /// The list as it is now, which every reader reads.
    nonisolated let broadcast = StateBroadcast(Snapshot.empty)
    /// The save that's due, and the stream of other devices' changes the list follows.
    private let tasks = OwnedTasks<Work>()
    /// Whether the list has read its store, so it may save to it.
    private var isStarted = false
    /// Whether the list has changed since it last saved.
    private var hasUnsavedChanges = false
    /// The store's last write, which the next waits for, so writes reach the store in order.
    private var lastWrite: Task<Void, Never>?
    /// How many wipes have begun, so a start a wipe overtakes while it reads the store drops what it read.
    private var wipeCount = 0
    /// How many wipes are under way: the store may still hold what they remove, so a start meanwhile throws.
    private var wipesUnderWay = 0

    /// Creates a list kept in `store`. It blocks nothing until ``start()`` reads the store.
    ///
    /// - Parameters:
    ///   - store: Where the list is saved, and where other devices' changes come from.
    ///   - limits: How many items it holds, and how long it keeps removals.
    ///   - saveDelay: How long a change waits before it's saved, with the changes made meanwhile; 5 seconds by
    ///     default.
    ///   - clock: The clock the save delay is measured on.
    ///   - now: The date each change is recorded with.
    ///   - log: Where the list notes what it does, under "moderation.blocks": what it blocks and unblocks, by kind
    ///     only, its saves and merges, by count, and what fails. It never writes a word, a topic or an identifier.
    public init(
        store: any BlockListStore,
        limits: Limits = Limits(),
        saveDelay: Duration = .seconds(5),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.store = store
        self.limits = limits
        self.saveDelay = saveDelay
        stopwatch = Stopwatch(clock)
        self.now = now
        var log = log
        log.category = "moderation.blocks"
        self.log = log
    }

    // MARK: Reading

    /// The list as it is now.
    public nonisolated var snapshot: Snapshot {
        broadcast.state
    }

    /// Whether the list blocks `item` now.
    public nonisolated func contains(_ item: Item) -> Bool {
        snapshot.contains(item)
    }

    /// Whether the list blocks `person` now.
    public nonisolated func isBlocked(_ person: PersonID) -> Bool {
        snapshot.contains(.person(person))
    }

    /// The list as it is now, then each change, until the reader stops or the list goes.
    public nonisolated func updates() -> AsyncStream<Snapshot> {
        broadcast.makeStream()
    }

    // MARK: Starting

    /// Reads the store, merges what it holds with the blocks made before, and follows other devices' changes. Does
    /// nothing once the list has started.
    ///
    /// Removals older than ``Limits/keepRemovals`` are pruned, and the list saves when the merge changed what the
    /// store holds.
    ///
    /// A wipe wins over a start it meets: a start while a wipe is under way, or one a wipe overtakes while it reads the
    /// store, publishes nothing it read and throws, as when the store can't be read, and the list stays cleared until
    /// this is called again.
    ///
    /// - Throws: ``ModerationError/storeFailed`` when the store can't be read now, such as while the device is locked,
    ///   or a wipe is under way or ran while it was read. The list then keeps the blocks made since in memory, saves
    ///   nothing, and starts when this is called again.
    public func start() async throws(ModerationError) {
        guard !isStarted else { return }
        guard wipesUnderWay == 0 else {
            log.notice("Didn't start: a wipe is under way")
            throw .storeFailed
        }
        let wipes = wipeCount
        // Followed from before the read, so no change another device saves meanwhile is missed.
        let changes = store.remoteChanges()
        let saved: Snapshot?
        do {
            saved = try await store.load()
        } catch {
            log.error("Couldn't read the store: \(error); saving nothing until it can be read")
            throw error
        }
        // Another call may have started the list while this one read the store.
        guard !isStarted else { return }
        guard wipeCount == wipes else {
            log.notice("Didn't start: a wipe ran while the store was read, so what it read is dropped")
            throw .storeFailed
        }
        let stored = saved ?? .empty
        let merged = stored.merging(snapshot, keepingRemovalsSince: removalCutoff)
        broadcast.publish(merged)
        isStarted = true
        log.info("Started with \(merged.items.count) items and \(merged.removals.count) removals")
        if merged != stored {
            noteChange()
        }
        follow(changes)
    }

    // MARK: Changing

    /// Blocks `item`. Does nothing when it's blocked already.
    ///
    /// - Throws: ``ModerationError/listFull`` when the list holds ``Limits/maximumItems`` items.
    public func block(_ item: Item) throws(ModerationError) {
        var changed = snapshot
        guard !changed.contains(item) else {
            log.debug("Already blocked: a \(public: item.kindName)")
            return
        }
        guard changed.items.count < limits.maximumItems else {
            log.warning("Refused to block a \(public: item.kindName): the list holds its \(limits.maximumItems) items")
            throw .listFull
        }
        let date = now()
        changed.items[item] = date
        changed.removals[item] = nil
        changed.updatedDate = date
        broadcast.publish(changed)
        log.info("Blocked a \(public: item.kindName): \(changed.items.count) items")
        noteChange()
    }

    /// Unblocks `item`, noting when, so another device's older block of it doesn't bring it back. Does nothing when it
    /// isn't blocked.
    public func unblock(_ item: Item) {
        var changed = snapshot
        guard changed.items.removeValue(forKey: item) != nil else {
            log.debug("Not blocked: a \(public: item.kindName)")
            return
        }
        let date = now()
        changed.removals[item] = date
        changed.updatedDate = date
        broadcast.publish(changed)
        log.info("Unblocked a \(public: item.kindName): \(changed.items.count) items")
        noteChange()
    }

    // MARK: Wiping

    /// Adds the wipe step "blocks" to `registry`: it clears the list, drops the save that's due and stops following
    /// other devices, and removes what the store keeps.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("blocks") { try await self.removeAll() })
    }

    /// Clears the list, and removes what the store keeps once any write under way has ended. The list starts again
    /// with ``start()``.
    private func removeAll() async throws(ModerationError) {
        wipeCount += 1
        wipesUnderWay += 1
        defer { wipesUnderWay -= 1 }
        tasks.cancelAll()
        isStarted = false
        hasUnsavedChanges = false
        broadcast.publish(.empty)
        await lastWrite?.value
        do {
            try await store.remove()
        } catch {
            log.error("Couldn't remove the saved list: \(error)")
            throw error
        }
        log.info("Removed every block")
    }

    // MARK: Internals

    /// What the list's own tasks do.
    private enum Work: Hashable, Sendable {
        /// Waits out the save delay, then saves.
        case save
        /// Follows other devices' changes.
        case follow
    }

    /// The date before which removals are pruned.
    private var removalCutoff: Date {
        now().addingTimeInterval(-limits.keepRemovals.timeInterval)
    }

    /// Notes that the list changed, and saves once the save delay has passed, unless a save is due already.
    private func noteChange() {
        hasUnsavedChanges = true
        guard isStarted, tasks.task(for: .save) == nil else { return }
        tasks.run(.save, Task { [weak self, stopwatch, saveDelay] in
            do {
                try await stopwatch.sleep(for: saveDelay)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await self?.save()
        })
    }

    /// Saves the list as it is once the store's last write has ended.
    private func save() async {
        tasks.finish(.save)
        let previous = lastWrite
        let writing = Task {
            await previous?.value
            await self.write()
        }
        lastWrite = writing
        await writing.value
    }

    /// Writes the list to the store, unless it was written since it last changed or the list was wiped meanwhile.
    private func write() async {
        guard isStarted, hasUnsavedChanges else { return }
        hasUnsavedChanges = false
        let saving = snapshot
        do {
            try await store.save(saving)
            log.debug("Saved \(saving.items.count) items and \(saving.removals.count) removals")
        } catch {
            hasUnsavedChanges = true
            log.error("Couldn't save the list: \(error); saving again with the next change")
        }
    }

    /// Follows `changes`, merging each into the list as it comes.
    private func follow(_ changes: AsyncStream<Snapshot>) {
        tasks.run(.follow, Task { [weak self] in
            for await change in changes {
                guard let self, !Task.isCancelled else { return }
                await self.merge(change)
            }
        })
    }

    /// Merges another device's `change` into the list, and saves when the merge holds what that device's doesn't.
    private func merge(_ change: Snapshot) {
        guard isStarted else { return }
        let merged = snapshot.merging(change, keepingRemovalsSince: removalCutoff)
        broadcast.publish(merged)
        log.debug("Merged another device's list: \(merged.items.count) items and \(merged.removals.count) removals")
        if merged != change {
            noteChange()
        }
    }
}

extension BlockList {
    /// What a block list holds at most, and how long it keeps what was unblocked.
    public struct Limits: Sendable, Hashable {
        /// How many items the list holds at most: a block past it is refused. A merge may bring more, from a device
        /// with a higher limit, and keeps them.
        public var maximumItems: Int
        /// How long the list keeps a removal, so another device's older block doesn't bring the item back.
        public var keepRemovals: Duration

        /// Creates limits.
        ///
        /// - Parameters:
        ///   - maximumItems: How many items the list holds at most; 500 by default.
        ///   - keepRemovals: How long it keeps a removal; 30 days by default.
        public init(maximumItems: Int = 500, keepRemovals: Duration = .seconds(30 * 86_400)) {
            self.maximumItems = maximumItems
            self.keepRemovals = keepRemovals
        }
    }
}
