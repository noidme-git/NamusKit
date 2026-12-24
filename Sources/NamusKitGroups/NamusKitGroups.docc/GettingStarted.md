# Getting started

Create a group, deliver its changes, answer invitations, send and read its messages, and handle what can't be done
yet.

## Create the store

A ``GroupStore`` needs the app's identity, which signs its changes and messages and opens the keys sealed to it, a file
store for the groups' histories, and a secret store for their keys. Use one store per namespace, in one process: two
stores writing the same group, such as an app's and its extension's, can overwrite each other's changes.

```swift
import NamusKitCore
import NamusKitGroups
import NamusKitIdentity

let identities = KeyRing<Identity>(secrets: keychain, namespace: "identities")
let identity = try await identities.loadOrCreate(named: "main")
let groups = GroupStore(
    identity: identity,
    files: DiskFileStore(directory: dataDirectory, protection: .completeUntilFirstUserAuthentication),
    secrets: keychain
)

var registry = Registry()
groups.register(into: &registry) // the app's data wipe forgets every group
```

Show the groups, and keep showing them as they change:

```swift
for await states in try await groups.updates() {
    model.groups = states.filter { $0.member(identity.fingerprint) != nil }
}
```

## Create a group and deliver it

Creating a group makes its first key and seals it to every member. Every call that changes a group returns a
``GroupStore/Report``: deliver each of its deliveries to its recipient, over any transport.

```swift
let report = try await groups.create(named: "Climbing", members: [ada, grace])
for delivery in report.deliveries {
    try await transport.send(delivery.data, to: delivery.recipient)
}
```

## Receive

Pass everything another member's store made for you to ``GroupStore/receive(_:)``. Every delivery is signed by its
sender, and the store takes it only from a member of the group. The report says what changed, in the order it applies,
for the lines a conversation shows, and which changes it showed before are no longer in effect. Deliver its deliveries
too: when a member leaves, the admin who ranks first rotates the key as soon as their store hears of it.

```swift
let report = try await groups.receive(data)
if let invitation = report.invitation {
    inbox.showInvitation(invitation) // see below
    return
}
for change in report.changes {
    conversation.showLine(for: change, in: report.state)
}
for change in report.revokedChanges {
    conversation.showUndone(change)
}
for delivery in report.deliveries {
    try await transport.send(delivery.data, to: delivery.recipient)
}
if report.isMissingChanges {
    try await transport.askForHistory(of: report.state.id)
}
```

A change can arrive before one it follows; it waits, and the report says so. Ask any member for the group's history,
and have their app answer with ``GroupStore/makeHistoryDelivery(of:to:)``, which also carries the keys of the recent
epochs you may read. ``GroupStore/changes(in:)`` rebuilds a conversation's lines from the changes in effect.

## Answer invitations

When someone creates a group with you or adds you to one, including one you'd left, the store keeps nothing until you
answer. The report's invitation shows the group and who added you; check them against your contacts, or ask the person,
taking as long as you need.

```swift
var accepted = await contacts.isTrusted(invitation.inviter.fingerprint)
if !accepted {
    accepted = await person.confirms(invitation)
}
if accepted {
    let report = try await groups.accept(invitation)
    deliver(report.deliveries)
}
// To decline, drop the invitation.
```

## Change the group

Check the rules before showing an action, then apply it and deliver what it returns. A change of who's in the group
rotates the key: members get the new key, someone added gets the whole history, and someone taken out gets the change
but never the new key.

```swift
if state.allows(.remove(grace.fingerprint), by: identity.fingerprint) {
    let report = try await groups.apply(.remove(grace.fingerprint), to: state.id)
    deliver(report.deliveries)
}

deliver(try await groups.apply(.leave, to: state.id).deliveries)
```

## Send and read messages

Seal a message for the group, and send the data to its members however the app reaches them: one by one, or through a
relay they all read. Only the group's identifier, the epoch and an identifier of the key can be read without the key.

```swift
do {
    let data = try await groups.seal(Data(text.utf8), in: state.id)
    try await relay.publish(data, topic: state.id.hexEncodedString())
} catch GroupsError.keyRotationNeeded {
    // Someone left and nobody has rotated the key yet: rotate it, deliver it, then seal again.
    deliver(try await groups.apply(.rotateKey, to: state.id).deliveries)
}
```

```swift
do {
    let message = try await groups.open(data)
    conversation.append(message.content, from: message.sender)
} catch GroupsError.unknownEpoch {
    // Its key may still be on its way: keep a few such messages a while, and try them again after a delivery.
    waiting.keep(data, in: state.id, atMost: 20, for: .seconds(7 * 24 * 60 * 60))
} catch GroupsError.epochTooOld {
    // Its key is gone, or it's from before you joined.
    conversation.appendPlaceholder()
}
```

Bound what waits. Anyone who can read the group's messages in transit can make ones that throw
``GroupsError/unknownEpoch``, since the group's identifier, the epoch and the key's identifier are readable without the
key, and the store can't tell a made-up key identifier from a rotation still on its way. So keep at most a few such
messages per group, oldest out first, and drop each once ``GroupStore/Limits/previousEpochLifetime`` has passed or once
``GroupStore/open(_:)`` throws ``GroupsError/epochTooOld`` for it.

A message can arrive after its sender left or was taken out: it opens for ``GroupStore/Limits/formerMemberGrace``
after your store learned they were out, since they held its key, and after that ``GroupStore/open(_:)`` throws
``GroupsError/senderNotAMember``, so someone out of the group can't go on sending under a key they kept. A copy of a
message opens as often as it's delivered: give your messages identifiers of your own and drop repeats.

## With NamusKitMessaging

NamusKitMessaging seals a group's messages to each member in turn, and reads who they are from the store: give its
`Messenger` a `GroupStoreMembership` over your store, and name a group's conversation by its ``GroupID``. The messenger
then sends to the group's members as the store holds them, and takes in what a sender sends while
``GroupStore/admitsMessage(from:in:)`` says the group admits them, by the same grace ``GroupStore/open(_:)`` gives.

```swift
let membership = GroupStoreMembership(store: groups)
let messenger = Messenger(identity: identity, store: messages, outbox: outbox, groups: membership)
try await messenger.send(Message.Body(text: "Lunch?"), in: Conversation.ID(group: state.id))
```

## Keep old keys from lingering

Each read of a group drops the keys of earlier epochs once ``GroupStore/Limits`` no longer keeps them. A group nobody
reads keeps them until it's read, so run ``GroupStore/removeExpiredKeys()`` from time to time, for example from a
background task.

Removing a key from the secret store rewrites the group's stored keys, and a store in another process doesn't know when
the app's store writes them. So make the store of an extension that only opens messages with
`removesExpiredKeysWhenReading: false`: it never uses an expired key, and leaves removing them to the app.

A group whose history can't be read, because it's damaged or a newer version of the app wrote it, is left out of
``GroupStore/groups()``; ``GroupStore/unreadableGroups()`` lists it, so the app can offer to remove it. It lists a group
whose keys can't be read too; such a group stays in ``GroupStore/groups()``, which reads no keys, but the calls that
use its keys throw.

## Know the limits

A group's history keeps every change, and a new member receives all of it. A creation names every first member and goes
to each of them, so a group of 1,000 makes 999 deliveries of about 66 KB. Keep groups that change often small, and see
<doc:DataFormats> for what each format holds.
