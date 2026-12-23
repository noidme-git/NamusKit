# ``NamusKitMessaging``

Conversations and their messages: one conversation per person, a history on the device, edits, deletions,
reactions, and delivery and read receipts merged into the delivery state each message shows.

## Overview

A ``Conversation`` is with one person, keyed by their fingerprint from NamusKitIdentity, or among the members of a
group, keyed by the group's identifier. Whatever transport carries a message to or from a person, it lands in the
one conversation with them, or, for an app that files by subject, in the thread with them about what it names, as
Subjects, below, shows. A group's members aren't kept with its conversation: the messenger reads them from a
``GroupMembership``, the app's one owner of who is in each group, as Groups, below, shows. Nor is whether the person
muted a conversation: the app's mute list keeps that, by the conversation's ID, as NamusKitNotifications' `MuteList`
does.

A ``Message`` holds its author, its sent date, a ``Message/Body`` of text, ``Message/Attachment``s by reference and a
``Message/Part`` the app defines, the message it replies to, whether it was edited or deleted, its ``Reaction``s,
and, for a message sent from here, each recipient's `DeliveryState` from NamusKitSync. It holds two dates of this
device's too: its ``Message/historyDate``, which places it in its conversation's history, and its
``Message/receivedDate``, which retention goes by. The store sets both as it adds the message: its history date is
its sent date, but never earlier than the conversation's latest message, so a reply from someone whose clock runs
behind still comes after the message it answers, and shows the time they sent it.

A ``MessageStore`` keeps conversations and messages in an SQLite database, through the system's SQLite, on a queue
of its own and under the file protection you choose: pages of history by date, unread counts, marking read up to a
message, retention by arrival, and streams of changes for screens and for a search index. A message is kept by its
``Message/Key``: its conversation, its author and its ID, so someone reusing another author's ID never replaces their
message, and whatever acts on one message, here or through the messenger, takes its key and reaches only that one.

A ``Messenger`` sends and receives:

- **Going out.** It seals each message, edit, deletion or reaction with NamusKitIdentity to each recipient: the
  conversation's person, or the group's members but this device, as the membership says now. The sealing uses the
  associated data `messaging-event-v1`, so it never opens as another kind of sealed data. It adds one item per
  recipient to an `Outbox` from NamusKitSync, whose destination is the recipient's fingerprint in hexadecimal. The
  outbox's updates move each recipient's delivery state on.
- **Coming in.** ``Messenger/receive(_:)`` opens what a transport delivered, which proves who sent it, asks the app's
  sender policy whether to accept, hold as a request, or refuse the sender (``SenderDecision``), decodes it with
  NamusKitWire, drops copies, and answers with a delivery receipt once it's taken in: what waits for a message or a
  group that hasn't come yet waits unanswered, in memory. Should this device forget it, as on a relaunch, it comes
  again only if its sender's outbox sends it again: when it went over a link that doesn't keep what it accepts, or
  when that outbox sets a redelivery delay, as Getting started does. A message removed from the device, by its
  person or by retention, stays out when a copy arrives again, and so does one sent more than 30 days before it
  arrives: the store remembers removals that long, so it can't tell such a message from one it removed. That one isn't
  answered, so a sender whose clock is far behind sees it fail. Retention goes by arrival: a message that comes late,
  after a conversation was cleared, is taken in.
- **Receipts.** Delivery and read receipts count only from the recipients a message went to, and someone taken out
  of a group stops counting for the messages that haven't reached everyone. Repeated, late and out-of-order receipts
  and outbox updates are merged, so a delivered or read message never goes back. A ``ReceiptPolicy`` says whether
  this device sends read receipts; a request sends none until it's accepted.

Give both the app's NamusKitCore `Log` to see what happens: the messenger writes what it sends, receives and decides
under "messaging", and the store what it reads, keeps and removes under "messaging.store". Conversations, messages
and people appear only as redacted identifiers, never with a message's text, a part's kind or payload, a reaction, a
title or a name.
Something turned down, a request the app made or data anyone could send, is a warning; a store that failed is an
error.

## Getting started

Open a store, make an outbox whose transports carry items to a destination fingerprint, and give both to a
messenger with the device's identity:

```swift
import NamusKitCore
import NamusKitIdentity
import NamusKitMessaging
import NamusKitSync

let store = try MessageStore(
    location: .file(.applicationSupportDirectory.appending(path: "messages.sqlite")),
    log: log
)
let outbox = Outbox(
    transports: [nearbyLink, server],
    store: DiskFileStore(
        directory: .applicationSupportDirectory.appending(path: "Outbox"),
        protection: .completeUntilFirstUserAuthentication
    ),
    // An item the server took that no delivery receipt answers within a day goes once more, so what a recipient
    // held unanswered and then forgot, as across a relaunch, comes again.
    policy: Outbox.Policy(redeliveryDelay: .seconds(86_400))
)
let messenger = Messenger(
    identity: identity,
    store: store,
    outbox: outbox,
    receiptPolicy: ReceiptPolicy(sendsReadReceipts: settings.sendsReadReceipts),
    log: log
) { sender in
    if await blocked.contains(sender.fingerprint) { return .refuse }
    return await contacts.contains(sender.fingerprint) ? .accept : .holdAsRequest
}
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

try await messenger.markRead(through: lastVisibleMessage.key)

// Messages from someone new wait in a request until the person accepts it.
try await messenger.acceptRequest(requestChat.id)
```

