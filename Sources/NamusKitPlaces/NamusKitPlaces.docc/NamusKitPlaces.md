# ``NamusKitPlaces``

Location for any app: where the person is, with their permission; sharing it live for a while; knowing when they
enter or leave a place; and geohash cells for nearby channels and for posts filed in an area. Private by default:
every service is as coarse as it can be unless the app asks for more, and nothing here ever writes a location into a
log.

## Overview

Everything starts from a ``LocationSource``: ``SystemLocationSource`` is the device's, through Core Location
(`CLLocationUpdate.liveUpdates` and `CLMonitor`), and ``ScriptedLocationSource`` stands in for it in tests and previews,
where the test says what the person allows and where the device is. Three services sit on a source:

- **Where the person is.** A ``Locator`` asks for permission the first time, follows the location until a recent one
  accurate enough comes, and gives it back coarsened to the ``LocationPrecision`` asked for: ``LocationPrecision/district``
  (about 5 km) by default, ``LocationPrecision/neighborhood`` (about a kilometre), or ``LocationPrecision/exact``.
- **Sharing it live.** A ``LocationShare`` runs for a set time and hands each ``LocationShare/Update`` to a
  ``LocationSender`` the app provides: the kit never sends over a network itself. Its ``LocationShare/Policy`` paces
  the updates by distance and time, with a heartbeat while the person stays still. It keeps following the location
  while an update is on its way, so a slow sender never holds it back. It ends on time, when the app stops it, or when
  the person takes permission away, and says so in a last update.
- **Entering and leaving places.** A ``GeofenceMonitor`` has the system watch each ``Geofence`` and reports an
  ``GeofenceMonitor/Event`` once a crossing has lasted its debounce, so a location that wanders over the edge and back
  isn't a crossing. It takes its geofences back from the system after a relaunch, so the crossing that woke the app is
  told, once.

The values are small and pure: a ``Coordinate``, a ``Location`` with its accuracy and date, a ``Region``, a
``Distance`` that can be rounded honestly for display (``Distance/rounded(for:)``), and a ``Geohash`` that encodes,
decodes, finds its neighbours and the cells it's in (``Geohash/chain(lengths:)``), picks a length for a radius and
covers a region with cells.

Two more values file posts in an area and find them again, for any feed of posts tied to a place: an ``AreaScope`` is
where a post is filed, one cell and the cells it's in, and an ``AreaCover`` is the cells a reader asks for, of one
length, made from the cell the reader is in rather than from where they are. An ``AreaPostService`` reads and
publishes ``AreaPost`` values with them, through whatever backend the app uses: see <doc:AreaPosts>. An
``InMemoryAreaPostService`` keeps them in memory instead, as the stand-in for tests and previews of everything built
on that seam.

Nothing in the kit is global: make each part once, where the app starts, and pass it on.

## Getting started

### Make a source, and ask at the right moment

Add `NSLocationWhenInUseUsageDescription` to the app's Info.plist, and `NSLocationAlwaysAndWhenInUseUsageDescription`
if it watches geofences while closed. Ask when the person does something that needs their location:

```swift
import NamusKitCore
import NamusKitPlaces

let source = SystemLocationSource(log: log)
let locator = Locator(source: source, log: log)

let authorization = await locator.requestAuthorization(.whileInUse)
if case .granted = authorization.access { … }
```

### Find where the person is, no more precisely than needed

```swift
let here = try await locator.currentLocation(precision: .neighborhood)
let shown = here.coordinate.distance(to: theirs.coordinate).rounded(for: .neighborhood)
```

A coarse location is the centre of its geohash cell, so many of them never reveal where in the cell the person is,
and a rounded distance never says more than the locations it came from know.

### Join the channels nearby

Subscribe to the cells around the person, and post to the one they're in:

```swift
let area = Region(center: here.coordinate, radius: .kilometers(2))
let channels = Geohash.cells(covering: area).map(\.rawValue)
```

### File posts in an area, and find them

Relays match a cell exactly, so a post carries a cell at every length a reader may ask with, and a reader asks for
cells of one length:

```swift
let scope = AreaScope(here.coordinate, lengths: 3...6)   // the cells of 3, 4, 5 and 6 the place is in
let cover = AreaCover(Region(center: here.coordinate, radius: .kilometers(5)))
let found = cover.contains(post.scope)                    // what a relay sent, checked again
```

A scope keeps only its cells, but its finest cell still says where a post is, to that cell's size: coarsen the
location first, as `here` is above, and for anything tied to a home, stay at length 6 or coarser, about a kilometre.
Check a scope that arrives from someone else with ``AreaScope/init(cells:maximumLength:)``, giving it the longest
length the app files at.

