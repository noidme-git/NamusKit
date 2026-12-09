# ``NamusKitCallsRTC``

NamusKitCalls' calls over NamusKitRTC's peer sessions: the wiring every app that calls over WebRTC needs.

## Overview

NamusKitCalls keeps a call's state and talks to CallKit; NamusKitRTC runs a call's peer connection. Neither knows the
other: this kit connects them, so an app that only wants the WebRTC helpers never links the calling glue.

- ``PeerCallMedia`` is the center's `CallMediaEngine`: one `PeerSession` a call, made as a call rings here or starts,
  with its offer or answer, mute, hold, video and audio. What the sessions signal comes out of
  ``PeerCallMedia/signals``, each call's in the order the other side must take it.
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
let media = PeerCallMedia(engine: FrameworkEngine(), policy: policy, audio: audio, log: log)
let center = CallCenter(system: CallKitSystem(configuration: configuration), media: media, log: log)

Task { await audio.run() }
Task { await CallConnectionReporter(media: media, center: center, log: log).run() }
Task {
    for await signal in media.signals {
        try await signalling.send(signal)
    }
}
```

As signalling brings an offer from a contact, ring the call and hand the offer over; the center answers it:

```swift
await media.ring(callID, from: .contact, hasVideo: false)
try await media.receive(offer, for: callID)
_ = try await center.reportIncomingCall(IncomingCall(id: callID, handle: handle))
```

## Topics

### Wiring

- ``PeerCallMedia``
- ``CallConnectionReporter``
