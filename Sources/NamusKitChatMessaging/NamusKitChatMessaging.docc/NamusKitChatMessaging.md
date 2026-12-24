# ``NamusKitChatMessaging``

NamusKitMessaging behind the chat screens: the wiring every app that keeps its conversations on the device with
NamusKitMessaging needs, so NamusKitChatUI and NamusKitChatsUI stay free of any backend.

## Overview

NamusKitChatUI's conversation screen and NamusKitChatsUI's inbox read conversations and messages in the app's own
identifiers, through seams an app implements over wherever it keeps them. This kit implements those seams over
NamusKitMessaging, NamusKitContacts, a group membership, NamusKitNotifications' mutes and NamusKitModeration's blocks:

- ``MessengerConversationService`` is a conversation screen's `ConversationService` over a `Messenger` and its
  `MessageStore`, and `ConversationModel`'s initialiser here makes one for a conversation.
- ``MessengerInbox`` is an inbox's `InboxModel` over the same store, named from the person's contacts and groups, with
  mutes in the app's `MuteList`, and the people the app's `BlockList` blocks hidden the moment they're blocked.
- ``MessageIndexer`` keeps a NamusKitSearch index in step with the store, for the inbox's search.

A person is named on every screen by their fingerprint's `PersonID`, NamusKitContacts' `PersonID(_:)`, and a
conversation by its identifier's description, `ConversationRecord.ID(_:)`. A conversation about a subject is a direct
conversation with its person and that subject, and a person's mute covers it.

A message carries its dates as NamusKitMessaging keeps them: the sent date for its bubble, the history date for its
place. A step of an offer travels as a part of the messenger's offer kind and reads as the record's offer; a part of
any other kind reaches the app as it is.

It logs under "chat-messaging.inbox" and "chat-messaging.indexer", identifiers only redacted and never a message's
words; the models and the messenger log under their own kits' categories.

## Getting started

Make the messenger, its store, the contacts, the mutes and the block list once, as the app starts:

```swift
import NamusKitChatMessaging
import NamusKitChatUI
import NamusKitChatsUI
import NamusKitContacts
import NamusKitMessaging
import NamusKitModeration
import NamusKitNotifications

let blocks = BlockList(store: FileBlockListStore(store: sharedFiles), log: log)
try await blocks.start()
let reader = blocks.reader
let contacts = ContactStore(identity: identity, files: files, isBlocked: { reader.isBlocked(PersonID($0)) }, log: log)
let mutes = MuteList(store: sharedFiles, log: log)

let messages = try MessageStore(location: .file(historyURL), log: log)
let membership = GroupStoreMembership(store: groupStore)
let messenger = Messenger(identity: identity, store: messages, outbox: outbox, groups: membership, log: log)
await messenger.start()

let index = SearchIndex(storage: .file(path: "search", files: disk), log: log)
let indexer = MessageIndexer(store: messages, index: index, log: log)
try await indexer.start()
```

Put the inbox on screen, and run it from the screen's task:

```swift
let inbox = MessengerInbox(
    messenger: messenger, store: messages, contacts: contacts, groups: membership,
    you: identity.fingerprint, mutes: mutes, blocks: blocks, search: index, files: files, log: log
)

InboxScreen(model: inbox.model)
    .task { await inbox.run() }
```

The block list is the app's one list, which every screen blocks people in and everything that hides them reads: the
contact store asks its reader whom the person blocks, the inbox follows it and hides a person's rows the moment
they're blocked, wherever that was, and NamusKitContactsUI's models block and unblock in it. Each names a person by
their fingerprint's `PersonID`. NamusKitModeration's article "Blocking" shows the rest, such as quieting a blocked
person's pushes in a notification service extension.

Open a conversation the person picks with a `ConversationModel` over the same messenger and store, and a
`PeopleDirectory` that names people by their `PersonID`:

```swift
if let selected = inbox.model.selection, let id = Conversation.ID(selected) {
    let conversation = ConversationModel(conversation: id, messenger: messenger, store: messages, people: people)
}
```

An app that names its own offer kind gives it to the `Messenger` alone: the conversation model and the inbox read
offers in the messenger's `offerKind`. Give the inbox's `now:` the date its `MuteList` reads, so a timed mute ends on
the row when it ends for notifications.

## Topics

### Conversations

- ``MessengerConversationService``

### The inbox

- ``MessengerInbox``
- ``MessageIndexer``
