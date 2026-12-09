# ``NamusKitRTC``

WebRTC for calls behind a seam: peer connections, the order ICE tries paths in, codec tiers for weak links, and the
audio session, with the WebRTC binary the app's own choice.

## Overview

The kit has no WebRTC code. An app links a WebRTC build, such as a public prebuilt framework or its own patched one,
and adapts it to ``PeerConnectionEngine`` and ``PeerConnection``: a few dozen lines mapping the kit's values onto the
framework's types. Everything else is the kit's, and runs and tests on the Mac without the binary, over
``InMemoryPeerConnectionEngine``.

- **Paths.** An ``ICEPolicy`` puts the devices' own addresses first, IPv6 before IPv4, then public addresses from STUN
  servers in the order the app lists them, and a TURN relay last, off by default. A ringing call gathers candidates
  only when it's a contact's, so a stranger learns nothing about the device before the person accepts.
- **Codecs.** A ``QualityTier`` gives Opus's bitrate and packet time, and the picture's size, from the lowest tier
  (6 kbps voice in 120 ms packets) up. A ``DescriptionTuner`` writes them, with in-band FEC and DTX, into every offer
  and answer, and negotiates the decoder's extensions as `x-` format parameters a peer without them ignores.
- **Sessions.** A ``PeerSession`` runs one call's connection: it tunes descriptions, filters and orders candidates,
  holds a stranger's offer until it's accepted, keeps early remote candidates until they can be added, and recovers
  without dropping a pair that's being checked or was just selected (``RecoveryPolicy``).
- **Calls.** ``PeerCallMedia`` is NamusKitCalls' `CallMediaEngine` over sessions, and a ``CallConnectionReporter``
  tells the `CallCenter` when media connects and drops.
- **Audio.** ``CallAudio`` sets up and follows the audio session: ``SystemCallAudioSession`` on iOS,
  ``InMemoryCallAudioSession`` elsewhere.
- **Quality.** ``CallQuality`` reads a statistics report: the path, round trip, bandwidth and audio lost each way.

Every part takes the app's NamusKitCore `Log`: sessions write under "rtc.session", call media under "rtc.call-media",
audio under "rtc.audio" and the reporter under "rtc.call-reporter". Logs carry kinds, counts and redacted call
identifiers, never an address, a candidate line, a description's text or a device's name.

## Getting started

Adapt the app's WebRTC build, then give the center a ``PeerCallMedia``:

```swift
import NamusKitCalls
import NamusKitRTC

let policy = ICEPolicy(servers: [
    ICEServer(urls: ["stun:stun.example.com:3478"])!,
    ICEServer(urls: ["stun:stun.example.net:3478"])!,
])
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

Choose a tier from the link, and move a call to it:

```swift
let quality = try await media.session(for: callID)?.quality()
let tier = QualityTier.highest(fitting: quality?.availableOutgoingBitrate ?? 0)
await media.session(for: callID)?.setTier(tier)
```

## Topics

### The seam

- ``PeerConnectionEngine``
- ``PeerConnection``
- ``InMemoryPeerConnectionEngine``
- ``InMemoryPeerConnection``

### Calls

- ``PeerSession``
- ``PeerCallMedia``
- ``CallConnectionReporter``
- ``LoopbackCall``

### Paths

- ``ICEPolicy``
- ``ICEServer``
- ``ICECandidate``
- ``CandidatePair``
- ``PeerTrust``
- ``RecoveryPolicy``

### Codecs and quality

- ``QualityTier``
- ``AudioEncoding``
- ``VideoEncoding``
- ``CodecPreferences``
- ``CodecFeature``
- ``DescriptionTuner``
- ``CallQuality``

### Audio

- ``CallAudio``
- ``CallAudioSession``
- ``SystemCallAudioSession``
- ``InMemoryCallAudioSession``
