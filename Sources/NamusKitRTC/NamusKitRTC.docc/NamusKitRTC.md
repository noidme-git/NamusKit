# ``NamusKitRTC``

WebRTC for calls behind a seam: peer connections, the servers ICE asks, codec tiers for weak links, and the
audio session, with the WebRTC binary the app's own choice.

## Overview

The kit has no WebRTC code. An app links a WebRTC build, such as a public prebuilt framework or its own patched one,
and adapts it to ``PeerConnectionEngine`` and ``PeerConnection``: a few dozen lines mapping the kit's values onto the
framework's types. Everything else is the kit's, and runs and tests on the Mac without the binary, over
``InMemoryPeerConnectionEngine``.

- **Paths.** An ``ICEPolicy`` chooses the STUN servers ICE asks, all at once, and a TURN relay, off by default. A
  session signals the devices' own addresses first, IPv6 before IPv4, then public addresses from STUN. A ringing call
  gathers candidates only when it's a contact's, so a stranger learns nothing about the device before the person
  accepts.
- **Codecs.** A ``QualityTier`` gives Opus's bitrate and packet time, and the picture's size, from the lowest tier
  (6 kbps voice in 120 ms packets) up. A ``DescriptionTuner`` writes them, with in-band FEC and DTX, into every offer
  and answer, and negotiates the decoder's extensions as `x-` format parameters a peer without them ignores.
- **Sessions.** A ``PeerSession`` runs one call's connection: it runs its offers and answers one at a time, signals
  each description before the candidates that follow it, tunes descriptions, filters and orders candidates, holds a
  stranger's offer until it's accepted, keeps early remote candidates until their ICE generation's description is
  set, and recovers without dropping a pair that's being checked or was just selected (``RecoveryPolicy``).
- **Audio.** ``CallAudio`` sets up and follows the audio session: `SystemCallAudioSession` on iOS,
  ``InMemoryCallAudioSession`` elsewhere.
- **Quality.** ``CallQuality`` reads a statistics report: the path, round trip, bandwidth and audio lost each way.

NamusKitCallsRTC wires sessions to NamusKitCalls' `CallCenter`, as its media engine; this kit doesn't know about
calls' states or CallKit.

Every part takes the app's NamusKitCore `Log`: sessions write under "rtc.session", audio under "rtc.audio", the
system's audio session under "rtc.audio-session" and the example under "rtc.example". Logs carry kinds, counts and
redacted call identifiers, never an address, a candidate line, a description's text or a device's name.

## Getting started

Adapt the app's WebRTC build, make a session for each call, and carry its signals:

```swift
import NamusKitRTC

let policy = ICEPolicy(servers: [
    ICEServer(urls: ["stun:stun.example.com:3478"])!,
])
let session = PeerSession(engine: FrameworkEngine(), role: .caller, policy: policy, log: log)
Task {
    for await signal in session.signals {
        try await signalling.send(signal)
    }
}
try await session.makeOffer()
```

Hand what comes from the other side to the session:

```swift
try await session.receive(answer)
await session.receive(candidate)
```

Choose a tier from the link, and move the call to it:

```swift
let quality = try await session.quality()
await session.setTier(QualityTier.highest(fitting: quality.availableOutgoingBitrate ?? 0))
```

## Topics

### The seam

- ``PeerConnectionEngine``
- ``PeerConnection``
- ``InMemoryPeerConnectionEngine``
- ``InMemoryPeerConnection``

### Sessions

- ``PeerSession``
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
- ``TrackKind``
- ``AudioEncoding``
- ``VideoEncoding``
- ``CodecPreferences``
- ``CodecFeature``
- ``DescriptionTuner``
- ``CallQuality``

### Audio

- ``CallAudio``
- ``CallAudioSession``
- ``InMemoryCallAudioSession``
