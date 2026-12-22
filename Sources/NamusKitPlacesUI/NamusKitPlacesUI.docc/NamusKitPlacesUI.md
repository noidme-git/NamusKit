# ``NamusKitPlacesUI``

The brains of an app's location screens: a place picker, live-location sharing and nearby channels, wired to
NamusKitPlaces and shown with NamusKitUI's values. The kit draws no views and no live maps: the app lays out its
screens and its map, and the models give them everything to show.

## Overview

Three `@Observable` models, each made once with a NamusKitPlaces `LocationSource` and the app's own parts:

- ``PlacePickerModel``: where the person is, at the precision the app or the person chooses, and the places the app's
  ``PlaceSearch`` finds near them, as NamusKitUI `PlaceSummary` values with honestly rounded distances. The person picks
  one, or their own location, as a ``PlaceChoice``.
- ``LiveLocationModel``: the share sheet's choices, from ``SharingDurations`` and a ``SharingRecipientPolicy``, and one
  NamusKitPlaces `LocationShare` for each recipient, handed to the app's ``LiveShareSender``. Shares can be
  extended without the recipient seeing them end, stopped one by one or all at once, and carried on after a relaunch.
  Each is a ``LiveShare`` with its phase, its time left and who viewed it. A ``SharingStopPolicy`` adds the app's stop
  rules.
- ``NearbyChannelsModel``: the geohash cells around the person for a radius, as ``NearbyChannel`` values: the cell they
  are in, to post to, and the eight around it, to listen to.

The picker's and the channels' `start()` and `stop()` follow the screen, from SwiftUI's `task` and `onDisappear`. The
sharing model has no screen lifecycle: it lives as long as the app, ``LiveLocationModel/restore()`` is its launch
step, and its actions say what they do, such as ``LiveLocationModel/startSharing()``.

The atoms turn NamusKitPlaces' values into what NamusKitUI shows: ``ApproximateDistance`` for `DistanceText`, a
`PlaceSummary` from a ``Place``, and words for a precision, a share's phase and time left, and a channel's direction,
from the kit's String Catalog. The models show permission as NamusKitUI's `PermissionStatus`, mapped once here:
NamusKitOnboardingUI's location source reads the same mapping.

### Private by default

Every model starts at a district's precision, the coarsest, and finds the location no more precisely than it needs.
A distance never shows a figure finer than the locations it came from know. The picker's search is told only the
coarse location. Nearby channels always come as a block of nine cells, which tells nobody where in their cell the
person is. No model asks for permission by itself: each has a `requestPermission()` for the person's tap.

## Getting started

### Pick a place

```swift
import NamusKitPlaces
import NamusKitPlacesUI

let picker = PlacePickerModel(source: SystemLocationSource(log: log), search: MapSearch(), log: log)
// In the view: .task { await picker.start() }, .searchable(text: $picker.searchText),
// rows from picker.summaries, and picker.choosePlace(id) or picker.chooseCurrentLocation() on a tap.
```

### Share a live location

```swift
let sharing = LiveLocationModel(
    source: SystemLocationSource(activity: .fitness, updatesInBackground: true, log: log),
    sender: ChatSender(messenger: messenger),
    store: settings,
    log: log
)
await sharing.restore()            // early at launch: carries on the shares from before

sharing.toggleRecipient(chat.id)
sharing.selectDuration(.seconds(60 * 60))
try await sharing.startSharing()

for share in sharing.activeShares {
    // CountdownText(until: share.endDate, endedText: …), share.viewers, share.phase.title
}
try await sharing.extendSharing(share.id, by: .seconds(15 * 60))
await sharing.stopSharing(share.id)
```

### Join the channels nearby

```swift
let nearby = NearbyChannelsModel(source: source, radius: .kilometers(2), log: log)
await nearby.start()
relays.subscribe(to: nearby.channels.map(\.geohash.rawValue))
post(to: nearby.currentChannel)
```

### Test without a device

Pass NamusKitPlaces' `ScriptedLocationSource`, NamusKitTesting's `ManualClock` and its date, an in-memory key-value
store, and a sender or search of the test's own.

## Logging

Each model takes a `Log` and writes under its own category: "places-ui.picker", "places-ui.sharing" and
"places-ui.channels". They log appearing, permission, precision, starts, extensions, stops and their reasons, counts
and decisions, with shares, recipients, viewers and places only redacted; never a location, a geohash, a place's name
or address, or what the person typed. The NamusKitPlaces services they run write under "places" and "places.sharing".

## Topics

### Models

- ``PlacePickerModel``
- ``LiveLocationModel``
- ``NearbyChannelsModel``

### The app's parts

- ``PlaceSearch``
- ``LiveShareSender``

### Policies

- ``SharingDurations``
- ``SharingRecipientPolicy``
- ``SharingStopPolicy``

### Values

- ``Place``
- ``PlaceChoice``
- ``LiveShare``
- ``NearbyChannel``
- ``ApproximateDistance``
- ``PlacesUIError``
