# The NamusKit map

NamusKit is a family of 50 small Swift kits. An app is a thin composition of kits plus its own settings and brand.
Every kit is one library product in one package, with one version for all of them, but for two made only for the
package itself: NamusKitUI's gallery and the harness its tests share, which no app links.

## Layers

Arrows point down only: a kit may import kits in its own layer or below, never above. NamusKitCore's `KitImportsTests`
checks this on every test run, that each target in Package.swift declares exactly the kits it imports, and that every
kit has one row in [The kits](#the-kits), in the layer this table gives it.

| Layer | Kits |
|---|---|
| Gallery | UIGallery |
| Scaffold | App, Renderer, Testing, CoreTesting, RendererTesting, UITesting |
| Screens | ChatUI, ChatsUI, ChatMessaging, CallsUI, ContactsUI, MediaUI, SettingsUI, OnboardingUI, PlacesUI, ListingsUI, ModerationUI, TrustUI |
| Design | UI |
| Domain | Messaging, Contacts, Groups, Media, Calls, CallsRTC, Notifications, Search, Places, PlacesNostr, Safety, AI, Purchases, Listings, ListingsNostr, Moderation, MediaNostr, Trust, ModerationNostr |
| Network | API, Realtime, Nostr, Mesh, Tor, RTC, Sync |
| Identity | Identity, Language |
| Base | Core, Wire |

UI depends only on Core, for its `Log`, so any app can use the look with Core alone. Testing may import any kit
it provides doubles, seed keys or sample data for, and nothing imports Testing except test targets. A test target that
links Testing builds those kits too: today they include Nostr, and with it Realtime and the secp256k1 library, for
`PrivateKey(testSeed:)`. RendererTesting sits beside the renderer and imports it, to describe what it draws as text:
test targets and tools import it, never an app. It isn't part of Testing, which only test targets may import and whose
every user would then build the renderer.

UIGallery is NamusKitUI's Pages level, as a kit of its own (see [Folder structure](#folder-structure)): every
component's samples, the runnable pages and their sample data, which the previews, the website gallery and the UI
kit's tests draw. It sits above every layer, so no kit imports it, and it has no product, so an app that links
NamusKitUI builds none of it. UITesting is the harness both UI test targets share, as CoreTesting is Core's: it draws
the kit's views off screen and reads what they draw, apply and write, through `package` API only the package's own
targets see.

Renderer sits with App because it runs a whole app described in Language, as one of App's modules. Language sits with
Identity because it verifies signed remote settings with Identity's keys.

## The kits

| # | Kit (product) | Layer | What it gives an app | Wave |
|---|---|---|---|---|
| 1 | NamusKitCore | Base | logging (`LogSink`), secrets (`SecretStore`, keychain), settings (`KeyValueStore`), files, a registry kits add themselves to, data wipe, diagnostics, a stopwatch on an injected clock (`Stopwatch`), work held to a time limit on it (`Deadline`), waits that grow between tries (`Backoff`) | 1 |
| 2 | NamusKitWire | Base | encoding: binary fields and framing, TLV records, versioned formats, strict and canonical JSON, base64url and hex | 1 |
| 3 | NamusKitIdentity | Identity | keys, signing and verifying, sealing and opening (CryptoKit), sealing any secret with a passphrase (scrypt and XChaCha20-Poly1305), identities and their storage, install attestation with App Attest, behind a port | 1 |
| 4 | NamusKitAPI | Network | HTTP API clients: endpoints, requests, retries with backoff, auth hooks, decoding, a network route (direct or private), a write budget | 1 |
| 5 | NamusKitRealtime | Network | WebSocket connections: reconnect with backoff, heartbeats, make-before-break handover on network changes | 2 |
| 6 | NamusKitNostr | Network | the Nostr protocol: events, signatures and signers, proof of work, relay pool, subscriptions, encrypted direct messages and gift wraps, addresses and deletions, lists with private items, an outbox transport that signs when it sends, reports, labels and content warnings, documents a service's operator signs, a Blossom client for blobs, and a key's credentials for HTTP requests (NIP-98) | 2 |
| 7 | NamusKitMesh | Network | a Bluetooth LE mesh: peers, announces, fragments, relaying | 3 |
| 8 | NamusKitTor | Network | a private network route through Tor, for API and Realtime | 3 |
| 9 | NamusKitRTC | Network | WebRTC helpers: peer connections, ICE ordering, codecs, audio session | 3 |
| 10 | NamusKitSync | Network | an outbox: send once, retry, acknowledge, route across transports | 2 |
| 11 | NamusKitMessaging | Domain | conversations with a person, a group, or a person about a subject; messages, with offers and parts an app defines; receipts, history storage; a group's members from NamusKitGroups, or the app's own `GroupMembership` | 3 |
| 12 | NamusKitContacts | Domain | contacts, requests, invites by link or QR | 3 |
| 13 | NamusKitGroups | Domain | group membership and group keys with epochs | 4 |
| 14 | NamusKitMedia | Domain | photos, videos and voice notes, with no interface: prepare (compress, thumbnail, strip metadata), describe, and chunk and reassemble for transfer | 3 |
| 15 | NamusKitCalls | Domain | call states, CallKit and PushKit glue, ringing, call history | 4 |
| 16 | NamusKitNotifications | Domain | local notifications, categories and actions, push registration, a client for an app's own push relay with sealed requests of one size, the push passes that let the people an app chooses wake the device (made, renewed, resealed, revoked, blocked, and withdrawn in a data wipe), an alert-only public pass for people it doesn't know, bound to a key each push through it proves a write to, and a sender that wakes a device with the pass it gave | 2 |
| 17 | NamusKitSearch | Domain | an on-device full-text index | 2 |
| 18 | NamusKitPlaces | Domain | location sharing, geofences, geohash channels | 4 |
| 19 | NamusKitSafety | Domain | SOS, check-ins, reminders | 4 |
| 20 | NamusKitAI | Domain | on-device AI through Apple's Foundation Models: availability, prompts, tools, fakes for tests | 1 |
| 21 | NamusKitPurchases | Domain | StoreKit 2: products, purchases, subscriptions, entitlements | 4 |
| 22 | NamusKitUI | Design | the design system: switchable themes from a brand, surfaces by role, tokens, atoms, molecules, organisms | 1 |
| 23 | NamusKitChatUI | Screens | wiring: screen models that connect a conversation service in the app's own identifiers, and Media's descriptions of attachments, to NamusKitUI's conversation views (bubbles, composer, reactions, replies); NamusKitChatMessaging puts Messaging behind that service | 5 |
| 24 | NamusKitChatsUI | Screens | wiring: screen models that connect an inbox service, a directory of people, groups and subjects, and a message search, all in the app's own identifiers, to NamusKitUI's inbox views (rows, filters, folders, search); NamusKitSearch's index is one such search, and a wiring kit puts Messaging, Contacts and Groups behind the rest | 5 |
| 25 | NamusKitCallsUI | Screens | wiring: screen models that connect Calls and Contacts to NamusKitUI's call views (call screen, call bar) | 5 |
| 26 | NamusKitContactsUI | Screens | wiring: screen models that connect Contacts and Identity to NamusKitUI's people views (lists, profiles, invites), with blocks from NamusKitModeration's `BlockList` | 5 |
| 27 | NamusKitMediaUI | Screens | wiring: screen models that connect Media to NamusKitUI's media views (viewer, picker); editing stays in apps | 5 |
| 28 | NamusKitSettingsUI | Screens | wiring: the settings model kits add sections to, shown with NamusKitUI's settings views | 6 |
| 29 | NamusKitOnboardingUI | Screens | wiring: onboarding and permission-ask models, shown with NamusKitUI's onboarding views | 6 |
| 30 | NamusKitPlacesUI | Screens | wiring: models that connect Places to NamusKitUI's place views (pickers, sharing); live maps stay in apps | 6 |
| 31 | NamusKitApp | Scaffold | start-up order, collecting the kits' registrations, routing, deep links, scenes | 6 |
| 32 | NamusKitTesting | Scaffold | test doubles: clocks, stores, network stubs, sample data | 2 |
| 33 | NamusKitCallsRTC | Domain | wiring: NamusKitCalls' media engine over NamusKitRTC's peer sessions, and the reporter that tells the call center when media connects and drops, so RTC needs nothing from Calls | 3 |
| 34 | NamusKitLanguage | Identity | the Namus language: a JSON app description read strictly, validated, its safe formulas evaluated, versions migrated, the bundle's hash lock checked, and the registries kits fill (components, capabilities, data providers); no UI | 7 |
| 35 | NamusKitRenderer | Scaffold | draws a validated Namus app with NamusKitUI's widgets: component adapters, the state store, the action runner, navigation, data sources, the app host view and the fallbacks, and the NamusKitApp module that loads it as the app starts | 7 |
| 36 | NamusKitRendererTesting | Scaffold | for tests and tools, never an app: an outline of what the renderer draws for a screen, as text, for goldens, and the work drawing it takes, which its tests hold to a measured baseline | 7 |
| 37 | NamusKitCoreTesting | Scaffold | test doubles for Core's seams, built with Core alone: clocks, stores that fail on demand, sample data and a wait until a condition holds, and the one writer of the relay vectors; NamusKitTesting gives them too | 2 |
| 38 | NamusKitListings | Domain | listings for any marketplace: a listing's life and its moves, category schemas and their checks, offers, allowances and packages, saved listings, saved searches with alerts, moderation through NamusKitModeration (its decision on a listing, a listing as what's reported, and which listings a person sees); a service seam neutral of any backend, and the centre that caches, queues writes and works offline; no UI | 8 |
| 39 | NamusKitListingsNostr | Domain | wiring: NamusKitListings' service seam over Nostr relays and Blossom photo hosts, composed from the generic parts: NamusKitListings' area listing service over NamusKitPlacesNostr's area posts, with a codec that writes a listing as an addressable event (NIP-99 by default) within the relay's limits, NamusKitMediaNostr's photo host, moderators' labels (NIP-32) as decisions, saved listings as a private list (NIP-51), and saved searches' alerts while the app is closed, through a matcher beside the relay | 8 |
| 40 | NamusKitChatMessaging | Screens | wiring: NamusKitMessaging behind NamusKitChatUI's conversation service and NamusKitChatsUI's inbox, with names from NamusKitContacts, a group's members from its `GroupMembership`, mutes in NamusKitNotifications' `MuteList`, blocks from NamusKitModeration's `BlockList`, and the search index kept in step; so the screen kits import no backend | 8 |
| 41 | NamusKitListingsUI | Screens | wiring: listings onto NamusKitUI's values (cards, facets, filters, facts, quotas, requests, chat subjects, form problems) and NamusKitChatUI's (a conversation's subject, an offer's steps), the posting form's model, the saved hearts' model, the owner's moves and the listing's offer rules in a conversation about it, the listings' default words, which an app replaces, and the reasons to report a listing as the item reasons of a NamusKitModeration report catalogue, the report desk's fallback when the operator publishes none; no views of its own | 8 |
| 42 | NamusKitUIGallery | Gallery | no product, for the package itself: NamusKitUI's Pages level, every component's samples in the states worth seeing, the runnable pages that wire templates to state and logs, and their sample data, for the previews, the website gallery and the UI kit's tests | 1 |
| 43 | NamusKitUITesting | Scaffold | no product, for the package's tests: draws NamusKitUI's views off screen and reads what they draw, what they apply for VoiceOver and touch, the haptics they play and the entries they write, with a phone's screen to draw a screen in | 1 |
| 44 | NamusKitModeration | Domain | reports and their tickets, a report desk over Sync's outbox, moderation decisions, blocks, what to show or hide, and text screens; no backend and no screens | 8 |
| 45 | NamusKitMediaNostr | Domain | wiring: NamusKitMedia's photo host seam on Blossom servers through NamusKitNostr's client: each file sent after a preflight (BUD-06), even to a server that keeps it, so it's the signer's to take down, with a kind-24242 authorization the app's signer signs, its answer checked against the bytes, copies on more servers (BUD-04), takedowns from every server, and the servers' answers mapped onto Media's host errors; the servers and the signer are the app's | 8 |
| 46 | NamusKitPlacesNostr | Domain | wiring: NamusKitPlaces' area posts over Nostr relays, for any feed tied to a place: a feed's codec for its own body, and the rest of the event written and read back checked: the scope's chain of geohash cells, topics, labels (NIP-32) under the app's namespace, a replaceable post's address and its expiry (NIP-40); the filters that read an area for a query, split to a relay's published limit on values; people through NamusKitNostr's `PersonKeys`; one signer, or one for each cell; and the service over relays, which publishes through NamusKitNostr's transport, copies posts to mirrors, keeps where each went for its deletions, and reads live updates and pages; and the registrar of watches with a matcher beside the relay, so a saved search alerts while the app is closed | 9 |
| 47 | NamusKitTrust | Domain | verification marks, trust signals and a policy that weighs them; no backend and no screens | 8 |
| 48 | NamusKitModerationUI | Screens | wiring: report filing over the report sheet, and the content gate, shown with NamusKitUI's views | 8 |
| 49 | NamusKitTrustUI | Screens | wiring: verification marks and highlights from trust assessments, shown with NamusKitUI's marks | 8 |
| 50 | NamusKitModerationNostr | Domain | wiring: Moderation's catalogue, labels, deny list, reports and blocks over Nostr | 8 |

