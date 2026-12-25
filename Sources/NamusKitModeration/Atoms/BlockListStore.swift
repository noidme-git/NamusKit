/// Where a ``BlockList`` keeps its snapshot, and how another device's changes to it come in.
///
/// ``FileBlockListStore`` keeps it in a file on the device, and ``InMemoryBlockListStore`` in memory for tests and
/// previews. A store that syncs, such as one on a server a person's devices share, hands each change another device
/// saves to ``remoteChanges()``, and the list merges it with its own (see ``BlockList/Snapshot``).
///
/// A store is the list's alone: the list decides when to save, so nothing else saves to it.
public protocol BlockListStore: Sendable {
    /// The snapshot last saved, or nil when nothing is.
    ///
    /// - Throws: ``ModerationError/storeFailed`` when it can't be read, such as while the device is locked.
    func load() async throws(ModerationError) -> BlockList.Snapshot?

    /// Saves `snapshot` in place of the one saved before.
    ///
    /// - Throws: ``ModerationError/storeFailed`` when it can't be saved.
    func save(_ snapshot: BlockList.Snapshot) async throws(ModerationError)

    /// Removes what the store keeps, for a wipe: the device's copy, and the copy a store that syncs keeps elsewhere,
    /// as it decides.
    ///
    /// - Throws: ``ModerationError/storeFailed`` when it can't be removed.
    func remove() async throws(ModerationError)

    /// The snapshots other devices save, each as it comes in, from the moment this is called: one stream for each
    /// call. A store with no other device, such as a file, gives a stream that ends at once.
    func remoteChanges() -> AsyncStream<BlockList.Snapshot>
}
