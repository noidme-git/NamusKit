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

UI depends only on Core, for its `Log`, so any app can use the look with Core alone. Testing may import any kit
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
| 22 | NamusKitUI | Design | the design system: switchable themes from a brand, surfaces by role, tokens, atoms, molecules, organisms | 1 |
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
  (`PrimaryButtonStyle`), modifiers read as verbs or roles (`.surface(_:)`, `.theme(_:)`), environment values are
  plain nouns (`\.theme`).
- **Small and composable.** Prefer a few general types that combine over many special-purpose ones. Public only what
  an app needs.

## Themes

NamusKitUI's `Theme` decides every visual choice: the palette from a `Brand`, type, the material of each surface
role, corners, borders, elevation, density, motion and haptics. Six families ship, each made from a brand: `.glass`
(the default: Liquid Glass on the floating layer, solid content), `.solid`, `.elevated`, `.outlined`, `.immersive`
and `.highContrast`; an app mixes the same parts into its own theme. Views ask for a `SurfaceRole`
(`.surface(.card)`), never a material, and take corners, spacing, edges and motion from the theme, so no widget
hard-codes a radius, a colour or a space, and none calls Liquid Glass directly. The theme applies Increase Contrast,
Reduce Transparency, Reduce Motion, Differentiate Without Color and Dynamic Type once, for every view. Every
component is checked in every family, light and dark.

## Rules every kit follows

- **No app inside a kit.** No server addresses, keys, product names or product rules. An app passes them in.
- **No globals, no singletons.** Kits get what they need through their initialisers; seams are protocols
  (see `Sources/NamusKitCore/Contracts.swift`).
- **Swift 6, strict concurrency.** Public types are `Sendable`; shared state lives in actors; UI state uses `@Observable`.
- **Below Design, no UIKit or SwiftUI.** Domain and Network kits build and test on the Mac without a simulator.
- **Small public surface.** Public only what an app needs; everything else is internal.
- **Tested.** Swift Testing, with an injected clock and in-memory stores; no network, no sleeps, no real keychain in tests.
- **Documented.** A doc comment on every public declaration, and a short "Getting started" in the kit's DocC catalog.
- **Private by default.** Logs never carry secrets or personal data. Code that logs takes a `Log`
  (`log: Log = .disabled`), never a `LogSink`, so every entry goes through Core's redaction and error summaries.
  SwiftUI views get theirs from the environment instead, which an app sets once with `.log(_:)`, and write under
  "ui.<component>" from actions, `onChange`, `task` and `onAppear`, never from `body`.
- **Accessible and localised (UI).** Dynamic Type, VoiceOver labels, and strings in the kit's own String Catalog.
- **Platforms.** iOS 26 and macOS 26 or later, one code path, no `#available` checks for older systems.
