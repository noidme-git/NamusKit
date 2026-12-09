# ``NamusKitCallsUI``

The brain of a call screen and a calls list: models that connect NamusKitCalls and NamusKitContacts to a call
screen's views.

## Overview

NamusKitCallsUI draws nothing. It follows a NamusKitCalls `CallCenter` and turns its calls into plain values for the
views: what the screen says under the name, who's on the call, which buttons it offers, how the connection holds,
and whether the full screen, a bar or a floating tile shows. It carries out what the views ask, through the center
and through the app's own media, and keeps a history of the calls that ended as NamusKitUI's `CallSummary` entries.
Video rendering stays in the app.

## Getting started

Make a directory of the people calls are with, from the app's contacts, and the app's media controls for the sound's
route, the camera and adding people. Then make the models and start them:

```swift
let directory = ContactParticipantDirectory(contacts: snapshot.contacts) { contact in
    CallHandle(handles.handle(for: contact.id))
}
let screen = CallScreenModel(center: center, directory: directory, media: controls, log: log)
let history = CallHistoryModel(center: center, directory: directory, files: files, log: log)

screen.start()
await history.start()
```

Show the call screen by ``CallScreenModel/presentation``, and build it from ``CallScreenModel/status``,
``CallScreenModel/participants`` and ``CallScreenModel/controls``. Send the controls to the model's actions, and what
the app's signalling and media hear to its reports, such as ``CallScreenModel/reportRinging(_:)`` and
``CallScreenModel/reportConnection(roundTrip:packetLoss:for:)``.

Give both models a new ``ContactParticipantDirectory`` whenever the contacts change, so names and pictures stay
current.

## Logging

Both models take a NamusKitCore `Log`. The screen model writes under "calls-ui.screen" and the history under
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
- ``AudioRoute``
- ``CameraPosition``
- ``ConnectionQuality``

### Policies

- ``CallControlPolicy``
- ``CallPresentationPolicy``
- ``ConnectionQualityPolicy``

### People and media

- ``ParticipantDirectory``
- ``ContactParticipantDirectory``
- ``CallMediaControls``

### History

- ``CallRecord``

### Failures

- ``CallScreenFailure``
- ``CallScreenError``
- ``CallHistoryFailure``
- ``CallHistoryError``