Remove messages through the messenger, so those sent from here that haven't reached everyone leave the outbox too:

```swift
try await messenger.removeMessages(before: .now.addingTimeInterval(-30 * 86_400))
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

## Groups

Give the messenger the groups' membership, and it takes part in them. With NamusKitGroups, ``GroupStoreMembership``
reads it from the app's `GroupStore`, and a group's conversation is named by its `GroupID`:

```swift
let messenger = Messenger(
    identity: identity,
    store: store,
    outbox: outbox,
    groups: GroupStoreMembership(store: groups),
    log: log
)
try await messenger.send(Message.Body(text: "Hi all"), in: Conversation.ID(group: group.id))
```

What a member sends is taken in while the group admits them: as a member, or for the group store's former-member
grace after they leave, so what they sent before is still taken in. Anything else for the group waits, unanswered,
until its members change. Nothing is kept or answered for a group this device left, or by a messenger made without a
membership. An app that keeps its groups some other way conforms its own type to ``GroupMembership``.

## Subjects

An app that talks with one person about many things, such as the items a buyer asks a seller about, makes its
messenger file by subject. Each ``Conversation/Subject`` is the app's own identifier, of 1 to 128 bytes, and only the
identifier travels: the app shows what it names its own way. A thread is keyed by the person and the subject, and
everything about nothing in particular stays in the conversation with them.

```swift
let messenger = Messenger(identity: identity, store: store, outbox: outbox, filing: .perSubject, log: log)
let thread = try await messenger.conversation(with: seller, about: Conversation.Subject(rawValue: item.id)!)
try await messenger.send(Message.Body(text: "Is it still for sale?"), in: thread.id)

let threads = try await store.loadConversations(with: seller.fingerprint)
```

Messages, edits, deletions and reactions in a thread name its subject; receipts don't, as they count wherever their
messages are. A messenger that files per person, the default, files everything a person sends in the one
conversation with them, whatever it names. What an earlier version of this kit sends names no subject: a change goes
where the message it changes is, and a reply where the message it answers is, among the sender's conversations
alone. A request is about a person: ``Messenger/acceptRequest(_:)`` accepts every request conversation with them,
and once a conversation with them is accepted, or this device started one, a thread they start later is no request.

## Parts

A message can carry one ``Message/Part`` that the app defines, such as an item it shares: a kind the app names, the
version of its payload's format, and a payload of at most 8 KiB, which the kit carries and keeps without reading. The
message's text is its fallback: an app that doesn't know the kind or the version, or an earlier version of this kit,
shows the text instead, so a part needs text that isn't blank.

```swift
let kind = Message.Part.Kind(rawValue: "com.example.item")!
if let item = Message.Part(kind: kind, version: 1, payload: try encoder.encode(bicycle)) {
    try await messenger.send(Message.Body(text: "Shared: a bicycle, 500", part: item), in: chat.id)
}
```

``Messenger/edit(_:text:part:)`` replaces the text and the part, for readers that know parts, and the text alone for
those that don't; ``Messenger/edit(_:text:)`` keeps the part. A deletion takes the part with the text. Receipts,
reactions, retention, removal and unread counts treat a message with a part as any other, and a search index fed from
the store's changes finds it by its text.

## Offers

A ``Message/Offer`` is one step of an offer made in a conversation: an amount made, countered or accepted, or an offer
declined or withdrawn. Every step of one offer carries the ID its first step was given, so the steps read as one offer
whatever order they arrive in. Whose turn it is, and whether the offer is still open, come from the steps the app
holds, by its own rules.

A step travels as a part of the kit's own kind: ``Message/Offer/part(kind:)`` makes it, and
``Message/Offer/init(_:kind:)`` reads it back from a message's part, or gives nil for any other part. Send it with text
that says what it does, for readers that don't know offers:

```swift
let opening = Message.Offer(id: Message.Offer.ID(), step: .make, amount: 450, currencyCode: "EUR")!
try await messenger.send(Message.Body(text: "Offered €450", part: opening.part()), in: thread.id)

