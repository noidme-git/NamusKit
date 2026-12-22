import Foundation
import NamusKitCore
import Observation

/// The app's call history: every call that ends, kept in a file, from the moment the app starts.
///
/// The store follows a ``CallCenter`` and records each call as it ends, the calls turned away as busy included, with
/// who it was with, which way it went, whether it had video, when it began, connected and ended, and why it ended. Make
/// it beside the center at launch, and start it there, so a call that rings in the background and is missed or
/// declined before any screen opens is in the history. A calls list, such as NamusKitCallsUI's `CallHistoryModel`,
/// shows its ``records``:
///
/// ```swift
/// let history = CallHistoryStore(center: center, files: files, log: log)
/// history.register(into: &registry)
/// await history.start()
/// ```
///
/// The history is as private as the calls themselves: keep its file in a store with data protection, such as a
/// NamusKitCore `DiskFileStore`. As calls ring while the device is locked, through a VoIP push that wakes the app in
/// the background, give the store `.completeUntilFirstUserAuthentication`, so the file can be read once the device has
/// been unlocked since it started; and call ``start()`` again when protected data becomes available.
///
/// While the file can't be read, as while the device is locked or when it's damaged, the store keeps the calls that
/// end in memory and never writes over the file. After a read that failed because the device was locked, the next call
/// that ends reads it again; ``start()`` always does, and ``removeAll()`` removes it, damaged or not. Add the store's
/// step to the app's NamusKitCore `DataWipe` with ``register(into:)``.
///
/// Give it the app's NamusKitCore `Log` to see what happens: it writes what it records, reads, saves and removes under
/// "calls.history", with calls only as redacted identifiers, and never a name or a handle.
@MainActor
@Observable
public final class CallHistoryStore {
    /// Where the store is in reading its history.
    public enum Phase: Sendable, Hashable {
        /// Not started.
        case idle
        /// Reading the history's file.
        case loading
        /// Holding the history, and keeping its file.
        case ready
        /// The history's file couldn't be read; ``CallHistoryStore/failure`` says why, and
        /// ``CallHistoryStore/start()`` tries again, as does the next call that ends after a read the locked device
        /// refused.
        case failed
    }

    /// Where the store is in reading its history.
    public internal(set) var phase: Phase = .idle
    /// The calls kept, newest first: at most the store's limit, the oldest going first.
    public internal(set) var records: [CallRecord] = []
    /// The latest thing the store couldn't do with its history, until ``dismissFailure()``.
    public internal(set) var failure: CallHistoryFailure?

    // MARK: Settings

    @ObservationIgnored let center: CallCenter
    /// The history's file, within the file store.
    nonisolated let path: String
    @ObservationIgnored let file: CallHistoryFile
    @ObservationIgnored let limit: Int
    @ObservationIgnored let now: @Sendable () -> Date
    @ObservationIgnored let log: Log

    // MARK: State behind the records

    /// The task following the center's updates; nil while the store doesn't follow them.
    @ObservationIgnored var following: Task<Void, Never>?
    /// When each live call began, as the store saw it start.
    @ObservationIgnored var startDates: [UUID: Date] = [:]
    /// Whether the store may write the file: once it has read it, or the history was cleared.
    @ObservationIgnored var isFileWritable = false
    /// Counts the times the history was cleared, so a read that began before one drops what it read.
    @ObservationIgnored var clearCount = 0
    /// Whether the last read failed in a way that passes, as while the device is locked: the next call that ends reads
    /// the file again.
    @ObservationIgnored var isLoadFailureTransient = false
    /// The latest write to the file, a save or its removal, which the next one waits for, so the file changes in
    /// order.
    @ObservationIgnored var lastWrite: Task<Void, Never>?
    /// The read of the file under way, or the last one.
    @ObservationIgnored var loading: Task<Void, Never>?

