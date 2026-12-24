import Foundation
import NamusKitChatUI

/// A folder the person made of some of their conversations, such as "Family" or "Work": a filter of their own, shown
/// after the standard ones.
///
/// An ``InboxModel`` makes, renames and removes folders, and keeps them on the device with the person's pins. A
/// conversation can be in any number of folders; removing a folder leaves its conversations as they are, and removing
/// a conversation takes it out of every folder.
///
/// ```swift
/// let family = try await inbox.createFolder(named: "Family", with: [mum.id, sister.id])
/// inbox.filter = .folder(family.id)
/// ```
public struct InboxFolder: Sendable, Hashable, Identifiable {
    /// The most characters a folder's name keeps; a longer name is cut.
    public static let maximumNameLength = 40

    /// The folder's identifier, made when the folder is. The kit's logs write it only redacted.
    public let id: UUID
    /// The folder's name, as the person typed it, trimmed. The kit's logs never write it.
    public var name: String
    /// The conversations in the folder, in the order they were added.
    public var conversations: [ConversationRecord.ID]

    /// Creates a folder, for SwiftUI previews and tests; an ``InboxModel`` makes the person's own.
    ///
    /// - Parameters:
    ///   - id: The folder's identifier; a new one by default.
    ///   - name: The folder's name.
    ///   - conversations: The conversations in it; none by default.
    public init(id: UUID = UUID(), name: String, conversations: [ConversationRecord.ID] = []) {
        self.id = id
        self.name = name
        self.conversations = conversations
    }

    /// `name` with the spaces and line breaks around it trimmed and runs of them inside it made one space, cut to
    /// ``maximumNameLength`` characters; nil when nothing is left.
    static func cleanedName(_ name: String) -> String? {
        let words = name.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
        let joined = words.joined(separator: " ")
        guard !joined.isEmpty else { return nil }
        return String(joined.prefix(maximumNameLength))
    }
}
