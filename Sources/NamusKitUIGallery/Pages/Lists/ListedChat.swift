import Foundation
import NamusKitUI
import SwiftUI

/// A conversation as a list of them keeps it: the conversation itself, as its page last left it, what the person
/// hasn't read in it, and how they keep it in the list. The one owner of each conversation the inbox and the search
/// hold: the page they open changes ``thread`` through a binding, so the row, the next search and the next opening all
/// show what was done in it.
struct ListedChat: Equatable, Identifiable {
    /// The conversation, which the page it opens changes.
    var thread: ChatThread
    /// The first item the person hasn't read; nil where they've read everything.
    private(set) var firstUnread: String?
    /// Whether it's pinned to the top of the list.
    var isPinned = false
    /// Whether its alerts are off.
    var isMuted = false
    /// Whether the person marked it unread with nothing new in it.
    var isMarkedUnread = false
    /// Whether it's kept out of the list, in Archived.
    var isArchived = false

    /// The conversation `chat`, as the list first holds it.
    init(_ chat: SampleChat) {
        thread = ChatThread(chat)
        firstUnread = chat.firstUnread
        isPinned = chat.isPinned
        isMuted = chat.isMuted
        isMarkedUnread = chat.isMarkedUnread
        isArchived = chat.isArchived
    }

    /// The conversation `thread`, unread from `firstUnread`, as a list that keeps no marks of its own shows it, such as
    /// the matches.
    init(_ thread: ChatThread, firstUnread: String?) {
        self.thread = thread
        self.firstUnread = firstUnread
    }

    var id: String {
        thread.subject.id
    }

    /// The items the person hasn't read: those from others from the first unread on.
    var unreadCount: Int {
        SampleChat.unreadCount(of: thread.messages, from: firstUnread)
    }

    /// Whether an unread item answers one of the person's own, as a mention does.
    var mentionsYou: Bool {
        SampleChat.mentionsYou(in: thread.messages, from: firstUnread)
    }

    /// Whether its newest item came after `other`'s; one with no items comes last.
    func isNewer(than other: ListedChat) -> Bool {
        (thread.messages.last?.date ?? .distantPast) > (other.thread.messages.last?.date ?? .distantPast)
    }

    /// Opens the conversation where the person stopped reading, under the line that counts what they hadn't, and
    /// reads it.
    mutating func open() {
        thread.reopen(unreadFrom: firstUnread)
        markRead()
    }

    /// Reads everything in it: nothing unread, nor marked so.
    mutating func markRead() {
        firstUnread = nil
        isMarkedUnread = false
    }

    /// The row of the conversation: its name and picture, its last item, named in a group, its draft, its marks, and
    /// whether someone in it is typing. Given `item`, as a search shows a message it found, the row shows that item in
    /// place of the last, without the draft, the marks or the typing, which are the conversation's and not the item's.
    func summary(showing item: SampleMessage? = nil) -> ThreadSummary {
        var image: ImageReference?
        var presence = Presence.hidden
        var isGroup = false
        switch thread.subject {
        case .person(let contact):
            image = contact.photo
            presence = contact.presence
        case .group:
            isGroup = true
        }
        let isLive = item == nil
        if isLive, thread.typing != nil {
            presence = .composing(.text)
        }
        return ThreadSummary(
            id: id,
            title: thread.subject.title,
            image: image,
            colorSeed: id,
            isGroup: isGroup,
            lastItem: (item ?? thread.messages.last).map { message in
                ThreadSummary.LastItem(
                    kind: message.content.kind,
                    excerpt: message.content.excerpt.map { Text(verbatim: $0) },
                    author: isGroup ? message.author.map { Text(verbatim: SampleChats.contact($0).title) } : nil,
                    date: message.date,
                    status: message.status
                )
            },
            draft: isLive ? draft.map { Text(verbatim: $0) } : nil,
            unreadCount: isLive ? unreadCount : 0,
            isMarkedUnread: isLive && isMarkedUnread,
            mentionsYou: isLive && mentionsYou,
            isMuted: isLive && isMuted,
            isPinned: isLive && isPinned,
            presence: presence
        )
    }

    /// What the person started writing and left: the field's words, though not while they change one of their own
    /// items, whose words aren't a new message; nil for nothing but spaces.
    private var draft: String? {
        if case .editing = thread.composing {
            return nil
        }
        let words = thread.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? nil : words
    }
}
