# ``NamusKitPlacesNostr``

NamusKitPlaces' area posts over Nostr: a post as an event its author signs, filed under its scope's geohash cells,
with its topics, labels and expiry as tags, read back checked.

## Overview

NamusKitPlaces says what an area post is, whatever backend carries it: an `AreaPost` with a feed's own `Body`, filed
under an `AreaScope`, and read through an `AreaPostService`. This kit carries them on Nostr relays, for any feed tied
to a place: notices for a neighbourhood, things lost and found, listings, or a channel for the cells around a person.

A feed writes only its own body, through an ``AreaEventCodec``: the event's content and the tags that are the body's.
The kit writes the rest of the event, the same for every feed, and checks it when it reads one back.

## Topics

### Events

- ``AreaEventCodec``
