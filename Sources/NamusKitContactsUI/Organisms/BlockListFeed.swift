import NamusKitCore
import NamusKitModeration

/// Follows the app's block list for a screen model: tells it of the list as it is, then of each change, until it's
/// stopped.
///
/// It writes under the category of the model that owns it.
@MainActor
final class BlockListFeed {
    private let log: Log
    private var task: Task<Void, Never>?

    /// Creates a feed that writes to `log`, already under its model's category.
    init(log: Log) {
        self.log = log
    }

    isolated deinit {
        task?.cancel()
    }

    /// Calls `changed` for the list as it is now, then after each change, in the background, until ``stop()``.
    /// Starting again stops what it followed before.
    func start(_ blocks: BlockList, changed: @escaping @MainActor () async -> Void) {
        stop()
        let updates = blocks.updates()
        task = Task {
            // A stream hands over what it holds even once its reader is cancelled: a stopped feed tells of none of it.
            for await _ in updates where !Task.isCancelled {
                await changed()
            }
        }
        log.debug("Following the block list")
    }

    /// Stops following the list. Stopping a feed that follows nothing does nothing.
    func stop() {
        guard let task else { return }
        task.cancel()
        self.task = nil
        log.debug("Stopped following the block list")
    }
}
