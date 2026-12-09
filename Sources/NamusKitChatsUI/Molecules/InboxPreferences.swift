import Foundation
import NamusKitMessaging

/// What the person sets on their conversations that the message store doesn't keep: pins, unread marks, when mutes
/// set for a while end, and folders.
///
/// A value: an ``InboxModel`` changes its copy, and a ``PreferenceStore`` keeps it in a file. Each change is a method,
/// so a change made before the file could be read can be made again on what the file holds.
struct InboxPreferences: Sendable, Equatable {
    /// The pinned conversations, the latest pinned first.
    private(set) var pins: [Conversation.ID] = []
    /// The conversations the person marked unread.
    private(set) var unreadMarks: Set<Conversation.ID> = []
    /// When each mute the person set for a while ends.
    private(set) var muteEnds: [Conversation.ID: Date] = [:]
    /// The person's folders, in the order they were made.
    private(set) var folders: [InboxFolder] = []

    // MARK: Pins

    /// Pins `id` above the conversations pinned before it. Does nothing when it's pinned already.
    mutating func pin(_ id: Conversation.ID) {
        guard !pins.contains(id) else { return }
        pins.insert(id, at: 0)
    }

    /// Takes `id`'s pin off. Does nothing when it has none.
    mutating func unpin(_ id: Conversation.ID) {
        pins.removeAll { $0 == id }
    }

    // MARK: Unread marks

    /// Marks `id` unread, or takes the mark off.
    mutating func setUnreadMark(_ isMarked: Bool, for id: Conversation.ID) {
        if isMarked {
            unreadMarks.insert(id)
        } else {
            unreadMarks.remove(id)
        }
    }

    // MARK: Mutes

    /// Keeps when `id`'s mute ends, or forgets it for a mute with no end.
    mutating func setMuteEnd(_ end: Date?, for id: Conversation.ID) {
        muteEnds[id] = end
    }

    // MARK: Folders

    /// Adds a folder after the others.
    mutating func add(_ folder: InboxFolder) {
        folders.append(folder)
    }

    /// Changes the folder with `id`; false when there's none.
    mutating func changeFolder(_ id: InboxFolder.ID, _ change: (inout InboxFolder) -> Void) -> Bool {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return false }
        change(&folders[index])
        return true
    }

    /// Removes the folder with `id`; false when there's none.
    mutating func removeFolder(_ id: InboxFolder.ID) -> Bool {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return false }
        folders.remove(at: index)
        return true
    }

    // MARK: Conversations that go

    /// Forgets everything about `id`: its pin, its unread mark, its mute's end, and its place in folders.
    mutating func forget(_ id: Conversation.ID) {
        forget { $0 == id }
    }

    /// Forgets everything about the conversations that aren't in `existing`, as after they were removed.
    ///
    /// - Returns: Whether anything was forgotten.
    @discardableResult
    mutating func keepOnly(_ existing: Set<Conversation.ID>) -> Bool {
        let before = self
        forget { !existing.contains($0) }
        return self != before
    }

    /// Forgets the mute ends of the conversations in `ids`, as for mutes ended elsewhere.
    ///
    /// - Returns: Whether anything was forgotten.
    @discardableResult
    mutating func forgetMuteEnds(of ids: some Sequence<Conversation.ID>) -> Bool {
        var isChanged = false
        for id in ids where muteEnds.removeValue(forKey: id) != nil {
            isChanged = true
        }
        return isChanged
    }

    private mutating func forget(where isGone: (Conversation.ID) -> Bool) {
        pins.removeAll(where: isGone)
        unreadMarks = unreadMarks.filter { !isGone($0) }
        muteEnds = muteEnds.filter { !isGone($0.key) }
        for index in folders.indices {
            folders[index].conversations.removeAll(where: isGone)
        }
    }
}

// MARK: - Stored form

extension InboxPreferences {
    /// The version of the stored form this kit writes.
    static let version = 1

    /// Why stored preferences couldn't be read.
    enum DecodingFailure: Error, Equatable {
        /// The data isn't stored preferences.
        case malformed
        /// A newer version of this kit wrote them.
        case newerVersion
    }

    /// The preferences as JSON, conversations by their IDs' text, in a stable order.
    func encoded() throws -> Data {
        let stored = Stored(
            version: Self.version,
            pins: pins.map(\.description),
            unreadMarks: unreadMarks.map(\.description).sorted(),
            muteEnds: Dictionary(uniqueKeysWithValues: muteEnds.map { ($0.key.description, $0.value) }),
            folders: folders.map { folder in
                StoredFolder(id: folder.id, name: folder.name, conversations: folder.conversations.map(\.description))
            }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(stored)
    }

    /// Reads preferences from their stored form. A conversation ID that can't be read is left out, and so is a pin,
    /// a mark or a folder's conversation repeated.
    static func decoded(from data: Data) throws(DecodingFailure) -> InboxPreferences {
        let decoder = JSONDecoder()
        guard let versioned = try? decoder.decode(Versioned.self, from: data) else { throw .malformed }
        guard versioned.version <= version else { throw .newerVersion }
        guard let stored = try? decoder.decode(Stored.self, from: data) else { throw .malformed }
        var preferences = InboxPreferences()
        for id in stored.pins.compactMap(Conversation.ID.init) where !preferences.pins.contains(id) {
            preferences.pins.append(id)
        }
        preferences.unreadMarks = Set(stored.unreadMarks.compactMap(Conversation.ID.init))
        for (key, end) in stored.muteEnds {
            if let id = Conversation.ID(key) {
                preferences.muteEnds[id] = end
            }
        }
        var folderIDs: Set<UUID> = []
        for folder in stored.folders where folderIDs.insert(folder.id).inserted {
            guard let name = InboxFolder.cleanedName(folder.name) else { continue }
            var conversations: [Conversation.ID] = []
            for id in folder.conversations.compactMap(Conversation.ID.init) where !conversations.contains(id) {
                conversations.append(id)
            }
            preferences.folders.append(InboxFolder(id: folder.id, name: name, conversations: conversations))
        }
        return preferences
    }

    /// Only the version, read first so a newer form is recognised however else it differs.
    private struct Versioned: Decodable {
        var version: Int
    }

    private struct Stored: Codable {
        var version: Int
        var pins: [String]
        var unreadMarks: [String]
        var muteEnds: [String: Date]
        var folders: [StoredFolder]
    }

    private struct StoredFolder: Codable {
        var id: UUID
        var name: String
        var conversations: [String]
    }
}