    /// Creates a store. It reads and records nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - center: The app's calls.
    ///   - files: Where the history's file is kept, such as a `DiskFileStore` with data protection.
    ///   - path: The history's file, within `files`; "call-history.json" by default.
    ///   - limit: The most calls the history keeps, the oldest going first; 500 by default.
    ///   - now: The clock calls are dated by when they begin.
    ///   - log: Where the store writes what it does, under "calls.history".
    public init(
        center: CallCenter,
        files: any FileStore,
        path: String = "call-history.json",
        limit: Int = 500,
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        precondition(limit > 0, "A history keeps at least one call.")
        self.center = center
        self.path = path
        file = CallHistoryFile(files: files, path: path)
        self.limit = limit
        self.now = now
        var log = log
        log.category = "calls.history"
        self.log = log
    }

    isolated deinit {
        following?.cancel()
    }

    // MARK: Recording

    /// Starts recording the calls that end from now on, and reads the history's file, unless it has been read already.
    ///
    /// Calls that end while the file is read are kept, and saved with what it held. After a failed read, calling it
    /// again reads the file again; while a read is under way, it waits for that one.
    public func start() async {
        if following == nil {
            follow()
        }
        switch phase {
        case .ready:
            log.debug("The history is read already")
        case .loading:
            log.debug("The history is being read already")
            await loading?.value
        case .idle, .failed:
            await beginLoad().value
        }
    }

    /// Stops recording calls: none that ends from now on is recorded, even one whose end is already on its way. The
    /// records stay as they are.
    public func stop() {
        guard let following else { return }
        following.cancel()
        self.following = nil
        log.debug("Stopped following the calls")
    }

    private func follow() {
        let updates = center.updates()
        let liveIDs = Set(center.calls.map(\.id))
        let ended = startDates.keys.filter { !liveIDs.contains($0) }
        if !ended.isEmpty {
            for id in ended {
                startDates[id] = nil
            }
            log.debug("Forgot when \(ended.count) calls began: they ended while the history was stopped")
        }
        let log = log
        following = Task { [weak self] in
            for await call in updates {
                // A stream can hand over an update it held after the task was cancelled: it's dropped, so a stopped
                // store records nothing more.
                guard !Task.isCancelled else {
                    log.debug("An update came after following stopped: it's dropped")
                    return
                }
                self?.apply(call)
            }
        }
        log.debug("Following the calls")
    }

    /// Takes one of the center's updates: notes when a call begins, and records it as it ends.
    func apply(_ call: Call) {
        guard case .ended = call.state else {
            if call.state.isLive, startDates[call.id] == nil {
                startDates[call.id] = now()
            }
            return
        }
        let startDate = startDates.removeValue(forKey: call.id)
        guard let record = CallRecord(call, startDate: startDate, now: now()) else { return }
        guard !records.contains(where: { $0.id == record.id }) else {
            log.debug("Call \(redacted: call.id) is in the history already")
            return
        }
        keep([record])
        let direction = record.direction.logName
        log.debug("Recorded call \(redacted: call.id): \(public: direction), \(public: record.endReason.logName)")
        save()
    }

    // MARK: Changing the history

    /// Removes the calls with identifiers in `ids` from the history, and from its file. A file that can't be written
    /// leaves a ``failure`` to remove from; identifiers the history doesn't hold change nothing.
    public func remove(_ ids: Set<UUID>) {
        let count = records.count
        records.removeAll { ids.contains($0.id) }
        let removed = count - records.count
        guard removed > 0 else {
            log.warning("None of the \(ids.count) calls to remove is in the history")
            return
        }
        log.info("Removed \(removed) calls from the history")
        save(for: .remove)
    }

    /// Clears the latest ``failure``, once a screen has told the person.
    public func dismissFailure() {
        guard failure != nil else { return }
        failure = nil
        log.debug("The failure was dismissed")
    }

    /// Adds `new` to the calls kept, newest first and each once, and lets the oldest past the limit go.
    func keep(_ new: [CallRecord]) {
        var seen = Set<UUID>()
        var merged = (records + new).filter { seen.insert($0.id).inserted }
        merged.sort { ($0.startDate, $0.endedDate) > ($1.startDate, $1.endedDate) }
        if merged.count > limit {
            log.debug("The history keeps \(limit) calls: the oldest \(merged.count - limit) go")
            merged.removeLast(merged.count - limit)
        }
        records = merged
    }
}
