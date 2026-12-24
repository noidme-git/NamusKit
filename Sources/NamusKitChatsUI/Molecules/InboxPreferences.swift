import Foundation
import NamusKitChatUI
import NamusKitWire

/// What the person sets on their conversations that the app's service doesn't keep: pins, unread marks and folders.
///
/// A value: an ``InboxModel`` changes its copy, and a ``PreferenceStore`` keeps it in a file. Each change is a method,
/// so a change made before the file could be read can be made again on what the file holds.
struct InboxPreferences: Sendable, Equatable {
    /// The pinned conversations, the latest pinned first.
    private(set) var pins: [ConversationRecord.ID] = []
    /// The conversations the person marked unread.
    private(set) var unreadMarks: Set<ConversationRecord.ID> = []
    /// The person's folders, in the order they were made.
    private(set) var folders: [InboxFolder] = []

    // MARK: Pins

    /// Pins `id` above the conversations pinned before it. Does nothing when it's pinned already.
    mutating func pin(_ id: ConversationRecord.ID) {
        guard !pins.contains(id) else { return }
        pins.insert(id, at: 0)
    }

    /// Takes `id`'s pin off. Does nothing when it has none.
    mutating func unpin(_ id: ConversationRecord.ID) {
        pins.removeAll { $0 == id }
    }

    /// Takes the pins of the conversations in `ids` off.
    ///
    /// - Returns: The conversations whose pins it took off.
    mutating func unpin(_ ids: Set<ConversationRecord.ID>) -> [ConversationRecord.ID] {
        let unpinned = pins.filter(ids.contains)
        pins.removeAll(where: ids.contains)
        return unpinned
    }

    /// Keeps at most `limit` of the pins among `shown`, the latest pinned, and takes the others among them off. Pins
    /// of conversations that aren't in `shown` stay as they are.
    ///
    /// - Returns: The conversations whose pins it took off.
    mutating func keepPins(atMost limit: Int, among shown: Set<ConversationRecord.ID>) -> [ConversationRecord.ID] {
        let over = pins.filter(shown.contains).dropFirst(max(limit, 0))
        return unpin(Set(over))
    }

    // MARK: Unread marks

    /// Marks `id` unread, or takes the mark off.
    mutating func setUnreadMark(_ isMarked: Bool, for id: ConversationRecord.ID) {
        if isMarked {
            unreadMarks.insert(id)
        } else {
            unreadMarks.remove(id)
        }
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

    /// Forgets everything about `id`: its pin, its unread mark, and its place in folders.
    mutating func forget(_ id: ConversationRecord.ID) {
        forget { $0 == id }
    }

    /// Forgets everything about the conversations that aren't in `existing`, as after they were removed.
    ///
    /// - Returns: Whether anything was forgotten.
    @discardableResult
    mutating func keepOnly(_ existing: Set<ConversationRecord.ID>) -> Bool {
        let before = self
        forget { !existing.contains($0) }
        return self != before
    }

    private mutating func forget(where isGone: (ConversationRecord.ID) -> Bool) {
        pins.removeAll(where: isGone)
        unreadMarks = unreadMarks.filter { !isGone($0) }
        for index in folders.indices {
            folders[index].conversations.removeAll(where: isGone)
        }
    }
}

// MARK: - Stored form

extension InboxPreferences {
    /// The versions of the stored form.
    enum Version: UInt8, Sendable {
        /// The first: canonical JSON of pins, unread marks and folders, conversations by their IDs' text, as the app
        /// gives it.
        case first = 1
    }

    /// The envelope that labels the stored form with its version: a LEB128 varint, then the JSON.
    static let envelope = EnvelopeFormat<Version>()

    /// Why stored preferences couldn't be read.
    enum DecodingFailure: Error, Equatable {
        /// The data isn't stored preferences.
        case malformed
        /// A newer version of this kit wrote them.
        case newerVersion
    }

    /// The preferences in their stored form: the same preferences always give the same bytes.
    func encoded() throws -> Data {
        let document = Document(
            pins: pins.map(\.rawValue),
            unreadMarks: unreadMarks.map(\.rawValue).sorted(),
            folders: folders.map { folder in
                StoredFolder(id: folder.id, name: folder.name, conversations: folder.conversations.map(\.rawValue))
            }
        )
        return try Self.envelope.encode(CanonicalJSONEncoder().encode(document), version: .first)
    }

    /// Reads preferences from their stored form. A conversation ID that can't be read is left out, and so is a pin,
    /// a mark or a folder's conversation repeated.
    static func decoded(from data: Data) throws(DecodingFailure) -> InboxPreferences {
        let contents: VersionedEnvelope<Version>
        do {
            contents = try envelope.decode(data)
        } catch {
            throw .malformed
        }
        let json: Data
        switch contents {
        case .known(.first, let payload): json = payload
        case .unknown: throw .newerVersion
        }
        guard let document = try? JSONDecoder().decode(Document.self, from: json) else { throw .malformed }
        var preferences = InboxPreferences()
        preferences.pins = uniqueIDs(document.pins)
        preferences.unreadMarks = Set(uniqueIDs(document.unreadMarks))
        var folderIDs: Set<UUID> = []
        for folder in document.folders where folderIDs.insert(folder.id).inserted {
            guard let name = InboxFolder.cleanedName(folder.name) else { continue }
            let conversations = uniqueIDs(folder.conversations)
            preferences.folders.append(InboxFolder(id: folder.id, name: name, conversations: conversations))
        }
        return preferences
    }

    /// The conversations `texts` name, in order, each once; text that names none is left out.
    private static func uniqueIDs(_ texts: [String]) -> [ConversationRecord.ID] {
        var ids: [ConversationRecord.ID] = []
        for id in texts.compactMap(ConversationRecord.ID.init(rawValue:)) where !ids.contains(id) {
            ids.append(id)
        }
        return ids
    }

    /// The JSON document. Readers ignore keys they don't know, so a later version can add some.
    private struct Document: Codable {
        var pins: [String]
        var unreadMarks: [String]
        var folders: [StoredFolder]
    }

    private struct StoredFolder: Codable {
        var id: UUID
        var name: String
        var conversations: [String]
    }
}
