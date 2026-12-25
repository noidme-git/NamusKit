# Area posts

Posts filed in an area, for any feed tied to a place, read and published through one seam whatever backend carries
them.

## Overview

An ``AreaPost`` is a feed's own content, its `Body`, filed under an ``AreaScope``, with topics and labels to find it
by, the date its author made it and, for a post that lasts only a while, the date it expires. A reader asks for the
posts in an ``AreaCover`` that match an ``AreaPostQuery``, through an ``AreaPostService``: the app's adapter for relays
or a server of its own, or ``InMemoryAreaPostService``, in memory, for tests and previews.

The same parts make many feeds. A channel for the cells around a person is ephemeral posts read in a cover of a cell
and the eight around it. Notes left for a neighbourhood are stored posts that expire. Listings are replaceable posts,
one address for each, where an edit is a new version.

### One feed's types are its own

The types nested in ``AreaPost`` are distinct for each body: an `AreaPost<Notice>.ID` isn't an
`AreaPost<Listing>.ID`, and neither is a draft, a cursor or a write key of the other's. So the compiler keeps one
feed's identifiers from standing for another's, even when two feeds share a backend.

### Identifiers

- An ``AreaPost/ID`` is the backend's name for one version of a post, such as an event's ID.
- An ``AreaPost/Address`` is a replaceable post's lasting name, which every version shares. The backend makes it from
  the author and the post's ``AreaPost/Key``, the author's own name for it.
- An ``AreaPost/WriteKey`` names one write, made on the device.

Each holds 1 to 128 bytes of UTF-8 and is checked when it's made from text or decoded, which it is from its bare text.
A backend may take a shorter key, since the address it makes from the key and the author holds 128 bytes at most.
Only a write key has `init()`, since only it is made on the device. A page's ``AreaPost/Page/Cursor`` is the backend's
own text, of up to 4 KiB, which the app passes back as it is.

### How a post is kept

A draft's ``AreaPost/Persistence`` says how the backend keeps the post:

- ``AreaPost/Persistence/ephemeral`` goes only to those reading when it's published, and is never stored;
- ``AreaPost/Persistence/stored``, the default, is kept until it expires or is withdrawn;
- ``AreaPost/Persistence/replaceable(_:)`` is kept at an address, where publishing again with the same key replaces
  it.

### Publishing and withdrawing

```swift
let key = AreaPost<Notice>.WriteKey()   // kept with the draft until an answer comes
switch try await service.publish(draft, key: key) {
case .posted(let post): show(post)
case .held(let post): showAsInReview(post)
}
```

The service signs as the person it's made for, so a draft names no author. A backend that reviews posts first holds
one for review (``AreaPost/Publication/held(_:)``), and serves it to no one until it's approved. Keep the write key
until the answer comes, and send the same key when trying again: a service answers a key once its write succeeds, so
a write tried again after its answer was lost never posts twice. A write that throws leaves its key without an answer:
log in after ``AreaPostError/unauthorized``, or wait after ``AreaPostError/rateLimited(retryAfter:)``, then send the
same key again. A withdrawal that throws ``AreaPostError/copiesPending`` is made at the backend, which serves none of
what it withdrew, so what follows it can go ahead; copies elsewhere, such as on a mirror, may take it only later, so
send the same key again until it's done.

Withdraw a post by its ``AreaPost/Target``: one version by its ID, or every version at an address. Readers get the
withdrawal as an ``AreaPost/Deletion``, which removes only its own author's posts. A version published at the address
after the withdrawal is served again.

A replaceable post's writes take effect in the order they're made, however soon one follows another, such as an edit
made in the second the post went up. A reader keeps the lower ID of two versions with one date, and a withdrawal takes
what's dated up to it, so the service dates a new version after the last version and withdrawal it wrote at the
address, a second on when the clock hasn't moved that far, and a withdrawal no earlier than the last version it wrote
there.

### Reading an area

```swift
for await update in try await service.updates(in: cover, matching: query) { … }
let older = try await service.page(in: cover, matching: query, after: page.next)
```

A stream of ``AreaPost/Update`` values hands on the stored posts, newest first, then
``AreaPost/Update/endOfStoredPosts(isComplete:)``, then new posts and withdrawals as they come, and last
``AreaPost/Update/ended(_:)``. An end that isn't complete means no source answered, so show the feed as connecting
rather than the area as empty. A query that leaves out stored posts (``AreaPostQuery/includesStored``) starts at the
end of them. Older posts come a page at a time (``AreaPost/Page``), each page's cursor leading to the next.