// Wherever the app shows a message:
if let part = message.body.part, let step = Message.Offer(part) {
    show(step)
} else {
    show(message.body.text)
}
```

A step is answered or withdrawn, never edited: the messenger's edits throw ``MessagingError/notEditable`` for a step,
or for an edit that would make a message one, and it refuses such an edit when one arrives. An app that sends offers
as a kind of its own gives that kind to the ``Messenger`` as `offerKind`, and to `part(kind:)` and `init(_:kind:)`.
Receipts, retention, removal and search treat a step as text, as they do every part.

The part is of kind `offer` (``Message/Offer/defaultKind``), version 1, and its payload, of at most 1 KiB, is TLV
records with LEB128 tags and lengths:

| Tag | Field | Value |
|---|---|---|
| 1 | id | UTF-8, 1 to 128 bytes: the offer's ID, the same in every step |
| 2 | step | varint: 1 make, 2 counter, 3 accept, 4 decline, 5 withdraw |
| 3 | amount | UTF-8: plain decimal digits, with a point only between two, as `Decimal` writes it in the POSIX locale, in the currency's major unit; above zero, and absent for a decline or a withdrawal |
| 4 | currency | UTF-8: an ISO 4217 code of three capital letters, A to Z |
| 5 | subject | UTF-8, 1 to 128 bytes: what the offer is about; absent for the conversation's own subject |
| 6 | expiry | varint: when an open make or counter lapses, in whole seconds since 1970; absent for never |

A reader skips tags it doesn't know, so a later version can add fields. It reads version 1 alone: a step of a later
version, a payload over 1 KiB, or one that breaks the format or a rule of steps reads as nil, and the app shows the
text.

## What travels

Each message, edit, deletion, reaction or receipt is an event sealed to its recipient with NamusKitIdentity, with the
associated data `messaging-event-v1`, so its sender is proven by the sealing, not written in it. Its bytes are a
NamusKitWire envelope, version 1, whose payload is TLV records with LEB128 tags and lengths:

| Tag | Field | Value |
|---|---|---|
| 1 | kind | varint: 1 message, 2 edit, 3 deletion, 4 reaction, 5 receipt |
| 2 | id | UTF-8: the event's ID, which for a message is the message's ID |
| 3 | group | UTF-8: the group's ID; absent in a conversation with one person |
| 4 | date | varint: milliseconds since 1970, by the sender's clock |
| 5 | text | UTF-8: a message's or an edit's text |
| 6 | attachment | records, repeated: reference (1), content type (2), byte count (3), name (4) |
| 7 | target | UTF-8: the message a message replies to, or an edit, deletion or reaction changes |
| 8 | emoji | UTF-8: a reaction; absent when a reaction is taken back |
| 9 | receipt | varint: 1 delivered, 2 read |
| 10 | acknowledged | UTF-8, repeated: the IDs of the events a receipt is for |
| 11 | subject | UTF-8, 1 to 128 bytes: what a conversation with one person is about; absent otherwise, and unread beside a group |
| 12 | part | records: kind (1), version (2), payload (3); a message's or an edit's part, the text its fallback |

Readers skip tags they don't know, and ``Messenger/receive(_:)`` answers a kind it doesn't know as
``Messenger/Arrival/unknown``, so later versions can add both. Tags 11 and
12 came after the first version, and both are optional: a reader that skips the subject files a thread's messages in
the conversation with the person, and one that skips a part shows the text, which is why a part needs text that isn't
blank.

## The store's versions

The store keeps the version of its tables in the database, and moves a database an earlier version of the kit wrote
on to this one as it opens, a step at a time, in one transaction. A database a later version wrote isn't opened:
the store throws ``MessagingError/unsupportedVersion``.

| Version | What its step does |
|---|---|
| 1 | The first tables |
| 2 | Adds each message's history date and arrival, both its sent date for a message stored before, and files the history by the first and retention by the second; lets go of the members a group's row kept, which come from the ``GroupMembership``; and drops the conversations' mute, which the app's mute list keeps |
| 3 | Adds each message's part, which none stored before had |

## Backends

The kit names no server and opens no connection: the messenger hands sealed events to an `Outbox`, and the
transports the app gives the outbox carry them, over any network. An event travels as the same bytes on every
transport, so a subject and a part go wherever the event goes. NamusKitMessagingNostr, a kit still to come and not
built yet, is to carry events over Nostr, subjects and parts included, and to bind the messenger's identity to the
person's Nostr key.

## Topics

### Conversations

- ``Conversation``
- ``Conversation/Subject``
- ``ConversationFiling``
- ``ConversationSummary``

### Groups

- ``GroupMembership``
- ``GroupStoreMembership``

### Messages

- ``Message``
- ``Message/Key``
- ``Message/Attachment``
- ``Message/Part``
- ``Message/Offer``
- ``Reaction``

### History

- ``MessageStore``

### Sending and receiving

- ``Messenger``
- ``Messenger/Arrival``
- ``SenderDecision``
- ``ReceiptPolicy``

### Errors

- ``MessagingError``
