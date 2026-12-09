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
- Pinning, muting for a while or for good, archiving, marking read or unread, removing, and folders are methods of the
  model. Muting and archiving change the conversation in the store, where other screens and notifications see them;
  pins, unread marks, mute ends and folders are kept by the model in a file, which it never writes over until it
  could read it.
- Search finds conversations by name at once, and messages by their words once the person stops typing, with the
  matches marked as NamusKitSearch's `HighlightedText`. A ``MessageIndexer`` keeps the search index in step with the
  store.

A row shows a message through a ``MessagePreview``: its kind and a few of its words. The standard one reads the
message's attachments by their content types; an app whose messages carry more, such as polls, gives the model its
own.

## Getting started

Make the model with the stores the app has, and start it as the screen appears:

```swift
import NamusKitChatsUI
import NamusKitCore

let files = DiskFileStore(
    directory: .applicationSupportDirectory.appending(path: "Inbox"),
    protection: .completeUntilFirstUserAuthentication,
    isExcludedFromBackup: true
)

struct InboxScreen: View {
    @State private var inbox: InboxModel

    var body: some View {
        List(inbox.rows, selection: $inbox.selection) { row in
            ConversationRow(row.summary) // a view that shows a ThreadSummary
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

Keep the search index fed, once, where the app starts its stores:

```swift
let indexer = MessageIndexer(store: messageStore, index: searchIndex, log: log)
await indexer.start()
```

Tell the model what only the app knows: who is typing, with ``InboxModel/setPresence(_:for:)``, and the words left in
a conversation's composer, with ``InboxModel/setDraft(_:for:)``. Add the model's step to the app's data wipe with
``InboxModel/register(into:)``.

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
