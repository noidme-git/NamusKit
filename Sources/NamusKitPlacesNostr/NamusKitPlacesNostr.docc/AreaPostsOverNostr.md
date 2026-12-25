# Area posts over Nostr

Publish, read and withdraw a feed's area posts on Nostr relays with ``NostrAreaPostService``.

## Overview

``NostrAreaPostService`` is NamusKitPlaces' `AreaPostService` for any feed whose body an ``AreaEventCodec`` writes.
It reads through any NamusKitNostr `RelayService`, an app's `RelayPool` or an `InMemoryRelay` in tests and previews,
and publishes through a `RelayPoolTransport`, which signs each post when it sends it, and sends the same event again
until the relays have it, after a relaunch too.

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
| no answer, or `error:` | `unavailable` |
| any other refusal | `refused` |

A relay that asks for proof of work gets the post mined to it, up to the configuration's
``NostrAreaPostService/Configuration/proofOfWork``.

### Mirrors

A post can be copied to more relays than the app's own, such as public relays, so people who read there find it.
Name them as ``NostrAreaPostService/Configuration/mirrors``, beside the relays a post is published to. A post goes to
the mirrors only once the relays have it, and never while it's held for review. A mirror's answer never decides a
write: one that refuses or doesn't answer is logged and left. A copy on a relay the app doesn't run may stay there
when the post is withdrawn, if that relay keeps no deletions.

### Where each post went

The service keeps, in the store it's given, the relays that took each of the person's posts, by its ID or its
address, with its kind and the cell its signer was chosen for: no content. A withdrawal sends a deletion (NIP-09),
with an `e` tag for each ID, an `a` tag for each address and a `k` tag for each kind, never a deletion's, to every
relay recorded for the posts and every configured one, so it reaches a mirror the app no longer names. It's done once
each configured relay has the deletion; a relay that didn't answer stays recorded, and the next withdrawal of the post
tries it again. The app's data wipe erases the record, and the events being sent, through
``NostrAreaPostService/register(into:)``.

### Reading

A read subscribes with the filters ``AreaEventMapping`` makes for the cover and the query, and with a filter for the
deletions of the feed's kinds made while it's open, which reach the reader as `AreaPost.Update.deletion(_:)`. Every
event is read back checked: one the filters don't match, the mapping or the codec refuses, the cover doesn't hold, or
that has expired at the service's date, is skipped. Pages read through the relays' paged fetch, whose cursor is the
page's: keep its text to read on, after a relaunch too, for the same cover and query.

### Logs

The service writes under "places-nostr.posts", and the transport that sends its posts under "nostr.transport", by
counts and codes: never a post's body, cells, topics, labels, author or keys, nor a relay's words. Write keys and post
IDs are redacted.
