# ``NamusKitMesh``

A Bluetooth LE mesh: nearby devices find each other, announce who they are, and relay packets for each other, so a
message reaches devices out of range of its sender.

## Overview

A ``Mesh`` runs over a ``Mesh/Radio``. ``BluetoothRadio`` takes both Bluetooth roles at once, advertising and
scanning for a service the app picks, so two devices link whichever starts first. ``InMemoryRadio`` simulates many
devices in one process for tests.

- **Peers.** Each device announces its public identity, from NamusKitIdentity, with up to 512 bytes of the app's own,
  such as a display name. Announces are signed, so every ``Mesh/Peer`` has an identity that's been checked. A device's
  address in packet headers is a short random peer ID that changes every
  ``Mesh/Policy/peerIDLifetime``; peers are known by their identity's fingerprint, which doesn't.
- **Messages.** ``Mesh/broadcast(_:)`` sends to every device in reach, ``Mesh/send(_:to:)`` to one peer. Every message
  is signed, and delivered only once its signature checks against its sender's announce.
- **Relaying.** Every packet carries a hop limit and a random ID. Devices remember the IDs they've seen, so a copy
  that comes back is dropped, and relay what's new after a random delay, until the hop limit runs out. In a dense
  mesh each relays a broadcast only by chance, and skips its relay when it hears a neighbour's first. A packet for
  one peer goes only over the link to it once it's a neighbour.
- **Fragments.** A packet longer than a link's datagrams is split for that link and joined at its other end, so
  links of any length mix. Fragments that stop coming are dropped after ``Mesh/Policy/fragmentTimeout``.
- **Write queues.** Each link has its own queue, written as fast as the radio takes datagrams. Announces go first,
  then this device's own messages, then relays, and a full queue drops relays first.
- **State.** ``Mesh/states()`` reports whether Bluetooth is on and allowed, whether the mesh is scanning, and the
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
    for await state in await mesh.states() {
        showNearby(state.peers)          // each with .identity, .announcement and .hopCount
        showBluetooth(state.availability) // .poweredOff, .unauthorized, ...
    }
}

Task {
    for await message in await mesh.messages() {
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

let alice = Mesh(radio: a, identity: Identity(), policy: policy, clock: testClock)
```

Give the mesh a clock the test moves, so announces, relay delays and timeouts happen when the test says.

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
