# ``NamusKitChatsUI``

The model behind an inbox: the person's conversations as rows, kept up to date from NamusKitMessaging,
NamusKitContacts and NamusKitGroups, with filters, folders, search through NamusKitSearch, and the actions a row
offers.

## Overview

The kit has no views of its own. It makes the values NamusKitUI's inbox views show, and does what their buttons ask:

- An ``InboxModel`` lists the conversations a `MessageStore` holds as ``InboxRow``s, each with the `ThreadSummary` a
  row shows: the conversation's name from the contacts or the group, its last message in a word or two, when it came,
  its ticks, how many messages are unread, and the marks the person set. It follows the stores, so a message that
  arrives, a contact renamed or a group renamed changes the rows it touches.
- ``InboxFilter`` picks what the list shows: the main list, its unread conversations, groups, contacts, one of the
  person's ``InboxFolder``s, the archive or the requests. Archived conversations and requests stay out of the main
  list.
- Pinning, muting, archiving, marking read or unread, removing, and folders are methods of the model. Muting,
  archiving and marking read change the conversation in the store, where other screens and notifications see them;
  with a `Messenger`, marking read sends read receipts as its `ReceiptPolicy` allows. Pins, unread marks and folders
  are kept by the model in a file, which it never writes over until it could read it.
- Search finds conversations by name at once, and messages by their words once the person stops typing, with the
  matches marked as NamusKitSearch's `HighlightedText`. A ``MessageIndexer`` keeps the search index in step with the
  store.

A row shows a message through a ``MessagePreview``: its kind and a few of its words. The standard one reads the
message's attachments by their content types; an app that knows more, such as the voice notes NamusKitMedia
described or polls, gives the model its own.

A conversation with someone who isn't a contact is titled by the start of their fingerprint. The name they gave
themselves is the row's ``InboxRow/claimedName``, for the view to show marked as theirs, so nobody passes for a
contact by taking a contact's name.

## Getting started

Make the model with the stores the app has, and start it as the screen appears:

```swift
import NamusKitChatsUI
import NamusKitCore
import NamusKitMessaging
import NamusKitUI
import SwiftUI

struct InboxScreen: View {
    @State private var inbox: InboxModel

    init(store: MessageStore, messenger: Messenger, files: any FileStore, log: Log) {
        _inbox = State(initialValue: InboxModel(store: store, messenger: messenger, files: files, log: log))
    }

    var body: some View {
        List(inbox.rows, selection: $inbox.selection) { row in
            ListRow(row.summary.title)
                .swipeActions(edge: .leading) {
                    Button(row.isUnread ? "Read" : "Unread") {
                        Task { try await row.isUnread ? inbox.markRead(row.id) : inbox.markUnread(row.id) }
                    }
                }
                .swipeActions(edge: .trailing) {
                    Button("Archive") { Task { try await inbox.archive(row.id) } }
                }
        }
        .searchable(text: $inbox.searchText)
        .task { await inbox.start() }
    }
}
```

Keep the inbox's file where only the app reads it, such as
`DiskFileStore(directory: inboxDirectory, protection: .completeUntilFirstUserAuthentication)`: it names
conversations.

Keep the search index fed, once, where the app starts its stores:

```swift
let indexer = MessageIndexer(store: messageStore, index: searchIndex, log: log)
await indexer.start()
```

Tell the model what only the app knows: who is typing, with ``InboxModel/setPresence(_:for:)``, and the words left in
a conversation's composer, with ``InboxModel/setDraft(_:for:)``. Add the model's step to the app's data wipe with
``InboxModel/register(into:)``.

## Known seams

These are glue between kits that this kit holds until the kits they belong to own them:

- A group's conversation is found from its group by the model's `groupID`: by default, the conversation keyed by the
  group's identifier as text, `Conversation(group: state.id.description, …)`. NamusKitMessaging and NamusKitGroups
  don't know this convention yet; an app that keys its groups' conversations another way passes its own mapping.
- ``MessageIndexer`` and the way a message becomes a search document live here although they show nothing; they
  belong with NamusKitMessaging and NamusKitSearch.
- How a message becomes a `ContentKind` and a `DeliveryStatus` follows the same table as the conversation screens'
  kit, which holds the same adapters.
- A mute lasts until the person unmutes it: the message store keeps only whether a conversation is muted, so timed
  mutes wait for it to keep when one ends.

## Topics

### The inbox

- ``InboxModel``
- ``InboxRow``
- ``InboxFilter``
- ``InboxFolder``
- ``InboxPolicy``
- ``InboxError``

### Rows

- ``MessagePreview``

### Search

- ``InboxSearchResults``
- ``ConversationMatch``
- ``MessageMatch``
- ``MessageIndexer``
