# ``NamusKitChatUI``

The brain of a conversation screen, for any app with chat: a messenger, a seller chat in a shopping app, a match's
chat in a dating app. It connects the app's conversations, in its own identifiers, to NamusKitUI's conversation views.

## Overview

The kit draws nothing: every view lives in NamusKitUI. It turns a conversation's messages into the plain values those
views take, and carries out what they ask.

- **Values.** A ``TimelineItem`` for each message, each day's start and the unread line. A message's
  ``MessageItem`` holds what its bubble draws: its run position, its author where a group names them, its words, its
  ``AttachmentItem``s, a part the app defines with its words as the fallback, the quote of the message it replies to,
  its `DeliveryStatus`, its reactions as `ReactionSummary` tallies, and whether it was edited or deleted. The adapters
  behind them are pure: `ContentKind(message, media:)`, `QuoteSummary(message, author:)` and
  `ReactionSummary.summaries(of:you:)`.
- **Policies.** A ``RunPolicy`` says when messages from one author run together, and a ``MessageActionPolicy`` which
  ``MessageAction``s a message allows: edits for 15 minutes once a message has left the device, unless it has a part,
  deletion for everyone of the person's own, and nothing that would answer a stranger in a request, unless the app
  allows it.
- **The model.** A ``ConversationModel`` reads the conversation through a ``ConversationService``, pages older
  messages, follows changes, keeps the composer's draft, reply and edit, sends, resends, reacts, deletes, marks read,
  and shows who's typing, timing them out on an injected clock.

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
by ``ConversationModel/canSend``, and send with ``ConversationModel/send()``; send a part the app defines, such as an
offer, with ``ConversationModel/send(_:text:)``. When the app's transport hears someone typing, pass it to
``ConversationModel/updateComposing(_:by:)`` with the `PersonID` their messages name.

## Topics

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
