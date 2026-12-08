# Running in the background

What iOS lets a Bluetooth mesh do while the app isn't in front, and how to set the app up for it.

## Overview

iOS keeps Bluetooth working for a backgrounded app only with the right background modes, and even then it does less
than in the foreground. A mesh still links, relays and delivers in the background, but finds new devices more slowly.

### Turn on the background modes

Add both to `UIBackgroundModes` in the Info.plist:

- `bluetooth-central`, so the radio keeps scanning, connecting and receiving.
- `bluetooth-peripheral`, so the radio keeps advertising and accepting writes and subscriptions.

### What changes in the background

- **Advertising.** A backgrounded app's service ID moves to an "overflow" area of the advertisement, which only
  other iOS devices scanning for that same service ID can see. Two backgrounded iPhones still find each other, more
  slowly; devices of other kinds may not see a backgrounded iPhone at all. The local name isn't advertised.
- **Scanning.** Scans in the background must name a service, which ``BluetoothRadio`` always does, and the system
  scans less often, so new devices take longer to appear. Repeated discoveries of one device are coalesced.
- **Links stay up.** Links already open keep carrying datagrams, so the mesh goes on relaying and delivering.
- **Timers.** The app may be suspended between Bluetooth events. The mesh's announces and timeouts run when the app
  runs, so a peer may stay listed longer than ``Mesh/Policy/peerTimeout`` while the app is suspended, and leaves
  when it runs again.

### Relaunch for Bluetooth events

With a restoration identifier, iOS relaunches an app it ended for memory when a Bluetooth event comes for it, and
hands back its connections:

```swift
let radio = BluetoothRadio(
    serviceID: serviceID,
    characteristicID: characteristicID,
    restorationIdentifier: "mesh"
)
```

Pass one only when both background modes are on, or CoreBluetooth stops the app. Create and start the radio and the
mesh early in every launch, such as in the app delegate's launch method, so the system finds the managers it's
restoring. A person who force-quits the app turns relaunch off until they open it again.

### Battery

Scanning and advertising cost battery whether or not devices are near. Stop the mesh with ``Mesh/stop()`` when the
app has no use for it, such as when the person turns the feature off, and start it again when they turn it back on.
