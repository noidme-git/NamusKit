import SwiftUI

/// What a row in a list of conversations shows: who it's with, what was checked about them and their status, what
/// it's about where it's about something, the last item, how many are unread, and whether the person is around.
///
/// The app makes one for each conversation, and makes a new one when anything in it changes, presence and
/// composing included: each row takes its own plain value, so one person typing redraws one row, not the list. With
/// NamusKitMessaging, a `ConversationSummary` gives the title (its conversation's title, or the other person's name),
/// the ``unreadCount``, ``isMuted``, and the ``lastItem`` from its last message: its kind, words and sent date, and,
/// for the person's own message, its `deliveryState` as a ``DeliveryStatus``.
///
/// ```swift
/// ThreadSummary(
///     id: conversation.id,
///     title: contact.name,
///     image: ImageReference(id: contact.photoID),
///     lastItem: .init(kind: .text, excerpt: Text(verbatim: last.text), date: last.sentDate, status: .read),
///     unreadCount: 2,
///     presence: .composing(.text)
/// )
/// ```
public struct ThreadSummary: Sendable, Equatable, Identifiable {
    /// The last item in a conversation, as its row shows it.
    public struct LastItem: Sendable, Equatable {
        /// What kind of item it is, for its icon and word, such as "Photo".
        public var kind: ContentKind
        /// A short part of its words, or its caption; nil for none.
        public var excerpt: Text?
        /// Who wrote it, where the row names them: "You", or a member of a group; nil to name no one.
        public var author: Text?
        /// When it was sent.
        public var date: Date
        /// How far it has got, for an item the person viewing sent; nil for anyone else's.
        public var status: DeliveryStatus?

        /// Creates a conversation's last item.
        ///
        /// - Parameters:
        ///   - kind: What kind of item it is; words by default.
        ///   - excerpt: A short part of its words; none by default.
        ///   - author: Who wrote it, where the row names them; no one by default.
        ///   - date: When it was sent.
        ///   - status: How far it has got, for the person's own item; none by default.
        public init(
            kind: ContentKind = .text,
            excerpt: Text? = nil,
            author: Text? = nil,
            date: Date,
            status: DeliveryStatus? = nil
        ) {
            self.kind = kind
            self.excerpt = excerpt
            self.author = author
            self.date = date
            self.status = status
        }
    }

    /// What a conversation is about, where it's about something and not only with someone: a listing, a booking, an
    /// order or a job, in the app's words. Its row shows the subject's photo with the other person's avatar on its
    /// corner, and its title and price on a line under the name. The app keeps what the subject is and which
    /// conversations are about it; the row only shows it. Give its photo no `accessibilityLabel` unless the photo says
    /// more than the title, which VoiceOver reads already.
    ///
    /// ```swift
    /// ThreadSummary.Subject(
    ///     Text(verbatim: listing.title),
    ///     image: ImageReference(id: listing.photoID),
    ///     price: listing.pricing
    /// )
    /// ```
    public struct Subject: Sendable, Equatable {
        /// What the conversation is about, in the app's words.
        public var title: Text
        /// Its photo, loaded by the app's image loader; nil shows the person's avatar alone.
        public var image: ImageReference?
        /// What it costs, shown after the title, which is cut short first; nil for none.
        public var price: Pricing?

        /// Creates what a conversation is about.
        ///
        /// - Parameters:
        ///   - title: What the conversation is about, in the app's words.
        ///   - image: Its photo; none by default, which shows the person's avatar alone.
        ///   - price: What it costs: one price, a range or a price per period; none by default.
        public init(_ title: Text, image: ImageReference? = nil, price: Pricing? = nil) {
            self.title = title
            self.image = image
            self.price = price
        }
    }

