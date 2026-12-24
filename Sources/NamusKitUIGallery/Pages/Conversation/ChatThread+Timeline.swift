import Foundation
import NamusKitUI
import SwiftUI

/// What the conversation's page shows of it: its timeline's rows, where it opens, its phase, the send button's mode,
/// who's named where, quotes, each row's entry, with its offer's card from ChatThread+Offers.swift, and its photos and
/// videos full screen.
extension ChatThread {
    /// The timeline's rows, oldest first, with the days in `calendar`: the conversation's notes, each day over its
    /// items, the unread divider over the first unread item, and each item at its place in its run.
    func rows(in calendar: Calendar) -> [ChatRow] {
        var rows = notes.enumerated().map { index, note in
            ChatRow(id: "notice-\(index)", kind: .notice(note.words, systemImage: note.systemImage))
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

    /// How many items from others the person hadn't read as they opened it, counted as the inbox's row counts them.
    var unreadCount: Int {
        SampleChat.unreadCount(of: messages, from: firstUnread)
    }

    /// What the page shows: the items, its empty state with none, or the load's phase.
    var phase: ContentPhase {
        loadPhase.shown(isEmpty: messages.isEmpty)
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
        guard case .person(let contact) = party else { return false }
        return !contact.isSaved
    }

    /// The name of who's writing now; nil while nobody is.
    var typistName: String? {
        typing.map { contact($0).title }
    }

    /// The line under a group's name: who's in it, the person last; nil with one person.
    var subtitle: String? {
        guard case .group(let group) = party else { return nil }
        return (group.members.map { contact($0).title } + ["You"]).joined(separator: ", ")
    }

    /// The person with the identifier `id`: who the conversation is with, where it's them, else one of the people the
    /// person using the app writes to.
    func contact(_ id: String) -> SampleContact {
        if case .person(let contact) = party, contact.id == id {
            return contact
        }
        return SampleChats.contact(id)
    }

    /// Who wrote the item `id`, named over it: someone else, in a group; nil for the person's own and with one person.
    func author(of id: String) -> SampleContact? {
        guard case .group = party, let author = messages.first(where: { $0.id == id })?.author else { return nil }
        return contact(author)
    }

    /// The quote of the item `id`: what it answers from outside the conversation, as it was given; or who wrote it,
    /// "You" for the person, and what it was; unavailable once it's gone.
    func quote(of id: String) -> QuoteSummary {
        if let outside = outsideItems[id] {
            return outside
        }
        guard let message = messages.first(where: { $0.id == id }) else {
            let author = removedAuthors[id] ?? nil
            return QuoteSummary(author: name(of: author), colorSeed: author ?? "", content: .unavailable)
        }
        return QuoteSummary(
            author: name(of: message.author),
            colorSeed: message.author ?? "",
            content: .available(
                kind: message.content.kind,
                excerpt: message.content.excerpt.map { Text(verbatim: $0) },
                thumbnail: Self.thumbnail(of: message.content)
            )
        )
    }

    /// What a quote bar of the item `id` says the next item does with it: comments on what's from outside the
    /// conversation, and answers the rest.
    func quoteKind(of id: String) -> QuoteBar.Kind {
        outsideItems[id] == nil ? .reply : .comment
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
            offer: offer(of: message),
            canEdit: Self.canEdit(message),
            canRetry: canRetry(message),
            isSelecting: isSelecting,
            isSelected: selection.contains(message.id)
        )
    }

    /// Whether the person may change the words of `message`: their own, in words alone.
    static func canEdit(_ message: SampleMessage) -> Bool {
        guard message.isMine, case .text = message.content else { return false }
        return true
    }

    /// Whether the person may send `message` again: it failed to send, and it isn't an offer in a conversation with one
    /// person. That offer reached no one, so it made no offer, and the person makes it again; in a group it may have
    /// reached some members, and sending it again goes to those it missed.
    func canRetry(_ message: SampleMessage) -> Bool {
        guard message.status == .failed else { return false }
        if case .offer = message.content {
            return subject.isGroup
        }
        return true
    }

    /// Every photo and video the conversation holds, oldest first, each with who sent it named as the conversation
    /// names them: "You" for the person.
    var mediaItems: [ChatMediaItem] {
        messages.flatMap { message in
            ChatMediaItem.items(in: message, sender: message.author.map { contact($0).title } ?? "You")
        }
    }

    /// The notes a conversation with `party` opens with: a group's making, or that a conversation with one person is
    /// private.
    static func notes(for party: SampleChatParty) -> [ChatNote] {
        switch party {
        case .group(let group):
            let maker = group.members.first.map { SampleChats.contact($0).title } ?? "Someone"
            return [
                ChatNote(words: "\(maker) created this group", systemImage: "person.3"),
                ChatNote(words: "\(maker) added you", systemImage: "person.badge.plus")
            ]
        case .person:
            let words = "Messages and calls in this chat are end-to-end encrypted"
            return [ChatNote(words: words, systemImage: "lock.fill")]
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
    private func name(of author: String?) -> Text {
        Text(verbatim: author.map { contact($0).title } ?? "You")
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
