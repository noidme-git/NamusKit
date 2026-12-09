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

    /// Stops recording calls: none that ends from now on is recorded, even one whose end is already on its way. The
    /// entries stay as they are until ``start()``.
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
        tasks.follow(.following, updates, log: log) { [weak self] call in
            self?.apply(call)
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

    /// Clears the latest ``failure``, once the screen has told the person.
    public func dismissFailure() {
        guard failure != nil else { return }
        failure = nil
        log.debug("The failure was dismissed")
    }

    // MARK: Keeping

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
}
