# Getting started

Make a key, publish a note, follow what others publish, and send a private message.

## Make or restore a key

A ``PrivateKey`` signs everything its owner publishes. Keep it in NamusKitIdentity's `KeyRing`, over a secret store
such as NamusKitCore's `KeychainSecretStore`; the ring's `loadOrCreate(named:)` makes the key the first time:

```swift
import NamusKitCore
import NamusKitIdentity
import NamusKitNostr

let keychain = KeychainSecretStore(service: "com.example.app.keys")
let keys = KeyRing<PrivateKey>(secrets: keychain, namespace: "nostr-keys")
let key = try await keys.loadOrCreate(named: "main")
```

Share its ``PrivateKey/publicKey``, whose ``PublicKey/npub`` is the form people copy. To back the key up, seal it with
a passphrase the person chooses (NIP-49), and restore it from that backup, or from one another Nostr app made:

```swift
let backup = try await key.ncryptsec(passphrase: passphrase)

// On a new device, before the app makes a key there: saving replaces the key stored under the name.
let restored = try await PrivateKey(ncryptsec: backup, passphrase: passphrase)
try await keys.save(restored, named: "main")
```

At the standard strength each takes 64 MiB, and about as long as one guess at the passphrase does, so never run them
in a notification service extension. A key the person kept as an `nsec` opens with ``PrivateKey/init(nsec:)``.

## Connect to relays

Give each relay its URL, and put them in a pool:

```swift
let pool = RelayPool(relays: [
    Relay(url: URL(string: "wss://relay.example.com")!),
    Relay(url: URL(string: "wss://relay.example.org")!),
])
await pool.start()
```

Each relay reconnects by itself, with backoff, and moves to a new network when the device does. Follow one's
connection with ``Relay/stateUpdates()``.

## Publish an event

Build an ``UnsignedEvent``, sign it, and publish it under a ``PublishPlan``, which says which relays must accept it:

```swift
let note = try UnsignedEvent(author: key.publicKey, kind: .textNote, content: "Hello", createdAt: .now)
    .signed(with: key)

let result = await pool.publish(note, plan: PublishPlan())
switch result.verdict {
case .accepted: break
case .retry(let after): sendAgain(note, after: after)
case .held, .remake, .refused, .refusedLocally: report(result.verdict)
}
```

Each relay answers within its ``Relay/Configuration/publishTimeout``, and ``PublishResult/outcomes`` holds each answer.
A retry that's because the relays take no more for now, a `rate-limited:` answer or a pause the pool keeps on a relay's
writes, has a ``PublishResult/rateLimit`` with the wait to keep to; any other retry, such as a relay that didn't answer,
has none.
A relay that drops its socket before it answers gets the event again on its next socket.

## Subscribe

A ``Filter`` says which events you want. A subscription delivers the stored ones first, then
``SubscriptionUpdate/endOfStoredEvents``, then new ones as they come:

```swift
let filter = Filter(authors: [friend], kinds: [.textNote], limit: 100)
for await update in try await pool.subscribe(to: [filter]) {
    switch update {
    case .event(let event, _): timeline.insert(event)
    case .endOfStoredEvents: timeline.isLoading = false
    case .closed(let reason, let relay): note(reason, from: relay)
    }
}
```

Every event is checked to be authentic and to match the filter, and comes once, however many relays send it. Cancel
the task, or call ``RelayPool/unsubscribe(_:)``, to close the subscription.

## Send a private message

Private messages (NIP-17) are rumors, unsigned, sealed by the sender and gift-wrapped for each recipient, so relays
see neither who wrote them nor what they say. The sender's ``NostrSigner`` seals and signs: a ``LocalSigner`` for a
key the app keeps, or a signer that keeps the key elsewhere. Wrap one for the recipient and one for yourself, for your
other devices:

```swift
let wrapping = GiftWrapping()
let signer = LocalSigner(key)
let message = UnsignedEvent.directMessage("See you at eight", from: signer.publicKey, to: [friend], createdAt: .now)
for recipient in [friend, signer.publicKey] {
    let wrap = try await wrapping.wrap(message, for: recipient, sealedBy: signer, at: .now)
    _ = await pool.publish(wrap, plan: PublishPlan())
}
```

To read yours, subscribe to the gift wraps addressed to you, reading on with a ``ReadCursor`` from where you got to,
and unwrap each:

