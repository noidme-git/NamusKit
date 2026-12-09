import Foundation
import NamusKitCalls
import NamusKitCore
import NamusKitUI
import Observation

/// The brain of a calls list: every call that ends, kept in a file, and shown as NamusKitUI's `CallSummary` entries.
///
/// The model follows a NamusKitCalls `CallCenter` and records each call as it ends, the calls turned away as busy
/// included, with who it was with, which way it went, whether it had video, when it began, connected and ended, and
/// why it ended. It shows them newest first, and folds calls in a row with one person, the same way, of the same kind
/// and with the same outcome, on one day, into one entry with a count. ``records(in:)`` gives an entry's calls back,
/// for a screen with their details or to call back:
///
/// ```swift
/// @State private var history = CallHistoryModel(center: center, directory: directory, files: files, log: log)
///
/// List(history.entries) { entry in
///     CallRow(entry)
///         .onTapGesture {
///             guard let latest = history.records(in: entry.id).first else { return }
///             Task { await screen.startCall(to: latest.handle, hasVideo: latest.hasVideo) }
///         }
/// }
/// .task { await history.start() }
/// ```
///
/// The history is as private as the calls themselves: keep its file in a store with data protection, such as a
/// NamusKitCore `DiskFileStore`. As calls ring while the device is locked, through a VoIP push that wakes the app in
/// the background, give the store `.completeUntilFirstUserAuthentication`, so the file can be read once the device has
/// been unlocked since it started; and call ``start()`` again when protected data becomes available.
///
/// While the file can't be read, as while the device is locked or when it's damaged, the model keeps the calls that
/// end in memory and never writes over the file. After a read that failed because the device was locked, the next call
/// that ends reads it again; ``start()`` always does, and ``removeAll()`` removes it, damaged or not. Add the model's
/// step to the app's NamusKitCore `DataWipe` with ``register(into:)``.
///
/// Give it the app's NamusKitCore `Log` to see what happens: it writes what it records, reads, saves and removes under
/// "calls-ui.history", with calls only as redacted identifiers, and never a name or a handle.
///
/// The entries name only the people the ``ParticipantDirectory`` knows; anyone else shows by a phone number or email
/// address handle, else as "Unknown", never by the name their call carried, which ``records(in:)`` gives as each
/// record's ``CallRecord/claimedName``.
@MainActor
@Observable
public final class CallHistoryModel {
    /// Where the model is in reading its history.
    public enum Phase: Sendable, Hashable {
        /// Not started.
        case idle
        /// Reading the history's file.
        case loading
        /// Showing the history, and keeping its file.
        case ready
        /// The history's file couldn't be read; ``CallHistoryModel/failure`` says why, and
        /// ``CallHistoryModel/start()`` tries again, as does the next call that ends after a read the locked device
        /// refused.
        case failed
    }

    /// Where the model is in reading its history.
    public internal(set) var phase: Phase = .idle
    /// The calls list's entries, newest first.
    public internal(set) var entries: [CallSummary] = []
    /// The latest thing the model couldn't do with its history, until ``dismissFailure()``.
    public internal(set) var failure: CallHistoryFailure?

    /// How the app shows the people its calls were with. Set a new one when a name or a picture changes: the entries
    /// show it at once.
    public var directory: any ParticipantDirectory {
        didSet {
            rebuildEntries()
            log.debug("The people's names and pictures changed: the entries show them")
        }
    }

    // MARK: Settings

    @ObservationIgnored let center: CallCenter
    /// The history's file, within the file store.
    nonisolated let path: String
    @ObservationIgnored let file: CallHistoryFile
    @ObservationIgnored let limit: Int
    @ObservationIgnored let folding: CallHistoryFolding
    @ObservationIgnored let now: @Sendable () -> Date
    @ObservationIgnored let log: Log
    @ObservationIgnored let tasks = OwnedTasks<Job>()

    // MARK: State behind the entries

    /// The calls kept, newest first, at most ``limit``.
    @ObservationIgnored var records: [CallRecord] = []
    /// Each entry's calls, newest first, by the entry's identifier.
    @ObservationIgnored var runs: [CallSummary.ID: [CallRecord]] = [:]
    /// When each live call began, as the model saw it start.
    @ObservationIgnored var startDates: [UUID: Date] = [:]
    /// Whether the model follows the center's updates.
    @ObservationIgnored var isFollowing = false
    /// Whether the model may write the file: once it has read it, or the person cleared it.
    @ObservationIgnored var isFileWritable = false
    /// Counts the times the person cleared the history, so a read that began before one drops what it read.
    @ObservationIgnored var clearCount = 0
    /// Whether the last read failed in a way that passes, as while the device is locked: the next call that ends reads
    /// the file again.
    @ObservationIgnored var isLoadFailureTransient = false
    /// The latest write to the file, a save or its removal, which the next one waits for, so the file changes in
    /// order.
    @ObservationIgnored var lastWrite: Task<Void, Never>?
    /// The read of the file under way, or the last one.
    @ObservationIgnored var loading: Task<Void, Never>?

