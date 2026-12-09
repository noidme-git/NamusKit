# The NamusKit map

NamusKit is a family of 32 small Swift kits. An app is a thin composition of kits plus its own settings and brand.
Every kit is one library product in one package, with one version for all of them.

## Layers

Arrows point down only: a kit may import kits in its own layer or below, never above.

| Layer | Kits |
|---|---|
| Scaffold | App, Testing |
| Screens | ChatUI, ChatsUI, CallsUI, ContactsUI, MediaUI, SettingsUI, OnboardingUI, PlacesUI |
| Design | UI |
| Domain | Messaging, Contacts, Groups, Media, Calls, Notifications, Search, Places, Safety, AI, Purchases |
| Network | API, Realtime, Nostr, Mesh, Tor, RTC, Sync |
| Identity | Identity |
| Base | Core, Wire |

UI depends on nothing but Apple's frameworks, so any app can use the look on its own. Testing may import any kit
it provides doubles for, and nothing imports Testing except test targets.

## The kits

| # | Kit (product) | Layer | What it gives an app | Wave |
|---|---|---|---|---|
| 1 | NamusKitCore | Base | logging (`LogSink`), secrets (`SecretStore`, keychain), settings (`KeyValueStore`), files, a registry kits add themselves to, data wipe, diagnostics | 1 |
| 2 | NamusKitWire | Base | encoding: binary fields and framing, TLV records, versioned formats, strict and canonical JSON, base64url and hex | 1 |
| 3 | NamusKitIdentity | Identity | keys, signing and verifying, sealing and opening (CryptoKit), identities and their storage | 1 |
| 4 | NamusKitAPI | Network | HTTP API clients: endpoints, requests, retries with backoff, auth hooks, decoding, a network route (direct or private), a write budget | 1 |
| 5 | NamusKitRealtime | Network | WebSocket connections: reconnect with backoff, heartbeats, make-before-break handover on network changes | 2 |
| 6 | NamusKitNostr | Network | the Nostr protocol: events, signatures, relay pool, subscriptions, encrypted direct messages and gift wraps | 2 |
| 7 | NamusKitMesh | Network | a Bluetooth LE mesh: peers, announces, fragments, relaying | 3 |
| 8 | NamusKitTor | Network | a private network route through Tor, for API and Realtime | 3 |
| 9 | NamusKitRTC | Network | WebRTC helpers: peer connections, ICE ordering, codecs, audio session | 3 |
| 10 | NamusKitSync | Network | an outbox: send once, retry, acknowledge, route across transports | 2 |
| 11 | NamusKitMessaging | Domain | conversations, messages, receipts, history storage | 3 |
| 12 | NamusKitContacts | Domain | contacts, requests, invites by link or QR | 3 |
| 13 | NamusKitGroups | Domain | group membership and group keys with epochs | 4 |
| 14 | NamusKitMedia | Domain | photos, videos and voice notes: pick, compress, thumbnail, send, receive | 3 |
| 15 | NamusKitCalls | Domain | call states, CallKit and PushKit glue, ringing | 4 |
| 16 | NamusKitNotifications | Domain | local notifications, categories and actions, push registration | 2 |
| 17 | NamusKitSearch | Domain | an on-device full-text index | 2 |
| 18 | NamusKitPlaces | Domain | location sharing, geofences, geohash channels | 4 |
| 19 | NamusKitSafety | Domain | SOS, check-ins, reminders | 4 |
| 20 | NamusKitAI | Domain | on-device AI through Apple's Foundation Models: availability, prompts, tools, fakes for tests | 1 |
| 21 | NamusKitPurchases | Domain | StoreKit 2: products, purchases, subscriptions, entitlements | 4 |
| 22 | NamusKitUI | Design | the design system: tokens, themes and brands, Liquid Glass surfaces, atoms, molecules, organisms | 1 |
| 23 | NamusKitChatUI | Screens | a conversation screen's parts: bubbles, composer, reactions, replies | 5 |
| 24 | NamusKitChatsUI | Screens | an inbox list: rows, filters, search | 5 |
| 25 | NamusKitCallsUI | Screens | call screens and the call bar | 5 |
| 26 | NamusKitContactsUI | Screens | contact lists, profiles, invite screens | 5 |
| 27 | NamusKitMediaUI | Screens | photo and video viewer, picker, editor | 5 |
| 28 | NamusKitSettingsUI | Screens | a settings frame that kits add sections to | 6 |
| 29 | NamusKitOnboardingUI | Screens | onboarding steps and permission asks | 6 |
| 30 | NamusKitPlacesUI | Screens | maps and place pickers | 6 |
| 31 | NamusKitApp | Scaffold | start-up order, collecting the kits' registrations, routing, deep links, scenes | 6 |
| 32 | NamusKitTesting | Scaffold | test doubles: clocks, stores, network stubs, sample data | 2 |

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
- **One word for one idea across all kits.** "store" holds data, "sink" receives log entries, "route" picks a network
  path, "policy" decides, "budget" paces. Use the same verbs everywhere: `load`/`save`/`remove`, `start`/`stop`,
  `seal`/`open`, `encode`/`decode`. "Authentication" means proving data authentic, as when sealed data fails to open
  (`authenticationFailed`); what a kit attaches to requests to prove who sends them is a "credential".
