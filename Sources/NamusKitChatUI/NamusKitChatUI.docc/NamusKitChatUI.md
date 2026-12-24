# ``NamusKitChatUI``

The brain of a conversation screen, for any app with chat: a messenger, a seller chat in a shopping app, a match's
chat in a dating app. It connects the app's conversations, in its own identifiers, to NamusKitUI's conversation views.

## Overview

The kit draws nothing: every view lives in NamusKitUI. It turns a conversation's messages into the plain values those
views take, and carries out what they ask.

- **Values.** A ``TimelineItem`` for each message, each day's start and the unread line. A message's
  ``MessageItem`` holds what its bubble draws: its run position, its author where a group names them, its words, its
  ``AttachmentItem``s, the card of an offer's step for NamusKitUI's `OfferCard`, a part the app defines with its words
  as the fallback, the quote of the message it replies to, its `DeliveryStatus`, its reactions as `ReactionSummary`
  tallies, and whether it was edited or deleted. The adapters behind them are pure: `ContentKind(message, media:)`,
  `QuoteSummary(message, author:)`, `ReactionSummary.summaries(of:you:)`, and ``OfferProgress``, which folds a
  conversation's offer steps into whose turn it is and how each offer ended.
- **Policies.** A ``RunPolicy`` says when messages from one author run together, and a ``MessageActionPolicy`` which
  ``MessageAction``s a message allows: edits for 15 minutes once a message has left the device, unless it has a part
  or an offer's step, deletion for everyone of the person's own, and nothing that would answer a stranger in a
  request, unless the app allows it. An offer policy, a closure the app gives the model, narrows the answers an offer
  allows to the app's own rules.
- **The model.** A ``ConversationModel`` reads the conversation through a ``ConversationService``, pages older
  messages, follows changes, keeps the composer's draft, reply and edit, sends, resends, reacts, deletes, marks read,
  makes and answers offers, and shows who's typing, timing them out on an injected clock, as it does offers that
  lapse.

The app's service hands over each conversation as a ``ConversationRecord`` and each message as a ``MessageRecord``,
named by the app's own identifiers: people by NamusKitCore's `PersonID`, and files by reference. The app knows names,
pictures and media descriptions, and hands them over through a ``PeopleDirectory`` and, when it keeps NamusKitMedia's
descriptions, a ``MediaDirectory``.

Give the model the app's NamusKitCore `Log` to see what happens: it writes every action, what it decided and what
failed under "chat-ui.conversation". Conversations, messages and people appear only as redacted identifiers, never with
a message's words, a reaction, a name, a file or its reference. Values, adapters and policies write nothing; the
model writes what they decide.

## Getting started

Make a ``ConversationService`` over wherever the app keeps its conversations, a directory of the people the app
knows, and a model for the conversation; start it as the screen appears, and stop it as it goes:

```swift
import NamusKitChatUI
import NamusKitCore
import SwiftUI

struct People: PeopleDirectory {
    var you: PersonID
    var names: [PersonID: String]

    func author(_ person: PersonID) -> AuthorSummary {
        let name = person == you ? String(localized: "You") : names[person, default: String(localized: "Someone")]
        return AuthorSummary(id: person, name: name)
    }
}

struct ConversationScreen: View {
    @State private var model: ConversationModel

    init(chat: ConversationRecord.ID, conversations: some ConversationService, people: People, log: Log) {
        _model = State(initialValue: ConversationModel(
            conversationID: chat,
            service: conversations,
            people: people,
            log: log
        ))
    }

    var body: some View {
        // NamusKitUI's conversation views take these values; plain text stands in for them here.
        List(model.timeline) { item in
            switch item {
            case .message(let message): Text(verbatim: message.text)
            case .day(let day): Text(day, format: .dateTime.day().month())
            case .unreadDivider(let count): Text("\(count) unread messages")
            }
        }
        .task { await model.start() }
        .onDisappear { model.stop() }
    }
}
```

