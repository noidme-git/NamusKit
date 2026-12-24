# Blocking

One block list for the whole app: where its blocks come from, what reads them, and how a notification service
extension quiets a blocked person's pushes.

## Overview

A person blocks from many places: a profile's menu, a conversation, a list of their contacts. Each of them changes the
same ``BlockList``, and everything that hides what they blocked reads it, so a block made anywhere holds everywhere at
once. Make one list when the app starts, keep it for the app's life, and hand it, or its ``BlockList/Reader``, to
whatever needs it. Never make a second list over the same store: each would save over the other's changes.

### Make the list

Keep the list in a file in the app group's container, so the app's extensions can read it too:

```swift
import NamusKitCore
import NamusKitModeration

let files = DiskFileStore(directory: appGroupURL, protection: .completeUntilFirstUserAuthentication)
let blocks = BlockList(store: FileBlockListStore(store: files), log: log)

var registry = Registry()
blocks.register(into: &registry) // first: the app's data wipe clears the list and removes its file
try await blocks.start()         // may throw before the device's first unlock: call it again once it's unlocked
```

``BlockList/start()`` throws ``ModerationError/storeFailed`` when the file can't be read yet, such as before the
device's first unlock or while a data wipe empties it, so register the wipe step first, as the example does: a start
that throws never skips it. The list then keeps any blocks made meanwhile in memory and saves nothing, so call it
again once the file can be read. An entry the app's version doesn't read, such as a person by an identifier it
refuses, is left out alone, and the rest of the list still blocks. A file that can be read but doesn't parse at all,
such as one cut short, reads as empty: the list starts with the blocks made since, and its first save replaces the
file. It holds 500 items by default, set by its ``BlockList/Limits``; past them a block throws
``ModerationError/listFull``.

A store that keeps the list for the person's other devices too sends their saves through
``BlockListStore/remoteChanges()``, and the list merges each, item by item, so a copy restored from elsewhere never
brings back someone the person unblocked since (see ``BlockList/Snapshot``).

### Block from the safety menu

NamusKitUI's `SafetyMenu` asks the person before it blocks, then calls the app's `block` closure. Make it the list's
``BlockList/block(_:)``, with the person the menu is about:

```swift
block: { try await blocks.block(.person(profile.person)) }
```

When the list is full, the block throws and the menu says it failed, so the person can unblock someone and try again.

### Hide what's blocked

Code that only asks whether someone is blocked takes the list's ``BlockList/reader``: a value that answers at once, from
any thread, with every block and unblock as it's made, and that can't change the list. A directory of people, such as
the one a chat list reads, answers its `isBlocked` from it, and follows ``BlockList/updates()`` to hide a person's rows
the moment they're blocked:

```swift
let reader = blocks.reader
reader.isBlocked(person) // true as soon as the person is blocked, wherever they were blocked from
```

What to show of a person's content, a listing or a message, is ``VisibilityPolicy``'s to decide. It takes the list's
``BlockList/snapshot`` with the operator's labels and deny list, which every call passes, so no list leaves the
operator out. It hides anything a blocked person made, and a blocked subject with whatever sits in it, as
``ContentVisibility/HideReason/blocked``, and text with a blocked word or topic as
``ContentVisibility/HideReason/blockedWord``.

### Quiet a blocked person's pushes

A push relay that filters pushes by sender could drop a blocked person's pushes before they reach the device, but it
knows a sender only by the pass their push came through. A pass the device made for one contact names that contact;
every stranger pushes through the same public pass, and the author of a sealed message is a key used once. So a relay
can't tell one stranger from another, and its filter can take only the people the device made a pass for. Blocking a
stranger happens on the device, in the app's notification service extension.

The extension opens the push, so it learns who sent it, and reads the list with ``BlockList/reader(from:)``. Do it
inside the rewrite closure of NamusKitNotifications' `PushContentRewriter`, so each push is checked against the blocks
the app saved before it came:

```swift
import NamusKitModeration
import NamusKitNotifications
import UserNotifications

final class NotificationService: UNNotificationServiceExtension {
    private let rewriter = PushContentRewriter { push in
        var content = try await inbox.open(push) // the app's own: the message's text, and its sender as `person`
        let blocks = try await BlockList.reader(from: FileBlockListStore(store: sharedFiles))
        if let sender = content.person, blocks.isBlocked(sender) {
            content.sound = nil
            content.interruptionLevel = .passive
        }
        return content
    }

    override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        rewriter.rewrite(request, contentHandler: contentHandler)
    }

    override func serviceExtensionTimeWillExpire() {
        rewriter.deliverUnchanged()
    }
}
```

A blocked person's push then arrives quietly, without a sound and to the notification list only, as a mute's quiet
effect delivers it: an extension can't stop a push from being shown without an entitlement from Apple. The reader only
reads the file, so the extension never saves over the app's list. Before the device's first unlock the file can't be
read: ``BlockList/reader(from:)`` throws, and the rewriter shows the push as it came.

This kit imports no notifications kit, and NamusKitNotifications knows nothing of blocks: the extension, which imports
both, joins them.

### What the list logs

The list writes under "moderation.blocks": each block and unblock by the item's kind only (a person, a word, a topic or
a subject) with the list's size, a block refused for a full list, its saves and the merges of other devices' copies by
count, a start a wipe overtook, and what fails, by the error's case. ``FileBlockListStore`` writes under
"moderation.block-file": a file it can't read, parse, encode, save or remove, how many entries it left out, and a file
in a newer format that it leaves untouched. Neither ever writes a word, a topic or an identifier.

``BlockList/Reader``, ``VisibilityPolicy`` and ``ContentVisibility`` are pure value code and log nothing: the code that
reads them logs what it does with the answer.
