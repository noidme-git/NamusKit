import Foundation
import NamusKitCore

// The history's file: reading it, reading it again after the locked device refused, writing it in order, and removing
// it for the person or the app's data wipe. Every read and write goes through the CallHistoryFile actor, off the main
// actor, and every write waits for the one before it.
extension CallHistoryModel {
    // MARK: Reading

    /// Starts reading the file, in a task the model keeps so a later ``start()`` can wait for it.
    @discardableResult
    func beginLoad() -> Task<Void, Never> {
        phase = .loading
        let task = Task { [weak self] in
            guard let self else { return }
            await load()
        }
        loading = task
        return task
    }

    /// Reads the file, and keeps what it holds with the calls recorded meanwhile, unless the person cleared the history
    /// meanwhile; or notes why it couldn't.
    func load() async {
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

    /// Notes a read that failed, and whether it failed in a way that passes.
    func loadFailed(_ error: any Error) {
        phase = .failed
        isLoadFailureTransient = (error as? CoreError) == .deviceLocked
        failure = CallHistoryFailure(operation: .load, error: error)
        log.error("Couldn't read the history: \(error)")
    }

    /// Reads the file again, after a read the locked device refused, as a call that ends while it can't be read would
    /// otherwise stay only in memory.
    func reloadIfTransient() {
        guard phase == .failed, isLoadFailureTransient else { return }
        log.notice("Reading the history again: the last read failed while the device was locked")
        beginLoad()
    }

    // MARK: Removing

    /// Removes every call from the history, and its file, even one that couldn't be read. It's what the person's
    /// clearing of the calls list runs, and the app's data wipe, through ``register(into:)``.
    ///
    /// The calls go from the entries at once; the file goes after any write before it. A call that ends meanwhile is
    /// kept, and saved after the removal.
    ///
    /// - Throws: The file store's error, which also stays as the ``failure``; calling it again finishes the job, and
    ///   clears that failure, or one from reading the file.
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
            if let operation = failure?.operation, operation == .load || operation == .remove {
                failure = nil
                let failed = operation == .load ? "read" : "removal"
                log.debug("The history's file is gone: the failed \(public: failed) goes")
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

    // MARK: Writing

    /// Writes the calls kept to the file, after any write before it; or, while the file can't be written, keeps them
    /// in memory, and reads the file again if the device was locked when it last tried.
    ///
    /// - Parameter operation: What the person did that the save is for, which a failure names.
    func save(for operation: CallHistoryFailure.Operation = .save) {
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

    /// Notes how a save went.
    func saved(_ result: Result<Void, any Error>, count: Int, operation: CallHistoryFailure.Operation) {
        switch result {
        case .success:
            log.debug("Saved the history: \(count) calls")
        case .failure(let error):
            saveFailed(error, operation: operation)
        }
    }

    /// Notes a save that failed, as the operation it was for.
    func saveFailed(_ error: any Error, operation: CallHistoryFailure.Operation) {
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
