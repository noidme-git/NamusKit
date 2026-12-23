# ``NamusKitChatsUI``

The model behind an inbox: the person's conversations as rows, in the app's own identifiers, kept up to date from
the app's service, with filters, folders, search, and the actions a row offers.

## Overview

The kit has no views of its own. It makes the values NamusKitUI's inbox views show, and does what their buttons ask:

- An ``InboxModel`` lists the conversations an ``InboxService`` gives as ``InboxRow``s, each with the `ThreadSummary`
  a row shows: the conversation's name, its last message in a word or two, when it came, its ticks, how many
  messages are unread, and the marks the person set. It follows the service, so a message that arrives changes the
  rows it touches.
- An ``InboxDirectory`` names what the service knows only by identifiers: each person, as an ``InboxPerson``, each
  group, as an ``InboxGroup``, and what a conversation is about. Give the model a new one when a name, a picture, a
  contact, a block or a group changes.
- ``InboxFilter`` picks what the list shows: the main list, its unread conversations, groups, contacts, one of the
  person's ``InboxFolder``s, the archive or the requests. Archived conversations and requests stay out of the main
  list. Which of the kit's filters the bar offers is the app's choice, in ``InboxPolicy/standardFilters``, and so
  are its own, in ``InboxModel/customFilters``, such as the conversations about things the person sells.
- Pinning, muting, archiving, marking read or unread, removing, and folders are methods of the model. Muting,
  archiving, marking read and removing go through the service, where other screens and notifications see them. Pins,
  unread marks and folders are kept by the model in a file, which it never writes over until it could read it.
- Search finds conversations by name at once, and messages by their words once the person stops typing, through a
  ``MessageSearch``, with the matches marked as NamusKitSearch's `HighlightedText`.

A row shows a message through a ``MessagePreview``: its kind and a few of its words. The standard one reads the
message's attachments by their content types; an app that knows more, such as voice notes or polls, gives the model
its own.

A row is titled only by the name the directory vouches for. A name someone gave themselves, which nobody checked, is
the row's ``InboxRow/claimedName``, for the view to show marked as theirs, so nobody passes for a contact by taking a
contact's name. A group without a name is titled by its members' names.

## Getting started

Make the model with the app's service and directory, and start it as the screen appears:

```swift
import NamusKitChatsUI
import NamusKitCore
import NamusKitUI
import SwiftUI

struct InboxScreen: View {
    @State private var inbox: InboxModel

    init(service: some InboxService, directory: some InboxDirectory, files: any FileStore, log: Log) {
        _inbox = State(initialValue: InboxModel(service: service, directory: directory, files: files, log: log))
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

Tell the model what only the app knows: who is typing, with ``InboxModel/setPresence(_:for:)``, and the words left in
a conversation's composer, with ``InboxModel/setDraft(_:for:)``. Add the model's step to the app's data wipe with
``InboxModel/register(into:)``.

## Your own backend

The kit reads conversations as NamusKitChatUI's `ConversationRecord`s and messages as its `MessageRecord`s, the same
records the conversation screens read, so one adapter serves both. Put whatever keeps the app's conversations behind
three seams:

- ``InboxService``: the list of conversations, as `ConversationRecord.Summary` values, sent again after every change,
  and what muting, archiving, reading and removing do. A conversation is muted for a NamusKitNotifications
  `MuteLength`, and so is a person, with every conversation with them: keep both in the app's `MuteList`, under the
  conversation's ID and the person's, so notifications follow the same mutes. Each summary says when its mutes end,
  and the inbox shows a timed one ended at its end.
- ``InboxDirectory``: how each person, group and subject shows. Every person has an ``InboxPerson``, someone the app
  has never met included, so the app words a stranger its own way.
- ``MessageSearch``: how messages are found. ``IndexMessageSearch`` finds them in a NamusKitSearch index the app
  keeps fed with each message's ``MessageDocument``:

```swift
if let document = MessageDocument.document(for: message) {
    try await index.save(document)
} else {
    try await index.remove(MessageDocument.id(of: message.key))
}
```

An app whose server searches passes a ``MessageSearch`` of its own instead, and an app with no search passes none:
search then finds conversations by their names only.

```swift
let inbox = InboxModel(
    service: ServerInbox(api: api),
    directory: Directory(contacts: contacts, groups: groups),
    search: IndexMessageSearch(index: searchIndex),
    files: files,
    policy: InboxPolicy(standardFilters: [.all, .unread])
)
```

## Topics

### The inbox

- ``InboxModel``
- ``InboxRow``
- ``InboxFilter``
- ``InboxFolder``
- ``InboxPolicy``
- ``InboxError``

### Your own backend

- ``InboxService``
- ``InboxDirectory``
- ``InboxPerson``
- ``InboxGroup``
- ``MessageSearch``
- ``MessageSearchResult``

### Rows

- ``MessagePreview``

### Search

- ``InboxSearchResults``
- ``ConversationMatch``
- ``MessageMatch``
- ``IndexMessageSearch``
- ``MessageDocument``