Every service keeps the contract written on ``AreaPostService``, and each implementation's tests check it: expired
and withdrawn posts are never served, ephemeral posts are never stored, and every stream ends with
``AreaPost/Update/ended(_:)``.

### Keeping a feed's posts

Posts reach a reader more than once and in any order: a stream's stored posts and then its new ones, pages of older
ones, and the same posts again when a source answers after it reconnects. An ``AreaFeedState`` turns them into the
posts to show, the latest version of each, newest first:

```swift
var state = AreaFeedState<Notice>()
for await update in try await service.updates(in: cover, matching: query) {
    if state.apply(update, at: now()) { show(state.posts) }
}
```

Whatever the order, a copy counts once, a replaceable post's newest version stays, a deletion removes only its
author's posts, and a post dated too far ahead, or already expired when it comes, is ignored. Advance the state to its
``AreaFeedState/nextExpirationDate`` to remove posts as they expire. What was deleted or expired stays out when a source
sends it again. Its ``AreaFeedState/Policy`` bounds what it keeps: the newest 1,000 posts by default, or every one, for
a service that keeps its own posts in it.

### A live feed of an area

An ``AreaFeed`` is what a screen shows of an area: it reads the cover through the service, keeps what comes in an
``AreaFeedState``, and hands on an ``AreaFeed/Snapshot`` of the posts to show, how the read is going, and whether older
posts may be loaded, each one different from the last:

```swift
let feed = AreaFeed(service: service, cover: cover, excluding: { hidden.contains($0.author) }, log: log)
await feed.start()
for await snapshot in feed.snapshots() { show(snapshot) }
```

Its ``AreaFeed/Snapshot/Phase`` is loading until the stored posts have all come, then live. When no source answers, or
the stream ends, it's connecting, and when a read fails, it's unavailable with the error; either way the feed reads
again after a wait that grows with each failure in a row, by its `backoff` on the clock it's given, and at least as long
as a backend asked, up to the backoff's longest wait. A read that ends before it has held live for that longest wait
is one more failure in a row, so a backend that ends every read soon after its stored posts is read again at the
backoff's pace. Each read counts once: when no source answered and then its stream ends too, the feed keeps the wait
it began, unless the backend asks for a longer one. The posts stay as they are through every phase, so nothing shows
empty while it connects again.
Only ``AreaPostError/unsupported`` and ``AreaPostError/malformed`` are final, since reading again would fail the same
way; a page of older posts that fails with either ends the older posts, until a move.

Posts leave the feed as they expire, on its clock, and a post the app excludes doesn't show. The feed asks `excluding`
as each post comes, so when the app changes what it leaves out, such as a person it now hides, it calls
``AreaFeed/move(to:query:)`` with the same cover, and the feed reads the area again without their posts.
``AreaFeed/loadOlder()`` adds older posts a page at a time, after those shown. ``AreaFeed/move(to:query:)`` reads
another cover from the start, and ``AreaFeed/stop()`` ends the read and its timers until ``AreaFeed/start()``.

The same feed makes many features, each over whichever service carries its posts. A nearby channel is a feed of
ephemeral posts in the cover of the person's cell and the eight around it: it shows the messages sent while it reads,
and moves to the cells around the new one when the person moves. Notes left for a neighbourhood are a feed of stored
posts with an expiration date, which leave the screen on that date; a page of older notes comes as the person scrolls
back.

### Privacy and logging

Area posts are public to whoever reads the area, and a post's finest cell says where it is, to that cell's size:
coarsen the location before making its scope, as <doc:NamusKitPlaces> says. A query says what a person looks for.

The values and a feed's state are pure and log nothing. A service's adapter logs counts and codes, never a post's
body, its author, its topics and labels, or its cells, and an ``AreaPostError`` is logged by its case alone, never the
field a backend named or the wait it asked for. An ``AreaFeed`` logs under "places.area-feed" the same way: its
phases, its waits and its counts.

## Topics

### Posts

- ``AreaPost``
- ``AreaPostQuery``

### Reading and publishing

- ``AreaPostService``
- ``AreaPostError``
- ``InMemoryAreaPostService``

### Feeds

- ``AreaFeed``
- ``AreaFeedState``
