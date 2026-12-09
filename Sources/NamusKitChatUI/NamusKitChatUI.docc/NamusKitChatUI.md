# ``NamusKitChatUI``

The brain of a conversation screen, for any app with chat: a messenger, a seller chat in a shopping app, a match's
chat in a dating app. It connects NamusKitMessaging and NamusKitMedia to NamusKitUI's conversation views.

## Overview

The kit draws nothing: every view lives in NamusKitUI. It turns a conversation's messages into the plain values those
views take, and carries out what they ask.

- **Values.** A ``TimelineItem`` for each message, each day's start and the unread line. A message's
  ``MessageItem`` holds what its bubble draws: its run position, its author where a group names them, its words, its
  ``AttachmentItem``s, the quote of the message it replies to, its `DeliveryStatus`, its reactions as
  `ReactionSummary` tallies, and whether it was edited or deleted. The adapters behind them are pure:
  `DeliveryStatus(message)`, `ContentKind(attachment, descriptor:)`, `QuoteSummary(message, author:)` and
  `ReactionSummary.summaries(of:isYours:)`.
- **Policies.** A ``RunPolicy`` says when messages from one author run together, and a ``MessageActionPolicy`` which
  ``MessageAction``s a message allows: edits for 15 minutes once a message has left the device, deletion for everyone
  of the person's own, and nothing that would answer a stranger in a request, unless the app allows it.
- **The model.** A ``ConversationModel`` reads the conversation through a ``ConversationService``, pages older
  messages, follows changes, keeps the composer's draft, reply and edit, sends, resends, reacts, deletes, marks read,
  and shows who's typing, timing them out on an injected clock.

NamusKitMessaging knows people by their fingerprints and files by reference; the app knows names, pictures and media
descriptions. It hands them over through a ``PeopleDirectory`` and, when it keeps NamusKitMedia's descriptions, a
``MediaDirectory``.

Give the model the app's NamusKitCore `Log` to see what happens: it writes every action, what it decided and what
failed under "chat-ui.conversation". Conversations, messages and people appear only as redacted identifiers, never with
a message's words, a reaction, a name, a file or its reference. Values, adapters and policies write nothing; the
model writes what they decide.

## Getting started

Make a service over the app's messenger and the store it keeps, a directory of the people the app knows, and a model
for the conversation; start it as the screen appears, and stop it as it goes:

```swift
import NamusKitChatUI
import NamusKitCore
import NamusKitIdentity
import NamusKitMessaging
import SwiftUI

struct People: PeopleDirectory {
    var you: Fingerprint
    var names: [Fingerprint: String]

    func author(of message: Message) -> AuthorSummary {
        let id = message.author.hexEncodedString()
        let name = message.author == you
            ? String(localized: "You")
            : names[message.author] ?? message.author.formatted(.short)
        return AuthorSummary(id: id, name: name)
    }

    func isYours(_ reaction: Reaction) -> Bool {
        reaction.author == you
    }
}

struct ConversationScreen: View {
    @State private var model: ConversationModel

    init(chat: Conversation.ID, messenger: Messenger, store: MessageStore, people: People, log: Log) {
        _model = State(initialValue: ConversationModel(
            conversationID: chat,
            service: MessengerConversationService(messenger: messenger, store: store),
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
by ``ConversationModel/canSend``, and send with ``ConversationModel/send()``. When the app's transport hears someone
typing, pass it to ``ConversationModel/updateComposing(_:by:)``.

## Topics

### The model

- ``ConversationModel``
- ``ConversationService``
- ``MessengerConversationService``
- ``ConversationFailure``
- ``ConversationError``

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