    /// The jobs the model runs tasks for.
    enum Job: Hashable, Sendable {
        /// Following the center's updates.
        case following
    }

    /// Creates a model. It reads and records nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - center: The app's calls.
    ///   - directory: How the app shows the people its calls were with.
    ///   - files: Where the history's file is kept, such as a `DiskFileStore` with data protection.
    ///   - path: The history's file, within `files`; "call-history.json" by default.
    ///   - limit: The most calls the history keeps, the oldest going first; 500 by default.
    ///   - calendar: The calendar whose days a run of calls doesn't cross; the person's by default.
    ///   - now: The clock calls are dated by when they begin.
    ///   - log: Where the model writes what it does, under "calls-ui.history".
    public init(
        center: CallCenter,
        directory: some ParticipantDirectory,
        files: any FileStore,
        path: String = "call-history.json",
        limit: Int = 500,
        calendar: Calendar = .autoupdatingCurrent,
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        precondition(limit > 0, "A history keeps at least one call.")
        self.center = center
        self.directory = directory
        self.path = path
        file = CallHistoryFile(files: files, path: path)
        self.limit = limit
        folding = CallHistoryFolding(calendar: calendar)
        self.now = now
        var log = log
        log.category = "calls-ui.history"
        self.log = log
    }

    // MARK: Reading and following

