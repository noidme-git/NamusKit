# Area posts over Nostr

Publish, read and withdraw a feed's area posts on Nostr relays with ``NostrAreaPostService``, and have a matcher alert
to new ones with ``AreaWatchRegistrar``.

## Overview

``NostrAreaPostService`` is NamusKitPlaces' `AreaPostService` for any feed whose body an ``AreaEventCodec`` writes.
It reads through any NamusKitNostr `RelayService`, an app's `RelayPool` or an `InMemoryRelay` in tests and previews,
and publishes through a `RelayPoolTransport`, which signs each post and each deletion when it sends it, and sends the
same event again until the relays have it, after a relaunch too.

### A feed in a few lines

```swift
let service = NostrAreaPostService(
    mapping: AreaEventMapping(codec: NoticeCodec(), labelNamespace: catalogue.labelNamespace),
    relays: pool,
    signing: .single(signer),
    store: files,
    configuration: .init(relays: [ownRelay], heldAnswer: held),   // such as `restricted: held for review`
    log: log
)

let draft = AreaPost<Notice>.Draft(body: Notice(text: "Found: a blue umbrella"), scope: scope, topics: ["found"])
switch try await service.publish(draft, key: AreaPost<Notice>.WriteKey()) {
case .posted(let post): show(post)
case .held: showInReview()
}

for await update in try await service.updates(in: cover, matching: AreaPostQuery(topics: ["found"])) {
    feed.apply(update)
}
```

### What a write's answer means

The relays' answers mean what NamusKitNostr's `RelayReason` table says, and the service gives each as an
`AreaPostError`, so a screen words it in the app's own language, never the relay's:

| The relays answer | The service gives |
|---|---|
| OK, or a duplicate | the post, posted |
| the configuration's held answer, such as `restricted: held …` | the post, held for review |
| a quota rule, `[quota.…]` | `limitReached` |
| a rule that names a field, `[rule@field]`, or `invalid:` | `invalid(field:)`, naming the field when the rule does |
| `auth-required:`, or a signer that says no | `unauthorized` |
| `rate-limited:` | `rateLimited(retryAfter:)`, with the wait the relay asks for |
| nothing, as the pool has paused writes to the relay | `rateLimited(retryAfter:)`, with the time left on the pause |
| no answer, or `error:` | `unavailable` |
| any other refusal | `refused` |
| to a withdrawal: OK from the configured relays, while another relay may take it later | `copiesPending` |

The pool pauses writes to a relay after a refusal its health policy pauses, such as `rate-limited:`, and reads the
relays' answers to a write together, as NamusKitNostr's `PublishResult.rateLimit` says: a write is rate-limited only
when no relay it counts failed, gave no answer or answered `error:`. A relay the pool rests after it failed is no rate
limit: a write that waits only for it is `unavailable`, and a withdrawal the configured relays have, `copiesPending`.

A relay that asks for proof of work gets the post, or its deletion, mined to it, up to the configuration's
``NostrAreaPostService/Configuration/proofOfWork``.

### Mirrors

A post can be copied to more relays than the app's own, such as public relays, so people who read there find it.
Name them as ``NostrAreaPostService/Configuration/mirrors``, beside the relays a post is published to. A post goes to
the mirrors only once the relays have it. One held for review isn't copied, then or later, as nothing tells the
service when the relay approves it: a replaceable post's next version, published once it's approved, goes to the
mirrors, and a stored post stays on the app's relays. A mirror's answer never decides a publish: one that refuses
or doesn't answer is logged and left. A copy on a relay the app doesn't run may stay there when the post is
withdrawn, if that relay keeps no deletions.

### Where each post went

