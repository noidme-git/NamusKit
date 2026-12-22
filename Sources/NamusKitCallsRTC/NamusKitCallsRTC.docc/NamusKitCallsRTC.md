# ``NamusKitCallsRTC``

NamusKitCalls' calls over NamusKitRTC's peer sessions: the wiring every app that calls over WebRTC needs.

## Overview

NamusKitCalls keeps a call's state and talks to CallKit; NamusKitRTC runs a call's peer connection. Neither knows the
other: this kit connects them, so an app that only wants the WebRTC helpers never links the calling glue.

- ``PeerCallMedia`` is the center's `CallMediaEngine`: one `PeerSession` a call, made as the center prepares a call
  that rings here or starts one, and closed as the center stops it, answered or not; with its offer or answer, mute,
  hold, video, audio, and recovery when a caller's connection drops. What the sessions signal comes out of
  ``PeerCallMedia/signals()``, each call's in the order the other side must take it, and what happens to their
  connections and data channels out of ``PeerCallMedia/events()``. It's also the `CallMediaService` a call screen
  calls: where the sound plays, as NamusKitCalls' `AudioOutput` over NamusKitRTC's `CallAudio`, and the camera, as
  each call's video track.
- ``CallConnectionReporter`` tells the `CallCenter` when each call's media connects and drops.

It logs under "calls-rtc.media" and "calls-rtc.reporter", with call identifiers redacted; each call's session writes
under "rtc.session".

## Getting started

Adapt the app's WebRTC build to NamusKitRTC's `PeerConnectionEngine`, then give the center a ``PeerCallMedia``:

```swift
import NamusKitCalls
import NamusKitCallsRTC
import NamusKitRTC

let policy = ICEPolicy(servers: [ICEServer(urls: ["stun:stun.example.com:3478"])!])
let audio = CallAudio(session: SystemCallAudioSession(), activation: .bySystem, log: log)
let media = PeerCallMedia(engine: FrameworkEngine(), policy: policy, audio: audio, trust: { call in
    await contacts.contains(call.handle) ? .contact : .stranger
}, log: log)
let center = CallCenter(system: CallKitSystem(configuration: configuration), media: media, log: log)

Task { await audio.run() }
Task { await CallConnectionReporter(media: media, center: center, log: log).run() }
```

Give a call screen the same media as its `CallMediaService`, so its speaker and route menu move the sound through the
call's audio session:

```swift
let screen = CallScreenModel(center: center, directory: directory, service: media, log: log)
```

It doesn't choose between cameras or invite people: an app with those wraps it in a `CallMediaService` of its own that
hands the sound and the camera to it.

Carry the signals while the app's signalling is connected, and read them again with a new loop as it reconnects:

```swift
for await signal in await media.signals() {
    try await signalling.send(signal)
}
```

A loop takes each signal only as it asks for the next, so one that stops loses no more than the signal it was sending:
the rest wait for the new loop.

As signalling brings an offer, report the call first, even one a VoIP push rang already: the center has the call's
media ready before it returns, so the offer can go to it then. The center answers the call as the person does:

```swift
_ = try await center.reportIncomingCall(IncomingCall(id: callID, handle: handle))
try await media.receive(offer, for: callID)
```

A caller's call recovers by itself when its connection drops. A callee's waits for the caller's new offer: if only the
callee sees the drop, its app asks the caller over the signalling, and the caller's app calls
``PeerCallMedia/recover(_:)``.

## Topics

### Wiring

- ``PeerCallMedia``
- ``CallConnectionReporter``