    /// Starts recording the calls that end from now on, and reads the history's file, unless it has been read already.
    ///
    /// Calls that end while the file is read are kept, and saved with what it held. After a failed read, calling it
    /// again reads the file again; while a read is under way, it waits for that one.
    public func start() async {
        if !isFollowing {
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

    /// Stops recording calls. The entries stay as they are until ``start()``.
    public func stop() {
        guard isFollowing else { return }
        isFollowing = false
        tasks.cancelAll()
        log.debug("Stopped following the calls")
    }

    private func follow() {
        isFollowing = true
        let updates = center.updates()
        let liveIDs = Set(center.calls.map(\.id))
        let ended = startDates.keys.filter { !liveIDs.contains($0) }
        if !ended.isEmpty {
            for id in ended {
                startDates[id] = nil
            }
            log.debug("Forgot when \(ended.count) calls began: they ended while the history was stopped")
        }
        tasks.run(.following, Task { [weak self] in
            for await call in updates {
                self?.apply(call)
            }
        })
        log.debug("Following the calls")
    }

    /// Starts reading the file, in a task the model keeps so a later ``start()`` can wait for it.
    @discardableResult
    private func beginLoad() -> Task<Void, Never> {
        phase = .loading
        let task = Task { [weak self] () -> Void in
            await self?.load()
        }
        loading = task
        return task
    }

    private func load() async {
        phase = .loading
        let clearsBefore = clearCount
        log.debug("Reading the history")
        let data: Data?
        switch await file.load() {
        case .success(let contents):
            data = contents
        case .failure(let error):
            loadFailed(error)
            return
        }
        var loaded = CallHistoryArchive.Contents(records: [])
        if let data {
            do throws(CallHistoryError) {
                loaded = try CallHistoryArchive.decode(data)
            } catch {
                loadFailed(error)
                return
            }
        }
        isFileWritable = true
        isLoadFailureTransient = false
        phase = .ready
        if failure?.operation == .load {
            failure = nil
            log.debug("The history is read: the failure to read it goes")
        }
        let recordedMeanwhile = records.count
        let wasCleared = clearsBefore != clearCount
        if !wasCleared {
            keep(loaded.records)
            log.info("Read the history: \(loaded.records.count) calls, and \(recordedMeanwhile) since")
            if loaded.skippedCount > 0 {
                log.warning("Left out \(loaded.skippedCount) calls in words this version doesn't know")
            }
        } else {
            log.info("The history was cleared while it was read: what it held goes")
        }
        rebuildEntries()
        if recordedMeanwhile > 0 {
            save()
        }
    }

    private func loadFailed(_ error: any Error) {
        phase = .failed
        isLoadFailureTransient = (error as? CoreError) == .deviceLocked
        failure = CallHistoryFailure(operation: .load, error: error)
        log.error("Couldn't read the history: \(error)")
    }

    /// Reads the file again, after a read the locked device refused, as a call that ends while it can't be read would
    /// otherwise stay only in memory.
    private func reloadIfTransient() {
        guard phase == .failed, isLoadFailureTransient else { return }
        log.notice("Reading the history again: the last read failed while the device was locked")
        beginLoad()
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
        rebuildEntries()
        save()
    }

    // MARK: Entries

    /// The calls an entry stands for, newest first; empty for an entry that isn't shown.
    public func records(in entry: CallSummary.ID) -> [CallRecord] {
        runs[entry] ?? []
    }

    /// Removes the calls an entry stands for from the history. A file that can't be written leaves a ``failure`` to
    /// remove from.
    public func remove(_ entry: CallSummary.ID) {
        guard let run = runs[entry] else {
            log.warning("No entry shows to remove")
            return
        }
        let ids = Set(run.map(\.id))
        records.removeAll { ids.contains($0.id) }
        log.info("Removed \(ids.count) calls from the history")
        rebuildEntries()
        save(for: .remove)
    }

    /// Removes every call from the history, and its file, even one that couldn't be read. It's what the person's
    /// clearing of the calls list runs, and the app's data wipe, through ``register(into:)``.
    ///
    /// The calls go from the entries at once; the file goes after any write before it. A call that ends meanwhile is
    /// kept, and saved after the removal.
    ///
    /// - Throws: The file store's error, which also stays as the ``failure``; calling it again finishes the job.
    public func removeAll() async throws {
        let count = records.count
        records = []
        clearCount += 1
        log.info("Removing all \(count) calls from the history")
        rebuildEntries()
        let previous = lastWrite
        let file = file
        let removal = Task {
            await previous?.value
            return await file.remove()
        }
        lastWrite = Task { _ = await removal.value }
        switch await removal.value {
        case .success:
            isFileWritable = true
            isLoadFailureTransient = false
            if phase == .failed {
                phase = .ready
            }
            log.info("Removed the history's file")
        case .failure(let error):
            failure = CallHistoryFailure(operation: .remove, error: error)
            log.error("Couldn't remove the history's file: \(error)")
            throw error
        }
    }

    /// Adds the model's wipe step to `registry`, so the app's data wipe removes the history and its file. The step's
    /// ID is `calls-ui.history:` followed by the file's path, so two histories in one app add two steps.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("calls-ui.history:\(path)") { try await self.removeAll() })
    }

    /// Clears the latest ``failure``, once the screen has told the person.
    public func dismissFailure() {
        guard failure != nil else { return }
        failure = nil
        log.debug("The failure was dismissed")
    }

    // MARK: Keeping

    /// Adds `new` to the calls kept, newest first and each once, and lets the oldest past the limit go.
    private func keep(_ new: [CallRecord]) {
        var seen = Set<UUID>()
        var merged = (records + new).filter { seen.insert($0.id).inserted }
        merged.sort { ($0.startDate, $0.endedDate) > ($1.startDate, $1.endedDate) }
        if merged.count > limit {
            log.debug("The history keeps \(limit) calls: the oldest \(merged.count - limit) go")
            merged.removeLast(merged.count - limit)
        }
        records = merged
    }

    /// Works the entries out from the calls kept, changing them only when they changed.
    func rebuildEntries() {
        var runs: [CallSummary.ID: [CallRecord]] = [:]
        var entries: [CallSummary] = []
        for run in folding.runs(of: records) {
            let newest = run[0]
            let participant = directory.summary(of: newest.handle, claimedName: newest.claimedName)
            let entry = CallSummary(run, participant: participant)
            runs[entry.id] = run
            entries.append(entry)
        }
        self.runs = runs
        if self.entries != entries {
            self.entries = entries
        }
    }

    /// Writes the calls kept to the file, after any write before it; or, while the file can't be written, keeps them
    /// in memory, and reads the file again if the device was locked when it last tried.
    ///
    /// - Parameter operation: What the person did that the save is for, which a failure names.
    private func save(for operation: CallHistoryFailure.Operation = .save) {
        guard isFileWritable else {
            log.warning("Kept the history in memory: its file can't be written until it's read or cleared")
            reloadIfTransient()
            return
        }
        let data: Data
        do {
            data = try CallHistoryArchive.encode(records)
        } catch {
            saveFailed(error, operation: operation)
            return
        }
        let count = records.count
        let previous = lastWrite
        let file = file
        lastWrite = Task { [weak self] in
            await previous?.value
            let result = await file.save(data)
            self?.saved(result, count: count, operation: operation)
        }
    }

    private func saved(_ result: Result<Void, any Error>, count: Int, operation: CallHistoryFailure.Operation) {
        switch result {
        case .success:
            log.debug("Saved the history: \(count) calls")
        case .failure(let error):
            saveFailed(error, operation: operation)
        }
    }

    private func saveFailed(_ error: any Error, operation: CallHistoryFailure.Operation) {
        failure = CallHistoryFailure(operation: operation, error: error)
        log.error("Couldn't \(public: operation.logName) the history: \(error)")
    }
}

/// The history's file, read, written and removed off the main actor.
actor CallHistoryFile {
    private let files: any FileStore
    private let path: String

    init(files: any FileStore, path: String) {
        self.files = files
        self.path = path
    }

    /// The file's contents, or nil when there's no file.
    func load() -> Result<Data?, any Error> {
        Result { try files.load(path) }
    }

    /// Writes `data` as the file's contents.
    func save(_ data: Data) -> Result<Void, any Error> {
        Result { try files.save(data, to: path) }
    }

    /// Removes the file; nothing to remove is no failure.
    func remove() -> Result<Void, any Error> {
        Result { try files.remove(path) }
    }
}