```swift
// Wraps are dated up to `dateSpread` in the past, so read on from that much before the newest one read, however
// long ago that was.
let cursor = ReadCursor(
    store: UserDefaultsKeyValueStore(), key: "inbox", overlap: wrapping.dateSpread, longestLookBack: nil
)
let inbox = Filter(kinds: [.giftWrap], tags: ["p": [key.publicKey.hexEncodedString()]])
for await case .event(let wrap, _) in try await pool.subscribe(to: [inbox], resume: cursor) {
    // Anyone can send you a wrap, so one that doesn't open is skipped, never the end of the inbox.
    guard let rumor = try? await wrapping.unwrap(wrap, with: signer) else { continue }
    show(rumor.content, from: rumor.author)
}
```

``GiftWrapping/unwrap(_:with:)-(_,NostrSigner)`` checks that the rumor's author is the seal's signer, so the sender can
be trusted. The cursor asks each relay only for the wraps since the newest it sent, less the overlap, on every new
socket and at the next launch, and moves on only once a relay has sent all it holds; the subscription still delivers
each wrap once.

## Present credentials to a relay

Some relays serve an event only to the keys it's addressed to, and challenge each socket for credentials (NIP-42).
Give such a relay a ``RelayCredential`` for each key to present, with the ``NostrSigner`` that signs its logins:

```swift
let relay = Relay(
    url: URL(string: "wss://inbox.example.com")!,
    credentials: [RelayCredential(signer: LocalSigner(key))],
    configuration: Relay.Configuration(challengeTimeout: .seconds(2))
)
```

With a ``Relay/Configuration/challengeTimeout``, each new socket waits that long for the relay's challenge, answers it,
and only then subscribes. A challenge that comes later is answered too, and the subscriptions and events the relay
refused for want of credentials are sent again once it accepts a key. If it accepts none, or gives no challenge or
no verdict within ``Relay/Configuration/credentialTimeout``, the refusal is final: the subscription ends with
``SubscriptionUpdate/closed(_:relay:)`` and the publish with ``PublishOutcome/refused(_:)``. Later refusals on the
same socket are then final at once, until the relay challenges again.

A signer that keeps the key elsewhere may take a while to sign, or say no. The credential timeout counts its time
too, even for a signer that never returns: a key whose login isn't signed by then counts as refused, like one the
relay gave no verdict on. A login belongs to its socket, so one signed after a new challenge or a new socket is never
sent. A socket presents at most
``Relay/Configuration/maxCredentialsPerSocket`` keys, 16 by default: the first given, each once.

A relay that asks for more than the key, such as proof that the app is genuine, reads it from the login's tags. Make
them for each challenge with ``LoginTags``, from the ``LoginContext`` the login answers:

```swift
let credential = RelayCredential(signer: signer) { context in
    [Event.Tag("proof", [try await proof(for: context.relay, challenge: context.challenge)])]
}
await relay.setCredentials([credential])
```

If they throw, the login goes without them, and the relay decides. A relay may report on a login, or on anything
else, in messages of a type of its own: they come on ``Relay/otherFrames``, each an ``OtherFrame`` holding the relay's
own text, to check before acting on it.

## Log what it does

Give relays and pools a NamusKitCore `Log`: a relay logs under "nostr.relay" and a pool under "nostr.pool", with
URLs, keys and IDs redacted, never an event's content, a login's challenge or proof tags, or a relay's text, and a
relay's connection logs under NamusKitRealtime's "realtime" categories. The connector and the network monitor a relay
makes by default log nothing, so pass ones made with the same log to have them log too:

```swift
let log = Log(category: "app", sink: SystemLogSink(subsystem: "com.example.app"), redactor: redactor)
let relay = Relay(
    url: URL(string: "wss://relay.example.com")!,
    connector: URLSessionWebSocketConnector(log: log),
    networkMonitor: SystemNetworkMonitor(log: log),
    log: log
)
let pool = RelayPool(relays: [relay], log: log)
```

## Test without a network

A ``Relay`` takes any NamusKitRealtime `WebSocketConnector`, so a test can play the relay with a `ScriptedServer`,
reading what the relay sends with ``ClientMessage/init(parsing:)`` and answering with ``RelayMessage/encoded()``:

```swift
let server = ScriptedServer()
let relay = Relay(url: url, connector: server, networkMonitor: nil, clock: clock)
await relay.start()
let socket = try await server.nextSocket()
socket.accept()

let publishing = Task { await relay.publish(event) }
guard case .text(let text) = try await socket.nextSentMessage(),
      case .event(let sent) = try ClientMessage(parsing: text) else { return }
socket.deliver(.text(RelayMessage.eventResult(eventID: sent.id, isAccepted: true, reason: RelayReason("")).encoded()))
#expect(await publishing.value == .accepted(RelayReason("")))
```
