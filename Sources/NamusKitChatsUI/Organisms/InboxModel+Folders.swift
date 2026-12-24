import Foundation
import NamusKitChatUI

extension InboxModel {
    /// Makes a folder of conversations, shown as a filter after the standard ones.
    ///
    /// - Parameters:
    ///   - name: The folder's name: trimmed, its runs of spaces made one, and cut to
    ///     ``InboxFolder/maximumNameLength`` characters.
    ///   - conversations: The conversations in it, in order; none by default. One given twice is in it once.
    /// - Returns: The folder.
    /// - Throws: ``InboxError/invalidFolderName`` when the name has nothing in it.
    @discardableResult
    public func createFolder(
        named name: String,
        with conversations: [ConversationRecord.ID] = []
    ) async throws(InboxError) -> InboxFolder {
        guard let cleaned = InboxFolder.cleanedName(name) else {
            log.warning("Didn't make a folder: its name is empty")
            throw .invalidFolderName
        }
        let folder = InboxFolder(name: cleaned, conversations: Self.unique(conversations))
        changePreferences { $0.add(folder) }
        log.info("Made folder \(redacted: folder.id) of \(folder.conversations.count) conversations")
        await savePreferences()
        return folder
    }

    /// Renames a folder.
    ///
    /// - Throws: ``InboxError/invalidFolderName`` when the name has nothing in it, and
    ///   ``InboxError/folderNotFound`` when there's no such folder.
    public func renameFolder(_ id: InboxFolder.ID, to name: String) async throws(InboxError) {
        guard let cleaned = InboxFolder.cleanedName(name) else {
            log.warning("Didn't rename folder \(redacted: id): the name is empty")
            throw .invalidFolderName
        }
        try requireFolder(id, doing: "rename")
        changePreferences { _ = $0.changeFolder(id) { $0.name = cleaned } }
        log.info("Renamed folder \(redacted: id)")
        await savePreferences()
    }

    /// Removes a folder. Its conversations stay as they are; a list showing it shows all.
    ///
    /// - Throws: ``InboxError/folderNotFound`` when there's no such folder.
    public func removeFolder(_ id: InboxFolder.ID) async throws(InboxError) {
        try requireFolder(id, doing: "remove")
        changePreferences { _ = $0.removeFolder(id) }
        log.info("Removed folder \(redacted: id)")
        await savePreferences()
    }

    /// Adds conversations to the end of a folder. Those in it already keep their places.
    ///
    /// - Throws: ``InboxError/folderNotFound`` when there's no such folder.
    public func addConversations(
        _ ids: [ConversationRecord.ID],
        to folder: InboxFolder.ID
    ) async throws(InboxError) {
        try requireFolder(folder, doing: "add to")
        changePreferences { preferences in
            _ = preferences.changeFolder(folder) { folder in
                folder.conversations = Self.unique(folder.conversations + ids)
            }
        }
        log.info("Added \(ids.count) conversations to folder \(redacted: folder)")
        await savePreferences()
    }

    /// Takes conversations out of a folder. The conversations themselves stay as they are.
    ///
    /// - Throws: ``InboxError/folderNotFound`` when there's no such folder.
    public func removeConversations(
        _ ids: [ConversationRecord.ID],
        from folder: InboxFolder.ID
    ) async throws(InboxError) {
        try requireFolder(folder, doing: "take out of")
        let removed = Set(ids)
        changePreferences { preferences in
            _ = preferences.changeFolder(folder) { $0.conversations.removeAll(where: removed.contains) }
        }
        log.info("Took \(removed.count) conversations out of folder \(redacted: folder)")
        await savePreferences()
    }

    /// Throws ``InboxError/folderNotFound`` when there's no folder `id`.
    private func requireFolder(_ id: InboxFolder.ID, doing action: String) throws(InboxError) {
        guard content.preferences.folders.contains(where: { $0.id == id }) else {
            log.warning("Couldn't \(public: action) folder \(redacted: id): there's no such folder")
            throw .folderNotFound
        }
    }

    /// `ids` in order, each once.
    nonisolated private static func unique(_ ids: [ConversationRecord.ID]) -> [ConversationRecord.ID] {
        var seen: Set<ConversationRecord.ID> = []
        return ids.filter { seen.insert($0).inserted }
    }
}
