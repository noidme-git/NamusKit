# ``NamusKitMesh``

A Bluetooth LE mesh: nearby devices find each other, announce who they are, and relay packets for each other, so a
message reaches devices out of range of its sender.

## Overview

A ``Mesh`` runs over a ``Mesh/Radio``. ``BluetoothRadio`` takes both Bluetooth roles at once, advertising and
scanning for a service the app picks, so two devices link whichever starts first. ``InMemoryRadio`` simulates many
devices in one process for tests.

- **Peers.** Each device announces its public identity, from NamusKitIdentity, with up to 512 bytes of the app's own,
  such as a display name. Announces are signed, so every ``Mesh/Peer`` has an identity that's been checked. A device's
  address in packet headers is a short peer ID, derived from its key and a fresh random nonce, that changes every
  ``Mesh/Policy/peerIDLifetime``: anyone can check that an ID is the announcing device's, so no other device can claim
  it. Peers are known by their identity's fingerprint, which doesn't change. A peer is a neighbour only once it has
  signed a challenge sent on its link, so a passed-on announce can't pose as one.
- **Messages.** ``Mesh/broadcast(_:)`` sends to every device in reach, ``Mesh/send(_:to:)`` to one peer. Every message
  is signed, and delivered or relayed only once its signature checks against its sender's announce.
- **Relaying.** Every packet carries a hop limit and a random ID. Devices remember the packets they've taken, so a
  copy that comes back is dropped, and relay what's new after a random delay, until the hop limit runs out. A relay
  leaves out the neighbours it has heard a copy from, and is called off when that's all of them. In a dense mesh each
  device relays a broadcast only by chance. A packet for one peer goes only over the link to it once it's a
  neighbour.
- **Bounds.** The mesh holds at most ``Mesh/Policy/maximumPeers`` peers, a bounded number of packets it has seen, relays
  waiting and messages waiting for their sender's announce, so a device announcing many identities or sending junk can't
  make it grow without limit. The room for peers, packets seen and messages waiting is shared fairly, so a device in
  range flooding, under one identity or ever new ones, can't take all of it. Peers share it by the neighbour their
  announces came through: one share for each identity proved on a link, and one for each link that proves none. A device
  linked twice that proves one identity on both links holds one share, and no device adds peers past one share for each
  link it opens, however many identities it makes. A neighbour's peers make room for another's only while it holds at
  least as many. The packets seen share the room by the link they came over, then by the identity that signed them: a
  link holding no more than an equal share keeps every packet, and a flood over one link pushes out another's only while
  that one holds more, its chattiest signers' oldest packets first. What a bounded memory can't stop is a flood pushing
  out packets from a link busier than its share, or that came over the flooding link itself, from the device at its
  other end or beyond it: a copy of such a packet replayed within ``Mesh/Policy/packetLifetime`` is taken again.
  Messages waiting for their sender's announce, which nothing has checked yet, share theirs by the link they came over:
  when it's full, the oldest from the link holding the most goes, so a flood over one link pushes out its own, and
  another link's only while that one holds more.
- **Fragments.** A packet longer than a link's datagrams is split for that link and joined at its other end, so
  links of any length mix. Fragments that stop coming are dropped after ``Mesh/Policy/fragmentTimeout``.
- **Write queues.** Each link has its own queue, written as fast as the radio takes datagrams. Announces go first,
  then this device's own messages, then relays, and a full queue drops relays first.
- **State.** ``Mesh/stateUpdates()`` reports whether Bluetooth is on and allowed, whether the mesh is scanning, and the
  peers it reaches.

The mesh carries messages to devices it reaches now. It doesn't keep them for devices out of reach, acknowledge
them, or encrypt them: pair it with an outbox for delivery later, and seal private payloads to their recipient.

## Getting started

Add `NSBluetoothAlwaysUsageDescription` to the app's Info.plist. Pick two random UUIDs, one for the service and one
for the characteristic, and use them in every build of the app that should mesh together.

```swift
import NamusKitIdentity
import NamusKitMesh

let radio = BluetoothRadio(serviceID: serviceID, characteristicID: characteristicID)
let mesh = Mesh(radio: radio, identity: identity, announcement: Data("Sam".utf8))
await mesh.start()

Task {
    for await state in mesh.stateUpdates() {
        showNearby(state.peers)          // each with .identity, .announcement and .hopCount
        showBluetooth(state.availability) // .poweredOff, .unauthorized, ...
    }
}

Task {
    for await message in mesh.messages() {
        show(message.payload, from: message.sender)
    }
}

try await mesh.broadcast(Data("Hello, everyone nearby".utf8))
try await mesh.send(sealedNote, to: friend.fingerprint)
```

### Testing with several devices

``InMemoryAirspace`` makes radios that are in range only when a test connects them, so a test can lay out a chain or
a crowd, and move devices in and out of range:

```swift
let airspace = InMemoryAirspace()
let a = await airspace.makeRadio()
let b = await airspace.makeRadio()
let c = await airspace.makeRadio(maximumDatagramLength: 20) // an old device: everything is fragmented
await airspace.connect(a, b)
await airspace.connect(b, c) // a reaches c only through b

let clock = ManualClock() // from NamusKitTesting
let alice = Mesh(radio: a, identity: Identity(), policy: policy, clock: clock, now: { clock.date })
```

Give the mesh a clock the test moves, so announces, relay delays and timeouts happen when the test says.

Call ``Mesh/stop()`` when the app is done with a mesh. A mesh released while running stops its radio too, but only
after it has gone.

## Topics

### The mesh

- ``Mesh``
- ``Mesh/Policy``
- ``Mesh/State``
- ``Mesh/Peer``
- ``Mesh/Message``
- ``MeshError``

### Radios

- ``Mesh/Radio``
- ``Mesh/RadioEvent``
- ``Mesh/Availability``
- ``Mesh/LinkID``
- ``BluetoothRadio``
- ``InMemoryAirspace``
- ``InMemoryRadio``

### Articles

- <doc:RunningInTheBackground>
