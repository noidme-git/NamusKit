# Getting started

Create a group, deliver its changes, send and read its messages, and handle what can't be done yet.

## Create the store

A ``GroupStore`` needs the app's identity, which signs its changes and messages and opens the keys sealed to it, a file
store for the groups' histories, and a secret store for their keys. Decide whose groups you take: the store asks before
keeping a group someone added you to.

```swift
import NamusKitCore
import NamusKitGroups
import NamusKitIdentity

let identity = try await IdentityStore(secrets: keychain).loadOrCreate(named: "main")
let groups = GroupStore(
    identity: identity,
    files: DiskFileStore(directory: dataDirectory, protection: .completeUntilFirstUserAuthentication),
    secrets: keychain,
    acceptsInvitation: { inviter in contactIDs.contains(inviter.fingerprint) }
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

Pass everything another member's store made for you to ``GroupStore/receive(_:)``. The report says what changed, in the
order it applies, for the lines a conversation shows. Deliver its deliveries too: when a member leaves, the admin who
ranks first rotates the key as soon as their store hears of it.

```swift
let report = try await groups.receive(data)
for change in report.changes {
    conversation.showLine(for: change, in: report.state)
}
for delivery in report.deliveries {
    try await transport.send(delivery.data, to: delivery.recipient)
}
if report.isMissingRecords {
    try await transport.askForRecords(of: report.state.id)
}
```

A record can arrive before one it follows; it waits, and the report says so. Ask any member for the group's records,
and have their app answer with ``GroupStore/delivery(of:to:)``, which also carries the keys of the recent epochs you may
read.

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
relay they all read. Only the group's identifier and the epoch can be read without the key.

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
    // The rotation that starts its epoch is still on its way: keep the message and try again later.
    pending.append(data)
} catch GroupsError.epochTooOld {
    // Its key is gone, or it's from before you joined.
    conversation.appendPlaceholder()
}
```

A copy of a message opens as often as it's delivered: give your messages identifiers of your own and drop repeats.