A cover takes the finest of its lengths whose cells fit its budget (``AreaCover/defaultBudget``), and past the
coarsest it's ``AreaCover/everywhere``, which the reader filters by distance itself. It's made from the cell the
reader is in, of 6 by default, so the relay learns that cell and no more: snap to a coarser length to reveal less, at
the cost of reading more. Add the cells' parents (``AreaCover/addingParents(lengths:)``) to find posts filed only
more coarsely, such as one for a whole city.

### Share a live location

```swift
struct ChatLocationSender: LocationSender {
    let chat: Chat
    func send(_ update: LocationShare.Update) async throws {
        try await chat.sendEncrypted(JSONEncoder().encode(update), timeout: .seconds(20))
    }
}

let share = LocationShare(
    duration: .seconds(60 * 60),
    precision: .exact,
    source: SystemLocationSource(activity: .fitness, updatesInBackground: true, log: log),
    sender: ChatLocationSender(chat: chat),
    log: log
)
try await share.start()
for await state in share.stateUpdates() { … }
```

Updates carry where the person is: send them end-to-end encrypted, and give each send a time limit of its own. They
encode to a flat, versioned form any platform can read (``LocationShare/Update/formatVersion``), with dates as seconds
since 1970. Updates are numbered, so the receiving side keeps the newest, and each carries the end date, so it stops
showing the share then even if the end never arrives. Keep the end date and the next number to carry a share on after
a relaunch with ``LocationShare/init(until:startingAt:precision:policy:source:sender:clock:now:log:)``.

### Watch places

```swift
let monitor = GeofenceMonitor(source: source, store: settings, log: log)
try await monitor.replaceAll(with: savedPlaces)
for await event in monitor.events {
    notify(event.crossing == .entered ? "Arrived" : "Left", event.geofenceID)
}
```

Do this early at every launch: the system watches the regions while the app isn't running, and wakes it at a
crossing. ``GeofenceMonitor/replaceAll(with:)`` listens before it asks the system anything, so it hears the crossing
that woke the app, and takes each geofence the system still watches back with the side the system kept, instead of
starting it over. That first crossing counts at once, since the app may have only seconds. The monitor keeps the
side of each geofence in its store as soon as it knows one: the side it last told the app of, the one the app said to
assume, or, while it's still learning the first, the one the system reported, without waiting for the debounce. So a
crossing from a side the monitor knew is told once, whichever way the system hands it over.

Adding, removing and replacing geofences run one at a time, in the order they're asked for, so a call made while
another waits on the system starts from the geofences that one leaves.

A monitor owns every region its source watches, and stops any it wasn't given. For two monitors, give each its own
``SystemLocationSource`` (with its own `monitorName`) and its own store key.

### Test without a device

```swift
let clock = ManualClock()
let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.whileInUse)))
let share = LocationShare(duration: .seconds(600), source: source, sender: sender, clock: clock, now: { clock.date })
source.report(Location(coordinate: station, accuracy: .meters(10), date: clock.date))
try await share.start()
source.report(nextLocation)
await source.waitUntilHandled()
```

## Logging

Every service takes a `Log` and writes under its own category: "places" for the ``Locator``, "places.sharing" for a
``LocationShare``, "places.geofences" for a ``GeofenceMonitor``, "places.system" for the ``SystemLocationSource`` and
"places.area-feed" for an ``AreaFeed``.
They log precision, counts, durations, states and reasons, and geofence identifiers only redacted; never a coordinate,
a geohash or an accuracy. The values, ``Geohash``, ``AreaScope`` and ``AreaCover`` among them, are pure and log
nothing: the code that calls them logs. So are the area posts' values, and an ``AreaPostError`` is logged by its
case alone. The stand-ins for tests and previews, ``ScriptedLocationSource`` and ``InMemoryAreaPostService``, log
nothing.

## Topics

### Services

- ``Locator``
- ``LocationShare``
- ``GeofenceMonitor``

### Sources

- ``LocationSource``
- ``SystemLocationSource``
- ``ScriptedLocationSource``
- ``LocationSender``

### Values

- ``Coordinate``
- ``Location``
- ``Distance``
- ``RoundedDistance``
- ``Region``
- ``RegionState``
- ``MonitoredRegion``
- ``Geofence``
- ``LocationPrecision``
- ``LocationAuthorization``
- ``LocationUpdate``
- ``RegionUpdate``
- ``PlacesError``

### Geohashes

- ``Geohash``

### Areas

- ``AreaScope``
- ``AreaCover``

### Area posts

- <doc:AreaPosts>
- ``InMemoryAreaPostService``
