import NamusKitCore

extension BlockList {
    /// What a block list blocks, read at once, from any thread: a value to hand to code that checks blocks but mustn't
    /// hold the list, such as a store that turns away requests from blocked people.
    ///
    /// A list's ``BlockList/reader`` follows the list, so it answers with every change as it's made. One made with
    /// ``BlockList/reader(from:)`` answers with what a store held when it was read, as an app extension needs, which
    /// has no list of its own.
    ///
    /// ```swift
    /// let blocks = try await BlockList.reader(from: FileBlockListStore(store: sharedFiles))
    /// if let sender, blocks.isBlocked(sender) { quiet(notification) }
    /// ```
    ///
    /// It doesn't log: the code that reads it logs what it does with the answer.
    public struct Reader: Sendable {
        private let read: @Sendable () -> Snapshot

        /// Creates a reader that answers with what `read` gives.
        init(_ read: @escaping @Sendable () -> Snapshot) {
            self.read = read
        }

        /// The list as the reader sees it now.
        public var snapshot: Snapshot {
            read()
        }

        /// Whether the list blocks `item`.
        public func contains(_ item: Item) -> Bool {
            read().contains(item)
        }

        /// Whether the list blocks `person`.
        public func isBlocked(_ person: PersonID) -> Bool {
            contains(.person(person))
        }
    }

    /// A reader that follows the list: it answers with every change as it's made, from any thread.
    public nonisolated var reader: Reader {
        Reader { [broadcast] in broadcast.state }
    }

    /// A reader of what `store` holds now, read once: for an app extension, which has no list of its own and must
    /// never save to the store. Nothing saved reads as a list that blocks nothing.
    ///
    /// - Parameter store: The store the app's list saves to, such as a ``FileBlockListStore`` in the app group's
    ///   container.
    /// - Throws: ``ModerationError/storeFailed`` when the store can't be read, such as before the device's first
    ///   unlock.
    public static func reader(from store: any BlockListStore) async throws(ModerationError) -> Reader {
        let snapshot = try await store.load() ?? .empty
        return Reader { snapshot }
    }
}
