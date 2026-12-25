# ``NamusKitContactsUI``

The models behind an app's people screens: a contact list, a contact's profile, and invites, connecting
NamusKitContacts and NamusKitIdentity to NamusKitUI's views.

## Overview

The kit has no views of its own. Each screen is a SwiftUI view of the app's, made of NamusKitUI's components, over one
of three `@Observable` models that read the person's `ContactStore` and the app's `BlockList` from NamusKitModeration,
follow their changes, and do what the screen's buttons ask:

- ``ContactListModel``: contacts in sections, the requests waiting either way, the blocked, and search.
- ``ContactProfileModel``: one person, their safety number, and answer, verify, nickname, mute, block, remove and
  share.
- ``InviteModel``: the person's own invite as a link or a code on the screen, and someone else's invite or contact
  card received.

Every person a screen shows is a ``PersonSummary`` made of NamusKitUI's values: a name and a colour seed for an
`Avatar`, an `ImageReference`, the `VerificationKind`s for `VerificationBadge`s, a `Presence`, and a ``SafetyNotice``
for a `Banner` when someone may not be who they seem.

### Getting started

Give the models the person's contact store, the app's block list, and a ``ContactMessageDelivery`` that hands the
requests and acceptances they make to the app's transport. The block list is the app's one list, which its other
screens block people in too, and which the store asks through its `isBlocked`: a block made anywhere shows on every
screen, and the store turns away the blocked person's requests.

```swift
struct Outbox: ContactMessageDelivery {
    let transport: Transport

    func deliver(_ message: ContactMessage) async throws {
        try await transport.send(message.data, to: message.recipient)
    }
}

let blocks = BlockList(store: FileBlockListStore(store: files), log: log)
try await blocks.start()
let reader = blocks.reader
let store = ContactStore(identity: identity, files: files, isBlocked: { reader.isBlocked(PersonID($0)) })

let list = ContactListModel(contacts: store, blocks: blocks, delivery: Outbox(transport: transport), log: log)
await list.start()
```

The models name each person in the block list by their fingerprint's `PersonID`, as NamusKitContacts does, so a person
is the same one in the block list whichever kit blocked them. Give NamusKitChatMessaging's inbox the same list, and a
person blocked here leaves the chat list at once. NamusKitModeration's article "Blocking" shows the rest: blocking
from NamusKitUI's safety menu, and quieting a blocked person's pushes in a notification service extension.

Show the list with NamusKitUI:

```swift
List {
    if !list.receivedRequests.isEmpty {
        Section("Requests") {
            ForEach(list.receivedRequests) { person in
                ListRow(person.name, subtitle: person.notice?.title) {
                    Avatar(person.name, colorSeed: person.colorSeed)
                }
            }
        }
    }
    ForEach(list.sections) { section in
        Section(section.title) {
            ForEach(section.people) { person in
                ListRow(person.name) {
                    Avatar(person.name, colorSeed: person.colorSeed)
                } trailing: {
                    ForEach(person.verifications) { verification in
                        VerificationBadge(verification)
                    }
                }
            }
        }
    }
}
.searchable(text: $list.searchText)
```

A profile also needs the person's own public identity, for the safety number, and the app's `MuteList` from
NamusKitNotifications if it keeps mutes: the same list its notifier follows, so muting someone on their profile
mutes the notifications about them.

```swift
let profile = ContactProfileModel(
    id: contact.id,
    ownIdentity: identity.publicIdentity,
    contacts: store,
    blocks: blocks,
    delivery: outbox,
    mutes: mutes,
    log: log
)
```

Previews can use ``InMemoryContactMessageDelivery``, a `BlockList` over an `InMemoryBlockListStore`, and a `MuteList`
over an `InMemoryFileStore`.

Invites need the person's identity, which signs them, the app's invite links, and the block list's reader, which says
whether the person blocked whoever an invite is from:

```swift
let invites = InviteModel(
    identity: identity,
    profile: Profile(name: "Ada"),
    contacts: store,
    blocks: blocks.reader,
    format: InviteLinkFormat(scheme: "https", host: "example.com", path: "/invite"),
    delivery: outbox,
    log: log
)
let link = try invites.makeLink()
```

### Safety

Keys can't change in place: someone on a new device is a new identity, as someone passing for them would be. So a
request, an invite or a card from someone new whose name is like a contact's carries a
``SafetyNotice/Reason/looksLikeContact`` notice, and a contact whose keys the app says changed carries a
``SafetyNotice/Reason/keysChanged`` one, in the list and on their profile, until the person compares safety numbers
again. A request with the code on the screen is accepted without asking only if the app turns that on (see
``InvitePolicy``), and never when its name is like a contact's. Sharing passes on only contacts whose keys the person
checked, unless the app chooses otherwise.

### Logging

Each model writes what it does to the `Log` it's given: the list under "contacts-ui.list", a profile under
"contacts-ui.profile" and invites under "contacts-ui.invites". People and invites are written only redacted; names,
nicknames, links, safety numbers and searches never. A block the app's block list turns down is written by its
error's type and case alone, `ModerationError.listFull`; the list writes its own changes under "moderation.blocks", by
the kind of thing blocked and never by whom.

## Topics

### Screens

- ``ContactListModel``
- ``ContactProfileModel``
- ``InviteModel``

### People

- ``PersonSummary``
- ``ContactSection``
- ``SafetyNotice``
- ``ContactCard``

### Invites

- ``InviteLink``
- ``InviteLinkState``
- ``ReceivedInvite``

### Choices

- ``ContactListPolicy``
- ``ContactProfilePolicy``
- ``InvitePolicy``

### Seams

- ``ContactMessageDelivery``
- ``InMemoryContactMessageDelivery``

### Errors

- ``ContactsUIError``
