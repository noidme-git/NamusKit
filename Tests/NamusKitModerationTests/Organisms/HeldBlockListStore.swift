import NamusKitModeration

/// A block list store in memory whose loads and removals a test can hold, so it can run other work while the list
/// waits on one: a held load reads what the store holds at once and answers only when released, as a slow read or a
/// network round trip does.
actor HeldBlockListStore: BlockListStore {
    /// A call the store can hold.
    enum Call: Hashable, Sendable {
        case load
        case remove
    }

    private let stored: InMemoryBlockListStore
    private var held: Set<Call> = []
    private var waiting: [Call: [CheckedContinuation<Void, Never>]] = [:]

    /// Creates a store holding `snapshot`, as if it had been saved; nothing by default.
    init(_ snapshot: BlockList.Snapshot? = nil) {
        stored = InMemoryBlockListStore(snapshot)
    }

    /// What the store holds: the last snapshot saved, or nil when none is.
    nonisolated var snapshot: BlockList.Snapshot? {
        stored.snapshot
    }

    /// Makes the calls of `call`'s kind wait until ``release(_:)``.
    func hold(_ call: Call) {
        held.insert(call)
    }

    /// Lets the waiting calls of `call`'s kind go on, and the later ones pass.
    func release(_ call: Call) {
        held.remove(call)
        for waiter in waiting.removeValue(forKey: call) ?? [] {
            waiter.resume()
        }
    }

    /// How many calls of `call`'s kind are waiting.
    func waitingCount(of call: Call) -> Int {
        waiting[call]?.count ?? 0
    }

    func load() async throws(ModerationError) -> BlockList.Snapshot? {
        let snapshot = stored.snapshot
        await pass(.load)
        return snapshot
    }

    func save(_ snapshot: BlockList.Snapshot) async throws(ModerationError) {
        try await stored.save(snapshot)
    }

    func remove() async throws(ModerationError) {
        await pass(.remove)
        try await stored.remove()
    }

    nonisolated func remoteChanges() -> AsyncStream<BlockList.Snapshot> {
        stored.remoteChanges()
    }

    /// Waits until `call` is released, when it's held.
    private func pass(_ call: Call) async {
        guard held.contains(call) else { return }
        await withCheckedContinuation { waiting[call, default: []].append($0) }
    }
}
