import Foundation
import NamusKitUI
import SwiftUI

/// One of the made-up people on the messenger's pages: someone the person using the app writes to and calls.
struct SampleContact: Sendable, Equatable, Identifiable {
    /// Their identifier: opaque, so it says nothing about them even before a log redacts it.
    let id: String
    /// Their first name.
    let name: String
    /// The line they show under their name, in their own words.
    let about: String
    /// Whether they're around, as they let others see it.
    var presence = Presence.hidden
    /// Whether they have a photo on their profile.
    var hasPhoto = true
    /// Whether the person using the app keeps them in their contacts; a stranger shows by their number.
    var isSaved = true

    /// Their phone number: the samples' number that ends in their identifier's digits, such as "+44 7700 900101" for
    /// "c101".
    var phone: String {
        SamplePhoneNumber.full(Int(id.suffix(3)) ?? 0)
    }

    /// What the person using the app sees them as: their name, or their number where they aren't in the contacts.
    var title: String {
        isSaved ? name : phone
    }

    /// Their profile photo, where they have one.
    var photo: ImageReference? {
        hasPhoto ? ImageReference(id: "\(id)-photo") : nil
    }
}

/// One of the made-up groups on the messenger's pages: its name, what it's for, and who's in it.
struct SampleGroup: Sendable, Equatable, Identifiable {
    /// The group's identifier.
    let id: String
    /// Its name.
    let name: String
    /// What it's for, in its admins' words.
    let about: String
    /// Its members besides the person using the app, in the order they joined.
    let members: [String]
    /// Its admins, who alone may write where the group is read only.
    let admins: Set<String>
}

/// What a conversation is with: one person, or a group.
enum SampleChatParty: Sendable, Equatable {
    case person(SampleContact)
    case group(SampleGroup)

    /// The person's title or the group's name.
    var title: String {
        switch self {
        case .person(let contact): contact.title
        case .group(let group): group.name
        }
    }

    /// Whether it's a group.
    var isGroup: Bool {
        if case .group = self {
            return true
        }
        return false
    }

    /// The identifier that picks the conversation's colour and names it.
    var id: String {
        switch self {
        case .person(let contact): contact.id
        case .group(let group): group.id
        }
    }
}

/// One of the made-up conversations: who it's with, its items oldest first, and how the person using the app keeps
/// it. The inbox and the search start from it, each keeping the conversation from then on as a ``ListedChat``, and the
/// info page reads it, so they agree.
struct SampleChat: Sendable, Equatable, Identifiable {
    /// Who it's with.
    let party: SampleChatParty
    /// Its items, oldest first.
    var messages: [SampleMessage]
    /// The first item the person using the app hasn't read; nil where they've read everything.
    var firstUnread: String?
    /// Who's writing to it now; nil while nobody is.
    var typing: String?
    /// What the person using the app started writing and left; nil for nothing.
    var draft: String?
    /// Whether it's pinned to the top of the inbox.
    var isPinned = false
    /// Whether its alerts are off.
    var isMuted = false
    /// Whether the person using the app marked it unread with nothing new in it.
    var isMarkedUnread = false
    /// Whether it's kept out of the inbox, in Archived.
    var isArchived = false
    /// Whether only its admins may write to it.
    var isReadOnly = false

    var id: String {
        party.id
    }

    /// How many of `messages` the person using the app hasn't read: those from others from `firstUnread` on. The one
    /// count a list's row and the conversation's unread line both show.
    static func unreadCount(of messages: [SampleMessage], from firstUnread: String?) -> Int {
        unread(in: messages, from: firstUnread).filter { !$0.isMine }.count
    }

    /// Whether an item of `messages` the person using the app hasn't read, from `firstUnread` on, answers one of their
    /// own, as a mention does.
    static func mentionsYou(in messages: [SampleMessage], from firstUnread: String?) -> Bool {
        unread(in: messages, from: firstUnread).contains { message in
            guard let quoted = message.replyTo else { return false }
            return messages.first { $0.id == quoted }?.isMine == true
        }
    }

    /// The items of `messages` from `firstUnread` on; none where it's nil or not among them.
    private static func unread(in messages: [SampleMessage], from firstUnread: String?) -> ArraySlice<SampleMessage> {
        guard let firstUnread, let start = messages.firstIndex(where: { $0.id == firstUnread }) else { return [] }
        return messages[start...]
    }
}

