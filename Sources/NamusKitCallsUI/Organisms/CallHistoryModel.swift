import Foundation
import NamusKitCalls
import NamusKitCore
import NamusKitUI
import Observation

/// The brain of a calls list: the app's NamusKitCalls `CallHistoryStore`, shown as NamusKitUI's `CallSummary`
/// entries.
///
/// The store records every call that ends, from the moment the app starts it; the model only reads it. It shows the
/// calls newest first, and folds calls in a row with one person, the same way, of the same kind and with the same
/// outcome, on one day, into one entry with a count. ``records(in:)`` gives an entry's calls back, for a screen with
/// their details or to call back:
///
/// ```swift
/// @State private var model = CallHistoryModel(history: history, directory: directory, log: log)
///
/// List(model.entries) { entry in
///     CallRow(entry)
///         .onTapGesture {
///             guard let latest = model.records(in: entry.id).first else { return }
///             Task { await screen.startCall(to: latest.handle, hasVideo: latest.hasVideo) }
///         }
/// }
/// .task { await model.start() }
/// ```
///
/// Give it the app's NamusKitCore `Log` to see what happens: it writes what the person removes, and when it follows
/// the history, under "calls-ui.history", never with a name or a handle. The store logs its own work.
///
/// The entries name only the people the ``ParticipantDirectory`` knows; anyone else shows by a phone number or email
/// address handle, else as "Unknown", never by the name their call carried, which ``records(in:)`` gives as each
/// record's `claimedName`.
@MainActor
@Observable
public final class CallHistoryModel {
    /// Where the history is in reading its file, as the store says.
    public var phase: CallHistoryStore.Phase {
        history.phase
    }

    /// The calls list's entries, newest first.
    public internal(set) var entries: [CallSummary] = []

    /// The latest thing the history couldn't do with its file, as the store keeps it until ``dismissFailure()``.
    public var failure: CallHistoryFailure? {
        history.failure
    }

    /// How the app shows the people its calls were with. Set a new one when a name or a picture changes: the entries
    /// show it at once.
    public var directory: any ParticipantDirectory {
        didSet {
            rebuildEntries()
            log.debug("The people's names and pictures changed: the entries show them")
        }
    }

    // MARK: Settings

    @ObservationIgnored let history: CallHistoryStore
    @ObservationIgnored let folding: CallHistoryFolding
    @ObservationIgnored let log: Log
    @ObservationIgnored let tasks = OwnedTasks<Job>()

    // MARK: State behind the entries

    /// Each entry's calls, newest first, by the entry's identifier.
    @ObservationIgnored var runs: [CallSummary.ID: [CallRecord]] = [:]
    /// Whether the model follows the history's changes.
    @ObservationIgnored var isFollowing = false

    /// The jobs the model runs tasks for.
    enum Job: Hashable, Sendable {
        /// Following the history's changes.
        case following
    }

    /// Creates a model. It shows nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - history: The app's call history, which the app starts at launch.
    ///   - directory: How the app shows the people its calls were with.
    ///   - calendar: The calendar whose days a run of calls doesn't cross; the person's by default.
    ///   - log: Where the model writes what it does, under "calls-ui.history".
    public init(
        history: CallHistoryStore,
        directory: some ParticipantDirectory,
        calendar: Calendar = .autoupdatingCurrent,
        log: Log = .disabled
    ) {
        self.history = history
        self.directory = directory
        folding = CallHistoryFolding(calendar: calendar)
        var log = log
        log.category = "calls-ui.history"
        self.log = log
    }

    // MARK: Following the history

    /// Shows the history's calls, and every change from now on. It starts the history too, should the app not have
    /// yet, which reads its file unless it's read already, and reads it again after a read that failed.
    public func start() async {
        if !isFollowing {
            follow()
        }
        await history.start()
        rebuildEntries()
    }

    /// Stops following the history: the entries stay as they are until ``start()``. The history goes on recording.
    public func stop() {
        guard isFollowing else { return }
        isFollowing = false
        tasks.cancelAll()
        log.debug("Stopped following the history")
    }

    private func follow() {
        isFollowing = true
        let changes = Observations { [history] in history.records }
        tasks.follow(.following, changes, log: log) { [weak self] _ in
            self?.rebuildEntries()
        }
        log.debug("Following the history")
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
        log.info("Removing an entry of \(run.count) calls")
        history.remove(Set(run.map(\.id)))
        rebuildEntries()
    }

    /// Removes every call from the history, and its file, as the person's clearing of the calls list. The entries go
    /// at once.
    ///
    /// - Throws: The file store's error, which also stays as the ``failure``; calling it again finishes the job.
    public func removeAll() async throws {
        log.info("Clearing the calls list")
        defer { rebuildEntries() }
        try await history.removeAll()
    }

    /// Clears the latest ``failure``, once the screen has told the person.
    public func dismissFailure() {
        history.dismissFailure()
    }

    /// Works the entries out from the history's records as they are now, changing them only when they changed.
    func rebuildEntries() {
        var runs: [CallSummary.ID: [CallRecord]] = [:]
        var entries: [CallSummary] = []
        for run in folding.runs(of: history.records) {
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
