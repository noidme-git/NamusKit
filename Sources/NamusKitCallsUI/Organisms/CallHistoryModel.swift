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
/// NamusKitCore `DiskFileStore`. While the file can't be read, as while the device is locked or when it's damaged, the
/// model keeps the calls that end in memory and never writes over the file; ``start()`` reads it again, and
/// ``removeAll()`` clears it.
///
/// Give it the app's NamusKitCore `Log` to see what happens: it writes what it records, reads, saves and removes under
/// "calls-ui.history", with calls only as redacted identifiers, and never a name or a handle.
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
        /// ``CallHistoryModel/start()`` tries again.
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
    /// The latest save, which the next one waits for, so the file is written in order.
    @ObservationIgnored var lastSave: Task<Void, Never>?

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
    /// again reads the file again.
    public func start() async {
        if !isFollowing {
            follow()
        }
        guard phase == .idle || phase == .failed else {
            log.debug("The history is \(public: phase == .ready ? "read" : "being read") already")
            return
        }
        await load()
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
        tasks.run(.following, Task { [weak self] in
            for await call in updates {
                self?.apply(call)
            }
        })
        log.debug("Following the calls")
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
        var loaded: [CallRecord] = []
        if let data {
            do throws(CallHistoryError) {
                loaded = try CallHistoryArchive.decode(data)
            } catch {
                loadFailed(error)
                return
            }
        }
        isFileWritable = true
        phase = .ready
        let recordedMeanwhile = records.count
        let wasCleared = clearsBefore != clearCount
        if !wasCleared {
            keep(loaded)
            log.info("Read the history: \(loaded.count) calls, and \(recordedMeanwhile) since")
        } else {
            log.info("The history was cleared while it was read: what it held goes")
        }
        rebuildEntries()
        if recordedMeanwhile > 0 || wasCleared {
            save()
        }
    }

    private func loadFailed(_ error: any Error) {
        phase = .failed
        failure = CallHistoryFailure(operation: .load, error: error)
        log.error("Couldn't read the history: \(error)")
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

    /// Removes the calls an entry stands for from the history.
    public func remove(_ entry: CallSummary.ID) {
        guard let run = runs[entry] else {
            log.warning("No entry shows to remove")
            return
        }
        let ids = Set(run.map(\.id))
        records.removeAll { ids.contains($0.id) }
        log.info("Removed \(ids.count) calls from the history")
        rebuildEntries()
        save()
    }

    /// Removes every call from the history, and clears its file, even one that couldn't be read.
    public func removeAll() {
        let count = records.count
        records = []
        clearCount += 1
        isFileWritable = true
        if phase == .failed {
            phase = .ready
        }
        log.info("Removed all \(count) calls from the history")
        rebuildEntries()
        save()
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
            let participant = directory.summary(of: newest.handle, displayName: newest.displayName)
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
    /// in memory.
    private func save() {
        guard isFileWritable else {
            log.warning("Kept the history in memory: its file can't be written until it's read or cleared")
            return
        }
        let data: Data
        do {
            data = try CallHistoryArchive.encode(records)
        } catch {
            saveFailed(error)
            return
        }
        let count = records.count
        let previous = lastSave
        let file = file
        lastSave = Task { [weak self] in
            await previous?.value
            let result = await file.save(data)
            self?.saved(result, count: count)
        }
    }

    private func saved(_ result: Result<Void, any Error>, count: Int) {
        switch result {
        case .success:
            log.debug("Saved the history: \(count) calls")
        case .failure(let error):
            saveFailed(error)
        }
    }

    private func saveFailed(_ error: any Error) {
        failure = CallHistoryFailure(operation: .save, error: error)
        log.error("Couldn't save the history: \(error)")
    }
}

/// The history's file, read and written off the main actor.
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
}
