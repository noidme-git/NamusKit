# ``NamusKitMessaging``

Conversations and their messages: one conversation per person, a history on the device, edits, deletions,
reactions, and delivery and read receipts merged into the ticks each message shows.

## Overview

A ``Conversation`` is with one person, keyed by their fingerprint from NamusKitIdentity, or among the members of a
group, keyed by the group's identifier. Whatever transport carries a message to or from a person, it lands in the
one conversation with them.

A ``Message`` holds its author, its sent date, a ``Message/Body`` of text and ``Attachment``s by reference, the
message it replies to, whether it was edited or deleted, its ``Reaction``s, and, for a message sent from here, each
participant's `DeliveryState` from NamusKitSync.

A ``MessageStore`` keeps conversations and messages in an SQLite database, through the system's SQLite: pages of
history by date, unread counts, marking read up to a message, retention by date, and streams of changes for screens
and for a search index.

A ``Messenger`` sends and receives:

- **Going out.** It seals each message, edit, deletion or reaction to each participant with NamusKitIdentity and adds
  one item per participant to an `Outbox` from NamusKitSync. An item's destination is the participant's fingerprint
  in hexadecimal. The outbox's updates move each participant's delivery state on.
- **Coming in.** ``Messenger/receive(_:)`` opens what a transport delivered, which proves who sent it, decodes it with
  NamusKitWire, drops copies by their IDs, and answers with a delivery receipt.
- **Receipts.** Delivery and read receipts count only from the participants a message went to. Repeated, late and
  out-of-order receipts and outbox updates are merged, so a delivered or read message never goes back. A
  ``ReceiptPolicy`` says whether this device sends read receipts.

## Getting started

Open a store, make an outbox whose transports carry items to a destination fingerprint, and give both to a
messenger with the device's identity:

```swift
import NamusKitCore
import NamusKitIdentity
import NamusKitMessaging
import NamusKitSync

let store = try MessageStore(
    location: .file(.applicationSupportDirectory.appending(path: "messages.sqlite"))
)
let outbox = Outbox(
    transports: [nearbyLink, server],
    store: DiskFileStore(
        directory: .applicationSupportDirectory.appending(path: "Outbox"),
        protection: .completeUntilFirstUserAuthentication
    )
)
let messenger = Messenger(
    identity: identity,
    store: store,
    outbox: outbox,
    receiptPolicy: ReceiptPolicy(sendsReadReceipts: settings.sendsReadReceipts)
)
await messenger.start()
try await outbox.start()
```

Send to a person, and show the conversation as it changes:

```swift
let chat = try await messenger.conversation(with: contact)
try await messenger.send(Message.Body(text: "On my way"), in: chat.id)

var page = try await store.loadMessages(in: chat.id, limit: 50)
for await change in await store.updates(in: chat.id) {
    // Apply the change to what's on screen.
}
```

Hand the messenger whatever a transport delivers, and mark what the person reads:

```swift
switch try await messenger.receive(sealedData) {
case .message(let message): notify(about: message)
default: break
}

try await messenger.markRead(in: chat.id, through: lastVisibleMessage.id)
```

Show the list of conversations, and keep a search index up to date:

```swift
for await summaries in await store.summaryUpdates(includingArchived: false) {
    inbox.show(summaries)
}

for await change in await store.updates() {
    index.apply(change)
}
```

## Topics

### Conversations

- ``Conversation``
- ``ConversationSummary``

### Messages

- ``Message``
- ``Attachment``
- ``Reaction``

### History

- ``MessageStore``

### Sending and receiving

- ``Messenger``
- ``ReceiptPolicy``

### Errors

- ``MessagingError``
