import Foundation
import NamusKitIdentity
import NamusKitMessaging
import Synchronization

/// Group membership a test sets by hand: each group's members, told to those following as they change.
final class MemoryGroupMembership: GroupMembership {
    private struct State {
        var members: [String: [PublicIdentity]] = [:]
        var observers: [UUID: AsyncStream<Set<String>>.Continuation] = [:]
    }

    private let state = Mutex(State())

    /// Sets a group's members, this device's own identity among them while it's a member, and tells those following.
    func setMembers(_ members: [Identity], of group: String) {
        let observers = state.withLock { state in
            state.members[group] = members.map(\.publicIdentity)
            return Array(state.observers.values)
        }
        for observer in observers {
            observer.yield([group])
        }
    }

    func members(of group: String) async throws -> [PublicIdentity]? {
        state.withLock { $0.members[group] }
    }

    func admitsMessage(from sender: Fingerprint, in group: String) async throws -> Bool {
        state.withLock { $0.members[group]?.contains { $0.fingerprint == sender } ?? false }
    }

    func updates() async throws -> AsyncStream<Set<String>> {
        let (stream, continuation) = AsyncStream.makeStream(of: Set<String>.self)
        let id = UUID()
        state.withLock { $0.observers[id] = continuation }
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { _ = $0.observers.removeValue(forKey: id) }
        }
        return stream
    }
}
