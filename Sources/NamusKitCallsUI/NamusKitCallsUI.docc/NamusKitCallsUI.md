# ``NamusKitCallsUI``

The brain of a call screen and a calls list: models that connect NamusKitCalls and NamusKitContacts to a call
screen's views.

## Overview

NamusKitCallsUI draws nothing. It follows a NamusKitCalls `CallCenter` and turns its calls into plain values for the
views: what the screen says under the name, who's on the call, which buttons it offers, how the connection holds,
and whether the full screen, a bar or a floating tile shows. It carries out what the views ask, through the center
and through the app's own media, and shows the NamusKitCalls `CallHistoryStore`'s calls as NamusKitUI's `CallSummary`
entries. Video rendering stays in the app.

## Getting started

Make a directory of the people calls are with, from the app's contacts, and the app's NamusKitCalls
`CallMediaService` for where the sound plays, the camera and adding people: NamusKitCallsRTC's `PeerCallMedia` over
WebRTC, or the app's own. Then make the models over the center and the history the app started at launch, and start
them:

```swift
let directory = ContactParticipantDirectory(contacts: snapshot.contacts) { contact in
    CallHandle(handles.handle(for: contact.id))
}
let screen = CallScreenModel(center: center, directory: directory, service: mediaService, log: log)
let calls = CallHistoryModel(history: history, directory: directory, log: log)

await screen.start()
await calls.start()
```

The defaults are private and opt-in. A ``CallControlPolicy`` offers voice calls of two until the app allows video or
more people, as the `CallMediaService`'s camera and adding methods refuse until the app implements them: turn on
both together.

```swift
let screen = CallScreenModel(
    center: center,
    directory: directory,
    service: mediaService, // implements setCameraOn(_:for:) and selectCamera(_:)
    controlPolicy: CallControlPolicy(allowsVideo: true),
    log: log
)
```

A ``CallPresentationPolicy`` keeps names off the system's call screen and recent calls, which may sync to the
person's other devices, until the app opts in with `showsNamesOnSystemScreen`.

Show the call screen by ``CallScreenModel/presentation``, and build it from ``CallScreenModel/status``,
``CallScreenModel/participants`` and ``CallScreenModel/controls``. Send the controls to the model's actions, and what
the app's signalling and media hear to its reports, such as ``CallScreenModel/reportRinging(_:)`` and
``CallScreenModel/reportConnection(roundTrip:packetLoss:for:)``.

Only the directory names anyone. It can name someone it doesn't know by what nobody can fake, such as the start of
their key's fingerprint, as NamusKitContacts' `PersonName(stranger:)` does, in a summary that isn't
``ParticipantSummary/isKnown``. Someone it can't name shows by a phone number or email address handle, else as
"Unknown". Either way the name their call carried is their ``ParticipantSummary/claimedName``. Mark them, such as with
"Not in your contacts", and show a claimed name as theirs, never as the name, so a stranger can't pass for a contact by
calling themselves the same.

Give both models a new ``ContactParticipantDirectory`` whenever the contacts change, so names and pictures stay
current.

The history records calls whether or not a calls list shows: the store, its file and its place in the app's data wipe
are NamusKitCalls'.

## Logging

Both models take a NamusKitCore `Log`. The screen model writes under "calls-ui.screen" and the calls list under
"calls-ui.history": the person's actions at info, the screen appearing or minimizing at notice, refused or late
actions and a weak connection at warning, failures at error, and state changes at debug. Calls and people appear only
as redacted identifiers; names, handles and pictures never do. The values, policies and the contact directory don't
log.

## Topics

### Models

- ``CallScreenModel``
- ``CallHistoryModel``

### What a call screen shows

- ``CallStatus``
- ``CallEnding``
- ``CallParticipant``
- ``ParticipantSummary``
- ``WaitingCall``
- ``CallControl``
- ``CallControlItem``
- ``CallPresentation``
- ``ConnectionQuality``

### Policies

- ``CallControlPolicy``
- ``CallPresentationPolicy``
- ``ConnectionQualityPolicy``

### People and media

- ``ParticipantDirectory``
- ``ContactParticipantDirectory``

### Failures

- ``CallScreenFailure``
- ``CallScreenError``
