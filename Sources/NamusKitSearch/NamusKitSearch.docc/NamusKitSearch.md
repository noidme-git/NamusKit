# ``NamusKitSearch``

An on-device full-text index: save documents, and find them by the words in them, with the matches highlighted.

## Overview

A ``SearchIndex`` keeps documents in one SQLite file, through the system's SQLite, and searches them with FTS5. Nothing
leaves the device, and the file has the data protection of the `DiskFileStore` it's kept in.

A ``SearchDocument`` has an ID, a kind, an optional container (such as the conversation a message is in), a title, a
body, keywords that are searched but never shown, and a date. A ``SearchQuery`` is text as a person typed it:

- Each word is found as the start of a word, so results can follow every key the person types. Every word must match,
  in any order and in any field.
- Words in quotation marks, straight or curly, must match whole and in a row.
- Case and accents don't matter, nor do the ways keyboards type one word differently: Hindi, Tamil and Telugu spelled
  with or without joiners, nuktas or vowel signs in two parts, digits in any script, and emoji with or without skin
  tones. Scripts written without spaces, such as Chinese, Japanese and Thai, are found anywhere in a sentence.
- Nothing typed is read as search syntax, so any text is safe to search for.

Results come best first, by BM25 with matches in titles counting most and whole words counting more than the starts of
longer ones, and newer documents first among equal matches; or newest first. Each ``SearchResult`` holds the title and a
one-line snippet of the body as ``HighlightedText``: the text, and the matches as character offsets for the app to style.

A document's ID is unique across the whole index, whatever its kind: when two kinds can have the same IDs, give each
kind's IDs a prefix, such as "contact:42".

## Getting started

Create the index once, in a file store of its own, and pass it to the code that needs it:

```swift
import NamusKitCore
import NamusKitSearch

let files = DiskFileStore(
    directory: .applicationSupportDirectory.appending(path: "Search"),
    protection: .completeUntilFirstUserAuthentication,
    isExcludedFromBackup: true
)
let index = SearchIndex(storage: .file(path: "index.sqlite", files: files), log: log)
```

Name the kinds of document the app indexes:

```swift
extension SearchDocument.Kind {
    static let message: Self = "message"
    static let contact: Self = "contact"
}
```

Save documents as they arrive or change, and remove them when they go. A batch saves in one transaction:

```swift
try await index.save(SearchDocument(
    id: message.id,
    kind: .message,
    container: conversation.id,
    body: message.text,
    keywords: [message.senderName],
    date: message.sentAt
))
try await index.remove(deletedMessage.id)
try await index.removeAll(matching: .container(clearedConversation.id))
```

Search, a page at a time:

```swift
let results = try await index.results(for: SearchQuery(searchText), limit: 20)
let more = try await index.results(for: SearchQuery(searchText), limit: 20, offset: 20)
```

Search one conversation, newest first, when only the IDs are needed:

```swift
let query = SearchQuery(
    searchText,
    filter: .container(conversation.id),
    order: .newestFirst,
    snippetLength: nil
)
let matches = try await index.results(for: query, limit: 500).map(\.id)
```

Show a snippet with its matches in bold:

```swift
var bold = AttributeContainer()
bold.inlinePresentationIntent = .stronglyEmphasized
let styled = result.snippet.attributedString(highlightedWith: bold)
```

Filter what the app holds in memory, such as a list of names, the way the index matches documents:

```swift
let query = SearchQuery(searchText)
let found = contacts.compactMap { contact in query.match(in: contact.name).map { (contact, $0) } }
```

Erase the index with the rest of the app's data; this works while the device is locked:

```swift
index.register(into: &registry)
```

Searches stop when their task is cancelled and throw ``SearchError/cancelled``, so search-as-you-type can cancel the
search for what was typed before. The index runs on a queue of its own, as SQLite blocks while it waits for the disk.

If the index file is ever damaged, the index replaces it with an empty one and the call that found it throws
``SearchError/unreadableIndex``: add the documents again. In tests, use an index in memory:

```swift
let index = SearchIndex(storage: .inMemory)
```

## Topics

### The index

- ``SearchIndex``
- ``SearchError``

### Documents

- ``SearchDocument``
- ``SearchFilter``

### Searching

- ``SearchQuery``
- ``SearchResult``
- ``HighlightedText``