    /// The conversation's identifier. The kit's logs write it only redacted.
    public var id: String
    /// The conversation's name: the other person's, or the group's. A `String`, not a `Text`, since the kit makes
    /// initials from it where there's no picture.
    public var title: String
    /// The person's or the group's picture; nil to show initials.
    public var image: ImageReference?
    /// What picks the avatar's colour, as for an ``Avatar``. The kit's logs never write it.
    public var colorSeed: String
    /// Whether the conversation is a group's.
    public var isGroup: Bool
    /// What the app says was checked about the other person, such as their phone, each kind shown once after the name
    /// as a mark without words, in the order given. Empty, the default, shows none: the kit claims nothing itself.
    public var verifications: [VerificationKind]
    /// One status the app shows after the name and its checks, such as "Top rated"; nil, the default, for none.
    public var highlight: Highlight?
    /// What the conversation is about, where it's about something; nil, the default, for one only with someone.
    public var subject: Subject?
    /// The last item in the conversation; nil while there's none.
    public var lastItem: LastItem?
    /// Words the person started writing and hasn't sent, shown in place of the last item; nil for none.
    public var draft: Text?
    /// How many items the person hasn't read.
    public var unreadCount: Int
    /// Whether the person marked the conversation unread, which shows even with nothing unread.
    public var isMarkedUnread: Bool
    /// Whether an unread item mentions the person.
    public var mentionsYou: Bool
    /// Whether the person muted the conversation: its count shows in neutral colours.
    public var isMuted: Bool
    /// Whether the person pinned the conversation to the top.
    public var isPinned: Bool
    /// Whether the other person is around. In a group, the app passes ``Presence/composing(_:)`` while a member is
    /// composing, which the row shows in words, and nothing else: a group's picture never shows a presence.
    public var presence: Presence

    /// Creates a conversation's summary.
    ///
    /// - Parameters:
    ///   - id: The conversation's identifier.
    ///   - title: The conversation's name.
    ///   - image: The person's or the group's picture; none by default.
    ///   - colorSeed: What picks the avatar's colour; the identifier by default.
    ///   - isGroup: Whether the conversation is a group's; false by default.
    ///   - verifications: What the app says was checked about the other person, each shown once after the name;
    ///     none by default.
    ///   - highlight: One status shown after the name and its checks, such as "Top rated"; none by default.
    ///   - subject: What the conversation is about, such as a listing; none by default.
    ///   - lastItem: The last item in the conversation; none by default.
    ///   - draft: Words the person started writing; none by default.
    ///   - unreadCount: How many items the person hasn't read; none by default.
    ///   - isMarkedUnread: Whether the person marked it unread; false by default.
    ///   - mentionsYou: Whether an unread item mentions the person; false by default.
    ///   - isMuted: Whether the person muted it; false by default.
    ///   - isPinned: Whether the person pinned it; false by default.
    ///   - presence: Whether the other person is around; nothing shown by default.
    public init(
        id: String,
        title: String,
        image: ImageReference? = nil,
        colorSeed: String? = nil,
        isGroup: Bool = false,
        verifications: [VerificationKind] = [],
        highlight: Highlight? = nil,
        subject: Subject? = nil,
        lastItem: LastItem? = nil,
        draft: Text? = nil,
        unreadCount: Int = 0,
        isMarkedUnread: Bool = false,
        mentionsYou: Bool = false,
        isMuted: Bool = false,
        isPinned: Bool = false,
        presence: Presence = .hidden
    ) {
        self.id = id
        self.title = title
        self.image = image
        self.colorSeed = colorSeed ?? id
        self.isGroup = isGroup
        self.verifications = verifications
        self.highlight = highlight
        self.subject = subject
        self.lastItem = lastItem
        self.draft = draft
        self.unreadCount = unreadCount
        self.isMarkedUnread = isMarkedUnread
        self.mentionsYou = mentionsYou
        self.isMuted = isMuted
        self.isPinned = isPinned
        self.presence = presence
    }

    /// The unread count the views show: never below zero.
    var shownUnreadCount: Int {
        max(unreadCount, 0)
    }

    /// Whether the row reads as unread: something is unread, or the person marked it so.
    var isUnread: Bool {
        shownUnreadCount > 0 || isMarkedUnread
    }

    /// The presence the picture shows: the other person's, with its dot while they're online or composing; none for a
    /// group, which is never online itself, so a member composing shows only in words on the row's second line.
    var avatarPresence: Presence {
        isGroup ? .hidden : presence
    }
}
