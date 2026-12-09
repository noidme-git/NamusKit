# ``NamusKitContactsUI``

The models behind an app's people screens: a contact list, a contact's profile, and invites, connecting
NamusKitContacts and NamusKitIdentity to NamusKitUI's views.

## Overview

The kit has no views of its own. Each screen is a SwiftUI view of the app's, made of NamusKitUI's components, over one
of three `@Observable` models that read the person's `ContactStore`, follow its changes, and do what the screen's
buttons ask:

- ``ContactListModel``: contacts in sections with an index, the requests waiting either way, the blocked, and search.
- ``ContactProfileModel``: one person, their safety number, and verify, nickname, mute, block, remove and share.
- ``InviteModel``: the person's own invite as a link or a code on the screen, and someone else's invite opened.

Every person a screen shows is a ``PersonSummary`` made of NamusKitUI's values: a name and a colour seed for an
`Avatar`, an `ImageReference`, a `VerificationKind` for a `VerificationBadge`, a `Presence`, and a ``SafetyNotice`` for
a `Banner` when someone may not be who they seem.

### Getting started

Give the models the person's contact store, and a ``ContactMessageDelivery`` that hands the requests and acceptances
they make to the app's transport:

```swift
struct Outbox: ContactMessageDelivery {
    let transport: Transport

    func deliver(_ message: ContactMessage) async throws {
        try await transport.send(message.data, to: message.recipient)
    }
}

let list = ContactListModel(contacts: store, delivery: Outbox(transport: transport), log: log)
await list.start()
```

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
                    if let verification = person.verification {
                        VerificationBadge(verification)
                    }
                }
            }
        }
    }
}
.searchable(text: $list.searchText)
```

A profile also needs the person's own public identity, for the safety number, and the app's ``MuteSettings``:

```swift
let profile = ContactProfileModel(
    id: contact.id,
    ownIdentity: identity.publicIdentity,
    contacts: store,
    mutes: mutes,
    log: log
)
```

Invites need the person's identity, which signs them, and the app's invite links:

```swift
let invites = InviteModel(
    identity: identity,
    profile: Profile(name: "Ada"),
    contacts: store,
    format: InviteLinkFormat(scheme: "https", host: "example.com", path: "/invite"),
    delivery: outbox,
    log: log
)
let link = try invites.makeLink()
```

### Safety

Keys can't change in place: someone on a new device is a new identity, as someone passing for them would be. So a
request or an invite from someone new whose name is like a contact's carries a
``SafetyNotice/Reason/looksLikeContact`` notice, and a profile whose app says its keys changed carries a
``SafetyNotice/Reason/keysChanged`` one until the person compares safety numbers again. Sharing passes on only
contacts whose keys the person checked, unless the app chooses otherwise.

### Logging

Each model writes what it does to the `Log` it's given: the list under "contacts-ui.list", a profile under
"contacts-ui.profile" and invites under "contacts-ui.invites". People and invites are written only redacted; names,
nicknames, links, safety numbers and searches never.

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
- ``OpenedInvite``

### Choices

- ``ContactListPolicy``
- ``InvitePolicy``

### Seams

- ``ContactMessageDelivery``
- ``MuteSettings``

### Errors

- ``PeopleError``