The service keeps, in the store it's given, the relays that took each of the person's posts, by its ID or its
address, with its kind, and under signing for each cell the cell its signer was chosen for, at the signing length:
no content, and no finer place. A withdrawal sends a deletion (NIP-09), with an `e` tag for each ID, an `a` tag for
each address and a `k` tag for each kind, never a deletion's, to every configured relay and every relay recorded for
the posts, so it reaches a mirror the app no longer names while the `RelayService` the service was given still holds
it. A post with no record, as when it couldn't be kept or the post was published elsewhere, may be on any mirror, so
its deletion goes to every one. A relay that answers the deletion for good, taking it, having it, or refusing it in a
way sending it again won't change, is no longer recorded. The withdrawal is done once each configured relay has the
deletion and no other relay it went to may take it when it's sent again. While one may, as when the relay service
deferred it there for the relay's health, pausing its writes or resting it, or the relay failed, didn't answer in
time, was rate-limited, erred or wants credentials, the withdrawal gives `copiesPending`, never a rate limit: the
configured relays have it, so what follows a withdrawal can go ahead, and a wait such a relay asks for, or the pool
keeps, holds back nothing else. The record keeps the signed deletion until the withdrawal is done, each withdrawal's
under its key, so the same withdrawal sent again, after a relaunch too, sends its own deletion to the relays still to
take it, and to no other: a version published at an address since stays where it went, and a relay that took such a
version no longer waits for the deletion of the one it replaced. A relay removed from the app's pool is sent a deletion
only when the deletion names it, through a relay the relay service makes for it, as a `RelayPool` given a `makeRelay`
does: a new deletion names the relays recorded for its posts when the configuration names its
``NostrAreaPostService/Configuration/relays``, and a kept one those still to take it. Otherwise it isn't, and the record
keeps it until a withdrawal reaches it. A withdrawal that can't read where its posts went, such as while the device is
locked, sends nothing and gives `unavailable`, so it can be tried again. The app's data wipe erases the record, and the
events being sent, through ``NostrAreaPostService/register(into:)``.

### Dates

The transport dates each event when it makes it. Relays keep the lower event ID of two versions with one date
(NIP-01), and take with a deletion what's dated up to it (NIP-09), so the service dates a replaceable post's writes in
the order it makes them, as NamusKitPlaces' contract asks: a new version after the last version or withdrawal it made
at the address, a second on when the clock hasn't moved that far, and a withdrawal no earlier than the last version.
A write mined for a relay that asks for proof of work goes out later than it was dated, as mining moves its date on
by the time it takes, so the next write at the address is dated after the date it went out with. An edit made in the
second the post went up, or the post published again in the second it was withdrawn, is kept, mined or not. The
service keeps those dates in memory: after a relaunch it dates by the clock again.

### Reading

A read subscribes with the filters ``AreaEventMapping`` makes for the cover and the query, and with a filter for the
deletions of the feed's kinds made while it's open, which reach the reader as `AreaPost.Update.deletion(_:)`. Every
event is read back checked: one the filters don't match, the mapping or the codec refuses, the cover doesn't hold, or
that has expired at the service's date, is skipped. Pages read through the relays' paged fetch, whose cursor is the
page's: keep its text to read on, after a relaunch too, for the same cover and query.

### Alerts while the app is closed

A saved search can alert the person while the app is closed through a matcher: a server beside the relay that reads
each post as it's published, and sends a push when one is what a watch asks for. An ``AreaWatchRegistrar`` registers
each watch with it:

```swift
let registrar = AreaWatchRegistrar(endpoint: URL(string: "https://relay.example.com/watch/v1/")!, signer: watchKey)
try await registrar.register(
    search.id,
    cover: cover,
    query: AreaPostQuery(topics: ["bikes"], labels: ["free"]),
    kinds: [30402],
    quietPeriod: .seconds(15 * 60),
    pushPass: pass,
    lifetime: AreaWatchRegistrar.maximumLifetime
)
```

A watch holds only what the matcher's filter needs: the cover's cells, the query's topics, and its labels under the
feed's label namespace, and the kinds. Then come the least time between two alerts, the push pass sealed to the
matcher's push relay, and the watch's end, at most 30 days on: register it again to keep it, and unregister it when
the search goes. The matcher still learns, for each pass, the areas and what the person looks for, so register a
watch only when the person turns its alerts on. Every request carries a NIP-98 credential, NamusKitNostr's
`HTTPAuthorization`, signed by the watches' own key, and the matcher's answers mean:

| The matcher answers | The registrar gives |
|---|---|
| `2xx` | done |
| `400` | `invalid(field:)`, naming no field |
| `401`, or a signer that says no | `unauthorized` |
| `403` | `refused` |
| `404` | `unsupported`; for a removal, done, as the watch is gone |
| `413` | `tooLarge` |
| `429` | `rateLimited(retryAfter:)`, with the wait its `Retry-After` asks for |
| anything else, or no answer | `unavailable` |

A lifetime past 30 days, no kinds, an empty push pass, a cover of everywhere, or a query of some people's posts is
refused before anything is sent.

### Logs

The service writes under "places-nostr.posts", and the transport that sends its posts under "nostr.transport", by
counts and codes: never a post's body, cells, topics, labels, author or keys, nor a relay's words. Write keys and post
IDs are redacted. The registrar writes under "places-nostr.watches" what came of each request, with the watch's ID
redacted, and the client that sends them under "api" and "api.signing": never a watch's cells, topics, labels or pass.