## Relay modules

[`relay/`](../relay/README.md) holds Go packages for the server side of apps built on Nostr. They aren't kits: the
Swift package doesn't contain them, and no app links them. They form one Go module with levels of its own, and each
package uses only its own level and those below; the relay README says what each level may do. Each package's comment
says what it does, and `go doc ./relay/<package>` prints it.

Each package is listed once below, by its folder in `relay/`, under the level it declares. The module's layout tests
fail when this list and the tree differ, so a new package adds itself here.

### Atoms

Values, rules, parsers and interfaces, with no files, network or clock.

- **Shared values:** `config` (the values profiles and instance files share), `strict` (JSON read strictly), `instance`
  (an operator's description of one deployment), `contract` (the interfaces services meet at), `webfolder` (whether a
  URL is in a server's folder).
- **Nostr:** `nostr` (events, filters and messages), `nostr/internal/bip340` (signatures), `httpauth` (signed HTTP
  requests, NIP-98), `nip11` (the relay's information document), `nip99` (classified listings).
- **Text and places:** `fold` (one folding, so a word matches however it's typed), `intake/internal/grapheme`
  (characters as a person counts them), `geohash`.
- **Write policy:** `policy` (what every rule shares), `policy/plugin` (the line protocol a relay speaks with it).
- **Listings and search:** `catalogue` (categories, attributes and prices), `search/doc`, `search/query`,
  `search/rank`, `watch` (saved searches of an area).
- **Blobs and pushes:** `blob` (checks on an upload), `push` (an app's push profile, templates and limits).
- **Moderation:** `bans` (the ban list), `cases` (a case, its states and its clocks), `plans` (what a decision does,
  step by step).

### Molecules

Compositions of atoms that give the same result for the same input; the time and random bytes are passed in.

- **Write policy:** `policy/profile` (reads a profile and builds its rules), `policy/chain` (runs them in order),
  `policy/rules` (every rule by name), and the rules: `policy/access`, `policy/content`, `policy/listing`,
  `policy/quota`, `policy/shape`, with `policy/detect` (contact details, listed words and reserved names in text).
- **Connections and pace:** `gate` (who may read and write), `gate/budget` (what one connection may spend),
  `ratelimit` (token buckets), `replay` (a credential taken once).
- **Blobs:** `blobauth` (signed upload and delete requests), `blobauth/quota`, `bloblife` (when a blob is served, held
  and deleted).
- **Search and removals:** `search/index` (the index in memory), `removals` (what has been removed, for services that
  follow the relay).
- **Keys and private messages:** `seal` (a secret key that signs and opens, and is never given out), `wrap` (gift
  wraps, NIP-59).
- **Moderation:** `intake` (a report becomes a case), `holds` (automatic holds), `notices` (what people are told),
  `rights` (requests about a person's own data), `staff` (the protocol staff give orders by).
- **Pushes:** `pushenv` (a push relay's sealed request), `pushproof` (proof that a stranger's push may be sent).
- **Running a relay:** `render` (the files an instance runs with).
- **Test support:** `nostr/nostrtest`, `policy/policytest`, `pushenv/pushenvtest`, `seal/sealtest`.

### Organisms

Files, sockets, processes and the clock, each passed in through a constructor.

- **Commands:** `cmd/relay-policy` (the write policy, as a relay's plugin), `cmd/search-relay`, `cmd/blob-server`,
  `cmd/area-matcher` (matches new listings to saved searches), `cmd/mod-worker` (moderation), `cmd/modctl` (a staff
  member's tool for it), `cmd/relay-backup`, `cmd/relay-monitor`, `cmd/relay-render`. The gate and the push relay
  have packages here but no command yet.
- **Connections:** `httpserver` (the one HTTP server, with bounds), `ws` (WebSocket), `control` (local control
  sockets), `webhook`, `pushclient`, `relaylink` (the relay a program reads from), `follow` (reads stored and new
  events).
- **Stored state:** `journal` (a file that only grows), `banfile`, `blobstore`, `casejournal`, `policy/facts`,
  `sealed` (evidence, sealed and kept for a set time), `spool` (ticket drafts), `watchstore`, `backup`.
- **Running services:** `executor` (carries out a decision's plan), `keyfile` (reads secrets), `reload` (settings read
  again as they change), `counts` (an hourly line of counts), `monitor`, `purge` (drops a cache's copies).
- **Test support:** `testkit` (a manual clock, seeded random bytes, temporary files), `vectors` (reads the kits'
  relay vectors), `harness` (runs a real relay in Docker), `blobstore/blobstoretest`, `contract/contracttest`,
  `follow/followtest`, `monitor/monitortest`.
- **The module's own checks:** `layout`.

### Templates

Ready-made settings with neutral values, as JSON files an operator starts from.

- `templates/policy` (a private mailbox, and public listings), `templates/blob` (public images, and sealed files in
  transit), `templates/search` (listings), `templates/push` (messaging, and listings), `templates/instance` (a sample
  deployment, with example names only).

## Naming and API design

The kits must read naturally to a developer who has never seen the app they came from. Code adapted from an earlier
app is a source of tested behaviour, never of names or shapes: rename and reshape everything to fit this section.

- **Follow the Swift API Design Guidelines.** Clarity at the point of use, full words, no abbreviations, methods read
  as English phrases (`store.removeValue(forKey:)`, `client.send(_:)`), Boolean properties read as assertions
  (`isAvailable`).
- **Name what a thing is, not where it came from.** No product, app, team or project words. A type called `Theme`,
  `Palette`, `RetryPolicy` or `FrameDecoder` says what it does anywhere.
- **No prefixes on types.** The module is the namespace (`NamusKitUI.Theme`). The one exception: avoid names Apple's
  frameworks already use in the same context (`Button`, `Label`, `Color`, `Image`, `Logger`, `Task`, `Clock`). Pick
  a more specific role name instead (`PrimaryButtonStyle`, `Avatar`, `LogSink`).
- **One word for one idea across all kits.** "store" holds data, "sink" receives log entries, "policy" decides,
  "budget" paces. "Route" alone is the place in an app a link leads to (NamusKitApp's `Route` and `RouteTable`); a
  path that traffic or sound takes is always qualified, as a "network route" (`NetworkRoute`) or an "audio route"
  (`AudioRoute`); where a call's sound plays, as a person picks it, is an "audio output" (`AudioOutput`). Use the
  same verbs everywhere: `load`/`save`/`remove`, `start`/`stop`, `seal`/`open`, `encode`/`decode`.
  "Authentication" means proving data authentic, as when sealed data fails to open (`authenticationFailed`); what a
  kit attaches to requests to prove who sends them is a "credential".
- **A shared type name has one owner.** NamusKitIdentity owns `Signature`, `SigningKey` and `VerifyingKey` for
  Ed25519. A kit with another signature scheme nests its own (`Event.Signature`) or names the scheme
  (`SchnorrSignature`), so an app that imports both kits never meets two types with one name. NamusKitCore's
  `PublicNameTests` checks this, and that no kit takes a name Swift Testing, SwiftUI or Foundation declares.
- **Errors are typed per kit** (`APIError`, `WireError`) with cases that say what went wrong, not where.
- **A screen kit's errors** are one per kit when its models fail in the same ways (`ContactsUIError`, shared by the
  contact list, profile and invite models), and one per model when they don't (`InboxError`, `ConversationError`).
- **SwiftUI names follow SwiftUI's own patterns:** views are nouns (`Avatar`, `EmptyState`), styles end in `Style`
  (`PrimaryButtonStyle`), modifiers read as verbs or roles (`.surface(_:)`, `.theme(_:)`), environment values are
  plain nouns (`\.theme`).
- **Small and composable.** Prefer a few general types that combine over many special-purpose ones. Public only what
  an app needs.

## Themes

NamusKitUI's `Theme` decides every visual choice: the palette from a `Brand`, type and the weight of each text role,
the material of each surface role, corners, borders, elevation, density, the sizes and opacities controls share, a
screen's layout at each width class (margins, gutters, columns, the widest readable line and the side column), motion
and haptics, and per-component overrides (`ChipTokens` and the like, as values, never closures, set on the
theme or on one part of an app with `.componentTokens(_:_:)`). Six families ship, each made from a brand: `.glass`
(the default: Liquid Glass on the floating layer, solid content), `.solid`, `.elevated`, `.outlined`, `.immersive`
and `.highContrast`; an app mixes the same parts into its own theme. Views ask for a `SurfaceRole`
(`.surface(.card)`), never a material, and take corners, spacing, edges and motion from the theme, so no widget
hard-codes a radius, a colour or a space, and none calls Liquid Glass directly. The theme applies Increase Contrast,
Reduce Transparency, Reduce Motion, Differentiate Without Color and Dynamic Type once, for every view, after every
override. Every component is checked in every family, light and dark, and `Theme.verify(overrides:)` checks any
theme an app makes, alone or with the overrides one part of the app passes to `.componentTokens(_:_:)`.

Open theme work, each with the step that owns it:

- **Hover** colours and pointer effects come with the iPad and Mac pointer work; pressed and focus are already the
  theme's (`Theme.Opacities`, `Theme.Borders.focusTone`).

## Rules every kit follows

- **No app inside a kit.** No server addresses, keys, product names or product rules. An app passes them in.
- **No globals, no singletons.** Kits get what they need through their initialisers; seams are protocols
  (see `Sources/NamusKitCore/Atoms/Contracts.swift`).
- **Swift 6, strict concurrency.** Public types are `Sendable`; shared state lives in actors; UI state uses `@Observable`.
- **Below Design, no UIKit or SwiftUI.** Domain and Network kits build and test on the Mac without a simulator.
- **Small public surface.** Public only what an app needs; everything else is internal.
- **Tested.** Swift Testing, with an injected clock and in-memory stores; no network, no sleeps, no real keychain in tests.
  Every suite with a test that waits has a time limit, so a wait that never ends fails instead of holding up the run;
  NamusKitCore's `TimeLimitTests` checks this. Tests wait on NamusKitCoreTesting's clocks, whose waits end at that
  limit, never on a copy of their own, which NamusKitCore's `ClockUseTests` checks. They wait for a fact with its
  `eventually`, and check that something didn't happen after its `settle`, the one settle window; NamusKitUI's drawn
  tests do both with NamusKitUITesting's waits, which count turns of the main actor and draw the view they're given
  again after each. No test keeps a wait of its own, or turns the actor or draws again itself, which `WaitUseTests`
  checks, but for the files it lists as still to move. Exit tests run only on the Mac, inside `#if os(macOS)`, which
  NamusKitCore's `ExitTestUseTests` checks.
- **One clock seam.** A type takes `clock: some Clock<Duration>` and keeps it as Core's `Stopwatch`, which it reads and
  waits on, never as a `sleep` or `elapsed` closure of its own, and it takes the date as
  `now: @escaping @Sendable () -> Date` rather than reading `Date()`. NamusKitCore's `ClockUseTests` checks this,
  outside previews.
- **Documented.** A doc comment on every public declaration, and a short "Getting started" in the kit's DocC catalog.
- **Private by default.** Logs never carry secrets or personal data (see [Logging](#logging)). Code that logs takes
  a `Log` (`log: Log = .disabled`), never a `LogSink`, so every entry goes through Core's redaction and error
  summaries. SwiftUI views get theirs from the environment instead, which an app sets once with `.log(_:)`, and write
  under "ui.<component>" from actions, `onChange`, `task` and `onAppear`, never from `body`.
- **Accessible and localised (UI).** Dynamic Type, VoiceOver labels, and strings in the kit's own String Catalog.
- **Platforms.** iOS 26 and macOS 26 or later, one code path, no `#available` checks for older systems.

## Folder structure

Each kit keeps the same five folders, in `Sources/<Kit>/` and again in its tests, `Tests/<Kit>Tests/`: `Atoms`,
`Molecules`, `Organisms`, `Templates` and `Pages`. NamusKitUI is the one kit that splits them: its Pages level is a kit
of its own, NamusKitUIGallery, which holds only that level, so NamusKitUI and NamusKitUITests keep the four below it,
and NamusKitUIGalleryTests holds the pages' tests and those that read the whole UI kit. Beside them sit only the kit's
DocC catalogue and its `Resources`; inside a level, files may be grouped in folders of their own (`Atoms/Theme`). A
level with no code yet holds an empty `.gitkeep` (SwiftPM ignores hidden files), and only while it's empty.
NamusKitCore's `PackageLayoutTests` checks all of this on every test run; a kit whose move into the levels hasn't merged
yet is listed there until it has.

| Level | In NamusKitUI | In every other kit |
|---|---|---|
| Atoms | the smallest views (one text, symbol, image, shape or surface, line, dot or track) and, beneath them, the foundations: theme, tokens, colour maths, values, and styles and behaviours that add no part of their own | the smallest types: values, IDs, errors, protocols and seams |
| Molecules | two or more atoms as one unit | small compositions of atoms: codecs, policies, small helpers |
| Organisms | views built from molecules, with or without atoms | the services an app uses |
| Templates | screen layouts | ready-made wirings of organisms |
| Pages | in NamusKitUIGallery: templates wired to state and logs, and every component's samples | runnable examples |

- **New code goes in at its level.** One file sits at one level; a file that holds more than one level sits at the
  highest it holds.
- **Code uses its own level and those below.** An atom never uses a molecule, and a molecule never uses an organism.
  A nested type's namespace doesn't count: `GroupStore.Limits`, declared with the molecules, is a molecule although
  `GroupStore` is an organism.
- **Component tokens sit below the atoms.** In NamusKitUI, a component's tokens type (`ChipTokens`,
  `PriceLabelTokens`) and the theme's registry of them, `Theme.Components`, are named design decisions, not views:
  they sit in `Atoms/Theme/Components`, at the tokens' level beneath the atoms. So `Theme.Components` holds the tokens
  of a component at any level, and a tokens type's documentation names the component it styles; no code there uses
  the component. A new component's tokens are added at the end of `Theme.Components`, of its labelled initialiser
  (`ThemeComponents+Init.swift`) and of its registry (`ThemeComponents+Registry.swift`), the one list that merges a
  nearer layer's tokens over the theme's and names what an override changes.
- **Extensions sit with what they add.** A file that only adds a nested value, error or protocol to a type sits where
  that nested type belongs; a file that adds behaviour to a service sits with the service.
- **A seam's implementations are organisms.** The system one (keychain, disk, network, a system framework) and its
  in-memory or scripted stand-in for tests and previews both sit in `Organisms`; the protocol stays in `Atoms`.
- **Tests mirror sources.** A test file sits at the level of the code it drives, and a test of several levels at the
  highest: a test that goes through a service sits with the organisms, whatever it checks. Shared fixtures and
  support files sit in `Atoms`, unless only one level uses them.

## Accessibility, proven

NamusKitUI's accessibility is proven by tests, not claimed in its documentation:

- **Words, not only structure.** Every gallery sample is drawn, and what its views apply through `ViewAccessibility`
  is checked against what its component says: the structure (element, traits, tap area, actions) and the English
  words of its label, value, hint, actions and Voice Control names.
- **Every language.** The kit's words ship in English, Hindi, Tamil and Telugu, as every kit's do. A word that holds a
  count has a form for one and a form for several in each, and those its components' tests read are resolved from the
  built bundle for 1 and 5. The release gate (`Tools/release-gate/run.sh`, see CONTRIBUTING.md) fails while a word is
  missing from a language or awaits review. The Hindi, Tamil and Telugu words were reviewed by an AI reviewer, and each
  change was checked by a second AI reviewer before it was applied. No native speaker has reviewed them yet;
  CONTRIBUTING.md says how to send a correction.
- **Every script.** The components that hold words or numbers are drawn in Devanagari, Tamil and Telugu, and in those
  scripts' digits, at the default text size and AX5: what they draw stays in their frame, numbers are drawn in the
  script's digits, text in a fixed frame (an avatar's initials, a step marker's number) isn't cut short to an ellipsis,
  a row's and a banner's title keeps all its ink when it wraps in a narrow space, and no title draws over another part.
  Three limits are recorded where the suite meets them, and wait for their components' own fixes: on the Mac, a
  `ListRow` title in Hindi that meets the row's leading edge, with nothing before it, has no room for the left side of
  a Devanagari conjunct; a `FactRow` value as long as its label is cut short at the default text size, where the row
  gives it half its width; and on iOS, at accessibility text sizes, a `CompletenessCard`'s value doesn't fit inside its
  ring, so it isn't drawn, though VoiceOver still reads it.
  A badge's and a chip's words take one line at the default sizes, by design, so there they're proven whole at their own
  width, and at accessibility sizes wrapped in a narrow space. A brand font without those scripts falls back to the
  system's.
- **The largest text size.** The everyday suite runs with `swift test` on the Mac, where text doesn't grow with
  Dynamic Type: there AX5 proves the layouts it switches to (stacking, line limits, wrapping), not text grown to AX5's
  size. Text grown to AX5's size is drawn on iOS, where the release gate runs the suite on a simulator before a tag.
- **What VoiceOver reads, as applied.** The tests read what each view applies, not what VoiceOver says: SwiftUI on the
  Mac builds no accessibility tree for a view drawn off screen, even in a window, so an element's combined label, and
  the order its parts are read in (a `ListRow`'s title before its leading content), are the intended ones until an app
  on a device checks them.
- **Settings.** Reduce Motion, Differentiate Without Color, Increase Contrast and Reduce Transparency change what a
  component draws in ways its tests check, and no state shows by colour alone.

Right-to-left layout is supported for Arabic and Hebrew scripts as built; which right-to-left languages the kit ships
waits for a decision. A full audit with `performAccessibilityAudit` needs an app host and a UI test bundle, which a
Swift package can't declare, so it runs in an app that uses the kits, not here.

## Logging

Code at every level, atoms to pages, logs what it does, except pure value code (see below), and all of it goes
through one type: NamusKitCore's `Log`.

These are the rules each kit meets. The kits are being brought to them one at a time: until a kit's logging pass
merges, some of its categories and levels differ from these, and it may have no `LogCoverageTests` yet.

- **Injected.** A type that logs takes `log: Log = .disabled` in its initialiser and keeps a copy under its own
  category. NamusKitUI's views read the log from the SwiftUI environment. Never a `LogSink`, a global or a logger of
  the kit's own: the `Log` is what redacts identifiers, summarises errors, skips levels below its minimum and dates
  entries by the app's clock.
- **Categories.** `"<kit>"` or `"<kit>.<part>"`, in lower case, and a name of several words joins them with hyphens.
  `<kit>` is the kit's name without `NamusKit` (NamusKitAPI writes under `"api"`, NamusKitAI under `"ai"`,
  NamusKitCallsUI under `"calls-ui"`): `"sync"`, `"calls-ui.screen"`, `"notifications.mutes"`,
  `"notifications.push-registration"`, `"ui.chip"`.
- **Levels.**

  | Level | For |
  |---|---|
  | `debug` | state and value changes, and the branches taken |
  | `info` | actions a person or the app takes |
  | `notice` | screens and sections appearing, navigation, settings changed, fallbacks used |
  | `warning` | problems recovered from, such as a retry or a rejected input |
  | `error` | failures |

- **No personal data.** Identifiers go through `redacted:`; other text only through `public:`, once it's known to be
  safe. Never names, message text, labels the app passed in, queries, addresses, amounts or codes. An error is
  interpolated as it is: the log writes only its type and case, or its domain and code, or, for a `LoggableError`,
  its own summary with only safe details such as a status code.
- **Not in a SwiftUI body.** A view logs from its actions, tasks and change handlers, never while its body is built.
- **Pure value code doesn't log.** Encoders, maths and value types stay silent; the code that calls them logs.
  NamusKitTesting's fakes don't log either.
- **Covered by tests.** Each kit keeps a `LogCoverageTests` suite: it drives the kit's types with a `Log` over an
  in-memory sink and checks the entries they write, their categories and levels, and that no personal data gets
  through.
