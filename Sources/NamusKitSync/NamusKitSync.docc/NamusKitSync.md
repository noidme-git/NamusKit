# ``NamusKitSync``

An outbox that sends each item once, retries until a transport accepts it, follows its receipts, routes across
transports, and picks up where it left off after a relaunch; and a filter that drops copies of items received twice.

## Overview

An ``Outbox`` holds what an app has to send, such as messages, receipts and updates, until it gets there. The app
gives it the ways items can go, its ``Outbox/Transport``s, in the order to try them: a direct link to a nearby device,
say, then a server. Each item goes by the first transport that can carry it now, and falls back to the next when one
doesn't take it.

- **Sent once.** Until a transport accepts an item, the outbox tries it again after a growing wait, its policy's
  `Backoff` from NamusKitCore,
  until it expires or the transports have refused it as often as its ``Outbox/Policy`` allows. Once a transport accepts it, the outbox doesn't send it again, except as the
  policy says: to back up a direct link that doesn't keep what it accepts, and once more after a long wait without a
  delivery receipt, before a server drops its copy. Items that aren't delivered in time fail as expired.
- **Receipts.** Delivery and read receipts move items on through ``Outbox/acknowledge(_:from:as:)``. Receipts that
  repeat, come out of order, or come before their item, are safe.
- **States.** Every change in an item's ``DeliveryState`` (queued, sending, accepted, delivered, read, or failed) comes
  through ``Outbox/updates()``, so a screen can show its ticks.
- **Order.** Items to one destination go one at a time, more urgent ones first, so a message someone just wrote
  doesn't wait behind a backlog, and those of one priority first sent in the order they were added. The outbox doesn't
  pace its sends: a transport whose server limits how fast a client writes paces its own, by each item's priority.
- **Replacing.** An item with an ``Outbox/Item/replacementKey`` takes the place of the items for its destination with
  that key that no transport has accepted yet, so an edit made offline goes instead of the version it edits.
- **Relaunches.** Items are saved in a `FileStore` from NamusKitCore, encoded with NamusKitWire, so a relaunch goes on
  with them. Payloads rest in the store as they were added, so protect its files and keep them out of backups.

On the receiving side, a ``DuplicateFilter`` remembers the identifiers of recent items, so a copy that arrives by a
second transport, or again after a lost receipt, is dropped.

## Getting started

Make a transport for each way items can go. A server that stores items until their destination fetches them keeps
what it accepts; a direct link doesn't, so the outbox backs it up:

```swift
import NamusKitCore
import NamusKitSync

struct ServerTransport: Outbox.Transport {
    let server: MessageServer

    func canCarry(_ item: Outbox.Item) async -> Bool {
        await server.isConnected
    }

    func send(_ item: Outbox.Item) async -> Outbox.SendOutcome {
        switch await server.store(item.payload, id: item.id, for: item.destination) {
        case .stored: .accepted
        case .invalid: .refused
        case .tooManyRequests(let wait): .rateLimited(retryAfter: wait)
        case .serverError, .timedOut, .cancelled: .unavailable
        }
    }
}

struct NearbyTransport: Outbox.Transport {
    let links: NearbyLinks

    var keepsAcceptedItems: Bool { false }

    func canCarry(_ item: Outbox.Item) async -> Bool {
        await links.isConnected(to: item.destination)
    }

    func send(_ item: Outbox.Item) async -> Outbox.SendOutcome {
        await links.write(item.payload, to: item.destination) ? .accepted : .unavailable
    }
}
```

Create the outbox once, where the app starts, and start it once the app can read its files:

```swift
let outbox = Outbox(
    transports: [NearbyTransport(links: links), ServerTransport(server: server)],
    store: DiskFileStore(
        directory: .applicationSupportDirectory.appending(path: "Outbox"),
        protection: .completeUntilFirstUserAuthentication
    ),
    policy: Outbox.Policy(lifetime: .seconds(5 * 86_400), redeliveryDelay: .seconds(2 * 86_400)),
    log: log
)
try await outbox.start()
```

Here the server keeps items for 3 days, so the outbox sends one more copy of an undelivered item after 2, and gives up
after 5. For a data wipe, add the outbox's step to the app's registry with ``Outbox/register(into:)``.

Add what to send, and follow what happens to it:

```swift
await outbox.add(Outbox.Item(id: message.id, destination: contact.id, payload: encoded, priority: .high))

for await update in await outbox.updates() {
    conversation.setState(update.state, ofMessage: update.id)
}
```

Pass receipts on once you know who sent them, and tell the outbox when a transport may have come up:

```swift
await outbox.acknowledge(receipt.messageID, from: receipt.sender, as: .read)
await outbox.retry()                    // The network is back.
await outbox.resend(to: contact.id)     // A direct link to them connected, or their keys changed.
```

Drop copies of what arrives twice:

```swift
var received = DuplicateFilter<String>(capacity: 5_000)

func receive(_ message: Message) {
    guard received.insert(message.id) else { return }
    show(message)
}
```

In tests, give the outbox an `InMemoryFileStore`, a clock you move by hand, and a `now` that follows it.

## Topics

### Sending

- ``Outbox``
- ``Outbox/Item``
- ``Outbox/Priority``

### Transports

- ``Outbox/Transport``
- ``Outbox/SendOutcome``

### Policy

- ``Outbox/Policy``

### States and receipts

- ``DeliveryState``
- ``Outbox/Update``
- ``Outbox/Receipt``

### Receiving

- ``DuplicateFilter``
