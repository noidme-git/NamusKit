# Getting started

Read the operator's report catalogue, follow its labels on what the app shows, and decide with the person's blocks
what to show.

## Configure the operator

The operator's keys, its relays and its label namespace are the app's configuration, and so are the reasons the app
insists on: the kit holds no operator of its own and ships no reasons. Pin the keys the app ships with, and give each
part the same ones.

```swift
import NamusKitCore
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr

let operators: Set<PublicKey> = [try PublicKey(hexEncoded: configuration.operatorKey)]
let namespace = configuration.labelNamespace // such as "example.moderation"
let pool = RelayPool(relays: [Relay(url: configuration.operatorRelay)])
await pool.start()
```

## Feed the report desk its catalogue

A ``CatalogueSource`` reads the catalogue the operator signs, in the person's languages, and gives the app's own
catalogue when there's no valid copy, from the relays or kept. Hand its ``CatalogueSource/load()`` to
NamusKitModeration's `ReportDesk`, which asks for the catalogue when it first needs it and keeps it, and asks again
on `catalogue(refresh:)`, so a new catalogue applies once the app refreshes:

```swift
let catalogue = CatalogueSource(
    pool: pool, operators: operators, languages: Locale.preferredLanguages,
    requiring: [childSafety], fallback: appCatalogue, store: files, log: log
)
let desk = ReportDesk(
    service: reportService, catalogueSource: { await catalogue.load() }, store: files, log: log
)
try await desk.start()
```

A copy without a reason the app requires, such as its child-safety reason, never counts, so a misused operator key
can't take that reason away. The same signed copy may announce a new key for reports:
``CatalogueSource/reportKey()`` gives the key of the copy the last load read, without asking the relays again: the key
of the newest catalogue the app loaded, which ``NostrReportService`` also files under. Keep the pinned one when it
announces none:

```swift
let reportKey = await catalogue.reportKey() ?? pinnedReportKey
```

## Follow the operator's labels

An ``OperatorFeed`` follows the operator's removals from the moment it starts, and the labels on what's on screen
once the app names it. Name the subjects each screen shows, as they change:

```swift
let feed = OperatorFeed(
    pool: pool, operators: operators, namespace: namespace, keys: .npub, store: files, log: log
)
await feed.start()
await feed.follow(Set(screen.subjects))
```

The feed names people as `keys` does: `.npub` names each by their key's `npub`, and an app that tells people apart by
something else passes its own `PersonKeys`, the same one its other Nostr kits take.

## Decide what to show

NamusKitModeration's `VisibilityPolicy` decides what to show of each subject, from the person's `BlockList`, the
feed's deny list and the labels on the subject. Give it the feed's ``OperatorFeed/issuers`` as its operators, the
people the feed's labels name as their issuer, and the same namespace:

```swift
let blocks = BlockList(store: FileBlockListStore(store: files), log: log)
try await blocks.start()
let policy = VisibilityPolicy(operators: feed.issuers, namespace: namespace)

func visibility(of subject: ReportSubject, text: String?) async -> ContentVisibility {
    policy.visibility(
        of: subject, text: text, labels: await feed.labels(for: subject),
        blocks: blocks.snapshot, deny: await feed.denyList
    )
}
```

The policy hides what carries "removed" or "held" and warns before what carries "warning", the feed's words by
default: an app that gives the feed another ``OperatorFeed/Vocabulary`` gives the policy the same words. The deny list
hides the copies the phone cached of what the operator removed, even those no screen follows. Decide again when the
feed or the block list changes:

```swift
for await change in await feed.updates() {
    refresh(change) // .labels(subjectID) for a subject on screen, or .denyList
}
```

and the same with the block list's `updates()`.

## Erase what they keep

Each keeps files, and adds its step to the app's data wipe:

```swift
var registry = Registry()
feed.register(into: &registry)      // the deny list and the labels, and the catalogue's copy kept beside them
catalogue.register(into: &registry) // the catalogue's copy, in whichever directory it's kept
blocks.register(into: &registry)
desk.register(into: &registry)
let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: settings)
```
