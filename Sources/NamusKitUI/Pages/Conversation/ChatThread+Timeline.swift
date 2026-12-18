import Foundation
import SwiftUI

/// What the conversation's page shows of it: its timeline's rows, where it opens, its phase, the send button's mode,
/// who's named where, quotes, and each row's entry.
extension ChatThread {
    /// The timeline's rows, oldest first, with the days in `calendar`: the conversation's notes, each day over its
    /// items, the unread divider over the first unread item, and each item at its place in its run.
    func rows(in calendar: Calendar) -> [ChatRow] {
        var rows = notices.enumerated().map { index, notice in
            ChatRow(id: "notice-\(index)", kind: .notice(notice.words, systemImage: notice.systemImage))
        }
        var day: Date?
        for message in messages {
            let start = calendar.startOfDay(for: message.date)
            if start != day {
                day = start
                rows.append(ChatRow(id: "day-\(Int(start.timeIntervalSinceReferenceDate))", kind: .day(start)))
            }
            if message.id == firstUnread, unreadCount > 0 {
                rows.append(ChatRow(id: Self.unreadRow, kind: .unread(unreadCount)))
            }
            rows.append(ChatRow(id: message.id, kind: .message(message, run: .alone)))
        }
        return rows.indices.map { index in
            guard case .message(let message, _) = rows[index].kind else { return rows[index] }
            let run = RunPosition(
                continuesPrevious: Self.message(at: index - 1, in: rows).map { Self.runs($0, into: message) } ?? false,
                continuesNext: Self.message(at: index + 1, in: rows).map { Self.runs(message, into: $0) } ?? false
            )
            return ChatRow(id: message.id, kind: .message(message, run: run))
        }
    }

    /// The row the timeline opens at: the unread divider while anything is unread; nil to open at the newest.
    var opening: String? {
        unreadCount > 0 ? Self.unreadRow : nil
    }

    /// How many items from others the person hadn't read as they opened it.
    var unreadCount: Int {
        guard let firstUnread, let start = messages.firstIndex(where: { $0.id == firstUnread }) else { return 0 }
        return messages[start...].filter { !$0.isMine }.count
    }

    /// What the page shows: the items, its empty state with none, or the load's phase.
    var phase: ContentPhase {
        switch loadPhase {
        case .loaded, .offline: messages.isEmpty ? .empty : loadPhase
        case .loading, .empty, .failed: loadPhase
        }
    }

    /// What the send button does: record with nothing written, send words, save an edit.
    var sendMode: SendButton.Mode {
        if case .editing = composing {
            return .save
        }
        return draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .record : .send
    }

    /// Why the person can't write here, in the composer's place; nil while they can.
    var readOnlyReason: String? {
        isReadOnly ? "Only admins can send messages to this group" : nil
    }

    /// Whether it's with someone who isn't in the person's contacts.
    var isStranger: Bool {
        guard case .person(let contact) = subject else { return false }
        return !contact.isSaved
    }

    /// The name of who's writing now; nil while nobody is.
    var typistName: String? {
        typing.map { SampleChats.contact($0).title }
    }

    /// The line under a group's name: who's in it, the person last; nil with one person.
    var subtitle: String? {
        guard case .group(let group) = subject else { return nil }
        return (group.members.map { SampleChats.contact($0).title } + ["You"]).joined(separator: ", ")
    }

    /// Who wrote the item `id`, named over it: someone else, in a group; nil for the person's own and with one person.
    func author(of id: String) -> SampleContact? {
        guard case .group = subject, let author = messages.first(where: { $0.id == id })?.author else { return nil }
        return SampleChats.contact(author)
    }

    /// The quote of the item `id`: who wrote it, "You" for the person, and what it was; unavailable once it's gone.
    func quote(of id: String) -> QuoteSummary {
        guard let message = messages.first(where: { $0.id == id }) else {
            let author = removedAuthors[id] ?? nil
            return QuoteSummary(author: Self.name(of: author), colorSeed: author ?? "", content: .unavailable)
        }
        return QuoteSummary(
            author: Self.name(of: message.author),
            colorSeed: message.author ?? "",
            content: .available(
                kind: message.content.kind,
                excerpt: message.content.excerpt.map { Text(verbatim: $0) },
                thumbnail: Self.thumbnail(of: message.content)
            )
        )
    }

    /// The player of the voice message `id`.
    func voice(_ id: String) -> ChatVoice {
        voices[id] ?? ChatVoice()
    }

    /// What the row of `message`, at `run`, draws.
    func entry(for message: SampleMessage, run: RunPosition) -> ChatEntry {
        ChatEntry(
            message: message,
            run: run,
            author: author(of: message.id),
            quote: message.replyTo.map(quote(of:)),
            voice: voice(message.id),
            canEdit: Self.canEdit(message),
            isSelecting: isSelecting,
            isSelected: selection.contains(message.id)
        )
    }

    /// The conversation's notes over its items: a group's making, or that a conversation with one person is private.
    private var notices: [(words: String, systemImage: String)] {
        switch subject {
        case .group(let group):
            let maker = group.members.first.map { SampleChats.contact($0).title } ?? "Someone"
            return [("\(maker) created this group", "person.3"), ("\(maker) added you", "person.badge.plus")]
        case .person:
            return [("Messages and calls in this chat are end-to-end encrypted", "lock.fill")]
        }
    }

    /// The item in the row at `index`, where there's a row there and it's an item.
    private static func message(at index: Int, in rows: [ChatRow]) -> SampleMessage? {
        guard rows.indices.contains(index), case .message(let message, _) = rows[index].kind else { return nil }
        return message
    }

    /// Whether `later` goes on the run `earlier` is in: one author, a few minutes apart.
    private static func runs(_ earlier: SampleMessage, into later: SampleMessage) -> Bool {
        earlier.author == later.author && later.date.timeIntervalSince(earlier.date) < runGap
    }

    /// An author's name as a quote shows it: theirs, or "You" for the person.
    private static func name(of author: String?) -> Text {
        Text(verbatim: author.map { SampleChats.contact($0).title } ?? "You")
    }

    /// The picture a quote shows beside an item's words.
    private static func thumbnail(of content: SampleMessageContent) -> ImageReference? {
        switch content {
        case .photo(let image), .video(let image, _, _): ImageReference(id: image)
        case .album(let images): images.first.map { ImageReference(id: $0) }
        default: nil
        }
    }
}
