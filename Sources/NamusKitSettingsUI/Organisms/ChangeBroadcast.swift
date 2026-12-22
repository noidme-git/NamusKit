import Foundation
import NamusKitCore
import Synchronization

/// Hands each setting change to every stream that follows the settings, from any thread, and forgets a stream once
/// whoever follows it stops.
///
/// A stream follows every change, or the values of one setting. The model starts and sends to them all on the main
/// actor, so a stream of values that starts from the value then held misses no change and is told none twice.
///
/// It writes under the settings model's category, with the model's log.
final class ChangeBroadcast: Sendable {
    /// One stream that follows the settings.
    private struct Follower: Sendable {
        /// The setting whose values the stream follows; nil for a stream of every change.
        let key: SettingKey?
        /// Hands a change to the stream, when it's about what the stream follows.
        let deliver: @Sendable (SettingChange) -> Void
        /// Ends the stream.
        let finish: @Sendable () -> Void
    }

    private let followers = Mutex<[UUID: Follower]>([:])
    private let log: Log

    init(log: Log) {
        self.log = log
    }

    /// A new stream of the changes from now on.
    func stream() -> AsyncStream<SettingChange> {
        let (stream, continuation) = AsyncStream<SettingChange>.makeStream(bufferingPolicy: .unbounded)
        let follower = Follower(key: nil, deliver: { continuation.yield($0) }, finish: { continuation.finish() })
        let count = add(follower, endedWith: continuation)
        log.debug("A change stream started; \(count) following")
        return stream
    }

    /// A new stream of the values of the setting under `key`: `value`, which it holds now, then each one it changes
    /// to. Call it where the changes are sent from, so none comes between `value` and the stream.
    func values(for key: SettingKey, startingWith value: SettingValue) -> AsyncStream<SettingValue> {
        let (stream, continuation) = AsyncStream<SettingValue>.makeStream(bufferingPolicy: .unbounded)
        continuation.yield(value)
        let follower = Follower(
            key: key,
            deliver: { change in
                if change.key == key {
                    continuation.yield(change.value)
                }
            },
            finish: { continuation.finish() }
        )
        let count = add(follower, endedWith: continuation)
        log.debug("A stream of \(public: key)'s values started; \(count) following")
        return stream
    }

    /// Hands `changes` to every stream, in order.
    func send(_ changes: [SettingChange]) {
        guard !changes.isEmpty else { return }
        let current = followers.withLock { Array($0.values) }
        for follower in current {
            for change in changes {
                follower.deliver(change)
            }
        }
    }

    /// Ends every stream, as the model goes away. Each stream ending forgets its follower.
    func finishAll() {
        let current = followers.withLock { Array($0.values) }
        for follower in current {
            follower.finish()
        }
    }

    /// Keeps `follower` until the stream `continuation` feeds ends; returns how many follow then.
    private func add<Element>(_ follower: Follower, endedWith continuation: AsyncStream<Element>.Continuation) -> Int {
        let id = UUID()
        continuation.onTermination = { [weak self] _ in
            self?.end(id)
        }
        return followers.withLock { followers in
            followers[id] = follower
            return followers.count
        }
    }

    private func end(_ id: UUID) {
        let (ended, count) = followers.withLock { followers in
            (followers.removeValue(forKey: id), followers.count)
        }
        guard let ended else { return }
        if let key = ended.key {
            log.debug("A stream of \(public: key)'s values ended; \(count) following")
        } else {
            log.debug("A change stream ended; \(count) following")
        }
    }
}