- **A shared type name has one owner.** NamusKitIdentity owns `Signature`, `SigningKey` and `VerifyingKey` for
  Ed25519. A kit with another signature scheme nests its own (`Event.Signature`) or names the scheme
  (`SchnorrSignature`), so an app that imports both kits never meets two types with one name.
- **Errors are typed per kit** (`APIError`, `WireError`) with cases that say what went wrong, not where.
- **SwiftUI names follow SwiftUI's own patterns:** views are nouns (`Avatar`, `EmptyState`), styles end in `Style`
  (`PrimaryButtonStyle`), modifiers read as verbs or roles (`.glassSurface()`, `.theme(_:)`), environment values are
  plain nouns (`\.theme`).
- **Small and composable.** Prefer a few general types that combine over many special-purpose ones. Public only what
  an app needs.

## Rules every kit follows

- **No app inside a kit.** No server addresses, keys, product names or product rules. An app passes them in.
- **No globals, no singletons.** Kits get what they need through their initialisers; seams are protocols
  (see `Sources/NamusKitCore/Contracts.swift`).
- **Swift 6, strict concurrency.** Public types are `Sendable`; shared state lives in actors; UI state uses `@Observable`.
- **Below Design, no UIKit or SwiftUI.** Domain and Network kits build and test on the Mac without a simulator.
- **Small public surface.** Public only what an app needs; everything else is internal.
- **Tested.** Swift Testing, with an injected clock and in-memory stores; no network, no sleeps, no real keychain in tests.
- **Documented.** A doc comment on every public declaration, and a short "Getting started" in the kit's DocC catalog.
- **Private by default.** Logs never carry secrets or personal data (see [Logging](#logging)).
- **Accessible and localised (UI).** Dynamic Type, VoiceOver labels, and strings in the kit's own String Catalog.
- **Platforms.** iOS 26 and macOS 26 or later, one code path, no `#available` checks for older systems.

## Folder structure

Every kit has the same five folders, in `Sources/<Kit>/` and again in its tests, `Tests/<Kit>Tests/`: `Atoms`,
`Molecules`, `Organisms`, `Templates` and `Pages`. A folder with no code yet holds an empty `.gitkeep` (SwiftPM
ignores hidden files). A kit's DocC catalogue and its `Resources` stay at the kit's root.

| Level | In NamusKitUI | In every other kit |
|---|---|---|
| Atoms | the smallest views, modifiers and styles, and the values under them: theme, tokens, colour maths, surfaces | the smallest types: values, IDs, errors, protocols and seams |
| Molecules | views made only of atoms | small compositions of atoms: codecs, policies, small helpers |
| Organisms | views made of molecules and atoms | the services an app uses |
| Templates | screen layouts | ready-made wirings of organisms |
| Pages | templates wired to state and logs | runnable examples |

- **New code goes in at its level.** One file sits at one level; a file that holds more than one level sits at the
  highest it holds.
- **Extensions sit with what they add.** A file that only adds a nested value, error or protocol to a type sits where
  that nested type belongs; a file that adds behaviour to a service sits with the service.
- **Stand-ins sit with what they stand in for.** A seam's implementation on the system (keychain, disk, network, a
  system framework) is an organism, and so is its in-memory or scripted stand-in for tests and previews.
- **Tests mirror sources.** A test file sits at the level of the code it tests, and a test of several levels at the
  highest. Shared fixtures and support files sit in `Atoms`, unless only one level uses them.

## Logging

Code at every level, atoms to pages, logs what it does, and all of it through one type: NamusKitCore's `Log`.

- **Injected.** A type that logs takes `log: Log = .disabled` in its initialiser and keeps a copy under its own
  category. NamusKitUI's views read the log from the SwiftUI environment. Never a `LogSink`, a global or a logger of
  the kit's own: the `Log` is what redacts identifiers, summarises errors, skips levels below its minimum and dates
  entries by the app's clock.
- **Categories.** `"<kit>"` or `"<kit>.<part>"`, in lower case: `"sync"`, `"notifications.mutes"`, `"ui.chip"`.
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
  interpolated as it is: the log writes only its type and case, or its domain and code.
- **Not in a SwiftUI body.** A view logs from its actions, tasks and change handlers, never while its body is built.
- **Pure value code doesn't log.** Encoders, maths and value types stay silent; the code that calls them logs.
  NamusKitTesting's fakes don't log either.
- **Covered by tests.** Every kit has a `LogCoverageTests` suite: it drives the kit's types with a `Log` over an
  in-memory sink and checks the entries they write, their categories and levels, and that no personal data gets
  through.
