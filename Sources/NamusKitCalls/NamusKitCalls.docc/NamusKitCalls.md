# ``NamusKitCalls``

Call states, the system's call screen, ringing, and VoIP pushes: everything about a call except its media and its
signalling, which stay the app's.

## Overview

A ``CallCenter`` keeps an app's calls. It moves each one through its states with a ``CallStateMachine``, from ringing
to connecting, connected, reconnecting, on hold, and ended with a ``CallEndReason``, and keeps three things in step:

- **The system's call screen.** A ``CallSystem`` shows the calls where the person expects them: ``CallKitSystem``
  rings on the lock screen and keeps the system's recent calls on iOS, and ``InAppCallSystem`` leaves calls to the
  app's own screens where there's no CallKit. What the person does there, such as answering, comes back to the center.
- **The app's media.** The center prepares, starts and stops a ``CallMediaEngine`` the app implements, such as a
  WebRTC peer connection, in the order things happened, and tells it when the system's audio session turns on and
  off. It owns each call's media from the moment the call comes in or starts until it ends, answered or not. What
  the person does with the media beyond that, where the sound plays (``AudioOutput``), the camera and who else
  joins, goes to the app's ``CallMediaService``, which a call screen calls.
- **Time.** Rings, connections and reconnections run out after the time its ``CallCenter/Policy`` gives them, on a
  clock the app injects.

A ``CallHistoryStore`` follows the center from launch and keeps every call that ends as a ``CallRecord``, in a file,
so a call missed while no screen was open is in the history; a calls list only reads it.

One call is active at a time. With ``CallCenter/CallWaiting``, a call that comes in during another rings, and answering
it puts the other on hold or ends it; without it, the new call is turned away as busy.

A ``VoIPPushReceiver`` takes VoIP pushes, from ``PushKitSource`` on iOS. iOS requires every VoIP push to report a call
to the system at once, and stops waking an app that doesn't, so the receiver reports one for every push, a payload it
can't read included. It hands the device's VoIP push token to a `PushRegistration` from NamusKitNotifications, which
uploads it to the app's server when it changes.

Give each part the app's NamusKitCore `Log` to see what happens to calls: the center writes under "calls", the
system's call screen under "calls.callkit" or "calls.in-app", VoIP pushes under "calls.voip-push" and
"calls.pushkit", and the history under "calls.history". Calls appear only as redacted identifiers, never with a handle, a name or a push token.

## Getting started

Implement the media engine with the app's own audio and video:

```swift
import NamusKitCalls

struct PeerConnectionEngine: CallMediaEngine {
    let connections: PeerConnections

    func start(_ call: Call) async throws {
        try await connections.open(call.id, video: call.hasVideo, muted: call.isMuted)
    }
    func stop(_ call: Call) async { await connections.close(call.id) }
    func setMuted(_ isMuted: Bool, for call: Call) async { await connections.mute(call.id, isMuted) }
    func setHeld(_ isOnHold: Bool, for call: Call) async { await connections.pause(call.id, isOnHold) }
    func startAudio() async { await connections.startAudio() }
    func stopAudio() async { await connections.stopAudio() }
}
```

Create the center once, at launch, with CallKit's configuration:

```swift
import CallKit

let configuration = CXProviderConfiguration()
configuration.supportsVideo = true
configuration.maximumCallGroups = 1
configuration.maximumCallsPerCallGroup = 1
configuration.supportedHandleTypes = [.generic]

let center = CallCenter(
    system: CallKitSystem(configuration: configuration, log: log),
    media: PeerConnectionEngine(connections: connections),
    log: log
)
```

Tell the center what the person does in the app's screens, and what the signalling and media report:

```swift
let call = try await center.startCall(to: CallHandle(contact.opaqueID), displayName: contact.name)

center.reportAnswered(call.id)                        // Their answer came.
center.reportConnected(call.id)                       // The media is through.
center.reportConnectionLost(call.id)                  // It dropped.
center.reportEnded(call.id, reason: .remoteHungUp)    // Their hang-up came.

_ = try await center.reportIncomingCall(IncomingCall(id: offer.callID, handle: CallHandle(sender.opaqueID)))
try center.answer(offer.callID)
try center.end(offer.callID)
```

Watch the calls to show them, and to send the signals the app's other side needs, such as telling a caller this
device was busy or nobody answered. Send an end only for a reason that's local: the others came from the other side
or the person's other devices, which know already.

```swift
for await call in center.updates() {
    if case .ended(let reason) = call.state, reason.isLocal {
        signalling.sendEnd(of: call.id, reason: reason)
    }
}
```

Keep the history from launch, in a file that can be read once the device has been unlocked since it started, as calls
ring while it's locked, and add it to the app's data wipe:

```swift
let history = CallHistoryStore(center: center, files: protectedFiles, log: log)
history.register(into: &registry)
await history.start()
// … and again when protected data becomes available, if the file couldn't be read before.
```

Take VoIP pushes, starting the receiver early at every launch:

```swift
import NamusKitNotifications

let registration = PushRegistration(store: settings, key: "voip-push-token") { token in
    try await api.send(.saveVoIPToken(token))
}
let receiver = VoIPPushReceiver(
    center: center,
    source: PushKitSource(log: log),
    registration: registration,
    decodePush: { payload in
        let push = try CallPushPayload.decode(payload)
        return push.isCancel ? .end(push.callID, reason: .remoteHungUp) : .ring(push.incomingCall)
    },
    log: log
)
receiver.start()
```

In tests, give the center a fake ``CallSystem`` and ``CallMediaEngine``, a clock you move by hand, and a `now` that
follows it.

## Topics

### Calls

- ``CallCenter``
- ``Call``
- ``CallHandle``
- ``IncomingCall``
- ``CallError``

### States

- ``CallState``
- ``CallEvent``
- ``CallEndReason``
- ``CallStateMachine``

### Policy

- ``CallCenter/Policy``
- ``CallCenter/CallWaiting``

### The system's call screen

- ``CallSystem``
- ``CallSystemRequest``
- ``CallSystemAction``
- ``CallKitSystem``
- ``InAppCallSystem``

### History

- ``CallHistoryStore``
- ``CallRecord``
- ``CallHistoryFailure``
- ``CallHistoryError``

### Media

- ``CallMediaEngine``
- ``CallMediaService``
- ``AudioOutput``
- ``AudioOutputs``
- ``CameraPosition``

### VoIP pushes

- ``VoIPPushReceiver``
- ``VoIPPush``
- ``VoIPPushSource``
- ``PushKitSource``