As messages come into view, call ``ConversationModel/markRead(through:)``; as the person scrolls to the top,
``ConversationModel/loadOlderMessages()``. Bind the composer to ``ConversationModel/draft``, enable its send button
by ``ConversationModel/canSend``, and send with ``ConversationModel/send()``; send a part the app defines, such as a
shared item, with ``ConversationModel/send(_:text:)``. When the app's transport hears someone typing, pass it to
``ConversationModel/updateComposing(_:by:)`` with the `PersonID` their messages name. For offers, quick replies and
the thing a conversation is about, see <doc:AConversationAboutAThing>.

## Your own backend

The kit needs no messaging kit and no keys. An app with a server of its own, or any other store of its
conversations, puts it behind a ``ConversationService`` in the identifiers it already uses:

- a person is NamusKitCore's `PersonID`, holding the app's text for them;
- a conversation is a ``ConversationRecord/ID``, and what it's about, such as an item for sale, a
  ``ConversationRecord/Subject``;
- a message is a ``MessageRecord/Key``: its conversation, its author and its ``MessageRecord/ID``, so two people who
  pick one identifier keep two messages.

Each takes any text but the empty one; a subject, which travels with the conversation's messages, takes 1 to 128 bytes
of UTF-8. Map what the server sends to records in one place, and make each requirement a call to the server:

```swift
import Foundation
import NamusKitChatUI
import NamusKitCore

/// A message as the app's server sends it.
struct ServerMessage: Decodable {
    var id: String
    var chatID: String
    var senderID: String
    var text: String
    var sentDate: Date
}

extension MessageRecord {
    /// The record of a message from the server; nil when one of its identifiers is empty.
    init?(_ message: ServerMessage, you: PersonID) {
        guard let chat = ConversationRecord.ID(rawValue: message.chatID),
              let author = PersonID(rawValue: message.senderID),
              let id = MessageRecord.ID(rawValue: message.id)
        else { return nil }
        self.init(
            key: Key(conversationID: chat, author: author, id: id),
            direction: author == you ? .outgoing : .incoming,
            sentDate: message.sentDate,
            body: Body(text: message.text)
        )
    }
}

struct ServerConversations: ConversationService {
    var server: ChatServer  // The app's own client for its API.
    var you: PersonID

    func loadMessages(
        in conversationID: ConversationRecord.ID,
        before message: MessageRecord.Key?,
        limit: Int
    ) async throws -> [MessageRecord] {
        try await server.messages(in: conversationID.rawValue, before: message?.id.rawValue, limit: limit)
            .compactMap { MessageRecord($0, you: you) }
    }

    // The other requirements call the server the same way.
}
```

- **Changes.** ``ConversationService/updates(in:)`` reports every change, those the service's own calls make included,
  in the order they happen: the model shows what the stream reports, not what a call returns.
- **Keys.** Look a message up by its whole key, never by its identifier alone, so an action never reaches another
  author's message with the same identifier.
- **Dates.** A server that orders messages as it receives them gives that time as the record's `historyDate`, which
  places the message; the bubble shows its `sentDate`, the sender's own time.
- **New messages.** A message made on this device can take a random identifier, `MessageRecord.ID()`; a server that
  names messages itself reports each one under its own name.
- **Errors.** What a call throws reaches the screen as it is, in ``ConversationFailure/error``, so the service throws
  the app's own errors.

An app that keeps its conversations with NamusKitMessaging doesn't write a service: NamusKitChatMessaging puts the
messenger behind this one.

## Topics

### Essentials

- <doc:AConversationAboutAThing>

### The model

- ``ConversationModel``
- ``ConversationService``
- ``ConversationFailure``
- ``ConversationError``

### Records

- ``ConversationRecord``
- ``MessageRecord``

### What the app knows

- ``PeopleDirectory``
- ``MediaDirectory``
- ``AuthorSummary``

### The timeline

- ``TimelineItem``
- ``MessageItem``
- ``AttachmentItem``

### The composer

- ``ComposerMode``
- ``ComposingAuthor``

### Policies

- ``RunPolicy``
- ``MessageActionPolicy``
- ``MessageAction``

### Offers

- ``OfferProgress``