/// One item of a made-up conversation: who wrote it and when, what it holds, how far it got, and what came of it.
struct SampleMessage: Sendable, Equatable, Identifiable {
    /// The item's identifier.
    let id: String
    /// Who wrote it: a contact's identifier, or nil for the person using the app.
    let author: String?
    /// When it was sent.
    let date: Date
    /// What it holds.
    var content: SampleMessageContent
    /// How far it got, for what the person using the app sent; nil for anyone else's.
    var status: DeliveryStatus?
    /// The marks beside its time.
    var flags: TimestampLine.Flags = []
    /// How often it was forwarded; nil for one written here.
    var forwarding: BubbleForwarding?
    /// The item it answers; nil for none.
    var replyTo: String?
    /// The reactions to it.
    var reactions: [ReactionSummary] = []

    /// Whether the person using the app wrote it.
    var isMine: Bool {
        author == nil
    }
}

/// What a made-up item holds: words, a picture, a clip, a file, a place, a person, a poll or an offer.
enum SampleMessageContent: Sendable, Equatable {
    /// Words.
    case text(String)
    /// Words with a web address in them, and the preview of the page it leads to.
    case link(String, SampleLink)
    /// A photo, by its image's identifier.
    case photo(String)
    /// A photo that can be seen once, by its image's identifier, opened or not yet.
    case viewOncePhoto(String, isOpened: Bool)
    /// A video, by its image's identifier, its length and how far it has arrived.
    case video(String, length: Duration, transfer: TransferState)
    /// Photos sent together, by their images' identifiers.
    case album([String])
    /// A voice message of a length.
    case voice(length: Duration)
    /// A document: its name, what it is and how far it has arrived.
    case document(name: String, detail: String, transfer: TransferState)
    /// A place, once.
    case place(name: String, address: String)
    /// Where someone is, shared live until a time.
    case liveLocation(until: Date, updated: Date)
    /// Someone's contact details, by their identifier.
    case contact(String)
    /// A poll.
    case poll(SamplePoll)
    /// A step of an offer for something on sale: making it, countering it, or answering it.
    case offer(SampleOfferStep)

    /// The kind of content, as a quote of it and a list's row name it.
    var kind: ContentKind {
        switch self {
        case .text, .link, .offer: .text
        case .photo, .viewOncePhoto, .album: .photo
        case .video(_, let length, _): .video(length)
        case .voice(let length): .voice(length)
        case .document: .document
        case .place: .location
        case .liveLocation: .liveLocation
        case .contact: .contact
        case .poll: .poll
        }
    }

    /// It with its download at `transfer`, for a video or a document; anything else as it is.
    func transferring(_ transfer: TransferState) -> SampleMessageContent {
        switch self {
        case .video(let image, let length, _): .video(image, length: length, transfer: transfer)
        case .document(let name, let detail, _): .document(name: name, detail: detail, transfer: transfer)
        default: self
        }
    }

    /// The words a quote of it and a list's row show of it, an offer's step the text it's sent with; nil where its
    /// kind says enough.
    var excerpt: String? {
        switch self {
        case .text(let words), .link(let words, _): words
        case .offer(let step): step.text
        case .document(let name, _, _): name
        case .place(let name, _): name
        case .contact(let id): SampleChats.contact(id).title
        case .poll(let poll): poll.question
        case .photo, .viewOncePhoto, .video, .album, .voice, .liveLocation: nil
        }
    }
}

/// The page a link in an item leads to, as its preview shows it.
struct SampleLink: Sendable, Equatable {
    /// The web address, as it's written in the item.
    let address: String
    /// The page's title.
    let title: String
    /// A line about the page.
    let detail: String

    /// The preview, where the address is one the kit opens.
    var summary: LinkSummary? {
        URL(string: address).flatMap(LinkDestination.init(url:)).map { destination in
            LinkSummary(
                destination: destination,
                title: Text(verbatim: title),
                detail: Text(verbatim: detail),
                image: ImageReference(id: "link-preview")
            )
        }
    }
}

/// A made-up poll: its question, its options with their votes, and whether people may choose more than one.
struct SamplePoll: Sendable, Equatable {
    /// One of a poll's options.
    struct Option: Sendable, Equatable, Identifiable {
        /// The option's identifier.
        let id: String
        /// Its words.
        let title: String
        /// How many chose it.
        var votes: Int
        /// Whether the person using the app chose it.
        var isChosen = false
    }

    /// What it asks.
    let question: String
    /// Its options, in the asker's order.
    var options: [Option]

    /// How many votes it has.
    var total: Int {
        options.reduce(0) { $0 + $1.votes }
    }

    /// Chooses the option `id` for the person using the app, in place of the one they chose; choosing the one they
    /// chose takes their vote back.
    mutating func vote(for id: String) {
        guard let index = options.firstIndex(where: { $0.id == id }) else { return }
        let wasChosen = options[index].isChosen
        for other in options.indices where options[other].isChosen {
            options[other].isChosen = false
            options[other].votes -= 1
        }
        if !wasChosen {
            options[index].isChosen = true
            options[index].votes += 1
        }
    }
}
